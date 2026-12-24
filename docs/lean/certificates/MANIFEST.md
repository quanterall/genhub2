# Lean 4 certificates: what GenHub2 certifies, and what it does not

Every certificate named below has been checked **valid** with lean-check; the verdicts, with the axioms each
theorem used, are in [`../results/`](../results/). How to run them: [`../README.md`](../README.md).

This table is not yet a list of every module. It is the start of the practice: an invariant a test can only
sample, a claim GenHub2 began making on 24 December 2026, the store every task names its inputs
in, the estimator and the two formulas every distance it reports comes from, and the algorithm its trees are built
by.

| certificate | what Lean checks | how |
| --- | --- | --- |
| `audit_chain.lean` | `gh_audit:verify/0` catches any change to the log: a record's hash commits to its content at its sequence number and after its predecessor; altering a record and keeping its hash stops `verify` at that record; repairing the hash stops it at the next one, whose `Prev` still names the old hash; removing a record is caught by the sequence number | the chain as written, with the record hash an injective function it is given (`NoCollisions`) |
| `bottom_s.lean` | `jaccard/3`, the bottom-s estimator the Mash distance is taken from: the number it divides by is exactly `min S |A ∪ B|`, the size of the union's bottom S; the shared count never exceeds it, so the quotient lies in [0, 1]; two equal sketches share every place the walk looks at, so the quotient is 1 and the distance 0; sketches with no hash in common share none | the index walk and its two drain loops as a recursion on the S remaining places, by cases on the two runs' heads |
| `neighbour_joining.lean` | the three facts Saitou and Nei's algorithm turns on, each against the expression `nj.rs` evaluates: the last step is exact (on a three-leaf star the final formulas return the star's own edges, and no other triple fits the three distances); the reduction is exact (`(d(i,k) + d(j,k) - d(i,j))/2` is the tree's own distance from the new node to k, so the reduced matrix is the reduced tree's); and the criterion picks a cherry (on a quartet with a positive internal edge, Q is strictly smaller for each true cherry than for any pair straddling that edge, and equal for the two cherries). With them: the limb formula `d(i,j)/2 + (r_i - r_j)/(2(m-2))` returns the limb exactly, the row sums derived from additivity rather than assumed, and the clamped branch lengths stay in [0, d(i,j)] and add to it | `ring` and `linarith` on the quartet; `Finset` sums for the row-sum split |
| `store.lean` | `gh_store`'s content addressing, given a hash that does not collide: what was put is what is read back, by either branch of the size check; putting keeps every entry hashing to the hash it is filed under, and putting the same content twice changes nothing; **one hash names one content across stores**, so two of a lab's nodes, or two sites, that hold a hash hold the same bytes; and the bytes `ensure/2` pulls from another node, which it hashes again, land at the hash they were asked for | the store as a partial map from hash to content, with `size` standing for `filelib:file_size/1` |
| `distances.lean` | the two formulas that turn a count into a distance, and the guards around the point where each stops being defined: the Mash distance is 0 for identical sketches, stays in [0, 1] for a Jaccard index in (0, 1], and never grows as the index grows; the Jukes-Cantor distance is 0 where nothing differs, stays in [0, `SATURATED`], and never falls as the share of differing sites grows; below each guard the logarithm's argument is positive, and at the Jukes-Cantor guard it is exactly 0 | Mathlib's `Real.log` (`log_nonpos`, `log_le_log`), with the quotients compared by `field_simp` and `linarith` |
| `sketch_format.lean` | `gh2k remap` and `gh_refdb:remap_references/0` change no answer: the ids and the sketches, the only sections of variable length, split and join as a bijection; the offsets section has one entry more than there are references and its last entry is the flat section's length; so every function of a decoded sketch file -- `nearest` among them -- gives what it gave before | `blocks`/`flatten` by induction; the offsets as the prefix sums of the lengths (`List.scanl`) |

## Not certified

- **Every measured result.** Species and family accuracy against NCBI Virus, agreement with Nextclade's
  substitutions, the protein classifier's contribution, and every timing in
  [`acceptance/RESULTS.md`](../../../acceptance/RESULTS.md). These are measurements, not theorems.
- **The confidence thresholds** (0.95 high, 0.85 medium). A threshold is a policy. `gh_classify` reports the
  measured accuracy at each level rather than assuming it, which is the right treatment and is not a proof.
- **Anything downstream of a third-party program**: minimap2, Nextclade, DIAMOND, FastTree, Hostile, Kraken. They
  are outside the trusted base entirely.
- **SHA-256 itself**, Mnesia's durability, and that an action which should have been logged was logged.
  `audit_chain.lean` certifies what `verify` detects, given a hash that does not collide; it does not certify the
  hash, the database, or the completeness of the log.
- **Floating point.** `distances.lean` states its theorems over ℝ, exactly; `gh2k` computes them in `f64`. Rounding,
  overflow and the order of the operations are not certified, and the theorems about the real numbers use
  `Classical.choice`, as any statement about ℝ does. The chain and the format certificates do not.
- **The byte-level sketch serialisation**: the little-endian `u64`s, the 8-byte alignment of each section, and the
  Rust that reads them. `sketch_format.lean` certifies the layout's arithmetic; `gh2k`'s own round-trip test
  (`the_mapped_format_holds_what_was_written`) and the acceptance results cover the bytes.

## Planned

Exact statements worth certifying, in the order they are worth it:

| what | where | method |
| --- | --- | --- |
| the shared count of `jaccard/3` against the set-theoretic definition, `|A ∩ B ∩ bottom_S(A ∪ B)|`, for two arbitrary sorted sketches. `bottom_s.lean` certifies the denominator in full and the shared count at both ends (equal sketches, disjoint sketches); the general numerator needs the union's membership lemmas (`x ∈ merge a b ↔ x ∈ a ∨ x ∈ b`) and the step from a sorted run's head to the rest of it | `minhash.rs` | `merge`'s membership lemma, then `List.countP_congr` over the taken prefix |
| that the three facts in `neighbour_joining.lean` **compose**: an additive matrix in, its own tree out, for every number of leaves. The last step, the reduction and the choice of pair are each certified; what is left is the induction over the leaves on top of them, with trees and additivity defined in Lean rather than taken apart by hand. The Rust test `additive_tree_is_recovered` checks one instance | `nj.rs` | a real proof, not an afternoon: a tree type, additivity, and the four-point condition at every size |
