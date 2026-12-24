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

* and the shared count is the set-theoretic definition itself: the hashes in both sketches among the first S of
  the union, for any two runs that are ascending and distinct -- which is what a sketch is.

Not certified: that a MinHash sketch estimates the Jaccard index well. That is Mash's claim, measured in
`acceptance/RESULTS.md`, not Lean's.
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

/-! ## The shared count against the definition -/

/-- A run that is ascending and distinct, which is what a sketch is. Defined here rather than taken from a library,
so the statement below says what it means on its own. -/
inductive Ascending : List ℕ → Prop
  | nil : Ascending []
  | cons {x : ℕ} {xs : List ℕ} : (∀ y ∈ xs, x < y) → Ascending xs → Ascending (x :: xs)

theorem Ascending.head_lt {x : ℕ} {xs : List ℕ} (h : Ascending (x :: xs)) : ∀ y ∈ xs, x < y := by
  cases h with | cons hlt _ => exact hlt

theorem Ascending.tail {x : ℕ} {xs : List ℕ} (h : Ascending (x :: xs)) : Ascending xs := by
  cases h with | cons _ ht => exact ht

/-- The merge holds exactly the hashes of the two sketches. -/
theorem mem_merge : ∀ (a b : List ℕ) (x : ℕ), x ∈ merge a b ↔ x ∈ a ∨ x ∈ b
  | [], b, x => by simp [merge]
  | a :: as, [], x => by simp [merge]
  | a :: as, b :: bs, x => by
      by_cases hab : a = b
      · subst hab
        have ih := mem_merge as bs x
        simp [merge, ih] <;> tauto
      · by_cases hlt : a < b
        · have ih := mem_merge as (b :: bs) x
          simp [merge, hab, hlt, ih] <;> tauto
        · have ih := mem_merge (a :: as) bs x
          simp [merge, hab, hlt, ih] <;> tauto
termination_by a b _ => a.length + b.length

/-- The definition the walk is measured against: the hashes in both sketches, among the first s of the union. -/
def sharedSpec (a b : List ℕ) (s : ℕ) : ℕ :=
  ((merge a b).take s).countP (fun x => decide (x ∈ a ∧ x ∈ b))

/-- The shared count is that definition, for any two sketches that are ascending and distinct. -/
theorem shared_eq : ∀ (s : ℕ) (a b : List ℕ), Ascending a → Ascending b →
    (jaccard a b s).1 = sharedSpec a b s
  | 0, a, b, _, _ => by cases a <;> cases b <;> simp [jaccard, sharedSpec]
  | _ + 1, [], b, _, _ => by simp [jaccard, sharedSpec]
  | _ + 1, a :: as, [], _, _ => by simp [jaccard, sharedSpec, merge]
  | s + 1, a :: as, b :: bs, ha, hb => by
      unfold sharedSpec
      by_cases hab : a = b
      · subst hab
        have hnotin : ∀ x ∈ merge as bs, x ≠ a := by
          intro x hx
          rcases (mem_merge as bs x).1 hx with h | h
          · exact (ha.head_lt x h).ne'
          · exact (hb.head_lt x h).ne'
        have ih : (jaccard as bs s).1
            = ((merge as bs).take s).countP (fun x => decide (x ∈ as ∧ x ∈ bs)) :=
          shared_eq s as bs ha.tail hb.tail
        simp only [jaccard, if_pos rfl, merge, List.take_succ_cons, List.countP_cons, ih]
        simp
        refine List.countP_congr ?_
        intro x hx
        have hxa : x ≠ a := hnotin x (List.mem_of_mem_take hx)
        simp [hxa]
      · by_cases hlt : a < b
        · have hanotb : a ∉ b :: bs := by
            intro hm
            rcases List.mem_cons.mp hm with h | h
            · exact absurd h (ne_of_lt hlt)
            · exact absurd (lt_trans hlt (hb.head_lt a h)) (lt_irrefl a)
          have hnotin : ∀ x ∈ merge as (b :: bs), x ≠ a := by
            intro x hx
            rcases (mem_merge as (b :: bs) x).1 hx with h | h
            · exact (ha.head_lt x h).ne'
            · intro hxa; exact hanotb (hxa ▸ h)
          have ih : (jaccard as (b :: bs) s).1
              = ((merge as (b :: bs)).take s).countP (fun x => decide (x ∈ as ∧ x ∈ b :: bs)) :=
            shared_eq s as (b :: bs) ha.tail hb
          simp only [jaccard, if_neg hab, if_pos hlt, merge, List.take_succ_cons, List.countP_cons, ih]
          simp [hanotb]
          refine List.countP_congr ?_
          intro x hx
          have hxa : x ≠ a := hnotin x (List.mem_of_mem_take hx)
          simp [hxa]
        · have hbnota : b ∉ a :: as := by
            intro hm
            rcases List.mem_cons.mp hm with h | h
            · exact hab h.symm
            · exact hlt (ha.head_lt b h)
          have hnotin : ∀ x ∈ merge (a :: as) bs, x ≠ b := by
            intro x hx
            rcases (mem_merge (a :: as) bs x).1 hx with h | h
            · intro hxb; exact hbnota (hxb ▸ h)
            · exact (hb.head_lt x h).ne'
          have ih : (jaccard (a :: as) bs s).1
              = ((merge (a :: as) bs).take s).countP (fun x => decide (x ∈ a :: as ∧ x ∈ bs)) :=
            shared_eq s (a :: as) bs ha hb.tail
          simp only [jaccard, if_neg hab, if_neg hlt, merge, List.take_succ_cons, List.countP_cons, ih]
          simp [hbnota]
          refine List.countP_congr ?_
          intro x hx
          have hxb : x ≠ b := hnotin x (List.mem_of_mem_take hx)
          simp [hxb]

end Genhub2Bottom
