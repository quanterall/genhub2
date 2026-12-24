/-!
# GenHub2's audit log chain (`gh_audit`)

Every record of the site's audit log (FS 3.4) carries `Prev`, the SHA-256 of the record before it, and `Hash`, the
SHA-256 of its own fields together with `Prev`. `gh_audit:verify/0` walks the log from the first record, holding the
hash it expects and the sequence number it expects, and reports `{broken, Seq}` at the first record whose `Prev`,
`Seq` or `Hash` does not match.

What is certified here: given that the record hash does not collide, a record cannot be changed without `verify`
reporting it, and repairing its hash only moves the break to the record after it. So changing one record of the log
means rewriting every record from it to the end, and removing one is caught by the sequence number.

The assumption is named and carried in every theorem below as `NoCollisions`: GenHub2's hash is SHA-256 of
`term_to_binary({Seq, Time, Actor, Action, Object, Outcome, Detail, Prev}, [deterministic])`, and Lean is told only
that it is injective. Nothing here certifies SHA-256 itself, Mnesia's durability, or that an action which should
have been logged was.
-/

namespace Genhub2Audit

variable {Content Hash : Type}

/-- One record: `content` is what `gh_audit:hash/1` hashes besides `Seq` and `Prev` (time, actor, action, object,
outcome, detail), and `hash` is the hash the record stores. -/
structure Rec (Content Hash : Type) where
  seq : Nat
  content : Content
  prev : Hash
  hash : Hash

/-- `gh_audit:verify/3`: `none` stands for `{broken, Seq}`, `some n` for `{ok, n}`. -/
def verify [DecidableEq Hash] (H : Nat → Content → Hash → Hash) :
    List (Rec Content Hash) → Hash → Nat → Option Nat
  | [], _, n => some (n - 1)
  | r :: rest, prev, n =>
      if r.prev = prev ∧ r.seq = n ∧ H r.seq r.content r.prev = r.hash
        then verify H rest r.hash (n + 1)
        else none

/-- The one assumption: the record hash does not collide. -/
def NoCollisions (H : Nat → Content → Hash → Hash) : Prop :=
  ∀ s c p s' c' p', H s c p = H s' c' p' → s = s' ∧ c = c' ∧ p = p'

/-- A record's stored hash commits to its content, at its sequence number and after its predecessor. -/
theorem content_determined {H : Nat → Content → Hash → Hash} (nc : NoCollisions H)
    {r r' : Rec Content Hash}
    (h : H r.seq r.content r.prev = r.hash) (h' : H r'.seq r'.content r'.prev = r'.hash)
    (hh : r.hash = r'.hash) : r.content = r'.content :=
  (nc _ _ _ _ _ _ (h.trans (hh.trans h'.symm))).2.1

/-- Change a record's content and leave its hash: `verify` stops at that record. -/
theorem altered_content_fails [DecidableEq Hash] {H : Nat → Content → Hash → Hash}
    (nc : NoCollisions H) (r : Rec Content Hash) (rest : List (Rec Content Hash)) (prev : Hash) (n : Nat)
    (hgood : H r.seq r.content r.prev = r.hash) (c' : Content) (hne : c' ≠ r.content) :
    verify H ({ r with content := c' } :: rest) prev n = none := by
  simp only [verify]
  split
  · next h => exact absurd (nc _ _ _ _ _ _ (h.2.2.trans hgood.symm)).2.1 hne
  · rfl

/-- Change a record's content and repair its hash: `verify` stops at the record after it, whose `Prev` still names
the hash the record used to have. -/
theorem rehashed_breaks_next [DecidableEq Hash] {H : Nat → Content → Hash → Hash}
    (nc : NoCollisions H) (r r2 : Rec Content Hash) (rest : List (Rec Content Hash)) (prev : Hash) (n : Nat)
    (hlink : r2.prev = r.hash) (hgood : H r.seq r.content r.prev = r.hash)
    (c' : Content) (hne : c' ≠ r.content) :
    verify H ({ r with content := c', hash := H r.seq c' r.prev } :: r2 :: rest) prev n = none := by
  have hneq : H r.seq c' r.prev ≠ r.hash := fun hh =>
    hne (nc _ _ _ _ _ _ (hh.trans hgood.symm)).2.1
  simp only [verify]
  split
  · next _ =>
      split
      · next h2 => exact absurd (h2.1.symm.trans hlink) hneq
      · rfl
  · rfl

/-- Remove the first record: the next one stands at sequence number 2 where 1 is expected. -/
theorem dropped_record_fails [DecidableEq Hash] {H : Nat → Content → Hash → Hash}
    (r2 : Rec Content Hash) (rest : List (Rec Content Hash)) (z : Hash) (h2 : r2.seq = 2) :
    verify H (r2 :: rest) z 1 = none := by
  simp only [verify]
  split
  · next h => exact absurd (h.2.1.symm.trans h2) (by decide)
  · rfl

end Genhub2Audit
