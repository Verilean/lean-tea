module

public import LeanJs.Ast

public section

/-! # LeanJs.Eval — interpret `Ast.Program` directly in Lean

Without this module the LSpec tests could only check "the compiled
JS, run through node, prints the expected output." That's a one-
sided check. For the Fay-style claim to hold — *same source, same
result on both sides* — we need a Lean-side interpreter that walks
the very same AST the codegen consumes, and we need every test to
agree on the answer.

What Eval covers
  * numbers / strings / vars
  * binops (+ - * /)
  * `let` / `if` / `fun` / function application
  * `match` on `inductive` values
  * `extern` (returns `Value.foreign`, can't be invoked from Lean
    — see `LeanJsSpec.lean` for how those tests are flagged)
  * `class` / `instance` — namespaced dictionaries identical to the
    JS-side lowering
  * `async def` (same as `def` here; no real concurrency)
  * `await` (no-op — the awaited value is the result)

The renderer at the bottom produces a `String` shaped like what
JavaScript's `console.log` prints for primitives, so the cross-
check can `==` against node's stdout byte-for-byte. -/

namespace LeanJs.Eval

open LeanJs.Ast

/-! ## Values + environments -/

inductive Value where
  | int     (n : Int) : Value
  | str     (s : String) : Value
  | bool    (b : Bool) : Value
  | null    : Value
  /-- Inductive constructor application: tag + fully-applied
      positional fields. -/
  | ctor    (tag : String) (fields : List Value) : Value
  /-- Reified constructor function — awaits more arguments. -/
  | ctorFn  (tag : String) (arity : Nat) (captured : List Value) : Value
  /-- Closure / function. `envEnc` is a list of `(name, jsonOf value)`
      — boxed via the embedded inductive below so we stay
      non-mutual. -/
  | closure (params : List String) (body : Ast.Expr)
            (env : List (String × Value)) : Value
  /-- Object — used for class containers and instance method tables. -/
  | dict    (kv : List (String × Value)) : Value
  /-- JS-shaped array. -/
  | arr     (xs : List Value) : Value
  /-- Result of an `extern js` declaration. We can't execute foreign
      JS from Lean, so any operation involving this throws. -/
  | foreign (rawJs : String) : Value
  deriving Inhabited

abbrev Env := List (String × Value)

private def envLookup : Env → String → Option Value
  | [], _ => none
  | (k, v) :: rest, name => if k == name then some v else envLookup rest name

private def envInsert (e : Env) (name : String) (v : Value) : Env :=
  (name, v) :: e

/-- Update an existing key in `Env` (used by `instance` declarations
    that mutate the class container). Adds if missing. -/
private def envUpdate (e : Env) (name : String) (v : Value) : Env :=
  match e with
  | [] => [(name, v)]
  | (k, w) :: rest =>
    if k == name then (k, v) :: rest else (k, w) :: envUpdate rest name v

/-! ## Truth + binop semantics

JS-flavoured: `0` is falsy, non-zero is truthy. Strings are truthy
unless empty. Matches what the codegen emits. -/

private def isTruthy : Value → Bool
  | .int n  => n != 0
  | .str s  => !s.isEmpty
  | .bool b => b
  | .null   => false
  | _       => true

/-- JS-flavoured truthiness check shared between `?:` and `&&`/`||`. -/
private def truthy : Value → Bool
  | .int n  => n != 0
  | .str s  => !s.isEmpty
  | .bool b => b
  | .null   => false
  | _       => true

/-- JavaScript's ToString, as template interpolation and string `+`
    apply it: arrays join their elements with `,` (null elements are
    empty), objects are `[object Object]`. Functions and foreign values
    are refused rather than guessed. -/
partial def jsString : Value → Except String String
  | .int n  => .ok (toString n)
  | .str s  => .ok s
  | .bool b => .ok (if b then "true" else "false")
  | .null   => .ok "null"
  | .arr xs => do
    let parts ← xs.mapM fun
      | .null => .ok ""
      | v => jsString v
    .ok (String.intercalate "," parts)
  | .dict _ | .ctor _ _ => .ok "[object Object]"
  | .closure .. | .ctorFn .. => .error "a function converted to a string"
  | .foreign raw => .error s!"foreign value `{raw}` converted to a string"

/-- JavaScript's StrWhiteSpaceChar: what ToNumber trims. -/
def isJsSpace (c : Char) : Bool :=
  let n := c.toNat
  n == 0x09 || n == 0x0A || n == 0x0B || n == 0x0C || n == 0x0D || n == 0x20 ||
  n == 0xA0 || n == 0x1680 || (0x2000 ≤ n && n ≤ 0x200A) || n == 0x2028 || n == 0x2029 ||
  n == 0x202F || n == 0x205F || n == 0x3000 || n == 0xFEFF

/-- 2^53: up to here every integer is a double, so an `Eval` integer and
    a JavaScript number agree. -/
def maxExact : Int := 9007199254740992

/-- JavaScript's ToNumber on a string, as far as `Eval` (exact integers
    only) can follow it: `some (some n)` is the integer `n`, `some none`
    a value no integer equals (NaN, ±Infinity, or a non-integer like
    `1.5`), `none` a string it can't decide exactly — its value is
    beyond ±2^53, it is a non-integer with more significant digits
    than a double keeps (`"1.0000000000000001"` is 1 in JavaScript), or
    it is below 10^-300 in magnitude (`"1e-324"` is 0 in JavaScript;
    subnormals like `"5e-324"` are refused too).
    Covers the whitespace JavaScript trims, the empty string (0), signed
    decimals with a fraction and an exponent, `0x` / `0o` / `0b`, and
    Infinity. -/
def jsToInt (s : String) : Option (Option Int) := Id.run do
  let cs := ((s.toList.dropWhile isJsSpace).reverse.dropWhile isJsSpace).reverse
  if cs.isEmpty then return some (some 0)
  let t := String.ofList cs
  if t == "Infinity" || t == "+Infinity" || t == "-Infinity" then return some none
  let exact (v : Int) : Option (Option Int) := if v.natAbs > maxExact.natAbs then none else some (some v)
  let digitsIn (base : Nat) (cs : List Char) : Option Nat :=
    if cs.isEmpty then none else
    cs.foldlM (fun acc c =>
      let d := if c.isDigit then c.toNat - '0'.toNat
        else if 'a' ≤ c.toLower ∧ c.toLower ≤ 'f' then c.toLower.toNat - 'a'.toNat + 10 else 99
      if d < base then some (acc * base + d) else none) 0
  -- 0x / 0o / 0b: no sign, no fraction
  match cs with
  | '0' :: k :: rest =>
    let base := match k with | 'x' | 'X' => 16 | 'o' | 'O' => 8 | 'b' | 'B' => 2 | _ => 0
    if base != 0 then
      match digitsIn base rest with
      | some v => return exact (Int.ofNat v)
      | none => return some none
  | _ => pure ()
  let (neg, cs) : Bool × List Char := match cs with
    | '-' :: r => (true, r) | '+' :: r => (false, r) | r => (false, r)
  let (mant, cs) := (cs.takeWhile (·.isDigit), cs.dropWhile (·.isDigit))
  let (frac, cs) : List Char × List Char := match cs with
    | '.' :: r => (r.takeWhile (·.isDigit), r.dropWhile (·.isDigit))
    | r => ([], r)
  if mant.isEmpty && frac.isEmpty then return some none
  let expo : Option Int := match cs with
    | [] => some 0
    | e :: r =>
      if e != 'e' && e != 'E' then none else
      let (eneg, r) : Bool × List Char := match r with
        | '-' :: q => (true, q) | '+' :: q => (false, q) | q => (false, q)
      (digitsIn 10 r).map fun v => if eneg then -(Int.ofNat v) else Int.ofNat v
  let some ex := expo | return some none
  -- value = sig × 10^e, with sig's leading and trailing zeros dropped
  let all := mant ++ frac
  let sig := all.dropWhile (· == '0')
  if sig.isEmpty then return some (some 0)
  let trailing := (sig.reverse.takeWhile (· == '0')).length
  let sig := sig.take (sig.length - trailing)
  let e : Int := ex - frac.length + trailing
  -- past ±2^53 either way; don't build huge powers
  if e > 20 then return none
  -- tiny values: a double rounds them toward (or to) ±0, so refuse
  -- anything whose leading digit is below 10^-300
  if e + sig.length - 1 < -300 then return none
  let m : Int := Int.ofNat ((digitsIn 10 sig).getD 0)
  let m := if neg then -m else m
  if e ≥ 0 then return exact (m * 10 ^ e.toNat)
  -- e < 0 with no trailing zeros in sig: not an integer
  if sig.length > 15 then return none
  return some none

/-- JavaScript's loose `==` between a string and a number: the string
    goes through ToNumber. Where `Eval`'s exact integers and JavaScript's
    doubles could disagree (beyond ±2^53, or a long fraction), it is an
    error, not a guess. -/
private def looseStrInt (s : String) (n : Int) : Except String Bool :=
  if n.natAbs > maxExact.natAbs then
    .error s!"`== {n}`: beyond ±2^53, JavaScript compares a rounded number"
  else match jsToInt s with
  | some v => .ok (v == some n)
  | none => .error s!"`\"{s}\" == {n}`: the string can't be converted to a number exactly"

private def doBinop (op : String) : Value → Value → Except String Value
  -- short-circuit logicals — match JS semantics (return the operand)
  | a, b =>
    match op with
    | "&&" => .ok (if truthy a then b else a)
    | "||" => .ok (if truthy a then a else b)
    -- string `+` converts the other side with ToString
    | "+" =>
      match a, b with
      | .int x, .int y => .ok (.int (x + y))
      | .str _, _ | _, .str _ => do .ok (.str ((← jsString a) ++ (← jsString b)))
      | _, _ => .error "binop + on mismatched types"
    | _ =>
      match a, b with
      | .int x, .int y =>
        match op with
        | "+" => .ok (.int (x + y))
        | "-" => .ok (.int (x - y))
        | "*" => .ok (.int (x * y))
        | "/" =>
          if y == 0 then .error "division by zero" else .ok (.int (x / y))
        | "%" =>
          if y == 0 then .error "mod by zero" else .ok (.int (x % y))
        | "==" | "===" => .ok (.bool (x == y))
        | "!=" | "!=="  => .ok (.bool (x != y))
        | "<"  => .ok (.bool (x < y))
        | "<=" => .ok (.bool (x ≤ y))
        | ">"  => .ok (.bool (x > y))
        | ">=" => .ok (.bool (x ≥ y))
        | _    => .error s!"unknown int op {op}"
      | .str x, .str y =>
        match op with
        | "+"           => .ok (.str (x ++ y))
        | "==" | "==="  => .ok (.bool (x == y))
        | "!=" | "!=="  => .ok (.bool (x != y))
        | _             => .error s!"strings: only + or ==/!="
      -- different types: never concatenated; strict equality is false,
      -- loose equality reads the string as a number
      | .str x, .int y | .int y, .str x =>
        match op with
        | "==" => do .ok (.bool (← looseStrInt x y))
        | "!=" => do .ok (.bool !(← looseStrInt x y))
        | "===" => .ok (.bool false)
        | "!==" => .ok (.bool true)
        | _ => .error s!"binop {op} on a string and a number"
      | .bool x, .bool y =>
        match op with
        | "==" | "===" => .ok (.bool (x == y))
        | "!=" | "!==" => .ok (.bool (x != y))
        | _    => .error s!"bools: only ==/!="
      -- values of different kinds are never strictly equal
      | _, _ =>
        match op with
        | "===" => .ok (.bool false)
        | "!==" => .ok (.bool true)
        | _ => .error s!"binop {op} on mismatched types"

/-! ## Rendering — match `console.log` for primitives -/

partial def render : Value → String
  | .int n      => toString n
  | .str s      => s
  | .bool b     => if b then "true" else "false"
  | .null       => "null"
  | .ctor tag fields =>
    let inside := String.intercalate ", " (fields.map render)
    s!"{tag}({inside})"
  | .ctorFn tag _ _ => s!"[ctor:{tag}]"
  | .closure _ _ _  => "[Function]"
  | .dict _         => "[Object]"
  | .arr xs         =>
    "[" ++ String.intercalate "," (xs.map render) ++ "]"
  | .foreign raw    => s!"[foreign:{raw}]"

/-! ## The interpreter -/

/-! `globals` carries the post-pass top-level env (all `def`s after
    `runProgram` finishes building them). It's read-only and threaded
    through every recursive call. Variable lookup checks the local
    `env` first (let-bindings, args, closure captures), then falls
    through to `globals`. This is the tie-the-knot for top-level
    recursion — `fact` looks up its own name at call time and finds
    itself in `globals`, even though the closure was created before
    the binding landed. -/
mutual

partial def eval (globals env : Env) : Ast.Expr → Except String Value
  | .num n   => .ok (.int n)
  | .numF _  => .error "float literal: unsupported in pure-Lean eval"
  /- Imperative statement constructs are JS-only (mutation / loops):
     the pure tree-walker doesn't model them. Tests that use them run
     `jsOnly`, so this branch is never hit in cross-check. -/
  | .doBlock _   => .error "do-block: JS-only construct"
  | .forE _ _ _  => .error "for-loop: JS-only construct"
  | .whileE _ _  => .error "while-loop: JS-only construct"
  | .letMutE _ _ _ => .error "let mut: JS-only construct"
  | .str s   => .ok (.str s)
  | .var x   =>
    match envLookup env x with
    | some v => .ok v
    | none   =>
      match envLookup globals x with
      | some v => .ok v
      | none   => .error s!"unbound variable: {x}"
  | .binop op l r => do
    let lv ← eval globals env l
    let rv ← eval globals env r
    doBinop op lv rv
  | .letE name v body => do
    let vv ← eval globals env v
    eval globals (envInsert env name vv) body
  | .ifE c t e => do
    let cv ← eval globals env c
    if isTruthy cv then eval globals env t else eval globals env e
  | .fnE params body => .ok (.closure params body env)
  | .app f args => do
    let fv ← eval globals env f
    let argvs ← evalElems globals env args
    apply globals fv argvs
  | .matchE scrut branches => do
    let sv ← eval globals env scrut
    matchOn globals env sv branches
  | .dotE e field => do
    let v ← eval globals env e
    match v with
    | .dict kv =>
      match kv.find? (·.1 == field) with
      | some (_, v) => .ok v
      | none        => .error s!"no field `{field}`"
    | .arr xs =>
      if field == "length" then .ok (.int (Int.ofNat xs.length))
      else .error s!"array has no field `{field}`"
    | _ => .error s!"`.{field}` on non-dict (foreign value or primitive)"
  | .awaitE e => eval globals env e
  | .arrE xs => do
    let vs ← evalElems globals env xs
    .ok (.arr vs)
  | .updE base kv => do
    match ← eval globals env base with
    | .dict old =>
      let mut out := old
      for (k, e) in kv do
        let v ← eval globals env e
        out := if out.any (·.1 == k) then out.map (fun (k', v') => if k' == k then (k, v) else (k', v'))
               else out ++ [(k, v)]
      .ok (.dict out)
    | _ => .error "`{ … with … }` on a non-object"
  | .objE kv => do
    let pairs ← kv.foldlM
      (fun acc (k, e) => do return acc ++ [(k, (← eval globals env e))]) []
    .ok (.dict pairs)
  | .idxE e ix => do
    let ev  ← eval globals env e
    let ixv ← eval globals env ix
    match ev, ixv with
    | .arr xs, .int i =>
      if i < 0 then .error "negative array index" else
      match xs.toArray[i.toNat]? with
      | some v => .ok v
      | none   => .error s!"array index out of bounds: {i}"
    | .dict kv, .str k =>
      match kv.find? (·.1 == k) with
      | some (_, v) => .ok v
      | none        => .error s!"no key `{k}`"
    | _, _ => .error "indexing: unsupported (need array+int or obj+str)"
  | .nullE => .error "null is JS-only"
  | .boolE b => .ok (.bool b)
  | .unopE op e => do
    let v ← eval globals env e
    match op, v with
    | "!", .bool b => .ok (.bool !b)
    | "-", .int n  => .ok (.int (-n))
    | "typeof", .int _ => .ok (.str "number")
    | "typeof", .str _ => .ok (.str "string")
    | "typeof", .bool _ => .ok (.str "boolean")
    | "typeof", .closure .. | "typeof", .ctorFn .. => .ok (.str "function")
    | "typeof", _ => .ok (.str "object")
    | _, _         => .error s!"unop {op} on incompatible value"
  | .newE _ _    => .error "new is JS-only"
  | .optDotE _ _ => .error "?. is JS-only"
  | .assignE _ _ => .error "<- assignment is JS-only"
  | .seqE a b    => do
    let _ ← eval globals env a
    eval globals env b
  | .tmplE parts xs => do
    let mut out := parts.headD ""
    for (x, p) in xs.zip parts.tail do
      out := out ++ (← jsString (← eval globals env x)) ++ p
    .ok (.str out)
  | .spreadE _ => .error "`...` outside a call, array or object"
  | .tryE _ _ _ => .error "try: JS-only construct"
  | .returnE _ | .breakE | .continueE => .error "return/break/continue: JS-only construct"
  | .throwE _ => .error "throw: JS-only construct"
  | .regexE _ _ => .error "regex literal: JS-only construct"
  | .objXE entries => do
    let mut out : List (String × Value) := []
    for en in entries do
      let kvs ← match en with
        | .field k v => do pure [(k, ← eval globals env v)]
        | .computed k v => do
          let kv ← eval globals env k
          let key ← match kv with
            | .str s => pure s
            | .int n => pure (toString n)
            | _ => .error "computed key: not a string or number"
          pure [(key, ← eval globals env v)]
        | .spread e => do
          match ← eval globals env e with
          | .dict kv => pure kv
          | _ => .error "`...` in an object: not an object"
      for (k, v) in kvs do
        out := if out.any (·.1 == k) then out.map (fun (k', v') => if k' == k then (k, v) else (k', v'))
               else out ++ [(k, v)]
    .ok (.dict out)
  | .recordLitE _ fields => do
    /- Treat a record literal like a regular dict — the type system
       gates field names elsewhere (in `Check`), so eval just needs
       to build a value-shaped record. -/
    let pairs ← fields.foldlM
      (fun acc (k, e) => do return acc ++ [(k, (← eval globals env e))]) []
    .ok (.dict pairs)

/-- Elements of an array literal or argument list; `...xs` splices the
    elements of the array `xs`. -/
partial def evalElems (globals env : Env) (xs : List Ast.Expr) : Except String (List Value) :=
  xs.foldlM (fun acc e => do
    match e with
    | .spreadE s =>
      match ← eval globals env s with
      | .arr vs => return acc ++ vs
      | _ => .error "`...`: not an array"
    | _ => return acc ++ [(← eval globals env e)]) []

/-- Apply a callable value to a list of arguments. -/
partial def apply (globals : Env) : Value → List Value → Except String Value
  | .closure params body env, args =>
    if args.length != params.length then
      .error s!"arity {params.length}, got {args.length}"
    else
      let env' := (params.zip args).reverse ++ env
      eval globals env' body
  | .ctorFn tag arity prev, args =>
    let all := prev ++ args
    if all.length < arity then .ok (.ctorFn tag arity all)
    else if all.length == arity then .ok (.ctor tag all)
    else .error s!"constructor {tag} over-applied"
  | .foreign rawJs, _ =>
    .error s!"cannot invoke foreign value `{rawJs}` from Lean eval"
  | _, _ => .error "value isn't callable"

/-- Match one (possibly nested) pattern; the bindings on success. -/
partial def matchPat : Pattern → Value → Option (List (String × Value))
  | .wildcard, _ => some []
  | .var x, v => some [(x, v)]
  | .strLit s', .str v => if v == s' then some [] else none
  | .numLit n, .int v => if v == n then some [] else none
  | .ctor name args, .ctor tag fields =>
    if name != tag || args.length != fields.length then none
    else (args.zip fields).foldlM (fun acc (p, f) => (matchPat p f).map (acc ++ ·)) []
  | _, _ => none

/-- Walk the branches; the first whose pattern matches the scrutinee
    runs with its bindings in scope. -/
partial def matchOn (globals env : Env) (sv : Value)
    : List MatchBranch → Except String Value
  | [] => .error s!"no match arm fired"
  | b :: rest =>
    match matchPat b.pat sv with
    | some binds => eval globals (binds.reverse ++ env) b.body
    | none => matchOn globals env sv rest

end

/-! ## Top-level evaluation -/

/-- Apply one top-level declaration to the environment.

    Zero-arity definitions and instance methods are evaluated eagerly
    using the current partial top-level env as both `globals` and the
    local scope. Closure-shaped definitions store the partial env as
    their capture but rely on `runProgram` later passing the *full*
    env as `globals` at call time — that's the tie-the-knot for
    top-level recursion. -/
def applyTopDef (env : Env) : TopDef → Except String Env
  | .defE name params _ body =>
    let names := params.map (·.name)
    if names.isEmpty then
      match eval env env body with
      | .ok v    => .ok (envInsert env name v)
      | .error e => .error s!"in def {name}: {e}"
    else
      .ok (envInsert env name (.closure names body env))
  | .asyncDefE name params body =>
    let names := params.map (·.name)
    if names.isEmpty then
      match eval env env body with
      | .ok v    => .ok (envInsert env name v)
      | .error e => .error s!"in async def {name}: {e}"
    else
      .ok (envInsert env name (.closure names body env))
  | .indE _ ctors => do
    let mut env' := env
    for c in ctors do
      let v : Value :=
        if c.arity == 0 then .ctor c.name []
        else .ctorFn c.name c.arity []
      env' := envInsert env' c.name v
    return env'
  | .externE name rawJs =>
    .ok (envInsert env name (.foreign rawJs))
  | .classE name _ =>
    .ok (envInsert env name (.dict []))
  | .instE clsName tyName methods => do
    let mut methodKV : List (String × Value) := []
    for (m, body) in methods do
      methodKV := methodKV ++ [(m, ← eval env env body)]
    -- Read the existing class dict (created by `classE`) and add
    -- our type entry under it.
    match envLookup env clsName with
    | some (.dict existing) =>
      let newClass : Value := .dict (existing ++ [(tyName, .dict methodKV)])
      .ok (envUpdate env clsName newClass)
    | _ =>
      -- Auto-create the class container if the user forgot the
      -- `class` declaration.
      let newClass : Value := .dict [(tyName, .dict methodKV)]
      .ok (envInsert env clsName newClass)
  | .importE _ _ =>
    /- Imports are a JS-runtime concept (module loading). The Lean
       evaluator has no notion of external modules — skip them. -/
    .ok env
  | .includeE _ =>
    /- Resolved before this point by `LeanJs.Includes.resolve`. If
       one survives to eval, treat it as a no-op rather than crash. -/
    .ok env
  | .recordE _ _ =>
    /- A record declaration is a shape-only construct (no runtime
       value). Field validation happens in `Check`; here we just
       drop the declaration. -/
    .ok env
  | .exprE _ =>
    /- Top-level expression statements run for their side effect.
       The eval interpreter is pure, so we have nothing to do here.
       (The compiled JS pipeline emits them as statements.) -/
    .ok env

/-- Walk the program, then evaluate `main` (or invoke it if it's a
    function). Returns the value `console.log` would have printed. -/
def runProgram (p : Program) : Except String Value := do
  let mut env : Env := []
  for d in p do
    env ← applyTopDef env d
  match envLookup env "main" with
  | none => .error "no `main` defined"
  | some v =>
    match v with
    | .closure _ _ _ =>
      -- Function-shaped main: call with no args (matches the JS
      -- emitter's `console.log(main())`). Pass the full top-level
      -- env as `globals` so any closure body reached from main can
      -- resolve siblings — closing the tie-the-knot loop.
      apply env v []
    | other => .ok other

end LeanJs.Eval
