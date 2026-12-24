# Lean 4 certificates: what GenHub2 certifies, and what it does not

Every certificate named below has been checked **valid** with lean-check; the verdicts, with the axioms each
theorem used, are in [`../results/`](../results/). How to run them: [`../README.md`](../README.md).

This table is not yet a list of every module. It is the start of the practice: an invariant a test can only
sample, a claim GenHub2 began making on 24 December 2026, and the two formulas every distance it reports comes
from.

| certificate | what Lean checks | how |
| --- | --- | --- |
| `audit_chain.lean` | `gh_audit:verify/0` catches any change to the log: a record's hash commits to its content at its sequence number and after its predecessor; altering a record and keeping its hash stops `verify` at that record; repairing the hash stops it at the next one, whose `Prev` still names the old hash; removing a record is caught by the sequence number | the chain as written, with the record hash an injective function it is given (`NoCollisions`) |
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
| the bottom-s estimator: that `jaccard/3` computes the shared hashes and the size of the union's bottom s, for sorted distinct sketches | `minhash.rs` | induction over the two sorted lists |
| the store's invariant, stated conditionally: a hash names one content, given that SHA-256 does not collide | `src/gh_store.erl` | as `audit_chain.lean` names its assumption |
| neighbour-joining recovers the tree of an additive distance matrix (Saitou and Nei 1987) | `nj.rs` | a real proof; the Rust test `additive_tree_is_recovered` checks one instance |
