//! MinHash sketches and nearest-reference search (FS 5.1), after Mash (Ondov et al. 2016,
//! doi:10.1186/s13059-016-0997-x): a genome's sketch is the S smallest hashes of its canonical K-mers; the Jaccard
//! index of two genomes is estimated from their sketches, and the Mash distance D = -ln(2j/(1+j))/K estimates the
//! per-base divergence, so 1 - D estimates the average nucleotide identity.
//!
//! The sketch file holds every reference's sketch and an index, all (hash, reference) pairs sorted, so a query finds
//! the references sharing any of its hashes by binary search, without loading anything else. It is written in
//! fixed-width sections, each starting at a multiple of 8 bytes (GH2SKT02), so a reader maps the file and reads its
//! sections in place: a task pays for the pages its queries touch, not for the file, and tasks on one node share
//! those pages through the page cache. Files in the format before it (GH2SKT01) are still read, by parsing the
//! whole file as before; `gh2k remap` rewrites one without re-sketching the genomes. Classification of a
//! query: the candidates are the references sharing hashes with it; each candidate's Jaccard index is computed
//! exactly from the two bottom-S sketches (the S smallest hashes of their union, Mash's estimator); the TOP nearest
//! are reported, ordered by distance, then shared hashes, then reference order (deterministic).

use crate::fasta::{self, code};
use crate::json_str;
use std::io::{BufWriter, Read, Write};

const MAGIC: &[u8; 8] = b"GH2SKT01";
/// The mapped format: the same sketches and index, in fixed-width sections a reader uses in place (load_v2).
const MAGIC2: &[u8; 8] = b"GH2SKT02";
/// u64 slots of a GH2SKT02 header: magic, k, s, n, m, the seven section offsets, the file's length, one reserved.
const HEAD2: usize = 14 * 8;

extern "C" {
    fn mmap(
        addr: *mut std::ffi::c_void,
        len: usize,
        prot: i32,
        flags: i32,
        fd: i32,
        offset: i64,
    ) -> *mut std::ffi::c_void;
    fn munmap(addr: *mut std::ffi::c_void, len: usize) -> i32;
    fn madvise(addr: *mut std::ffi::c_void, len: usize, advice: i32) -> i32;
}

/// A file mapped read-only and private, unmapped when dropped. The pages are the kernel's page cache, so
/// concurrent tasks on one node share them instead of each holding its own copy.
pub struct Map {
    base: *mut std::ffi::c_void,
    len: usize,
}

// The mapping is read-only for its whole life and has no interior mutability, so sharing it between threads is safe.
unsafe impl Send for Map {}
unsafe impl Sync for Map {}

impl Drop for Map {
    fn drop(&mut self) {
        unsafe { munmap(self.base, self.len) };
    }
}

impl Map {
    fn open(path: &str) -> Result<Map, String> {
        use std::os::fd::AsRawFd;
        let f = std::fs::File::open(path).map_err(|e| format!("{path}: {e}"))?;
        let len = f.metadata().map_err(|e| format!("{path}: {e}"))?.len() as usize;
        if len == 0 {
            return Err(format!("{path}: empty"));
        }
        // PROT_READ, MAP_PRIVATE
        let base = unsafe { mmap(std::ptr::null_mut(), len, 1, 2, f.as_raw_fd(), 0) };
        if base as isize == -1 {
            return Err(format!("{path}: cannot map ({})", std::io::Error::last_os_error()));
        }
        // MADV_RANDOM: the index is read by binary search, so readahead would fetch pages no query asks for
        unsafe { madvise(base, len, 1) };
        Ok(Map { base, len })
    }

    #[inline]
    fn bytes(&self) -> &[u8] {
        unsafe { std::slice::from_raw_parts(self.base as *const u8, self.len) }
    }

    /// The `n` u64s at `off`. The offsets come from the header, which load_v2 has checked against the file's
    /// length, and every section offset it writes is a multiple of 8, so the slice is in range and aligned.
    #[inline]
    fn u64s(&self, off: usize, n: usize) -> &[u64] {
        unsafe { std::slice::from_raw_parts(self.bytes()[off..].as_ptr() as *const u64, n) }
    }

    #[inline]
    fn u32s(&self, off: usize, n: usize) -> &[u32] {
        unsafe { std::slice::from_raw_parts(self.bytes()[off..].as_ptr() as *const u32, n) }
    }
}

pub struct Sketch {
    pub id: String,
    pub length: u64,
    /// ascending, distinct
    pub hashes: Vec<u64>,
}

#[inline]
fn mix(mut x: u64) -> u64 {
    // splitmix64's finaliser: a fixed bijection, so equal K-mers hash equally on every platform
    x = (x ^ (x >> 30)).wrapping_mul(0xbf58476d1ce4e5b9);
    x = (x ^ (x >> 27)).wrapping_mul(0x94d049bb133111eb);
    x ^ (x >> 31)
}

/// The S smallest distinct hashes of the canonical K-mers (K <= 32) of seq; K-mers with other bases than A, C, G, T
/// are skipped.
pub fn sketch(seq: &[u8], k: usize, s: usize) -> Vec<u64> {
    assert!((1..=32).contains(&k));
    let mask: u64 = if k == 32 {
        u64::MAX
    } else {
        (1u64 << (2 * k)) - 1
    };
    let shift = 2 * (k as u64 - 1);
    let (mut fwd, mut rev, mut valid) = (0u64, 0u64, 0usize);
    let mut all: Vec<u64> = Vec::with_capacity(seq.len());
    for &b in seq {
        match code(b) {
            Some(c) => {
                fwd = ((fwd << 2) | c) & mask;
                rev = (rev >> 2) | ((3 - c) << shift);
                valid += 1;
                if valid >= k {
                    all.push(mix(fwd.min(rev)));
                }
            }
            None => valid = 0,
        }
    }
    bottom(all, s)
}

fn bottom(mut v: Vec<u64>, s: usize) -> Vec<u64> {
    if v.len() / 4 > s {
        let (lo, _, _) = v.select_nth_unstable(s * 4);
        let mut lo = lo.to_vec();
        lo.sort_unstable();
        lo.dedup();
        if lo.len() >= s {
            lo.truncate(s);
            return lo;
        }
    }
    v.sort_unstable();
    v.dedup();
    v.truncate(s);
    v
}

/// Mash's Jaccard estimate from two bottom-S sketches: among the S smallest hashes of their union, the fraction in
/// both. Returns (shared among those, the number of those).
pub fn jaccard(a: &[u64], b: &[u64], s: usize) -> (usize, usize) {
    let (mut i, mut j, mut n, mut shared) = (0, 0, 0, 0);
    while n < s && i < a.len() && j < b.len() {
        if a[i] == b[j] {
            shared += 1;
            i += 1;
            j += 1;
        } else if a[i] < b[j] {
            i += 1;
        } else {
            j += 1;
        }
        n += 1;
    }
    while n < s && i < a.len() {
        i += 1;
        n += 1;
    }
    while n < s && j < b.len() {
        j += 1;
        n += 1;
    }
    (shared, n)
}

pub fn distance(j: f64, k: usize) -> f64 {
    if j <= 0.0 {
        1.0
    } else {
        (-(2.0 * j / (1.0 + j)).ln() / k as f64).min(1.0)
    }
}

/// Writes a GH2SKT02 file: the per-reference values as fixed-width sections, each starting at a multiple of 8
/// bytes, so a reader maps the file and takes its slices without parsing. The ids and the sketches have variable
/// length, so each gets an offsets section of n + 1 entries (the last is the section's end).
fn write_v2(
    out: &str,
    k: usize,
    s: usize,
    sketches: &[Sketch],
    index: &[(u64, u32)],
) -> Result<(), String> {
    let (n, m) = (sketches.len(), index.len());
    let hashes: usize = sketches.iter().map(|x| x.hashes.len()).sum();
    let ids: usize = sketches.iter().map(|x| x.id.len()).sum();
    let pad8 = |x: usize| (x + 7) & !7;
    // the sections, in the order they are written
    let o_ref_len = HEAD2;
    let o_hash_off = o_ref_len + n * 8;
    let o_hashes = o_hash_off + (n + 1) * 8;
    let o_id_off = o_hashes + hashes * 8;
    let o_ids = o_id_off + (n + 1) * 8;
    let o_index_hash = pad8(o_ids + ids);
    let o_index_ref = o_index_hash + m * 8;
    let total = o_index_ref + m * 4;

    let mut w = BufWriter::new(std::fs::File::create(out).map_err(|e| format!("{out}: {e}"))?);
    let io = |e: std::io::Error| format!("{out}: {e}");
    w.write_all(MAGIC2).map_err(io)?;
    for v in [
        k as u64,
        s as u64,
        n as u64,
        m as u64,
        o_ref_len as u64,
        o_hash_off as u64,
        o_hashes as u64,
        o_id_off as u64,
        o_ids as u64,
        o_index_hash as u64,
        o_index_ref as u64,
        total as u64,
        0,
    ] {
        w.write_all(&v.to_le_bytes()).map_err(io)?;
    }
    for sk in sketches {
        w.write_all(&sk.length.to_le_bytes()).map_err(io)?;
    }
    let mut at = 0u64;
    for sk in sketches {
        w.write_all(&at.to_le_bytes()).map_err(io)?;
        at += sk.hashes.len() as u64;
    }
    w.write_all(&at.to_le_bytes()).map_err(io)?;
    for sk in sketches {
        for h in &sk.hashes {
            w.write_all(&h.to_le_bytes()).map_err(io)?;
        }
    }
    let mut at = 0u64;
    for sk in sketches {
        w.write_all(&at.to_le_bytes()).map_err(io)?;
        at += sk.id.len() as u64;
    }
    w.write_all(&at.to_le_bytes()).map_err(io)?;
    for sk in sketches {
        w.write_all(sk.id.as_bytes()).map_err(io)?;
    }
    w.write_all(&vec![0u8; o_index_hash - (o_ids + ids)])
        .map_err(io)?;
    for (h, _) in index {
        w.write_all(&h.to_le_bytes()).map_err(io)?;
    }
    for (_, i) in index {
        w.write_all(&i.to_le_bytes()).map_err(io)?;
    }
    w.flush().map_err(io)?;
    Ok(())
}

/// Rewrites a sketch file in the mapped format, so a site adopts it without re-sketching its reference genomes.
/// The sketches and the index are copied as they are: the references, their hashes and their order do not change,
/// and a query's hits and distances are the same before and after.
pub fn remap_cmd(from: &str, to: &str) -> Result<i32, String> {
    let db = load(from)?;
    let (n, k, s) = (db.n(), db.k(), db.s());
    let sketches: Vec<Sketch> = (0..n)
        .map(|r| Sketch {
            id: db.ref_id(r).to_string(),
            length: db.ref_length(r),
            hashes: db.ref_hashes(r).to_vec(),
        })
        .collect();
    let (ih, ir) = (db.index_hash(), db.index_ref());
    let index: Vec<(u64, u32)> = ih.iter().copied().zip(ir.iter().copied()).collect();
    write_v2(to, k, s, &sketches, &index)?;
    println!(
        "{{\"references\":{},\"k\":{},\"s\":{},\"index\":{}}}",
        n,
        k,
        s,
        index.len()
    );
    Ok(0)
}

pub fn sketch_cmd(k: usize, s: usize, db: &str, out: &str) -> Result<i32, String> {
    let recs = fasta::read(db)?;
    let sketches = par_map(&recs, |r| Sketch {
        id: r.id.clone(),
        length: r.seq.len() as u64,
        hashes: sketch(&r.seq, k, s),
    });
    let mut index: Vec<(u64, u32)> = Vec::new();
    for (i, sk) in sketches.iter().enumerate() {
        index.extend(sk.hashes.iter().map(|&h| (h, i as u32)));
    }
    index.sort_unstable();
    write_v2(out, k, s, &sketches, &index)?;
    println!(
        "{{\"references\":{},\"k\":{},\"s\":{},\"index\":{}}}",
        sketches.len(),
        k,
        s,
        index.len()
    );
    Ok(0)
}

/// Where a reference's sketch and the index live: either mapped in place (GH2SKT02) or parsed into memory
/// (GH2SKT01, the format before it, still read so existing bundles keep working).
enum Backing {
    /// section offsets into the map, in bytes
    Mapped {
        map: Map,
        ref_len: usize,
        hash_off: usize,
        hashes: usize,
        id_off: usize,
        ids: usize,
        index_hash: usize,
        index_ref: usize,
    },
    Parsed {
        refs: Vec<Sketch>,
        index_hash: Vec<u64>,
        index_ref: Vec<u32>,
    },
}

pub struct Db {
    k: usize,
    s: usize,
    n: usize,
    m: usize,
    backing: Backing,
}

impl Db {
    #[inline]
    pub fn k(&self) -> usize {
        self.k
    }

    #[inline]
    pub fn s(&self) -> usize {
        self.s
    }

    /// the references
    #[inline]
    pub fn n(&self) -> usize {
        self.n
    }

    /// the (hash, reference) pairs, ascending by hash: index_hash[i] belongs to reference index_ref[i]
    #[inline]
    pub fn index_hash(&self) -> &[u64] {
        match &self.backing {
            Backing::Mapped { map, index_hash, .. } => map.u64s(*index_hash, self.m),
            Backing::Parsed { index_hash, .. } => index_hash,
        }
    }

    #[inline]
    pub fn index_ref(&self) -> &[u32] {
        match &self.backing {
            Backing::Mapped { map, index_ref, .. } => map.u32s(*index_ref, self.m),
            Backing::Parsed { index_ref, .. } => index_ref,
        }
    }

    /// reference r's sketch: ascending, distinct
    #[inline]
    pub fn ref_hashes(&self, r: usize) -> &[u64] {
        match &self.backing {
            Backing::Mapped {
                map,
                hash_off,
                hashes,
                ..
            } => {
                let o = map.u64s(*hash_off, self.n + 1);
                let (a, b) = (o[r] as usize, o[r + 1] as usize);
                map.u64s(*hashes + a * 8, b - a)
            }
            Backing::Parsed { refs, .. } => &refs[r].hashes,
        }
    }

    #[inline]
    pub fn ref_id(&self, r: usize) -> &str {
        match &self.backing {
            Backing::Mapped {
                map, id_off, ids, ..
            } => {
                let o = map.u64s(*id_off, self.n + 1);
                let (a, b) = (o[r] as usize, o[r + 1] as usize);
                std::str::from_utf8(&map.bytes()[*ids + a..*ids + b]).unwrap_or("")
            }
            Backing::Parsed { refs, .. } => &refs[r].id,
        }
    }

    /// the reference genome's length in bases, as sketched
    #[allow(dead_code)]
    #[inline]
    pub fn ref_length(&self, r: usize) -> u64 {
        match &self.backing {
            Backing::Mapped { map, ref_len, .. } => map.u64s(*ref_len, self.n)[r],
            Backing::Parsed { refs, .. } => refs[r].length,
        }
    }
}

/// A sketch file, by its magic: GH2SKT02 is mapped and used in place, GH2SKT01 is parsed.
pub fn load(path: &str) -> Result<Db, String> {
    let mut head = [0u8; 8];
    {
        use std::io::Read as _;
        let mut f = std::fs::File::open(path).map_err(|e| format!("{path}: {e}"))?;
        f.read_exact(&mut head)
            .map_err(|_| format!("{path}: not a gh2k sketch file"))?;
    }
    if &head == MAGIC2 {
        load_v2(path)
    } else if &head == MAGIC {
        load_v1(path)
    } else {
        Err(format!("{path}: not a gh2k sketch file"))
    }
}

/// GH2SKT02: the header is read, the rest is left to the page cache. Nothing is copied or parsed, so the cost does
/// not grow with the file, and a task that classifies one query pays no more than the mapping itself.
fn load_v2(path: &str) -> Result<Db, String> {
    let map = Map::open(path)?;
    if map.len < HEAD2 {
        return Err(format!("{path}: truncated"));
    }
    let h = map.u64s(0, HEAD2 / 8);
    let (k, s, n, m) = (h[1] as usize, h[2] as usize, h[3] as usize, h[4] as usize);
    let off: Vec<usize> = (5..12).map(|i| h[i] as usize).collect();
    if h[12] as usize != map.len {
        return Err(format!("{path}: length {} is not the header's {}", map.len, h[12]));
    }
    for o in &off {
        if *o % 8 != 0 || *o > map.len {
            return Err(format!("{path}: bad section offset {o}"));
        }
    }
    // the sections must end inside the file: the last is index_ref, m u32s
    if off[6] + m * 4 > map.len {
        return Err(format!("{path}: truncated index"));
    }
    Ok(Db {
        k,
        s,
        n,
        m,
        backing: Backing::Mapped {
            map,
            ref_len: off[0],
            hash_off: off[1],
            hashes: off[2],
            id_off: off[3],
            ids: off[4],
            index_hash: off[5],
            index_ref: off[6],
        },
    })
}

/// GH2SKT01: the whole file is read and rebuilt as a String and a Vec per reference. Kept so bundles written
/// before GH2SKT02 still load; `gh2k remap` converts one without re-sketching the genomes.
fn load_v1(path: &str) -> Result<Db, String> {
    let mut f =
        std::io::BufReader::new(std::fs::File::open(path).map_err(|e| format!("{path}: {e}"))?);
    let mut buf = Vec::new();
    f.read_to_end(&mut buf)
        .map_err(|e| format!("{path}: {e}"))?;
    if buf.len() < 40 || &buf[..8] != MAGIC {
        return Err(format!("{path}: not a gh2k sketch file"));
    }
    let mut p = 8;
    let u64at = |p: &mut usize| -> Result<u64, String> {
        let v = buf
            .get(*p..*p + 8)
            .ok_or_else(|| format!("{path}: truncated"))?;
        *p += 8;
        Ok(u64::from_le_bytes(v.try_into().unwrap()))
    };
    let (k, s, n, m) = (
        u64at(&mut p)? as usize,
        u64at(&mut p)? as usize,
        u64at(&mut p)? as usize,
        u64at(&mut p)? as usize,
    );
    let mut refs = Vec::with_capacity(n);
    for _ in 0..n {
        let l = u64at(&mut p)? as usize;
        let id = String::from_utf8_lossy(buf.get(p..p + l).ok_or("truncated")?).into_owned();
        p += l;
        let length = u64at(&mut p)?;
        let c = u64at(&mut p)? as usize;
        let mut hashes = Vec::with_capacity(c);
        for _ in 0..c {
            hashes.push(u64at(&mut p)?);
        }
        refs.push(Sketch { id, length, hashes });
    }
    let (mut index_hash, mut index_ref) = (Vec::with_capacity(m), Vec::with_capacity(m));
    for _ in 0..m {
        index_hash.push(u64at(&mut p)?);
        let v = buf.get(p..p + 4).ok_or("truncated")?;
        index_ref.push(u32::from_le_bytes(v.try_into().unwrap()));
        p += 4;
    }
    Ok(Db {
        k,
        s,
        n,
        m,
        backing: Backing::Parsed {
            refs,
            index_hash,
            index_ref,
        },
    })
}

pub struct Hit {
    pub r: usize,
    pub shared: usize,
    pub of: usize,
    pub distance: f64,
}

pub fn nearest(db: &Db, q: &[u64], top: usize) -> Vec<Hit> {
    let (index_hash, index_ref) = (db.index_hash(), db.index_ref());
    let mut cand: Vec<u32> = Vec::new();
    for h in q {
        let lo = index_hash.partition_point(|x| x < h);
        let mut i = lo;
        while i < index_hash.len() && index_hash[i] == *h {
            cand.push(index_ref[i]);
            i += 1;
        }
    }
    cand.sort_unstable();
    cand.dedup();
    let mut hits: Vec<Hit> = cand
        .into_iter()
        .map(|r| {
            let r = r as usize;
            let (shared, of) = jaccard(q, db.ref_hashes(r), db.s());
            let j = if of > 0 {
                shared as f64 / of as f64
            } else {
                0.0
            };
            Hit {
                r,
                shared,
                of,
                distance: distance(j, db.k()),
            }
        })
        .filter(|h| h.shared > 0)
        .collect();
    hits.sort_by(|a, b| {
        a.distance
            .total_cmp(&b.distance)
            .then(b.shared.cmp(&a.shared))
            .then(a.r.cmp(&b.r))
    });
    hits.truncate(top);
    hits
}

pub fn classify_cmd(db: &str, query: &str, top: usize, to: Option<&str>) -> Result<i32, String> {
    let db = load(db)?;
    let qs = fasta::read(query)?;
    let lines = par_map(&qs, |q| {
        let sk = sketch(&q.seq, db.k(), db.s());
        let hits = nearest(&db, &sk, top);
        let hs: Vec<String> = hits
            .iter()
            .map(|h| {
                format!(
                    "{{\"ref\":{},\"shared\":{},\"of\":{},\"distance\":{:.6},\"ani\":{:.6}}}",
                    json_str(db.ref_id(h.r)),
                    h.shared,
                    h.of,
                    h.distance,
                    1.0 - h.distance
                )
            })
            .collect();
        format!(
            "{{\"query\":{},\"length\":{},\"hashes\":{},\"hits\":[{}]}}",
            json_str(&q.id),
            q.seq.len(),
            sk.len(),
            hs.join(",")
        )
    });
    let text: String = lines.iter().map(|l| format!("{l}\n")).collect();
    match to {
        Some(f) => std::fs::write(f, text).map_err(|e| format!("{f}: {e}"))?,
        None => std::io::stdout()
            .lock()
            .write_all(text.as_bytes())
            .map_err(|e| e.to_string())?,
    }
    Ok(0)
}

/// the distinct values occurring at least twice in a sorted slice
fn solid(v: &[u64]) -> Vec<u64> {
    let mut out = Vec::new();
    let mut i = 0;
    while i < v.len() {
        let mut j = i + 1;
        while j < v.len() && v[j] == v[i] {
            j += 1;
        }
        if j - i >= 2 {
            out.push(v[i]);
        }
        i = j;
    }
    out
}

/// The nearest references of a read set (one or two FASTQ files), as one query named "reads": its sketch is the
/// S smallest hashes among the canonical K-mers seen at least twice, so most sequencing errors (K-mers seen once)
/// stay out (Mash's -m 2).
pub fn screen_cmd(db: &str, fastqs: &[&str], top: usize) -> Result<i32, String> {
    let db = load(db)?;
    let mut data = Vec::new();
    for f in fastqs {
        data.push(std::fs::read(f).map_err(|e| format!("{f}: {e}"))?);
    }
    let reads: Vec<&[u8]> = data
        .iter()
        .flat_map(|d| d.split(|&b| b == b'\n').skip(1).step_by(4))
        .map(|l| l.strip_suffix(b"\r").unwrap_or(l))
        .collect();
    let bases: usize = reads.iter().map(|r| r.len()).sum();
    let chunks: Vec<&[&[u8]]> = reads.chunks(reads.len().div_ceil(16).max(1)).collect();
    let parts = par_map(&chunks, |c| {
        c.iter()
            .flat_map(|r| sketch(r, db.k(), usize::MAX))
            .collect::<Vec<u64>>()
    });
    drop(chunks);
    let mut all: Vec<u64> = parts.into_iter().flatten().collect();
    all.sort_unstable();
    let mut sk = solid(&all);
    drop(all);
    sk.truncate(db.s());
    let hits = nearest(&db, &sk, top);
    println!(
        "{{\"query\":\"reads\",\"reads\":{},\"bases\":{},\"hashes\":{},\"hits\":[{}]}}",
        reads.len(),
        bases,
        sk.len(),
        hits.iter()
            .map(|h| hit_json(&db, h))
            .collect::<Vec<_>>()
            .join(",")
    );
    Ok(0)
}

fn hit_json(db: &Db, h: &Hit) -> String {
    format!(
        "{{\"ref\":{},\"shared\":{},\"of\":{},\"distance\":{:.6},\"ani\":{:.6}}}",
        json_str(db.ref_id(h.r)),
        h.shared,
        h.of,
        h.distance,
        1.0 - h.distance
    )
}

/// Threads for the parallel loops: GH2K_THREADS if set (a task given one of PQCF's slots uses one), otherwise the
/// machine's.
pub fn threads() -> usize {
    std::env::var("GH2K_THREADS")
        .ok()
        .and_then(|v| v.parse().ok())
        .filter(|&n: &usize| n > 0)
        .unwrap_or_else(|| {
            std::thread::available_parallelism()
                .map(|n| n.get())
                .unwrap_or(1)
        })
}

/// f over xs on threads() threads, results in xs' order.
pub fn par_map<T: Sync, U: Send, F: Fn(&T) -> U + Sync>(xs: &[T], f: F) -> Vec<U> {
    let threads = threads().min(xs.len().max(1));
    let chunk = xs.len().div_ceil(threads).max(1);
    std::thread::scope(|sc| {
        let hs: Vec<_> = xs
            .chunks(chunk)
            .map(|c| sc.spawn(|| c.iter().map(&f).collect::<Vec<U>>()))
            .collect();
        hs.into_iter().flat_map(|h| h.join().unwrap()).collect()
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    fn rng_seq(n: usize, seed: u64) -> Vec<u8> {
        let mut x = seed;
        (0..n)
            .map(|_| {
                x = x.wrapping_add(0x9e3779b97f4a7c15);
                b"ACGT"[(mix(x) >> 62) as usize]
            })
            .collect()
    }

    #[test]
    fn canonical_and_identity() {
        let s = rng_seq(5000, 1);
        let a = sketch(&s, 21, 500);
        assert_eq!(a, sketch(&fasta::revcomp(&s), 21, 500));
        assert_eq!(a.len(), 500);
        assert_eq!(jaccard(&a, &a, 500), (500, 500));
        assert_eq!(distance(1.0, 21), 0.0);
        assert_eq!(distance(0.0, 21), 1.0);
    }

    #[test]
    fn the_mapped_format_holds_what_was_written() {
        // a file written as GH2SKT02 and mapped back gives the same ids, sketches and index
        let sketches: Vec<Sketch> = (0..5u64)
            .map(|i| Sketch {
                id: format!("NC_{i:06}.1"),
                length: 1000 + i,
                hashes: (0..3 + i).map(|h| mix(h * 31 + i)).collect::<Vec<u64>>(),
            })
            .map(|mut sk| {
                sk.hashes.sort_unstable();
                sk.hashes.dedup();
                sk
            })
            .collect();
        let mut index: Vec<(u64, u32)> = Vec::new();
        for (i, sk) in sketches.iter().enumerate() {
            index.extend(sk.hashes.iter().map(|&h| (h, i as u32)));
        }
        index.sort_unstable();
        let path = std::env::temp_dir().join(format!("gh2k-map-{}.sketch", std::process::id()));
        let path = path.to_str().unwrap();
        write_v2(path, 21, 1000, &sketches, &index).unwrap();
        let db = load(path).unwrap();
        assert_eq!((db.k(), db.s(), db.n()), (21, 1000, 5));
        for (r, sk) in sketches.iter().enumerate() {
            assert_eq!(db.ref_id(r), sk.id);
            assert_eq!(db.ref_length(r), sk.length);
            assert_eq!(db.ref_hashes(r), sk.hashes.as_slice());
        }
        let (ih, ir) = (db.index_hash(), db.index_ref());
        assert_eq!(ih.len(), index.len());
        for (i, (h, r)) in index.iter().enumerate() {
            assert_eq!((ih[i], ir[i]), (*h, *r));
        }
        // and a query finds the reference it was taken from
        let hits = nearest(&db, &sketches[2].hashes, 1);
        assert_eq!(hits[0].r, 2);
        std::fs::remove_file(path).unwrap();
    }

    #[test]
    fn distance_tracks_divergence() {
        let s = rng_seq(30000, 2);
        let mut m = s.clone();
        for i in (0..m.len()).step_by(100) {
            m[i] = if m[i] == b'A' { b'C' } else { b'A' };
        }
        let (a, b) = (sketch(&s, 21, 1000), sketch(&m, 21, 1000));
        let (sh, of) = jaccard(&a, &b, 1000);
        let d = distance(sh as f64 / of as f64, 21);
        assert!((d - 0.01).abs() < 0.004, "{d}");
    }
}
