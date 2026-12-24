/-!
# GenHub2's content-addressed store (`src/gh_store.erl`)

A file is kept at `<data_dir>/store/<first two hex digits>/<sha256 hex>` and never changed, "so a hash names its
content everywhere: in tasks, results, provenance records and MQTT messages" (FS 3.2). Tasks on an owner's other
nodes fetch what they need from the coordinating node's store (`ensure/2`), and between sites the FVLLMP data route
will do the same (FS 4.5). Everything that rests on that sentence rests on one assumption, which is stated here as a
hypothesis rather than assumed quietly: **the hash does not collide**.

`put_file/1` and `move_file/1` keep an entry already at a hash when `filelib:is_regular(Dst)` holds and its size
equals the source's, and write it otherwise. The size comparison is a guard against an earlier write that was cut
short; it is not what makes the store sound. What makes it sound is the hash, and `put_get` below is where that
shows: the shortcut returns the content asked for **because** equal hashes mean equal content, not because equal
sizes mean equal content.

What is certified:

* putting content leaves the store holding that content at its hash, by either branch of the size check;
* putting keeps the store well formed, and putting the same content twice changes nothing: an entry is written once;
* one hash names one content **across stores** -- two of a lab's nodes, or two sites of the federation, that hold
  the same hash hold the same bytes, which is what lets a task name its inputs by hash alone;
* `ensure/2` re-hashes what it pulls (`Hash = put_binary(Bin)`), so bytes that arrive from another node and pass
  that match land at the hash they were asked for.

Not certified: SHA-256 itself; the file system under the store (`rename`'s atomicity, the hard links, the read-only
mode that makes a write through another link fail, `filelib:file_size`); Mnesia's durability; and that a size
comparison distinguishes two contents -- it does not, which is the point made above.
-/

namespace Genhub2Store

variable {Content Hash : Type}

/-- The store as the paths say it is: a hash either names a file or it does not. -/
abbrev Store (Content Hash : Type) := Hash → Option Content

/-- The one assumption, named: `gh_store:file_hash/1` does not collide. -/
def NoCollisions (H : Content → Hash) : Prop := ∀ c c', H c = H c' → c = c'

/-- Every entry holds content that hashes to the hash it is filed under. -/
def WellFormed (H : Content → Hash) (st : Store Content Hash) : Prop :=
  ∀ h c, st h = some c → H c = h

/-- `put_file/1` and `move_file/1`: an entry already at the hash is kept when its size matches, and written
otherwise. `size` stands for `filelib:file_size/1`. -/
def put [DecidableEq Hash] (H : Content → Hash) (size : Content → ℕ)
    (st : Store Content Hash) (c : Content) : Store Content Hash :=
  match st (H c) with
  | some c' => if size c' = size c then st else Function.update st (H c) (some c)
  | none => Function.update st (H c) (some c)

/-- What was put is what is read back, by either branch. In the branch that keeps an entry it is the hash, not the
size, that makes this true: the entry already there hashes to the same hash, so it is the same content. -/
theorem put_get [DecidableEq Hash] {H : Content → Hash} {size : Content → ℕ}
    (nc : NoCollisions H) {st : Store Content Hash} (hwf : WellFormed H st) (c : Content) :
    put H size st c (H c) = some c := by
  unfold put
  cases hst : st (H c) with
  | none => simp [hst, Function.update_self]
  | some c' =>
      have hc' : c' = c := nc c' c (hwf (H c) c' hst)
      by_cases hsz : size c' = size c
      · simpa [hst, hsz, hc'] using hst
      · simp [hst, hsz, Function.update_self]

/-- Putting keeps the store well formed. -/
theorem put_wellFormed [DecidableEq Hash] {H : Content → Hash} {size : Content → ℕ}
    {st : Store Content Hash} (hwf : WellFormed H st) (c : Content) :
    WellFormed H (put H size st c) := by
  unfold WellFormed put
  cases hst : st (H c) with
  | none =>
      intro h x hx
      by_cases hh : h = H c
      · subst hh; simp at hx; subst hx; rfl
      · simp only [Function.update_apply, if_neg hh] at hx; exact hwf h x hx
  | some c' =>
      by_cases hsz : size c' = size c
      · simp only [hsz, if_true]; exact hwf
      · simp only [hsz, if_false]
        intro h x hx
        by_cases hh : h = H c
        · subst hh; simp at hx; subst hx; rfl
        · simp only [Function.update_apply, if_neg hh] at hx; exact hwf h x hx

/-- An entry is written once: putting the same content again changes nothing. -/
theorem put_idem [DecidableEq Hash] {H : Content → Hash} {size : Content → ℕ}
    (nc : NoCollisions H) {st : Store Content Hash} (hwf : WellFormed H st) (c : Content) :
    put H size (put H size st c) c = put H size st c := by
  have h1 : put H size st c (H c) = some c := put_get nc hwf c
  generalize hst' : put H size st c = st' at h1 ⊢
  unfold put
  rw [h1]
  simp

/-- One hash names one content, across any two well-formed stores: two of a lab's nodes, or two sites, that hold
the same hash hold the same bytes. -/
theorem same_hash_same_content {H : Content → Hash} (nc : NoCollisions H)
    {st₁ st₂ : Store Content Hash} (h₁ : WellFormed H st₁) (h₂ : WellFormed H st₂)
    {h : Hash} {c₁ c₂ : Content} (e₁ : st₁ h = some c₁) (e₂ : st₂ h = some c₂) : c₁ = c₂ :=
  nc c₁ c₂ ((h₁ h c₁ e₁).trans (h₂ h c₂ e₂).symm)

/-- `ensure/2`: the bytes pulled from another node are hashed again, and the match `Hash = put_binary(Bin)` holds
only if they hash to the hash asked for. Bytes that pass it land at that hash. -/
theorem pulled_lands_at_its_hash [DecidableEq Hash] {H : Content → Hash} {size : Content → ℕ}
    (nc : NoCollisions H) {st : Store Content Hash} (hwf : WellFormed H st)
    {h : Hash} {c : Content} (checked : H c = h) : put H size st c h = some c := by
  subst checked
  exact put_get nc hwf c

end Genhub2Store
