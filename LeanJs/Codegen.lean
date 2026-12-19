module

public import LeanJs.Ast
public import LeanJs.Check
public import LeanTea

public section

/-! # LeanJs.Codegen — walk the Lean-subset AST, emit JavaScript

Targets `LeanTea.Js.Expr` / `Stmt` so the rendered output composes
with the rest of the framework.

Mapping:

  numbers / strings / vars     → matching JS literals
  binop op l r                → (l op r)
  let x := v; body             → IIFE `((x) => body)(v)`
  if c then a else b          → ternary
  fun (xs) => body            → arrow function
  app f args                  → call expression

Sum types:

  inductive Name where | Ctor1 (a b) | Ctor2
    → `const Ctor1 = (a, b) => ({tag:"Ctor1",$0:a,$1:b});`
      `const Ctor2 = ({tag:"Ctor2"});`
  match expr with | C a => e1 | D => e2
    → `((__m) => __m.tag === "C" ? ((a) => e1)(__m.$0) :
                                    __m.tag === "D" ? e2 :
                                    null)(expr)`

Tag dispatch uses chained ternaries so `match` stays an expression
— consistent with the rest of the lowering strategy. -/

namespace LeanJs.Codegen

open LeanJs.Ast LeanTea.Js LeanTea.Js.E LeanTea.Js.S

/-! ## Expressions -/

mutual

partial def compileExpr : Ast.Expr → LeanTea.Js.Expr
  | .num n        => E.n n
  | .numF lit     => E.raw lit
  | .str s'       => E.s s'
  | .var x        => E.i x
  | .binop op l r =>
    let l' := compileExpr l
    let r' := compileExpr r
    match op with
    | "+" => l' + r'
    | "-" => l' - r'
    | "*" => l' * r'
    | "/" => l' / r'
    | _   => binop op l' r'
  | .letE name value body =>
    let body' := compileExpr body
    let val'  := compileExpr value
    call (arrow [name] [retE body']) [val']
  | .ifE c t e =>
    tern (compileExpr c) (compileExpr t) (compileExpr e)
  | .fnE params body =>
    arrow params [retE (compileExpr body)]
  | .app f args =>
    call (compileExpr f) (args.map compileExpr)
  | .matchE scrutinee branches =>
    -- ((__m) => <chained ternary>)(scrutinee)
    let lam := arrow ["__m"] [retE (compileMatchChain branches)]
    call lam [compileExpr scrutinee]
  | .dotE e field => dot (compileExpr e) field
  | .awaitE e     => await_ (compileExpr e)
  | .arrE xs      => arr (xs.map compileExpr)
  | .objE kv      => obj (kv.map fun (k, v) => (k, compileExpr v))
  | .idxE e ix    => idx (compileExpr e) (compileExpr ix)
  | .nullE        => E.nul
  | .boolE b      => E.b b
  | .unopE "typeof" e => E.raw ("(typeof " ++ LeanTea.Js.renderExpr (compileExpr e) ++ ")")
  | .unopE op e   => E.unop op (compileExpr e)
  | .newE cls xs  => E.new_ (compileExpr cls) (xs.map compileExpr)
  | .optDotE e f  => E.optDot (compileExpr e) f
  | .assignE l r  =>
    /- JS assignment expression — `(lhs = rhs)`. `.assignS` is
       statement-only, so we render the sub-expressions and splice
       via `raw` to keep the whole thing expression-shaped. -/
    let lhs := LeanTea.Js.renderExpr (compileExpr l)
    let rhs := LeanTea.Js.renderExpr (compileExpr r)
    E.raw s!"({lhs} = {rhs})"
  | .seqE a b     =>
    /- Comma expression — `(a, b)` evaluates a (for effect),
       returns b. Same `raw` trick as assignment. -/
    let aStr := LeanTea.Js.renderExpr (compileExpr a)
    let bStr := LeanTea.Js.renderExpr (compileExpr b)
    E.raw s!"({aStr}, {bStr})"
  | .recordLitE cls fields =>
    /- `Cls({k1: v1, k2: v2, …})` — call the constructor with one
       object-shaped argument. Check has already verified the field
       set matches the declared shape, so codegen is unconditional. -/
    let lit := obj (fields.map fun (k, v) => (k, compileExpr v))
    call (i cls) [lit]
  | .doBlock body =>
    -- `do <stmts>` → synchronous IIFE `(() => { <block> })()`.
    call (arrow [] (compileStmts true body)) []
  | .updE base fields =>
    -- `({...base, k: v})` — a fresh object; `base` is not mutated.
    let kvs := fields.map fun (k, v) => s!",{k}:{LeanTea.Js.renderExpr (compileExpr v)}"
    E.raw s!"(\{...{LeanTea.Js.renderExpr (compileExpr base)}{String.join kvs}})"
  | .letMutE name value body =>
    -- Reachable only if a `let mut` shows up in pure-expression
    -- position (outside a block). Mutability is moot there, so treat
    -- it like an ordinary `let` IIFE.
    call (arrow [name] [retE (compileExpr body)]) [compileExpr value]
  | .forE v iter body =>
    -- Bare loop in expression position → run it in a void IIFE.
    call (arrow [] [forOf v (compileExpr iter) (compileStmts false body)]) []
  | .whileE c body =>
    call (arrow [] [whileS (compileExpr c) (compileStmts false body)]) []
  | .tmplE parts xs => tmpl parts (xs.map compileExpr)
  | .spreadE e => E.raw ("..." ++ LeanTea.Js.renderExpr (compileExpr e))
  | .objXE entries =>
    let one : ObjEntry → String
      | .field k v => LeanTea.Js.renderKey k ++ ":" ++ LeanTea.Js.renderExpr (compileExpr v)
      | .computed k v => "[" ++ LeanTea.Js.renderExpr (compileExpr k) ++ "]:" ++ LeanTea.Js.renderExpr (compileExpr v)
      | .spread e => "..." ++ LeanTea.Js.renderExpr (compileExpr e)
    E.raw ("({" ++ String.intercalate "," (entries.map one) ++ "})")
  | .regexE body flags => E.raw ("/" ++ body ++ "/" ++ flags)
  | e@(.throwE _) => call (arrow [] (compileStmts false e)) []
  -- `Check` keeps these out of expression position; if one gets here
  -- anyway (unchecked compile), fail loudly at run time.
  | .returnE _ | .breakE | .continueE =>
    E.raw "(()=>{throw new Error('return/break/continue used as a value')})()"
  | e@(.tryE _ _ _) =>
    -- `try` in expression position: run the statement in an IIFE
    -- whose result is the value of whichever block finishes.
    call (arrow [] (compileStmts true e)) []

/-- The test a pattern makes on the value at `e` (`none` = always
    matches). Nested constructor fields are reached through `e.$k`. -/
partial def patGuard (e : LeanTea.Js.Expr) : Pattern → Option LeanTea.Js.Expr
  | .wildcard | .var _ => none
  | .strLit s' => some (eq e (E.s s'))
  | .numLit n => some (eq e (E.n n))
  | .ctor name args =>
    let here := eq (dot e "tag") (E.s name)
    let subs := (args.zipIdx.filterMap fun (p, k) => patGuard (idx e (E.s s!"${k}")) p)
    some (subs.foldl (fun acc g => binop "&&" acc g) here)

/-- The variables a pattern binds, with the expression for each value. -/
partial def patBinds (e : LeanTea.Js.Expr) : Pattern → List (String × LeanTea.Js.Expr)
  | .var x => [(x, e)]
  | .ctor _ args => (args.zipIdx.flatMap fun (p, k) => patBinds (idx e (E.s s!"${k}")) p)
  | _ => []

/-- `match` branches as a chain of guarded values on `__m`:
    `guard ? ((x, y) => body)(__m.$0, __m.$1.$0) : <rest>`. A branch
    whose pattern always matches ends the chain; running off the end
    yields `null` (`LeanJs.Check` rejects non-exhaustive matches). -/
partial def compileMatchChain : List MatchBranch → LeanTea.Js.Expr
  | []            => E.nul
  | b :: rest     =>
    let body' := compileExpr b.body
    let binds := patBinds (i "__m") b.pat
    let value :=
      if binds.isEmpty then body'
      else call (arrow (binds.map (·.1)) [retE body']) (binds.map (·.2))
    match patGuard (i "__m") b.pat with
    | none => value
    | some g => tern g value (compileMatchChain rest)

/-- Flatten a statement-chain expression into a JS statement block.
    Shared by `do` blocks (sync IIFE) and `async def` bodies (async
    IIFE) so `let` / `let mut` / `for` / `while` / reassignment / `if`
    all lower to real JS statements.

    `tail` marks whether a terminal expression is the block's result:
    at the block's tail it becomes `return e`; anywhere mid-sequence
    (a `seqE` left, or a loop/void `if` branch) it is a bare
    expression statement run for its side effect. Loop and `seqE`-left
    bodies are always emitted with `tail := false`. -/
partial def compileStmts (tail : Bool) : Ast.Expr → Block
  | .letE "_" value rest =>
    -- `let _ := e; …` — run `e` for effect, no binder (a repeated
    -- `const _` would collide in one block).
    doE (compileExpr value) :: compileStmts tail rest
  | .letE name value rest =>
    constV name (compileExpr value) :: compileStmts tail rest
  | .letMutE name value rest =>
    letV name (compileExpr value) :: compileStmts tail rest
  | .seqE a b =>
    compileStmts false a ++ compileStmts tail b
  | .forE v iter body =>
    [forOf v (compileExpr iter) (compileStmts false body)]
  | .whileE c body =>
    [whileS (compileExpr c) (compileStmts false body)]
  | .assignE lhs rhs =>
    [assign (compileExpr lhs) (compileExpr rhs)]
  | .ifE c t e =>
    [ifS (compileExpr c) (compileStmts tail t) (compileStmts tail e)]
  | .nullE =>
    -- A `null` terminal means "no value" — emit nothing so a void
    -- block doesn't end with a spurious `return null`.
    []
  | .matchE scr bs =>
    -- A `match` in statement position is a chain of `if`s on `__m`
    -- (in its own `{ … }`, so `__m` doesn't clash), so its arms are
    -- statement blocks: they may reassign `let mut` locals.
    let rec arms : List MatchBranch → Block
      | [] => []
      | b :: rest =>
        let body := (patBinds (i "__m") b.pat).map (fun (x, e) => constV x e) ++ compileStmts tail b.body
        match patGuard (i "__m") b.pat with
        | none => body
        | some g => [ifS g body (arms rest)]
    let blk : Block := constV "__m" (compileExpr scr) :: arms bs
    [.rawS ("{" ++ blk.render ++ "}")]
  | .doBlock body =>
    -- A nested `do` in statement position (an `if` branch, a loop
    -- body) is inlined as a `{ … }` block instead of an IIFE: same
    -- scoping (const/let are block-scoped), no closure per iteration,
    -- and a tail `return` still returns the enclosing block's value.
    [.rawS ("{" ++ (compileStmts tail body).render ++ "}")]
  | .tryE body handler fin =>
    let blk (t : Bool) (e : Ast.Expr) := "{" ++ (compileStmts t e).render ++ "}"
    let c := match handler with
      | some ("_", h) => "catch" ++ blk tail h
      | some (x, h) => s!"catch({x})" ++ blk tail h
      | none => ""
    let f := match fin with
      | some e => "finally" ++ blk false e
      | none => ""
    [.rawS ("try" ++ blk tail body ++ c ++ f)]
  | .returnE none => [.rawS "return;"]
  | .returnE (some e) => [retE (compileExpr e)]
  | .breakE => [.rawS "break;"]
  | .continueE => [.rawS "continue;"]
  | .throwE e => [.rawS ("throw " ++ LeanTea.Js.renderExpr (compileExpr e) ++ ";")]
  | terminal =>
    if tail then [retE (compileExpr terminal)]
    else [doE (compileExpr terminal)]

end

/-! ## Top-level definitions -/

/-- A `def` becomes `const name = ...;`. Parameters drop their
    type annotations on the way to JS — JS has none. -/
def compileDefE (name : String) (params : List Param) (body : Ast.Expr) : Stmt :=
  let bodyE := compileExpr body
  let paramNames := params.map (·.name)
  let value : LeanTea.Js.Expr :=
    if paramNames.isEmpty then bodyE
    else arrow paramNames [retE bodyE]
  constV name value

/-- An `inductive` becomes one `const` per constructor. Arity-0
    constructors are tag-only objects; higher-arity constructors
    are arrow functions that build the tagged record. -/
def compileInductive (ctors : List CtorDecl) : Block :=
  ctors.map fun c =>
    let tagPair : (String × LeanTea.Js.Expr) := ("tag", s c.name)
    if c.arity == 0 then
      constV c.name (obj [tagPair])
    else
      -- Build params x0…x{arity-1}.
      let params : List String := c.arity.fold (init := []) fun k _ acc => acc ++ [s!"x{k}"]
      let fields : List (String × LeanTea.Js.Expr) :=
        tagPair :: params.zipIdx.map (fun (name, k) => (s!"${k}", i name))
      constV c.name (arrow params [retE (obj fields)])

/-- Flatten an `async def` body into a JS statement block so that
    `await` survives in the enclosing async function's lexical scope.

    Without this, `let x := y; rest` lowers to `((x) => rest)(y)` —
    the inner arrow is **not** async, and any `await` reachable from
    `rest` becomes a `SyntaxError: Unexpected identifier`. JS only
    permits `await` directly under an `async function` / arrow.

    Strategy: walk the `letE` chain producing `const x = compile(v);`
    statements; descend into `ifE` so branch bodies stay flattened;
    a terminal expression becomes `return compile(e);`. This is the
    closest analogue we can offer to Lean's `Task`/`Task.get` — both
    sides build linear "do" blocks where `await` (or `.get`) blends
    in with the surrounding sequence. -/
def compileAsyncDefE (name : String) (params : List Param) (body : Ast.Expr) : Stmt :=
  -- Async bodies flatten through the shared statement compiler, so
  -- `await` survives in the async arrow's scope and `for` / `let mut`
  -- / `while` work in async functions too.
  let stmts := compileStmts true body
  let value := aarrow (params.map (·.name)) stmts
  constV name value

/-- A class declaration emits one `const Name = {};` so instances
    can attach themselves with `Name.Type = { ... }`. -/
def compileClass (name : String) : Block :=
  [constV name (obj [])]

/-- A record declaration emits a constructor function that takes the
    fields as a single object argument and returns it as-is. We pass
    the object straight through so callers can destructure fields,
    use spread, etc., without going through indirection. -/
def compileRecord (name : String) (_fields : List (String × String)) : Block :=
  /- `const Name = (rec) => rec;` -/
  [constV name (arrow ["__rec"] [retE (i "__rec")])]

/-- An instance writes the method dict at `ClassName.TypeName`. We
    use a raw assignment statement so the existing class binding is
    mutated in place. -/
def compileInstance (cls ty : String) (methods : List (String × Ast.Expr))
    : Block :=
  let methodObj : LeanTea.Js.Expr :=
    obj (methods.map fun (m, body) => (m, compileExpr body))
  [assign (dot (i cls) ty) methodObj]

/-- Lower `import { name as local, * } from "src"` into the
    framework's `importStar` / `importNamed` statements.
    A bindings list that contains a `*` falls back to a namespace
    import; otherwise we group the names. -/
def compileImport (bindings : List ImportBinding) (source : String) : Block :=
  match bindings.find? (·.name == "*") with
  | some b =>
    /- `import * as Foo from "src"` — namespaceAs holds the local
       alias if the user wrote `as Foo`; otherwise the alias *is*
       the namespace import's only name. -/
    let alias := b.namespaceAs.getD b.name
    [importStar alias source]
  | none =>
    let binds := bindings.map fun b => (b.name, b.namespaceAs.getD b.name)
    [importNamed binds source]

def compileTopDef : TopDef → Block
  | .defE name params _ body    => [compileDefE name params body]
  | .asyncDefE name params body => [compileAsyncDefE name params body]
  | .indE _ ctors               => compileInductive ctors
  | .externE name rawJs         => [constV name (raw rawJs)]
  | .classE name _              => compileClass name
  | .instE cls ty methods       => compileInstance cls ty methods
  | .importE bindings source    => compileImport bindings source
  | .includeE _                 => []  -- resolved before codegen runs
  | .recordE name fields        => compileRecord name fields
  | .exprE e                    => [doE (compileExpr e)]

/-- Top-level program → JS source. If a `main` def exists, we emit
    `console.log(main)` for a value-shaped main and `console.log(
    main())` for a function-shaped one. -/
def compileProgram (p : Program) : Block :=
  let defs : Block := p.toList.flatMap compileTopDef
  -- Look up the user's `main`. An async main always uses `await`
  -- on the call so `console.log` sees the resolved value.
  let mainDef? : Option (Bool × List Param) := p.findSome? fun
    | .defE       "main" params _ _ => some (false, params)
    | .asyncDefE  "main" params _   => some (true,  params)
    | _ => none
  let tail : Block := match mainDef? with
    | none                 => []
    | some (isAsync, params) =>
      let callExpr : LeanTea.Js.Expr :=
        if params.isEmpty && !isAsync then i "main" else call (i "main") []
      let target : LeanTea.Js.Expr :=
        if isAsync then await_ callExpr else callExpr
      if isAsync then
        -- Wrap in an IIFE so top-level await works in any node.
        let body : LeanTea.Js.Expr := aarrow [] [
          doE (mcall (i "console") "log" [target])
        ]
        [doE (call body [])]
      else
        [doE (mcall (i "console") "log" [target])]
  defs ++ tail

/-- The renderable JavaScript source string. -/
def compileToString (p : Program) : String :=
  (compileProgram p).render

/-- Like `compileToString` but runs `LeanJs.Check.check` first, so
    arity errors (calling a known binding with the wrong number of
    arguments) become an early, loud failure instead of a silent
    runtime bug. Use this from servers that read `.leanjs` at
    startup. -/
def compileChecked (p : Program) : Except String String := do
  let _ ← Check.check p
  return compileToString p

end LeanJs.Codegen
