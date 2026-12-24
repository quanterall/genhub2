# GenHub2 results certified by Lean 4

GenHub2's published results are mostly **measurements**: 564 of 593 species right, 885 of 1,000 genomes with
identical substitutions to Nextclade, a 10 MB upload in 4.5 s. Lean has nothing to say about any of them, and a
certificate claiming otherwise would be worse than none.

Underneath those measurements sit a few things that *are* logical claims: pure functions, a hash chain, a file
format. Those are what is certified here, in the manner PQCF settled on
([`docs/lean-certificates.md`](https://github.com/quanterall/pqcf/blob/main/docs/lean-certificates.md)): GenHub2
stays the program, Lean is the judge of the statements it is asked about.

## The trusted base

Lean's kernel, Mathlib and the pinned toolchain, and Lean's standard axioms. Every verdict names the axioms each
theorem used, and the verdicts are kept in [`results/`](results/), one file per day. A certificate's assumptions
about GenHub2 itself are hypotheses carried in the theorem, never axioms: `audit_chain.lean` assumes only that the
record hash does not collide, and says so in every statement that needs it.

## Running them

The checker is [lean-check](https://github.com/quanterall/erlang-lean4) (Lean 4 + Mathlib behind a pool of
supervised workers), in a container with no network:

```sh
git clone https://github.com/quanterall/erlang-lean4 ../lean-check
(cd ../lean-check && docker build -t lean-check docker)
LEAN_CHECK_SRC=../lean-check sh docs/lean/certify_all.sh                   # every certificate
LEAN_CHECK_SRC=../lean-check sh docs/lean/certify_all.sh audit_chain.lean  # one of them
```

GenHub2 does not depend on lean-check to build or to run; nothing in `src/` calls it. `pq_lean`, PQCF's own
certificate writer, is in the node's code path through the `pq` dependency, and is not used yet: GenHub2's results
are per-sample and empirical, so the certificates here are about its modules, not about single answers.

## What is certified

[`certificates/MANIFEST.md`](certificates/MANIFEST.md), with what each certificate states, and -- as important --
what is outside the certified base.
