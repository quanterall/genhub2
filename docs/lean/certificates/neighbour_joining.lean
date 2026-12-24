/-!
# GenHub2's neighbour-joining (`gh2k`, `native/gh2k/src/nj.rs`)

`newick/2` is Saitou and Nei's algorithm (1987): with m leaves active it picks the pair minimising
`Q(i,j) = (m-2) d(i,j) - r_i - r_j`, writes that pair's two branch lengths, replaces it with one node whose distance
to every other leaf k is `(d(i,k) + d(j,k) - d(i,j))/2`, and stops at three leaves, whose three edges it writes as
`(d(a,b) + d(a,c) - d(b,c))/2` and its rotations.

The theorem the algorithm is famous for -- that on an additive matrix it returns the tree the matrix came from --
is an induction over the leaves on top of three facts, and it is those three that are certified here, each against
the expression `nj.rs` evaluates:

* **the last step is exact**: on a three-leaf star the final formulas return the star's own edge lengths, and no
  other triple fits the three distances;
* **the reduction is exact**: when i and j are joined at a new node u, `(d(i,k) + d(j,k) - d(i,j))/2` is the tree's
  own distance from u to k, so the reduced matrix is the reduced tree's matrix -- the step the induction turns on;
* **the criterion picks a cherry**: on a quartet whose internal edge is longer than nothing, Q is strictly smaller
  for each of the two true cherries than for any of the four pairs that straddle the internal edge, and equal for
  the two cherries. This is the four-point condition in the smallest case that has any content, and it is why the
  pair Q minimises is a pair the tree really joins.

Also certified: the branch lengths `nj.rs` writes for a joined pair stay within [0, d(i,j)] and still add to
d(i,j), clamping and all, and the limb formula `d(i,j)/2 + (r_i - r_j)/(2(m-2))` returns the limb exactly.

Not certified: the induction itself -- that these three facts compose into "an additive matrix in, its own tree
out", for every number of leaves. It is named in the manifest. Nor is any of the floating-point
arithmetic certified: these statements are exact over ℝ, and `nj.rs` computes in `f64`.
-/

namespace Genhub2NJ

/-! ## The last step: three leaves -/

/-- With three leaves left, `nj.rs` writes the three edges of a star. On a star with edges x, y, z the three
formulas return x, y and z exactly. -/
theorem star_exact (x y z : ℝ) :
    ((x + y) + (x + z) - (y + z)) / 2 = x ∧
    ((x + y) + (y + z) - (x + z)) / 2 = y ∧
    ((x + z) + (y + z) - (x + y)) / 2 = z :=
  ⟨by ring, by ring, by ring⟩

/-- And no other triple of edges gives those three distances: the star the last step writes is the only one. -/
theorem star_unique {x y z x' y' z' : ℝ}
    (hab : x + y = x' + y') (hac : x + z = x' + z') (hbc : y + z = y' + z') :
    x = x' ∧ y = y' ∧ z = z' :=
  ⟨by linarith, by linarith, by linarith⟩

/-! ## Joining a pair -/

/-- `nj.rs`'s reduced distance. With i and j joined at a new node u, every path from i to another leaf k runs along
i's limb and then from u to k, and likewise for j; the formula then gives the tree's own distance from u to k, so
the matrix the next round works on is the reduced tree's matrix. -/
theorem reduced_is_the_tree_distance {δi δj dik djk dij duk : ℝ}
    (hik : dik = δi + duk) (hjk : djk = δj + duk) (hij : dij = δi + δj) :
    (dik + djk - dij) / 2 = duk := by
  subst hik; subst hjk; subst hij; ring

/-- Saitou and Nei's limb estimate, as `nj.rs` computes it: given that the two row sums differ only through the two
limbs, over the m - 2 other active leaves, the formula returns i's limb exactly. -/
theorem limb_exact {m δi δj dij ri rj S : ℝ} (hm : 2 < m)
    (hij : dij = δi + δj)
    (hri : ri = (m - 2) * δi + S + dij)
    (hrj : rj = (m - 2) * δj + S + dij) :
    dij / 2 + (ri - rj) / (2 * (m - 2)) = δi := by
  subst hij; subst hri; subst hrj
  have h : m - 2 ≠ 0 := by linarith
  field_simp
  ring

/-- The two branch lengths written for the joined pair: `nj.rs` clamps the first into [0, d(i,j)] because a joined
distance can come out slightly negative, and takes the second as the remainder. They stay non-negative and still
add to d(i,j). -/
theorem limbs_clamped (dij li : ℝ) (h : 0 ≤ dij) :
    0 ≤ min (max li 0) dij ∧ min (max li 0) dij ≤ dij ∧
      0 ≤ dij - min (max li 0) dij ∧ min (max li 0) dij + (dij - min (max li 0) dij) = dij := by
  refine ⟨le_min (le_max_right _ _) h, min_le_right _ _, ?_, by ring⟩
  have : min (max li 0) dij ≤ dij := min_le_right _ _
  linarith

/-- The row sum `r_i` on an additive tree, split into the part that is i's own limb and the part every leaf shares:
over the m - 2 leaves that are neither i nor j, each path from i runs along i's limb and then from u, and the two
remaining terms are d(i,i) = 0 and d(i,j). -/
theorem row_sum_split {ι : Type} [DecidableEq ι] {L : Finset ι} {i j : ι}
    (hi : i ∈ L) (hj : j ∈ L) (hij : i ≠ j)
    {d : ι → ι → ℝ} {δ : ι → ℝ} {du : ι → ℝ}
    (hii : d i i = 0)
    (hik : ∀ k ∈ L, k ≠ i → k ≠ j → d i k = δ i + du k) :
    ∑ k ∈ L, d i k
      = ((L.card : ℝ) - 2) * δ i + (∑ k ∈ (L.erase i).erase j, du k) + d i j := by
  have hjL : j ∈ L.erase i := Finset.mem_erase.mpr ⟨hij.symm, hj⟩
  have h2le : 2 ≤ L.card := Finset.one_lt_card.mpr ⟨i, hi, j, hj, hij⟩
  have h1 : ∑ k ∈ L, d i k = d i i + ∑ k ∈ L.erase i, d i k :=
    (Finset.add_sum_erase L _ hi).symm
  have h2 : ∑ k ∈ L.erase i, d i k = d i j + ∑ k ∈ (L.erase i).erase j, d i k :=
    (Finset.add_sum_erase _ _ hjL).symm
  have h3 : ∑ k ∈ (L.erase i).erase j, d i k = ∑ k ∈ (L.erase i).erase j, (δ i + du k) := by
    refine Finset.sum_congr rfl ?_
    intro k hk
    have hk1 : k ≠ j := (Finset.mem_erase.mp hk).1
    have hk2 : k ≠ i := (Finset.mem_erase.mp (Finset.mem_erase.mp hk).2).1
    have hkL : k ∈ L := (Finset.mem_erase.mp (Finset.mem_erase.mp hk).2).2
    exact hik k hkL hk2 hk1
  have hcard : (((L.erase i).erase j).card : ℝ) = (L.card : ℝ) - 2 := by
    rw [Finset.card_erase_of_mem hjL, Finset.card_erase_of_mem hi,
        Nat.cast_sub (by omega), Nat.cast_sub (by omega)]
    push_cast
    ring
  rw [h1, hii, h2, h3, Finset.sum_add_distrib, Finset.sum_const, nsmul_eq_mul, hcard]
  ring

/-- So on an additive tree the limb formula returns i's limb from the row sums themselves, with nothing assumed
about their shape. -/
theorem limb_exact_on_tree {ι : Type} [DecidableEq ι] {L : Finset ι} {i j : ι}
    (hi : i ∈ L) (hj : j ∈ L) (hij : i ≠ j) (hm : 2 < (L.card : ℝ))
    {d : ι → ι → ℝ} {δ : ι → ℝ} {du : ι → ℝ}
    (hii : d i i = 0) (hjj : d j j = 0) (hsym : d j i = d i j)
    (hdij : d i j = δ i + δ j)
    (hik : ∀ k ∈ L, k ≠ i → k ≠ j → d i k = δ i + du k)
    (hjk : ∀ k ∈ L, k ≠ i → k ≠ j → d j k = δ j + du k) :
    d i j / 2 + ((∑ k ∈ L, d i k) - (∑ k ∈ L, d j k)) / (2 * ((L.card : ℝ) - 2)) = δ i := by
  have h1 := row_sum_split hi hj hij hii hik
  have h2 := row_sum_split hj hi hij.symm hjj (fun k hk hkj hki => hjk k hk hki hkj)
  have hswap : (L.erase j).erase i = (L.erase i).erase j := by
    ext x
    simp only [Finset.mem_erase]
    tauto
  rw [hswap, hsym] at h2
  exact limb_exact hm hdij h1 h2

/-! ## Which pair the criterion picks -/

/-- A quartet: leaves 1 and 2 hang off one end of an internal edge of length e, leaves 3 and 4 off the other, with
limbs a, b, c and d. With four leaves active `nj.rs` compares `2 d(i,j) - r_i - r_j`.

Q is strictly smaller for the cherry {1,2} than for any of the four pairs that straddle the internal edge, and the
other cherry {3,4} ties with it. So the pair the criterion minimises is one the tree really joins, which is what
makes the reduction above apply to it. -/
theorem q_picks_the_cherry {a b c d e d12 d34 d13 d14 d23 d24 r1 r2 r3 r4 : ℝ}
    (he : 0 < e)
    (h12 : d12 = a + b) (h34 : d34 = c + d)
    (h13 : d13 = a + e + c) (h14 : d14 = a + e + d)
    (h23 : d23 = b + e + c) (h24 : d24 = b + e + d)
    (hr1 : r1 = d12 + d13 + d14) (hr2 : r2 = d12 + d23 + d24)
    (hr3 : r3 = d13 + d23 + d34) (hr4 : r4 = d14 + d24 + d34) :
    2 * d12 - r1 - r2 < 2 * d13 - r1 - r3 ∧
    2 * d12 - r1 - r2 < 2 * d14 - r1 - r4 ∧
    2 * d12 - r1 - r2 < 2 * d23 - r2 - r3 ∧
    2 * d12 - r1 - r2 < 2 * d24 - r2 - r4 ∧
    2 * d34 - r3 - r4 = 2 * d12 - r1 - r2 := by
  subst h12; subst h34; subst h13; subst h14; subst h23; subst h24
  subst hr1; subst hr2; subst hr3; subst hr4
  refine ⟨by linarith, by linarith, by linarith, by linarith, by ring⟩

end Genhub2NJ
