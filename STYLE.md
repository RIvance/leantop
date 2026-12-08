# Lean 4 coding style

This guide gives house conventions for Lean programs, libraries, and proofs. The module layout
distinguishes implementation, formalization, and worked examples. The formatting rules apply across
all three. Modules that encode a published calculus also use the conventions for metavariables,
notation, and inference rules.

- [Project structure](#project-structure)
- [Names, notation, and comments](#names-notation-and-comments)
- [Expressions and indentation](#expressions-and-indentation)
- [Definitions and theorem statements](#definitions-and-theorem-statements)
- [Proofs](#proofs)
  - [Rewrite lists and tactic clauses](#rewrite-lists-and-tactic-clauses)
  - [Cases and induction](#cases-and-induction)
  - [Calculational proofs](#calculational-proofs)

Examples of individual tactics, branches, and rules assume the surrounding local context. Some
examples show two layouts of the same short expression so the point of the line break is visible. In
ordinary code, use the compact form when it fits. Every counterexample starts with `-- BAD` on its
own line.

## Project structure

A Lean project has two principal parts. The **implementation** defines the data and operations that
clients use. The **formalization** gives mathematical specifications and proves properties of the
model and the implementation. Worked examples have a third, optional home. Choose directory names
that fit the project. For example, the codec below calls its implementation `Implementation/`,
while the language project calls it `Core/`. Both use `Formalization/` for the mathematical
development and `Examples/` for worked examples. `Metatheory/` is another name for the formalization.

### A library and its formalization

Consider a run-length codec. A run stores a count and a value. The encoder groups adjacent equal
values into positive-length runs. The decoder repeats each value its specified number of times.

```text
Rle.lean                           -- public entry point for the codec
Rle/
  Implementation/
    Run.lean                       -- Run α and the operations its clients need
    Encode.lean                    -- encode : List α → List (Run α), given decidable equality
    Decode.lean                    -- decode : List (Run α) → List α
  Formalization/
    Canonical.lean                 -- positive counts and different values in adjacent runs
    Decode.lean                    -- laws of decoding, including distribution over append
    RoundTrip.lean                 -- the two round-trip laws and their hypotheses
  Examples/
    RepeatedLetters.lean           -- a worked encoding and decoding
Main.lean                          -- optional executable, including argument handling and IO
```

The two round trips explain the boundary. `decode (encode xs) = xs` holds for every input list. The
converse, `encode (decode rs) = rs`, needs `Canonical rs`. For example, `[⟨1, 'a'⟩, ⟨1, 'a'⟩]`
re-encodes as `[⟨2, 'a'⟩]` after decoding. A zero-length run disappears altogether. The encoder and
decoder belong in `Implementation/`. The predicate and theorems belong in `Formalization/`. A
walk-through of how `['a', 'a', 'b']` becomes two runs belongs in `Examples/RepeatedLetters.lean`,
even if the walk-through ends with a proof.

Implementation modules import the interfaces and algorithms they use. A client can import
`Rle.Implementation.Decode` on its own. `Rle.lean` gathers the public implementation modules.
Formalization modules can import any of those modules. `Rle.Formalization.RoundTrip` imports the
encoder, decoder, and the specification it needs. A worked example may import either part or both.
Keep both the implementation and its formalization independent of `Examples/`. If the proofs have a
public entry point of their own, `Rle/Formalization.lean` can collect them. A regression test
belongs with the test suite.

**A proof's role determines its home.** Keep a termination argument with its recursive function, a
bounds proof with the access it justifies, and a small lemma required to construct or use a public
value with that interface. Put independent laws, correctness results, and substantial induction
arguments in the formalization. If an interface itself mentions an invariant, put the invariant
where the interface can depend on it. Keep one definition of the shared type or predicate.

The following excerpts from `Implementation/Run.lean` and `Implementation/Decode.lean` give the
declarations used by the proof examples below. They share the package namespace.

```lean
structure Run (α : Type) where
  count : Nat
  value : α

def decode {α : Type} : List (Run α) → List α
  | [] => []
  | run :: rest => List.replicate run.count run.value ++ decode rest
```

In `Examples/RepeatedLetters.lean`, one can show what a particular input does.

```lean
example : decode [⟨2, 'a'⟩, ⟨1, 'b'⟩] = ['a', 'a', 'b'] := rfl
```

### A language implementation and its metatheory

The same division applies to a language project. An executable typechecker and a declarative typing
judgment are different artifacts. The theorem relating them imports both. A syntax type shared by
the checker and the judgment has one owner. For example, a project with two evaluation relations and
an elaborator can grow into this layout.

```text
Mini/
  Core/
    Syntax.lean                    -- shared terms, types, binders, and substitution
    Typecheck.lean                 -- executable typechecker
    Eval.lean                      -- executable evaluator
    Elaborate.lean                 -- source-to-target translation
  Formalization/
    Substitution.lean              -- algebraic laws of binding and substitution
    Typing/
      Judgment.lean                -- contexts, well-formedness, subtyping, and typing
      Structural.lean              -- regularity, weakening, substitution, and uniqueness
      CheckerCorrectness.lean      -- relates Typecheck to the typing judgment
    Semantics/
      Common.lean                  -- states, values, and observations shared by the relations
      SmallStep.lean               -- one-step reduction and dispatch rules
      BigStep.lean                 -- evaluation relation
      Safety.lean                  -- progress and preservation
      Determinism.lean             -- uniqueness of evaluation results
      EvalCorrectness.lean         -- relates Eval to the evaluation relation
      Correspondence.lean          -- agreement between small-step and big-step semantics
    Elaboration/
      Judgment.lean                -- source-to-target elaboration relation
      Correctness.lean             -- totality, soundness, or completeness
  Examples/
    Identity.lean                  -- a worked program and its derivation
```

Within `Formalization/`, group modules by subject and distinguish a judgment from theorems about it.
`Typing/Judgment.lean` can define `HasType` without importing the checker.
`Typing/CheckerCorrectness.lean` imports both `HasType` and the checker to state their agreement.
Similarly, `Semantics/Safety.lean` imports typing and reduction to prove preservation. Its result
depends on both subjects and belongs with the behavior it characterizes. In a foundational type
theory, typing, equality, and reduction may form one family of judgments under
`Formalization/Semantics.lean`. Give typing its own module when it is an independent subject. If a
project only formalizes a calculus, its mathematical syntax can live in `Formalization/Syntax.lean`
until an actual implementation shares it.

Use one module for a small subject, such as `Eval.lean`. Split it into a directory when the subject
has several modules or a clear reason to grow. Put related variants beneath their subject, shared
definitions at that subject's root, and correspondence results where they can import both variants.
For instance, if small-step semantics grows, `Semantics/SmallStep.lean` can become
`Semantics/SmallStep/Rules.lean` and `Semantics/SmallStep/Safety.lean` can hold its safety proofs.
The comparison with big-step semantics still belongs in `Semantics/Correspondence.lean`. This works
equally well for distinct elaboration algorithms or relations. Add only the layers the project uses.
`Examples/` may contain a single module because it marks the boundary between the development and
its worked uses.

Keep a canonical import path for each public concept. When a concept moves, update its imports. Use
forwarding modules or deprecated aliases for an explicit compatibility commitment. Keep the CLI and
its dependencies at the executable boundary.

## Names, notation, and comments

| Declaration | House convention | Examples |
| --- | --- | --- |
| Types, inductive types, structures, and type classes | `UpperCamelCase` | `Run`, `ParseError`, `HasWeight` |
| Named propositions, predicates, and relations | `UpperCamelCase` | `Canonical`, `HasType`, `Step` |
| Variables, fields, functions, and values | `lowerCamelCase` | `input`, `byteOffset`, `parseEntry` |
| Named proofs, lemmas, and theorems | `lowerCamelCase` | `decodeAppend`, `decodeEncode`, `preservation` |
| Data and relation constructors | `lowerCamelCase` within the type's namespace | `ParseError.unexpectedEnd`, `HasType.var`, `Step.beta` |

In a pattern, `.unexpectedEnd` suffices when the expected type identifies the constructor. Lean
already supplies the constructor namespace. Prefixes such as `T_Var` and `Step_Beta` duplicate it.
Keep an established external API's spelling when referring to its declarations, including library
theorems such as `List.map_append`.

Use English names that distinguish roles in executable code, such as `input`, `offset`, and
`fallback`. Short conventional names work where the type and scope explain them, as in
`(f : α → β) (xs : List α)`. Use the conventional Unicode spelling for a mathematical symbol in code
and comments, including `→`, `←`, `∀`, `∧`, and `≃`. Keep ordinary Lean tokens such as `fun`, `=>`,
and `:=`. Use established notation consistently in a domain that has it.

Use `/-! … -/` for a module introduction or a named section and `/-- … -/` for documentation
attached to a declaration. Explain what a reader needs to know, such as the unit of an offset or an
invariant connecting two fields. A short plain section comment also suffices.

```lean
/-! ### Input positions -/

/-- Position of a parser in its input. -/
structure Cursor where
  /-- Byte offset of the next unread character. -/
  byteOffset : Nat
```

Use the heading itself to mark the section. Decorative dividers add noise to symbol searches and are
awkward to maintain.

```lean
-- BAD
/-- ========================================================================= -/
/-- ** Value Application                                                      -/
/-- ========================================================================= -/
```

## Expressions and indentation

### Block indentation and line length

Use two spaces per nested block. Arguments of one application, operands at the same level,
alternative branches, and premises of one rule are siblings. Give each group a common indentation.
Never align a continuation by counting across a long name on the preceding line.

Aim for 120 columns. Keep short applications, ordinary infix expressions, `let` bindings, named
arguments, and short tactic sequences intact. A modest excess is reasonable for a complete equation.
When a line genuinely needs wrapping, look first for the boundary between the statement and its
proof, a `calc` equation and its justification, a tactic and its expression, or a term and its
argument list. A long argument list is the ordinary case where sibling expressions can each occupy a
line. Split inside a single equation or comparison only after these boundaries have been used.

Short match alternatives may align their arrows locally.

```lean
match e with
| .lit n     => .lit n
| .var x     => .var x
| .add e₁ e₂ => .add (simplify e₁) (simplify e₂)
| .mul e₁ e₂ => .mul (simplify e₁) (simplify e₂)
| .call f es => .call (simplify f) (es.map simplify)
```

A complex branch starts a new block immediately after `=>`, or opens a delimiter on the arrow line.
This counterexample makes the indentation depend on the width of the pattern.

```lean
-- BAD
| .branch cond yes no => .branch (simplify cond)
                                 (simplify yes)
                                 (simplify no)
```

If the application needs to wrap, indent its head under the branch, then indent its arguments one
level further. The abbreviated terms below illustrate the shape of a longer branch.

```lean
| .branch cond yes no =>
  .branch
    (simplify cond)
    (simplify yes)
    (simplify no)
```

The same rule works for sequential code. Line up the actions in a `do` block. Indent an action
controlled by `for` or `if` under that construct.

```lean
def printNonempty (lines : List String) : IO Unit := do
  for line in lines do
    if !line.isEmpty then
      IO.println line
```

### Applications, operators, and delimiters

Keep `exact List.Perm.trans hxy hyz` on one line. If an application following a tactic is genuinely
long, give the tactic and its argument distinct levels. Parenthesize the whole term when the
delimiter makes the extent of a long application visible. Arguments remain siblings even when one
contains a nested application.

```lean
exact (
  List.Perm.trans
    (List.Perm.append hleft₁ hright₁)
    (List.Perm.append hleft₂ hright₂)
)
```

For `change`, put the tactic on its own line when it governs a wrapped expression. Place the
function below it and the function's arguments one level further in. If the goal is an equality,
bring `=` back to the level of its left operand.

```lean
change
  List.foldl
    (fun acc x => acc + weight x)
    initial
    items
  = expected
```

```lean
-- BAD
change List.foldl
  (fun acc x => acc
    + weight x) initial items = expected
```

Preserve an ordinary expression such as `a + b = c` as a unit. If even a single side is
exceptionally wide, start each continued operator at the same depth as the first operand. Do not end
a line of an ordinary proposition with a bare `=`, `↔`, `→`, or comparison sign and leave its
right-hand side on the next line. In a documented judgment constructor, the premise-per-line layout
deliberately keeps `→` after each premise. The schematic operands here stand for expressions that
would actually need the space.

```lean
change
  weightOfAcceptedEntries configuration accepted
  + weightOfRetriedEntries configuration retried
  + weightOfDeferredEntries configuration deferred
  = totalWeight
```

Keep connected notation such as `matrix[i][j]` together. For a multiline group opened by `(`, `[`,
`{`, or `⟨` whose contents begin on the following line, show the matching delimiter at the
indentation of the construct that opened it. Give it its own line. Where the enclosing syntax
continues, its punctuation or clause can follow the closing delimiter, as in `) : List String` or
`) with ⟨hx, hy⟩`. A multiline proof's final `}` always stands alone.

For example, keep `exact ⟨h₁, h₂⟩` inline. Longer tuple, subtype, and existential constructor terms
use the same shape.

```lean
exact ⟨
  Nat.le_trans h₁ h₂,
  Nat.le_trans h₃ h₄
⟩
```

## Definitions and theorem statements

### Declaration heads and bodies

The position of `:=` depends on everything **before** it. A short head and result type keep `:=` on
the same line, even when the body itself needs a block.

```lean
def transform (xs : List Nat) (f : Nat → Nat) : List Nat := xs.map f
```

```lean
def transformPositive (xs : List Nat) (f : Nat → Nat) : List Nat :=
  (xs.map f).filter (fun n => n > 0)
```

Once the head or type has wrapped, put `:=` at the declaration's base indentation on a fresh line.
Wrapped parameters and the result proposition belong one level under the declaration. Keep adjacent
short binders together when they fit. Inside a long binder, break after `x :`, indent the type, then
indent that type constructor's arguments. Bring the closing parenthesis back to the binder's level.
The compact types below stand in for longer application-specific types.

```lean
def collectNames
  (entries :
    List
      (String × List (Nat × Bool))
  ) : List String
:= entries.map Prod.fst
```

Definitions admit a second layout. A result type brought back to the **base** indentation can carry
`:=` on the same line. This exception applies to the base-level `: Result` line. An indented final
parameter or result line still takes a fresh `:=`.

```lean
def transform
  (xs : List Nat)
  (f : Nat → Nat)
: List Nat := xs.map f
```

```lean
-- BAD
def transform
  (xs : List Nat)
  (f : Nat → Nat) : List Nat := xs.map f
```

### Propositions and proof openers

For a `theorem`, `lemma` where supported, `example`, or local `have`, keep `:= by …` inline only if
the keyword, complete proposition, and proof opener share one line. A wrapped statement takes
`:= by {` on a fresh line at the declaration's indentation, even for a single tactic. Indent wrapped
binders and the proposition equally. Keep the equation together when breaking before its proof
suffices.

```lean
theorem appendNil (xs : List α) : xs ++ [] = xs := by simp

theorem lengthMapAppend
  (f : α → β) (prefix suffix : List α) :
  ((prefix ++ suffix).map f).length = prefix.length + suffix.length
:= by {
  simp only [List.length_map, List.length_append]
}
```

Apply the same boundary inside a proof. A short local fact may read `have h : P := by simp`. For a
long proposition, align the opener with `have`.

```lean
have hpreserved :
  Γ ⊢ substitute σ e ∶ A⟦σ⟧
:= by {
  exact substitutionPreservesTyping hσ he
}
```

If the two sides of an equation really do need separate lines, put `=` at the start of the second
line. The following fragments show the two layouts with a substitution law.

```lean
-- BAD
have hcomm :
  rename ρ (substitute σ e) =
    substitute (renameSubstitution ρ σ) (rename ρ e)
:= by {
  exact renameSubstitutionCommutes ρ σ e
}
```

```lean
have hcomm :
  rename ρ (substitute σ e)
  = substitute (renameSubstitution ρ σ) (rename ρ e)
:= by {
  exact renameSubstitutionCommutes ρ σ e
}
```

### The scope of `by`

A short, single-statement proof may be unbraced on the same line, as in `by rfl`,
`by simp [lookup]`, or `by omega`. A newline immediately after `by` or a proof containing multiple
tactics requires braces. The opening brace follows `by` immediately. When the body starts on the
next line, put the closing brace alone at the proof's indentation. This applies to theorem bodies,
local `have` proofs, recursive equations, and proof arguments inside larger terms.

```lean
-- BAD
example (P : Prop) : P → P := by
  intro h
  exact h
```

```lean
example (P : Prop) : P → P := by {
  intro h
  exact h
}
```

```lean
-- BAD
example (P : Prop) : P → P := by {
  intro h
  exact h }
```

Keep a small proof argument inline, for example `(by simp)` or `(by { cases h; rfl })`. Do not give
an argument a separate `by` line merely to move a few tokens onto the next line. Parenthesize a long
application as a whole and indent its arguments together.

For example, given `h : xs.reverse.reverse = ys` and `k : ys = zs`, one application of transitivity
suffices. Its first argument uses the double-reverse law.

```lean
-- BAD
exact Eq.trans
  (by
    simpa only [List.reverse_reverse] using h)
  k
```

```lean
exact Eq.trans (by simpa only [List.reverse_reverse] using h) k
```

Use `| pat => by { … }` in a recursive equation whose proof has multiple tactics. A branch proved
by one simplification may keep `=> by simp only [` on the arrow line. If long lemma names require
the list to wrap, use the [rewrite-list layout](#rewrite-lists-and-tactic-clauses). The tactic
itself still starts on the `by` line.

## Proofs

### Express the argument directly

Use a proof term or a named lemma when it gives the argument in one step. `rfl` exhibits
definitional equality. Use `exact` for a term of the goal type, `apply` to expose a lemma's
premises, `change` to show a definitionally equal goal, and `rw` for a particular rewrite. Use
`cases`, `constructor`, or `calc` when elimination, introduction, or a chain of equations is the
mathematical argument.

```lean
theorem swapAnd (h : P ∧ Q) : Q ∧ P := ⟨h.2, h.1⟩

theorem mapOverAppend (f : α → β) (xs ys : List α) :
  (xs ++ ys).map f = xs.map f ++ ys.map f
:= by {
  rw [List.map_append]
}
```

**Use automation for one recognizable step at a time.** A reader should be able to tell which fact
advances the proof without running the tactic. A focused `simpa only [List.reverse_reverse] using h`
is readable because it says exactly how `h` differs from the goal. Plain `simp` is appropriate when
the step is routine normalization by the ambient simp rules.

Avoid a large `simp` or `simpa` call that unfolds the implementation, applies its correctness
theorem, and normalizes the result all at once. Adding `only` makes the rewrite set explicit, but
leaves the reader to reconstruct the argument. Apply the decisive lemma by name. Use `calc` to show
intermediate expressions or a typed `have` to state the fact needed next. The same rule applies
when a sequence of automatic tactics hides the steps. The test is whether each step has a clear
purpose, regardless of how many lines or lemma names it takes.

Prefer a constructive lemma when it proves the needed result. Use classical reasoning where the
argument calls for it. A `simp only` list controls which rewrites the simplifier uses. Each listed
theorem still carries its own assumptions. The Lean command `#print axioms theoremName` exposes the
axioms on which a declaration depends.

### Rewrite lists and tactic clauses

A short rewrite list stays entirely inline.

```lean
simp only [List.map_append, List.map_map, Function.comp_apply]
```

If the list must wrap, put the opening bracket at the end of the tactic line, start **all** entries
on the next line, and align the closing bracket with the tactic. Related entries can share a line.
These two forms use the same small list to isolate the layout decision.

```lean
-- BAD
simp only [List.map_append, List.map_map,
  Function.comp_apply]
```

```lean
simp only [
  List.map_append, List.map_map,
  Function.comp_apply
]
```

Apply the same convention to `rw`, `dsimp`, `simp`, and `simpa`, including their `only` variants
where supported. A short `simpa … using …` stays together. For a long call, break at `using` and
give the supplied expression its own block. A short `with` pattern stays on the `with` line even
when the expression being destructured spans several lines.

```lean
simpa only [List.length_map] using hLengths
```

```lean
rcases (
  And.intro
    (List.Perm.length_eq hxy)
    (List.Perm.length_eq hyz)
) with ⟨hlen₁, hlen₂⟩
```

### Cases and induction

Choose the layout according to how many branches need space and whether their names distinguish the
obligations.

| Shape of the split | Layout |
| --- | --- |
| One short expression, tactic, or linear sequence per branch | Keep each body on its `=>` line. A small split can fit on one line. |
| Several short branches and one long branch | Use `cases … with` or `induction … with`. Give the long branch a block. |
| Several substantial branches with meaningful names | Prefer a grouped `<;> { … }` with `try case` clauses. A `with` split with individually braced branches is also suitable. |
| Independent goals with uninformative names | Use `·` bullets. Name a goal explicitly when the name explains what must be shown. |

#### Short cases and bullets

A branch with one tactic stays on its `=>` line. A short linear sequence may use `;`. Adjacent short
patterns can align their arrows when it helps scanning. A nested `cases` may also be inline if the
entire branch reads easily, as in `| some x => cases h with | intro hx _ => exact hx`. Give a long
linear sequence a small block even if it has only two tactics.

```lean
-- BAD
| int =>
    intro h₂
    cases h₂
    rfl
| ann h₂ =>
    simp [ih h₂]
```

```lean
| int    => intro h₂; cases h₂; rfl
| ann h₂ => simp [ih h₂]
```

Tiny cases need no braces. For example, an impossible case can read
`| var _ => intro e' hstep; cases hstep`. For simple directional goals such as `mp` and `mpr`,
bullets often carry enough information. A descriptive `case name =>` works on its own as well as in
a grouped proof.

```lean
example (P Q : Prop) (h : P ∨ Q) : Q ∨ P := by {
  cases h
  case inl hp => exact Or.inr hp
  case inr hq => exact Or.inl hq
}
```

```lean
example (P Q : Prop) : (P ∧ Q) ↔ (Q ∧ P) := by {
  constructor
  · intro h; exact ⟨h.2, h.1⟩
  · intro h; exact ⟨h.2, h.1⟩
}
```

```lean
example (b : Bool) : (if b then true else false) = b := by {
  cases b with | false => rfl | true => rfl
}
```

#### One long branch

The codec lemma `decodeAppend` belongs in `Formalization/Decode.lean`. Induct on the left input. The
empty case computes immediately. In the cons case, name the block emitted by the first run, expose
the recursive call with `change`, and rewrite with the induction hypothesis and associativity.

```lean
theorem decodeAppend {α : Type} (left right : List (Run α)) :
  decode (left ++ right) = decode left ++ decode right
:= by {
  induction left with
  | nil => rfl
  | cons run rest ih => {
    let block := List.replicate run.count run.value
    change block ++ decode (rest ++ right) = (block ++ decode rest) ++ decode right
    rw [ih, List.append_assoc]
  }
}
```

Keep the early branches inline when only the final branch is long. Open its brace on the arrow line
and align its closing brace with that branch. Give a branch an explicit scope when it has nested
subcases or grows beyond roughly three lines.

#### Several substantial branches

Prefer grouped named cases when the constructor names help the reader follow several nontrivial
obligations. Attach `<;> { … }` to `cases`, `induction`, `constructor`, `apply`, or `refine`. The
right-hand block runs on **each** generated goal. Prefix **each** named clause with `try` so a
clause for one constructor can be skipped on another goal. Every generated goal still needs a proof.

For example, given `P ∨ Q` and two ways to produce a pair of facts, the constructor determines which
disjunct to introduce in each component of the result.

```lean
example {P Q R S T U : Prop} (h : P ∨ Q) (pFacts : P → R ∧ S) (qFacts : Q → T ∧ U) :
  (R ∨ T) ∧ (S ∨ U)
:= by {
  cases h <;> {
    try case inl hp => · {
      obtain ⟨hr, hs⟩ := pFacts hp
      exact ⟨Or.inl hr, Or.inl hs⟩
    }
    try case inr hq => · {
      obtain ⟨ht, hu⟩ := qFacts hq
      exact ⟨Or.inr ht, Or.inr hu⟩
    }
  }
}
```

There are two useful variations. In an ordinary `cases … with` or `induction … with` split with
several long branches, place each branch's braces one level under its arrow. Here is the same split
in that form.

```lean
cases h with
| inl hp =>
  {
    obtain ⟨hr, hs⟩ := pFacts hp
    exact ⟨Or.inl hr, Or.inl hs⟩
  }
| inr hq =>
  {
    obtain ⟨ht, hu⟩ := qFacts hq
    exact ⟨Or.inr ht, Or.inr hu⟩
  }
```

Inside an existing grouped block, a few short tactics may instead be indented directly below
`try case … =>`. The outer block already establishes their scope. Keep a single short tactic on the
arrow line.

```lean
cases h <;> {
  try case inl hp =>
    obtain ⟨hr, hs⟩ := pFacts hp
    exact ⟨Or.inl hr, Or.inl hs⟩
  try case inr hq =>
    obtain ⟨ht, hu⟩ := qFacts hq
    exact ⟨Or.inr ht, Or.inr hu⟩
}
```

With `apply`, use the generated case names when they help. With `refine`, choose them explicitly by
naming the holes. In both examples the branches are short enough to remain inline.

```lean
example (P Q : Prop) (hp : P) (hq : Q) : P ∧ Q := by {
  apply And.intro <;> {
    try case left  => exact hp
    try case right => exact hq
  }
}

example (P Q : Prop) (hp : P) (hq : Q) : P ∧ Q := by {
  refine And.intro ?left ?right <;> {
    try case left  => exact hp
    try case right => exact hq
  }
}
```

### Calculational proofs

In `calc`, each equation and its justification form one step. Keep the equation intact if it fits.
When adding the justification would make the line unwieldy, indent `:=` under that equation. Align
the next `_ = …` with its left-hand side.

Suppose the codec formalization supplies `decodeAppend` and the round-trip law `decodeEncode`. To
find the length of two encoded chunks decoded together, first distribute decoding over append, then
recover the two input lists, then take their combined length. Each line uses a different fact. The
local names keep the intermediate expressions readable.

```lean
theorem lengthDecodeJoined {α : Type} [DecidableEq α] (left right : List α) :
  (decode (encode left ++ encode right)).length = left.length + right.length
:= by {
  let leftRuns := encode left
  let rightRuns := encode right
  change (decode (leftRuns ++ rightRuns)).length = left.length + right.length
  calc
    (decode (leftRuns ++ rightRuns)).length = (decode leftRuns ++ decode rightRuns).length
      := congrArg List.length (decodeAppend leftRuns rightRuns)
    _ = (left ++ right).length := by simp only [leftRuns, rightRuns, decodeEncode]
    _ = left.length + right.length := by rw [List.length_append]
}
```

For example, suppose `hCapacity : left.length + right.length ≤ capacity`. We want to show that
mapping a function `f` over the decoded result also fits. This proof makes the reader rediscover
the codec argument inside a list-length calculation.

```lean
-- BAD
simpa only [List.length_map, decodeAppend, decodeEncode, List.length_append] using hCapacity
```

Use the length theorem just proved. The three lines now identify why mapping preserves the count,
how that count relates to the inputs, and where the bound comes from.

```lean
calc
  ((decode (encode left ++ encode right)).map f).length = (decode (encode left ++ encode right)).length
    := by rw [List.length_map]
  _ = left.length + right.length := lengthDecodeJoined left right
  _ ≤ capacity := hCapacity
```

Keep a `let`, a `change`, or a short `simpa … using …` together when it fits. An intermediate
expression merits a name when it recurs or identifies the next mathematical step.


# Design C bindings in idiomatic Lean 4

**Design the Lean API from the caller’s point of view.** Before writing an `@[extern]` declaration, write a short Lean function that uses the proposed API. The caller should be able to express the operation naturally with values, pattern matching, and composition. The bridge is responsible for translating that design into the calls the C library requires.

- Return a value for a single result, a structure for several related results, `Option` for ordinary absence, and `Except` when callers need to distinguish reasons for failure.
- Keep deterministic operations pure when their results depend only on their inputs. Use `IO` for effects such as reading a file, changing native state, or interacting with a window.
- Represent native resources with opaque Lean types. When two resources support different operations, give them distinct types. Keep raw pointers, allocation, and ownership bookkeeping inside the binding.
- For a resource with a bounded lifetime, provide a scoped operation such as `withReader` that also cleans up when the caller throws. The bridge must still check lifetimes if a handle can escape that scope.

For a stateful C API, first identify what the caller needs to control. A native cursor that is opened, advanced, and closed in one traversal can often become a Lean iterator. If callers need to seek or interleave operations on a live resource, give them a scoped opaque handle with methods in `IO`. Lean’s `do`, `for`, `let mut`, and early `return` are natural choices for genuinely sequential work.

## A pure operation over borrowed bytes

C’s `memchr` searches a buffer for a byte. It takes a pointer and a length, then returns either a pointer into that buffer or `NULL`. A Lean caller already has a `ByteArray`. The useful result is an optional byte offset.

```lean
namespace Bytes

@[extern "example_find_byte"]
opaque findByte? (input : @& ByteArray) (needle : UInt8) : Option Nat

def splitOnce? (input : ByteArray) (separator : UInt8) : Option (ByteArray × ByteArray) := do
  let i ← findByte? input separator
  return (input.extract 0 i, input.extract (i + 1) input.size)

end Bytes
```

`splitOnce?` shows why the API has this shape. Finding a separator at offset `0` produces an empty first piece. A missing separator propagates as `none` through `←`. The caller needs neither a special-case index nor a separate success flag.

The C bridge borrows the array for the duration of the call and converts the interior pointer to an offset before returning.

```c
#include <lean/lean.h>
#include <string.h>

lean_object *example_find_byte(b_lean_obj_arg input, uint8_t needle) {
  const uint8_t *bytes = lean_sarray_cptr(input);
  const uint8_t *found = memchr(bytes, needle, lean_sarray_size(input));
  if (found == NULL) {
    return lean_box(0);  /* Option.none */
  }

  lean_object *some = lean_alloc_ctor(1, 1, 0);  /* Option.some */
  lean_ctor_set(some, 0, lean_usize_to_nat((size_t)(found - bytes)));
  return some;
}
```


## An imperative API when the caller needs the cursor

Lean's file API provides a concrete example of exposing native operations as effectful methods. Suppose the first byte selects a decoder, and that decoder expects to read the entire file, including the tag. Reading the tag advances the cursor. The next operation depends on the result of that read.

```lean
def decodeTagged? (path : System.FilePath) (decode : UInt8 → IO.FS.Handle → IO α) : IO (Option α) :=
  IO.FS.withFile path .read fun file => do
    let first ← file.read 1
    let some tag := first[0]? | return none
    file.rewind
    return some (← decode tag file)
```

The caller controls the order of `read`, `rewind`, and `decode` in a `do` block. An empty file yields `none`. A native read or rewind failure propagates through `IO`. After a successful rewind, the selected decoder sees the tag at offset zero. This example uses the existing `IO.FS.Handle` binding directly.

## An imperative file cursor exposed as a Lean iterator

The C protocol is `fopen`, repeated calls to `fread` that advance a mutable cursor, and `fclose`. Suppose the caller needs to scan the file, run an effect for each chunk, and stop early when it finds a match. Give the caller a `for` loop. The `FileChunks` value holds a path. Each traversal opens a fresh stream, so two traversals have independent cursors.

```lean
structure FileChunks where
  path : System.FilePath

@[extern "example_for_chunks"] 
private opaque forChunks 
  {σ : Type} (path : @& String) (initial : σ) 
  (step : @& (ByteArray → σ → IO (ForInStep σ))) 
: IO σ

instance : ForIn IO FileChunks ByteArray where
  forIn source initial step := forChunks source.path.toString initial step

def containsByte (path : System.FilePath) (needle : UInt8) : IO Bool := do
  for chunk in (FileChunks.mk path) do
    if (Bytes.findByte? chunk needle).isSome then return true
  return false

def countBytes (path : System.FilePath) : IO Nat := do
  let mut count := 0
  for chunk in (FileChunks.mk path) do
    count := count + chunk.size
  return count
```

`containsByte` leaves the loop as soon as it finds the requested byte. `countBytes` shows ordinary local mutation in Lean. The `ForIn` instance handles both through the same callback. Its `ForInStep.yield state` means continue with that state, and `ForInStep.done state` means finish with it. A Lean callback can also raise an `IO.Error`.

### C bridge for the iterator

This bridge targets Lean 4 and POSIX file paths. The caller owns each chunk it receives and may retain it. The bridge owns the `FILE *` and closes it on end-of-file, early exit, a read error, or a callback error.

```c
#include <lean/lean.h>
#include <stdio.h>
#include <string.h>

static lean_object *io_failure(const char *message) {
  return lean_io_result_mk_error(lean_mk_io_user_error(lean_mk_string(message)));
}

static lean_object *visit_chunks(FILE *file, lean_obj_arg state, b_lean_obj_arg step) { ... }

lean_object *example_for_chunks(b_lean_obj_arg path, lean_obj_arg initial, b_lean_obj_arg step) { ... }
```

Only the bridge knows the buffer capacity, native pointer, and callback ABI. It transfers the updated Lean state out of each successful callback result before releasing that result. A callback error passes through unchanged, including when cleanup also fails.
