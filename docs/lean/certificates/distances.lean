/-!
# GenHub2's two distances (`gh2k`: `minhash.rs`, `nj.rs`)

Two formulas turn a count into a distance, and each is written with a guard around the point where it stops being
defined. The guards are what is certified here, together with the range and the direction of each formula.

* **The Mash distance** (`minhash.rs`, `distance/2`), from the estimated Jaccard index j of two sketches:
  `if j <= 0 { 1 } else { min(-ln(2j/(1+j))/k, 1) }`. A classification reports `ani = 1 - D`, so D's range is what
  makes an identity an identity.
* **The Jukes-Cantor distance** (`nj.rs`), from the share p of compared sites that differ:
  `if p >= 0.75 { 5 } else { min(-0.75 ln(1 - 4p/3), 5) }`, the 5 being the code's `SATURATED`.

The Jukes-Cantor guard is the interesting one. At p = 3/4 the argument of the logarithm is exactly 0, and above it
the argument is negative: the formula has no value there, which is why the code refuses to evaluate it and returns
the saturated distance instead. Lean's `Real.log` is 0 at 0 by convention, so without that guard a saturated pair of
sequences would come out at distance 0 -- the nearest possible -- rather than the furthest. `jc_argument_vanishes`
states the vanishing, so the guard is on the record as load-bearing and not as decoration.

Not certified: `gh2k` computes in `f64` and Lean's statements are exact over ℝ, so nothing here covers rounding,
overflow or the order of the floating-point operations. Nor does it cover whether these are the right distances for
viral genomes; that is Mash's and Jukes and Cantor's claim, measured in `acceptance/RESULTS.md`, not Lean's.
-/

namespace Genhub2Distance

open Real

/-! ## The Mash distance -/

/-- `minhash.rs`'s `distance(j, k)`. -/
noncomputable def mash (j : ℝ) (k : ℕ) : ℝ :=
  if j ≤ 0 then 1 else min (-(Real.log (2 * j / (1 + j))) / k) 1

/-- For a positive Jaccard index the logarithm's argument is positive: the formula is defined wherever the guard
lets it be evaluated. -/
theorem mash_argument_pos {j : ℝ} (hj : 0 < j) : 0 < 2 * j / (1 + j) := by
  have : (0 : ℝ) < 1 + j := by linarith
  positivity

/-- And it is at most 1 exactly while j ≤ 1, which is what keeps the distance non-negative. -/
theorem mash_argument_le_one {j : ℝ} (hj : 0 < j) (h1 : j ≤ 1) : 2 * j / (1 + j) ≤ 1 := by
  have hp : (0 : ℝ) < 1 + j := by linarith
  rw [div_le_one hp]
  linarith

/-- Two identical sketches are at distance 0. -/
theorem mash_identity {k : ℕ} : mash 1 k = 0 := by
  have h : ¬ ((1 : ℝ) ≤ 0) := by norm_num
  simp only [mash, h, if_false]
  norm_num

/-- The distance never leaves [0, 1], so `ani = 1 - D` never does either. -/
theorem mash_nonneg {j : ℝ} {k : ℕ} (hj : 0 < j) (h1 : j ≤ 1) : 0 ≤ mash j k := by
  have h : ¬ (j ≤ 0) := not_le.mpr hj
  simp only [mash, h, if_false]
  have hlog : Real.log (2 * j / (1 + j)) ≤ 0 :=
    Real.log_nonpos (le_of_lt (mash_argument_pos hj)) (mash_argument_le_one hj h1)
  have : 0 ≤ -(Real.log (2 * j / (1 + j))) / k := by
    apply div_nonneg (by linarith) (Nat.cast_nonneg k)
  exact le_min this (by norm_num)

theorem mash_le_one {j : ℝ} {k : ℕ} : mash j k ≤ 1 := by
  unfold mash
  split
  · exact le_refl 1
  · exact min_le_right _ _

/-- A nearer sketch is never given a greater distance. -/
theorem mash_antitone {j₁ j₂ : ℝ} {k : ℕ} (h1 : 0 < j₁) (h12 : j₁ ≤ j₂) (h2 : j₂ ≤ 1) :
    mash j₂ k ≤ mash j₁ k := by
  have hj2 : 0 < j₂ := lt_of_lt_of_le h1 h12
  have ha : ¬ (j₁ ≤ 0) := not_le.mpr h1
  have hb : ¬ (j₂ ≤ 0) := not_le.mpr hj2
  simp only [mash, ha, hb, if_false]
  have harg : 2 * j₁ / (1 + j₁) ≤ 2 * j₂ / (1 + j₂) := by
    rw [← sub_nonneg]
    have hgap : 2 * j₂ / (1 + j₂) - 2 * j₁ / (1 + j₁)
        = 2 * (j₂ - j₁) / ((1 + j₁) * (1 + j₂)) := by
      have h1' : (1 : ℝ) + j₁ ≠ 0 := by positivity
      have h2' : (1 : ℝ) + j₂ ≠ 0 := by positivity
      field_simp
      ring
    rw [hgap]
    exact div_nonneg (by linarith) (by positivity)
  have hlog : Real.log (2 * j₁ / (1 + j₁)) ≤ Real.log (2 * j₂ / (1 + j₂)) :=
    Real.log_le_log (mash_argument_pos h1) harg
  have hneg : -(Real.log (2 * j₂ / (1 + j₂))) ≤ -(Real.log (2 * j₁ / (1 + j₁))) := neg_le_neg hlog
  have hdiv : -(Real.log (2 * j₂ / (1 + j₂))) / k ≤ -(Real.log (2 * j₁ / (1 + j₁))) / k := by
    rw [div_eq_mul_inv, div_eq_mul_inv]
    exact mul_le_mul_of_nonneg_right hneg (by positivity)
  exact min_le_min hdiv (le_refl 1)

/-! ## The Jukes-Cantor distance -/

/-- `nj.rs`'s `SATURATED`. -/
noncomputable def saturated : ℝ := 5

/-- `nj.rs`'s Jukes-Cantor distance of the share p of compared sites that differ. -/
noncomputable def jc (p : ℝ) : ℝ :=
  if 3 / 4 ≤ p then saturated else min (-(3 / 4) * Real.log (1 - 4 * p / 3)) saturated

/-- Below the guard the logarithm's argument is positive: the formula is defined exactly where it is evaluated. -/
theorem jc_argument_pos {p : ℝ} (hp : p < 3 / 4) : 0 < 1 - 4 * p / 3 := by linarith

/-- At the guard it is 0, where the formula has no value. Lean's `Real.log` is 0 there, so without the guard the
furthest pair of sequences would be reported at distance 0. -/
theorem jc_argument_vanishes : (1 : ℝ) - 4 * (3 / 4) / 3 = 0 := by norm_num

/-- Sequences that differ nowhere are at distance 0. -/
theorem jc_zero : jc 0 = 0 := by
  have h : ¬ ((3 : ℝ) / 4 ≤ 0) := by norm_num
  simp only [jc, h, if_false, saturated]
  norm_num

/-- The distance is never negative and never above the saturated value. -/
theorem jc_nonneg {p : ℝ} (hp : 0 ≤ p) : 0 ≤ jc p := by
  unfold jc saturated
  split
  · norm_num
  · next hlt =>
      have hlt' : p < 3 / 4 := not_le.mp hlt
      have hle : 1 - 4 * p / 3 ≤ 1 := by linarith
      have hlog : Real.log (1 - 4 * p / 3) ≤ 0 :=
        Real.log_nonpos (le_of_lt (jc_argument_pos hlt')) hle
      exact le_min (by nlinarith) (by norm_num)

theorem jc_le_saturated {p : ℝ} : jc p ≤ saturated := by
  unfold jc
  split
  · exact le_refl saturated
  · exact min_le_right _ _

/-- More differing sites never give a smaller distance. -/
theorem jc_mono {p₁ p₂ : ℝ} (h0 : 0 ≤ p₁) (h12 : p₁ ≤ p₂) (h2 : p₂ < 3 / 4) : jc p₁ ≤ jc p₂ := by
  have h1 : p₁ < 3 / 4 := lt_of_le_of_lt h12 h2
  have ha : ¬ ((3 : ℝ) / 4 ≤ p₁) := not_le.mpr h1
  have hb : ¬ ((3 : ℝ) / 4 ≤ p₂) := not_le.mpr h2
  simp only [jc, ha, hb, if_false]
  have hlog : Real.log (1 - 4 * p₂ / 3) ≤ Real.log (1 - 4 * p₁ / 3) :=
    Real.log_le_log (jc_argument_pos h2) (by linarith)
  exact min_le_min (by nlinarith) (le_refl saturated)

end Genhub2Distance
