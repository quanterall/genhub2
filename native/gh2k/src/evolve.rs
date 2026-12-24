//! Synthetic sequences with a known answer, for tests: a genome at a given distance from another (`mutate`), and
//! sequences down a given tree (`evolve`). Both substitute under Jukes and Cantor's model, which is the model
//! `nj.rs` inverts (`d = -3/4 ln(1 - 4p/3)`), so a tree evolved here is a tree neighbour-joining can be asked to
//! recover. `simulate` then turns any of these genomes into reads.
//!
//! A branch of length d is **expected substitutions a site**, not the share of sites that end up differing: along
//! it a site differs with probability 3/4 (1 - e^(-4d/3)), which is below d and approaches 3/4. Both commands
//! report what they actually did, so a test compares against the counts rather than against the rate it asked for.
//!
//! Only A, C, G and T are substituted; anything else (N, a gap) is left where it is, so `evolve`'s output is an
//! alignment: every sequence has the sites the root had, in the same order. `mutate` also inserts and deletes, so
//! its output is a genome and not an alignment.
//!
//! The same arguments give the same files: one SplitMix64 stream (`simulate::Rng`) seeded by SEED, drawn in the
//! order the records are read and, for a tree, in depth-first order with the children as the tree writes them.

use crate::fasta;
use crate::phylo;
use crate::simulate::Rng;
use std::io::{BufWriter, Write};

const BASES: [u8; 4] = [b'A', b'C', b'G', b'T'];

/// The longest insertion or deletion one event makes.
const MAX_INDEL: u64 = 10;

/// Jukes and Cantor: the probability that a site differs across a branch of length d.
pub fn jc_p(d: f64) -> f64 {
    0.75 * (1.0 - (-4.0 * d / 3.0).exp())
}

/// Substitutions along one branch, in place; the number made. Each A, C, G or T becomes one of the other three,
/// chosen uniformly, with probability `jc_p(d)`.
fn substitute(seq: &mut [u8], d: f64, rng: &mut Rng) -> usize {
    if d <= 0.0 {
        return 0;
    }
    let p = jc_p(d);
    let mut n = 0;
    for b in seq.iter_mut() {
        let i = match *b {
            b'A' => 0,
            b'C' => 1,
            b'G' => 2,
            b'T' => 3,
            _ => continue,
        };
        if rng.unit() < p {
            *b = BASES[(i + 1 + rng.below(3) as usize) % 4];
            n += 1;
        }
    }
    n
}

fn write_fasta(out: &str, recs: &[(String, Vec<u8>)]) -> Result<(), String> {
    let f = std::fs::File::create(out).map_err(|e| format!("{out}: {e}"))?;
    let mut w = BufWriter::new(f);
    let io = |e: std::io::Error| format!("{out}: {e}");
    for (id, seq) in recs {
        w.write_all(b">").map_err(io)?;
        w.write_all(id.as_bytes()).map_err(io)?;
        w.write_all(b"\n").map_err(io)?;
        w.write_all(seq).map_err(io)?;
        w.write_all(b"\n").map_err(io)?;
    }
    w.flush().map_err(io)
}

/// `gh2k mutate IN.fa RATE INDEL SEED OUT`: every record substituted along a branch of length RATE, then insertions
/// and deletions at INDEL a site, each 1 to MAX_INDEL bases, insertion or deletion with even chance. The id of each
/// record is kept, so a classification's answer can be checked against the genome it came from.
pub fn mutate_cmd(path: &str, rate: f64, indel: f64, seed: u64, out: &str) -> Result<i32, String> {
    let recs = fasta::read(path)?;
    let mut rng = Rng(seed);
    let (mut subs, mut ins, mut del, mut bases) = (0usize, 0usize, 0usize, 0usize);
    let mut done: Vec<(String, Vec<u8>)> = Vec::with_capacity(recs.len());
    for r in &recs {
        let mut s = r.seq.clone();
        subs += substitute(&mut s, rate, &mut rng);
        let mut o: Vec<u8> = Vec::with_capacity(s.len());
        let mut i = 0;
        while i < s.len() {
            if indel > 0.0 && rng.unit() < indel {
                let l = 1 + rng.below(MAX_INDEL) as usize;
                if rng.next() & 1 == 0 {
                    for _ in 0..l {
                        o.push(BASES[rng.below(4) as usize]);
                    }
                    ins += 1;
                    o.push(s[i]);
                    i += 1;
                } else {
                    i += l.min(s.len() - i);
                    del += 1;
                }
            } else {
                o.push(s[i]);
                i += 1;
            }
        }
        bases += o.len();
        done.push((r.id.clone(), o));
    }
    write_fasta(out, &done)?;
    println!(
        "{{\"records\":{},\"bases\":{},\"substitutions\":{},\"insertions\":{},\"deletions\":{},\"rate\":{:.6},\"site_difference\":{:.6}}}",
        done.len(),
        bases,
        subs,
        ins,
        del,
        rate,
        jc_p(rate)
    );
    Ok(0)
}

/// Down the tree from the root sequence: substitutions along each branch, the leaves collected in depth-first
/// order. An internal node's name is ignored; a leaf must have one.
fn walk(
    n: &phylo::Node,
    seq: &[u8],
    rng: &mut Rng,
    out: &mut Vec<(String, Vec<u8>)>,
    subs: &mut usize,
) -> Result<(), String> {
    let d: f64 = match &n.len {
        Some(s) => s
            .trim()
            .parse()
            .map_err(|_| format!("a branch length that is not a number: {s}"))?,
        None => 0.0,
    };
    let mut s = seq.to_vec();
    *subs += substitute(&mut s, d, rng);
    if n.kids.is_empty() {
        if n.name.is_empty() {
            return Err("a leaf without a name".into());
        }
        out.push((n.name.clone(), s));
    } else {
        for k in &n.kids {
            walk(k, &s, rng, out, subs)?;
        }
    }
    Ok(())
}

/// `gh2k evolve TREE.nwk ROOT.fa SEED OUT`: the root's one sequence evolved down TREE, written as an alignment of
/// its leaves. `gh2k nj` on that alignment can then be compared with TREE, which is the answer it should return.
pub fn evolve_cmd(tree: &str, root: &str, seed: u64, out: &str) -> Result<i32, String> {
    let text = std::fs::read_to_string(tree).map_err(|e| format!("{tree}: {e}"))?;
    let t = phylo::parse(&text)?;
    let recs = fasta::read(root)?;
    if recs.len() != 1 {
        return Err(format!("{root}: one root sequence is needed, not {}", recs.len()));
    }
    let mut rng = Rng(seed);
    let mut leaves: Vec<(String, Vec<u8>)> = Vec::new();
    let mut subs = 0usize;
    walk(&t, &recs[0].seq, &mut rng, &mut leaves, &mut subs)?;
    if leaves.is_empty() {
        return Err(format!("{tree}: no leaves"));
    }
    write_fasta(out, &leaves)?;
    println!(
        "{{\"leaves\":{},\"sites\":{},\"substitutions\":{}}}",
        leaves.len(),
        recs[0].seq.len(),
        subs
    );
    Ok(0)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_branch_of_no_length_changes_nothing() {
        let mut s = b"ACGTACGTACGT".to_vec();
        let before = s.clone();
        let mut rng = Rng(1);
        assert_eq!(substitute(&mut s, 0.0, &mut rng), 0);
        assert_eq!(s, before);
    }

    #[test]
    fn jc_p_is_zero_at_zero_and_below_three_quarters() {
        assert_eq!(jc_p(0.0), 0.0);
        assert!(jc_p(0.01) > 0.0 && jc_p(0.01) < 0.01);
        assert!(jc_p(0.1) < jc_p(1.0));
        assert!(jc_p(1.0) < 0.75);
        // 3/4 is the limit, and f64 reaches it once e^(-4d/3) underflows: exact over the reals, not in f64
        assert!(jc_p(100.0) <= 0.75);
    }

    #[test]
    fn substitutions_keep_the_sites_and_leave_other_letters() {
        // every site stays a site, so evolve's output is an alignment; N is not substituted
        let mut s = b"ACGTNNNNACGT".to_vec();
        let mut rng = Rng(2);
        let n = substitute(&mut s, 1.0, &mut rng);
        assert_eq!(s.len(), 12);
        assert_eq!(&s[4..8], b"NNNN");
        assert!(n > 0, "a branch of length 1 should substitute something");
        assert!(s[..4].iter().all(|b| BASES.contains(b)));
    }

    #[test]
    fn a_substituted_base_is_one_of_the_other_three() {
        let mut rng = Rng(3);
        for _ in 0..200 {
            let mut s = b"A".to_vec();
            if substitute(&mut s, 2.0, &mut rng) == 1 {
                assert!(s[0] == b'C' || s[0] == b'G' || s[0] == b'T');
            } else {
                assert_eq!(s[0], b'A');
            }
        }
    }

    #[test]
    fn a_tree_gives_one_sequence_a_leaf_of_the_root_s_length() {
        let dir = std::env::temp_dir().join(format!("gh2k-evolve-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let root = dir.join("root.fa");
        let tree = dir.join("t.nwk");
        let out = dir.join("aln.fa");
        std::fs::write(&root, b">r\nACGTACGTACGTACGTACGTACGTACGTACGT\n").unwrap();
        std::fs::write(&tree, b"((a:0.1,b:0.1):0.1,c:0.1,d:0.1);\n").unwrap();
        let s = |p: &std::path::PathBuf| p.to_str().unwrap().to_string();
        assert_eq!(evolve_cmd(&s(&tree), &s(&root), 5, &s(&out)).unwrap(), 0);
        let recs = fasta::read(&s(&out)).unwrap();
        assert_eq!(recs.len(), 4);
        let names: Vec<&str> = recs.iter().map(|r| r.id.as_str()).collect();
        assert_eq!(names, vec!["a", "b", "c", "d"]);
        assert!(recs.iter().all(|r| r.seq.len() == 32));
        // the same seed gives the same alignment
        let again = dir.join("aln2.fa");
        evolve_cmd(&s(&tree), &s(&root), 5, &s(&again)).unwrap();
        assert_eq!(
            std::fs::read(&out).unwrap(),
            std::fs::read(&again).unwrap()
        );
        std::fs::remove_dir_all(&dir).unwrap();
    }

    #[test]
    fn mutate_keeps_the_ids_and_is_seeded() {
        let dir = std::env::temp_dir().join(format!("gh2k-mutate-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let input = dir.join("in.fa");
        let (a, b) = (dir.join("a.fa"), dir.join("b.fa"));
        std::fs::write(&input, b">NC_000001.1 a genome\nACGTACGTACGTACGTACGTACGTACGTACGT\n").unwrap();
        let s = |p: &std::path::PathBuf| p.to_str().unwrap().to_string();
        assert_eq!(mutate_cmd(&s(&input), 0.1, 0.01, 9, &s(&a)).unwrap(), 0);
        mutate_cmd(&s(&input), 0.1, 0.01, 9, &s(&b)).unwrap();
        assert_eq!(std::fs::read(&a).unwrap(), std::fs::read(&b).unwrap());
        let recs = fasta::read(&s(&a)).unwrap();
        assert_eq!(recs.len(), 1);
        assert_eq!(recs[0].id, "NC_000001.1");
        std::fs::remove_dir_all(&dir).unwrap();
    }
}
