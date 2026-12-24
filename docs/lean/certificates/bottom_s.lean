/-!
# GenHub2's bottom-s estimator (`gh2k`, `native/gh2k/src/minhash.rs`)

A sketch is the S smallest hashes of a genome's canonical k-mers. To compare two of them, `jaccard/3` walks both
ascending runs at once and stops after S elements of their union: it returns the hashes they share among those S,
and how many of the union it looked at. `nearest` divides the one by the other and hands the quotient to the Mash
distance (`distances.lean`).

`jaccard` is a loop over indices with two drain loops after it; here it is the same walk written as a recursion on
the S remaining places. What is certified:

* the number it divides by is exactly `min S |A ∪ B|`, the size of the union's bottom S -- Mash's denominator, and
  the reason the quotient is an estimate of the Jaccard index rather than of something else;
* the shared count never exceeds it, so the quotient it hands on lies in [0, 1], which is the range
  `mash_argument_le_one` needs;
* two equal sketches share every place, so the quotient is 1 and the Mash distance is 0 (`mash_identity`);
* sketches with no hash in common share none, so the quotient is 0 and the distance is the saturated 1.

Not certified here: that the shared count equals the full set-theoretic definition for two arbitrary sorted
sketches. That needs the union's membership lemmas, and it is named in the manifest as the next step. Nor does
anything here certify that a MinHash sketch estimates the Jaccard index well; that is Mash's claim, measured in
`acceptance/RESULTS.md`.
-/

namespace Genhub2Bottom

/-- The two sketches' hashes in one ascending run, each hash once: the union the walk is taken over. -/
def merge : List ℕ → List ℕ → List ℕ
  | [], bs => bs
  | a :: as, [] => a :: as
  | a :: as, b :: bs =>
      if a = b then a :: merge as bs
      else if a < b then a :: merge as (b :: bs)
      else b :: merge (a :: as) bs
termination_by a b => a.length + b.length

/-- `minhash.rs`'s `jaccard(a, b, s)`: the shared hashes among the first `s` of the union, and how many of the
union were looked at. The two drain loops after the walk are the second and third cases. -/
def jaccard : List ℕ → List ℕ → ℕ → ℕ × ℕ
  | _, _, 0 => (0, 0)
  | [], bs, s => (0, min s bs.length)
  | a :: as, [], s => (0, min s (a :: as).length)
  | a :: as, b :: bs, s + 1 =>
      if a = b then ((jaccard as bs s).1 + 1, (jaccard as bs s).2 + 1)
      else if a < b then ((jaccard as (b :: bs) s).1, (jaccard as (b :: bs) s).2 + 1)
      else ((jaccard (a :: as) bs s).1, (jaccard (a :: as) bs s).2 + 1)

/-- The denominator is the size of the union's bottom s: Mash's denominator, exactly. -/
theorem count_eq : ∀ (s : ℕ) (a b : List ℕ), (jaccard a b s).2 = min s (merge a b).length
  | 0, a, b => by cases a <;> cases b <;> simp [jaccard]
  | _ + 1, [], b => by simp [jaccard, merge]
  | _ + 1, a :: as, [] => by simp [jaccard, merge]
  | s + 1, a :: as, b :: bs => by
      by_cases hab : a = b
      · have ih := count_eq s as bs
        simp [jaccard, merge, hab, ih]
      · by_cases hlt : a < b
        · have ih := count_eq s as (b :: bs)
          simp [jaccard, merge, hab, hlt, ih]
        · have ih := count_eq s (a :: as) bs
          simp [jaccard, merge, hab, hlt, ih]

/-- The shared count never exceeds it, so the quotient handed to the Mash distance is in [0, 1]. -/
theorem shared_le_count : ∀ (s : ℕ) (a b : List ℕ), (jaccard a b s).1 ≤ (jaccard a b s).2
  | 0, a, b => by cases a <;> cases b <;> simp [jaccard]
  | _ + 1, [], b => by simp [jaccard]
  | _ + 1, a :: as, [] => by simp [jaccard]
  | s + 1, a :: as, b :: bs => by
      by_cases hab : a = b
      · have ih := shared_le_count s as bs
        simp [jaccard, hab]
        omega
      · by_cases hlt : a < b
        · have ih := shared_le_count s as (b :: bs)
          simp [jaccard, hab, hlt]
          omega
        · have ih := shared_le_count s (a :: as) bs
          simp [jaccard, hab, hlt]
          omega

/-- Two equal sketches share every place the walk looks at: the quotient is 1, and the Mash distance 0. -/
theorem jaccard_self : ∀ (s : ℕ) (a : List ℕ), jaccard a a s = (min s a.length, min s a.length)
  | 0, a => by cases a <;> simp [jaccard]
  | _ + 1, [] => by simp [jaccard]
  | s + 1, x :: xs => by
      have ih := jaccard_self s xs
      simp [jaccard, ih]

/-- Sketches with no hash in common share none: the quotient is 0, and the distance the saturated 1. -/
theorem jaccard_disjoint : ∀ (s : ℕ) (a b : List ℕ), (∀ x ∈ a, x ∉ b) → (jaccard a b s).1 = 0
  | 0, a, b, _ => by cases a <;> cases b <;> simp [jaccard]
  | _ + 1, [], b, _ => by simp [jaccard]
  | _ + 1, a :: as, [], _ => by simp [jaccard]
  | s + 1, a :: as, b :: bs, hd => by
      have hne : a ≠ b := by
        intro h
        exact hd a (by simp) (by simp [h])
      by_cases hlt : a < b
      · have ih := jaccard_disjoint s as (b :: bs) (fun x hx => hd x (by simp [hx]))
        simp [jaccard, hne, hlt, ih]
      · have ih := jaccard_disjoint s (a :: as) bs
          (fun x hx => fun hxb => hd x hx (by simp [hxb]))
        simp [jaccard, hne, hlt, ih]

end Genhub2Bottom
