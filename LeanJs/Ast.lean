module

public section

/-! # LeanJs.Ast — abstract syntax for the Lean-subset we compile to JS

```text
Program ::= TopDef*

TopDef  ::= 'def' ident ('(' params ')')? ':=' Expr
         |  'inductive' ident 'where' ('|' Ctor)+

Ctor    ::= ident ('(' ident,* ')')?   -- arity-only, no types

Expr    ::= 'let' ident ':=' Expr ';' Expr
         |  'if' Expr 'then' Expr 'else' Expr
         |  'fun' '(' params ')' '=>' Expr
         |  'match' Expr 'with' ('|' Pattern '=>' Expr)+
         |  Add

Pattern ::= ident ('(' ident,* ')')?   -- constructor head + binders

Add     ::= Mul (('+' | '-') Mul)*
Mul     ::= App (('*' | '/') App)*
App     ::= Atom ('(' Expr,* ')')*
Atom    ::= NUMBER | STRING | IDENT | '(' Expr ')'
```

Sum types arrive via `inductive`: each declaration introduces one
type whose values are tagged variants. A constructor with arity > 0
is callable like a function (`Some(x)`); zero-arity constructors
are values (`None`). `match` does dispatch on the tag and binds
constructor fields by position.

The AST is what the parser produces and what the emitter consumes.
The emitter targets `LeanTea.Js.Expr` / `Stmt`, so the rendered
output composes with everything else the framework ships. -/

namespace LeanJs.Ast

/-- A `match` pattern. Patterns nest: `Some(Rect(w, _))`.
    * `ctor C [p…]` — constructor `C` whose fields match `p…`
      (a name starting with an uppercase letter, or followed by `(…)`)
    * `var x` — binds the value to `x` (a lowercase name)
    * `strLit "s"` / `numLit n` — matches that literal
    * `wildcard` — `_`, matches anything -/
inductive Pattern where
  | ctor    (name : String) (args : List Pattern) : Pattern
  | var     (name : String) : Pattern
  | strLit  (s : String) : Pattern
  | numLit  (n : Int) : Pattern
  | wildcard : Pattern
  deriving Inhabited

/-- Every variable a pattern binds, left to right. -/
partial def Pattern.binders : Pattern → List String
  | .ctor _ args => args.flatMap Pattern.binders
  | .var x => [x]
  | _ => []

/-- Source-like rendering, for error messages. -/
partial def Pattern.show : Pattern → String
  | .ctor c [] => c
  | .ctor c args => c ++ "(" ++ String.intercalate ", " (args.map Pattern.show) ++ ")"
  | .var x => x
  | .strLit s => "\"" ++ s ++ "\""
  | .numLit n => toString n
  | .wildcard => "_"

mutual

inductive Expr where
  | num   (n : Int) : Expr
  /-- Floating-point literal, kept as the source text so we don't
      round at parse time. The emitter copies the literal verbatim. -/
  | numF  (lit : String) : Expr
  | str   (s : String) : Expr
  | var   (name : String) : Expr
  | app   (f : Expr) (args : List Expr) : Expr
  | binop (op : String) (l r : Expr) : Expr
  | letE  (name : String) (value body : Expr) : Expr
  | ifE   (c t e : Expr) : Expr
  | fnE   (params : List String) (body : Expr) : Expr
  /-- `match scrutinee with | Ctor1 a b => body1 | Ctor2 => body2 ...` -/
  | matchE (scrutinee : Expr) (branches : List MatchBranch) : Expr
  /-- `e.field` — accessor on an expression. Used for FFI calls
      like `arr.length` or `r.json()`. -/
  | dotE  (e : Expr) (field : String) : Expr
  /-- `await e` — evaluates an async value. -/
  | awaitE (e : Expr) : Expr
  /-- `[e1, e2, …]` — array literal. -/
  | arrE  (xs : List Expr) : Expr
  /-- `{k1: v1, k2: v2, …}` — object literal (string keys). -/
  | objE  (fields : List (String × Expr)) : Expr
  /-- `e[idx]` — index / lookup. Arrays by integer; objects by
      string. -/
  | idxE  (e idx : Expr) : Expr
  /-- `null` — the JS null sentinel. Distinct from absent / undefined
      so the host APIs that return it (e.g. `Map.get`) can be tested. -/
  | nullE : Expr
  /-- Boolean literal `true` / `false`. -/
  | boolE (b : Bool) : Expr
  /-- Unary prefix op — currently `!` (logical not) and `-` (numeric
      negate). Parens get added at emit so precedence is unambiguous. -/
  | unopE (op : String) (e : Expr) : Expr
  /-- `new C(args…)` — JS constructor invocation. `C` is itself an
      expression so `new mod.Klass(x)` works. -/
  | newE  (cls : Expr) (args : List Expr) : Expr
  /-- `e?.field` — optional chaining. Returns `undefined` if `e`
      is null/undefined; otherwise reads `field`. -/
  | optDotE (e : Expr) (field : String) : Expr
  /-- Assignment statement, valued as the RHS so it stays
      expression-shaped (consistent with the rest of LeanJs's IIFE
      lowering). LHS must be a `dotE`, `optDotE`, `idxE`, or `var`. -/
  | assignE (lhs rhs : Expr) : Expr
  /-- Sequenced expression `a; b`. Evaluates `a` for its effect,
      returns `b`. Lowers to a comma expression. -/
  | seqE   (a b : Expr) : Expr
  /-- `Cls { f1: v1, f2: v2, … }` — record-literal construction.
      Lowers to a call into the record's constructor (`Cls({…})`).
      `Check` verifies that the supplied field set matches the
      declared shape so typos surface at compile-time. -/
  | recordLitE (cls : String) (fields : List (String × Expr)) : Expr
  /-- `do <statements>` — a statement block. Lowers to a synchronous
      IIFE whose body is the flattened statement list. The block is
      the entry point for the imperative constructs below (`for`,
      `let mut`, reassignment, `while`): they are only meaningful in a
      statement context, which `do` (and `async def` bodies) provide. -/
  | doBlock (body : Expr) : Expr
  /-- `for v in iter do body` — for-of loop over an array/iterable.
      Statement-only (inside a `do` block or async body). Numeric
      ranges use a `range(lo, hi, step)` helper on the iterable side,
      so this single construct covers every loop. -/
  | forE (v : String) (iter body : Expr) : Expr
  /-- `while cond do body` — statement-only loop. -/
  | whileE (cond body : Expr) : Expr
  /-- `let mut name := value; body` — a *reassignable* binding.
      Same shape as `letE` but lowers to `let` (not `const`) so later
      `name := …` reassignments in the same block are legal. -/
  | letMutE (name : String) (value body : Expr) : Expr
  /-- `{ base with f1 := v1, f2 := v2 }` — a copy of `base` with some
      fields replaced; `base` is untouched. The functional way to
      "change" a record: lowers to `{...base, f1: v1, f2: v2}`. -/
  | updE (base : Expr) (fields : List (String × Expr))
  /-- `` `text ${e} more` `` — a template literal. `parts` has one more
      element than `exprs`: the text before, between and after the
      interpolations, with escapes already decoded. -/
  | tmplE (parts : List String) (exprs : List Expr)
  /-- `...e` — spread. Only meaningful as an element of an array
      literal, an argument of a call or `new`, or (via `ObjEntry`) an
      entry of an object literal; `Check` rejects it anywhere else. -/
  | spreadE (e : Expr)
  /-- An object literal with entries a plain `objE` can't hold:
      `{...base, [key]: v, k: v}`. Plain literals stay `objE`. -/
  | objXE (entries : List ObjEntry)
  /-- `try body catch e => handler finally fin` — a statement. At least
      one of `handler` / `fin` is present; the binder may be `_`. -/
  | tryE (body : Expr) (handler : Option (String × Expr)) (fin : Option Expr)
  /-- `return e` / `return` — leaves the innermost function: a `def`,
      `async def` or `fun` body, or a `do` block used as a value (which
      lowers to its own function). Statement-only; `Check` enforces it. -/
  | returnE (e : Option Expr)
  /-- `break` — leaves the innermost `for` / `while`. Statement-only. -/
  | breakE
  /-- `continue` — next iteration of the innermost loop. Statement-only. -/
  | continueE
  /-- `throw e`. A statement; in expression position it runs in an IIFE. -/
  | throwE (e : Expr)
  /-- `/body/flags` — a regular-expression literal, kept as written. -/
  | regexE (body flags : String)

/-- One entry of an `objXE` literal. -/
inductive ObjEntry where
  | field    (key : String) (value : Expr) : ObjEntry
  | computed (key value : Expr) : ObjEntry
  | spread   (e : Expr) : ObjEntry

/-- One arm of a `match`. `pat` carries either a constructor
    pattern (with named field binders), a string literal, or a
    wildcard. -/
inductive MatchBranch where
  | mk (pat : Pattern) (body : Expr) : MatchBranch

end

namespace MatchBranch
def pat : MatchBranch → Pattern
  | .mk p _ => p
def body : MatchBranch → Expr
  | .mk _ b => b
end MatchBranch

instance : Inhabited Expr := ⟨.num 0⟩
instance : Inhabited ObjEntry := ⟨.spread (.num 0)⟩
instance : Inhabited MatchBranch := ⟨.mk .wildcard (.num 0)⟩

/-- One formal parameter of a `def` (or field of a constructor).
    `type? = none` means it was written without an annotation — we
    default to `Int` when emitting Lean source so the program stays
    compilable. -/
structure Param where
  name  : String
  type? : Option String := none
  deriving Inhabited, Repr

/-- One constructor of an inductive declaration: `Some(v)` or, with
    types, `Damaged(id : Float, amount : Float)`. JavaScript only needs
    the *arity*; the field types are for `LeanJs.Typed`. -/
structure CtorDecl where
  name   : String
  arity  : Nat
  fields : List Param := []
  deriving Inhabited, Repr

/-- One binding of an `import` clause.
    * `namespaceAs none`        → `import { name } from "…"`
    * `namespaceAs (some "X")`  → `import { name as X } from "…"`
    A `*` (namespace import) is encoded as `name = "*"`. -/
structure ImportBinding where
  name        : String
  namespaceAs : Option String := none
  deriving Inhabited

inductive TopDef where
  /-- `def name (params) (: returnType)? := body` — sync def. -/
  | defE  (name : String) (params : List Param) (retType? : Option String)
          (body : Expr) : TopDef
  /-- `async def name (params) := body` — async def; emits an
      `async` arrow. Caller must `await` it. -/
  | asyncDefE (name : String) (params : List Param) (body : Expr) : TopDef
  /-- `inductive Name where | Ctor1 (a b) | Ctor2` — sum type. -/
  | indE  (name : String) (ctors : List CtorDecl) : TopDef
  /-- `extern js "raw-js-expr" name` — binds `name` at JS-emit time
      to the verbatim source on the right. The minimal FFI. -/
  | externE (name : String) (rawJs : String) : TopDef
  /-- `class Name where m1 m2 m3` — declares a typeclass with the
      named methods. Lowers to `const Name = {}` so instances can
      attach to it. -/
  | classE (name : String) (methods : List String) : TopDef
  /-- `instance Name Type where m1 := body1, m2 := body2` — registers
      a per-type method dictionary at `Name.Type`. Methods are
      called via `Name.Type.m1(args)`. -/
  | instE  (className typeName : String)
           (methods : List (String × Expr)) : TopDef
  /-- `import * as Name from "module"` (namespace import) or
      `import { a, b as c } from "module"` (named). -/
  | importE (bindings : List ImportBinding) (source : String) : TopDef
  /-- `include "path.leanjs"` — compile-time splice of another LeanJs
      file's top-level defs into this program. Unlike `importE` which
      lowers to a JS ESM import, `includeE` is resolved by
      `LeanJs.Includes.resolve` before Check / Codegen / Eval ever
      see the program — Codegen and friends just skip it. -/
  | includeE (path : String) : TopDef
  /-- `record Name where f1 : T1, f2 : T2, …` — declares a record
      type. Field types are recorded as strings (no type-check); the
      shape is what `Check` enforces on `recordLitE` constructions. -/
  | recordE (name : String) (fields : List (String × String)) : TopDef
  /-- Top-level expression statement. Useful for boot calls like
      `tick()` or `loadOne("p1")` that don't bind a name but must
      run at module load. -/
  | exprE  (e : Expr) : TopDef
  deriving Inhabited

abbrev Program := Array TopDef

end LeanJs.Ast
