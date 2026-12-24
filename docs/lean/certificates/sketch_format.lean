/-!
# GenHub2's sketch file: the mapped format holds what was written (`gh2k`, `native/gh2k/src/minhash.rs`)

A reference bundle's sketch file was read by parsing it into a string and two vectors per reference (GH2SKT01); it is
now written in fixed-width sections that a reader maps and uses in place (GH2SKT02), and `gh2k remap` rewrites a
bundle from the one format into the other. The claim that command makes, and that `gh_refdb:remap_references/0`
repeats to the operator, is that **a query's hits and distances do not change**: the references, their hashes and
their order are copied as they are.

The two sections of variable length, the reference ids and the reference sketches, are the only part of the layout
with arithmetic in it: each is written as one flat array with an offsets section of n + 1 entries, and a reader takes
reference r's block between offsets r and r + 1. What is certified here is that this splitting and joining is a
bijection, that the offsets section has one entry more than there are references and that its last entry is the flat
array's length, and that therefore every function of the decoded sketch file -- `nearest` among them, which reads
nothing else -- gives the same answer before and after a remap.

Not certified: the byte-level serialisation (the little-endian `u64`s and the 8-byte alignment of each section), the
Rust implementation itself, and that the sketches are a good estimator of anything. Those are covered by `gh2k`'s own
round-trip test and by the acceptance results, not by Lean.
-/

namespace Genhub2Sketch

universe u
variable {α β : Type u}

/-- One reference, as a query sees it: the identifier, the genome's length and the sketch, ascending and distinct. -/
structure Ref where
  id : List Char
  length : Nat
  hashes : List Nat

/-- A sketch file's content, independent of how it is laid out. -/
structure Db where
  k : Nat
  s : Nat
  refs : List Ref
  index : List (Nat × Nat)

/-- Several blocks written one after another into one flat section. -/
def flatten : List (List α) → List α
  | [] => []
  | xs :: rest => xs ++ flatten rest

/-- A reader taking the blocks back out, each as long as its entry says. -/
def blocks : List Nat → List α → List (List α)
  | [], _ => []
  | l :: ls, xs => xs.take l :: blocks ls (xs.drop l)

/-- The offsets section: n + 1 entries, the prefix sums of the blocks' lengths. -/
def offsets (ls : List Nat) : List Nat := ls.scanl (· + ·) 0

/-- The blocks come back out of the flat section exactly as they went in. -/
theorem blocks_flatten : ∀ xss : List (List α), blocks (xss.map List.length) (flatten xss) = xss
  | [] => rfl
  | xs :: rest => by
      simp only [List.map_cons, blocks, flatten, List.take_left, List.drop_left,
                 blocks_flatten rest]

/-- The offsets section has one entry more than there are blocks. -/
theorem offsets_length (ls : List Nat) : (offsets ls).length = ls.length + 1 := by
  simp [offsets]

private theorem scanl_getLast : ∀ (a : Nat) (ls : List Nat),
    (ls.scanl (· + ·) a).getLast? = some (a + ls.sum)
  | _, [] => by simp
  | a, x :: t => by
      have ih := scanl_getLast (a + x) t
      cases t with
      | nil => simp
      | cons y u => simpa [Nat.add_assoc] using ih

/-- Its last entry is the flat section's length, so the last block ends where the section does. -/
theorem offsets_getLast (ls : List Nat) : (offsets ls).getLast? = some ls.sum := by
  simpa [offsets] using scanl_getLast 0 ls

/-- What `gh2k` writes: the two flat sections with their lengths, and the index as two arrays. -/
structure Sections where
  k : Nat
  s : Nat
  refLength : List Nat
  idLength : List Nat
  ids : List Char
  hashLength : List Nat
  hashes : List Nat
  indexHash : List Nat
  indexRef : List Nat

def encode (db : Db) : Sections where
  k := db.k
  s := db.s
  refLength := db.refs.map Ref.length
  idLength := (db.refs.map Ref.id).map List.length
  ids := flatten (db.refs.map Ref.id)
  hashLength := (db.refs.map Ref.hashes).map List.length
  hashes := flatten (db.refs.map Ref.hashes)
  indexHash := db.index.map Prod.fst
  indexRef := db.index.map Prod.snd

def decode (f : Sections) : Db where
  k := f.k
  s := f.s
  refs := (List.zipWith (fun i (lh : Nat × List Nat) => ⟨i, lh.1, lh.2⟩)
            (blocks f.idLength f.ids)
            (List.zip f.refLength (blocks f.hashLength f.hashes)))
  index := List.zip f.indexHash f.indexRef

theorem refs_roundtrip : ∀ refs : List Ref,
    List.zipWith (fun i (lh : Nat × List Nat) => (⟨i, lh.1, lh.2⟩ : Ref))
      (refs.map Ref.id) (List.zip (refs.map Ref.length) (refs.map Ref.hashes)) = refs
  | [] => rfl
  | r :: rest => by
      simp only [List.map_cons, List.zip_cons_cons, List.zipWith_cons_cons]
      rw [refs_roundtrip rest]

theorem index_roundtrip : ∀ index : List (Nat × Nat),
    List.zip (index.map Prod.fst) (index.map Prod.snd) = index
  | [] => rfl
  | (_, _) :: rest => by
      simp only [List.map_cons, List.zip_cons_cons]
      rw [index_roundtrip rest]

/-- Reading the file back gives the sketches that were written: the references, their ids, their lengths, their
hashes and the index, in their order. -/
theorem decode_encode (db : Db) : decode (encode db) = db := by
  cases db with
  | mk k s refs index =>
      simp only [decode, encode, blocks_flatten, refs_roundtrip, index_roundtrip]

/-- Therefore every answer a query gives is the answer it gave before the remap: `nearest`, and anything else that
reads the sketch file, is a function of what `decode` returns and of nothing else. -/
theorem every_answer_unchanged (f : Db → β) (db : Db) : f (decode (encode db)) = f db := by
  rw [decode_encode]

end Genhub2Sketch
