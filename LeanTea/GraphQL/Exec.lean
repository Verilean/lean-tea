module

public import LeanTea.GraphQL.Validate

public section

/-! # Executing GraphQL against Lean types

`execute` works in steps, and each must succeed before the next: parse,
validate the whole document, coerce the variables, then the arguments of
every root field. Only then does the first resolver run, so a mistake
anywhere in the request never leaves half of a mutation done.

A resolver gives JSON; the result type's `Schema` says which fields a
query may select, and the executor picks them out.

Errors follow the spec (§7.1): a request that fails before it runs gets
`errors` and no `data`; a resolver that fails gets `null` in its place and
an error with the path. A `null` in a non-null position goes up to the
nearest nullable parent (§6.4.4). -/

namespace LeanTea.GraphQL

open Lean (Json JsonNumber)
open LeanTea.Schema (Ty Decl)

/-- `@skip(if:)` and `@include(if:)` (§3.13). -/
def included (vars : Json) (ds : List Directive) : Bool :=
  let flag (d : Directive) := match (d.args.lookup "if").map (Value.toJson vars) with
    | some (.bool b) => b
    | _ => false
  !(ds.any fun d => d.name == "skip" && flag d) &&
    ds.all fun d => d.name != "include" || flag d

abbrev ExecM := StateT (Array Json) IO

private def addError (msg : String) (path : List Json) : ExecM Unit :=
  modify (·.push (Json.mkObj [("message", .str msg), ("path", .arr path.toArray)]))

/-- The value for `ty` from the resolver's JSON, with only the selected
    fields. `none` is a `null` that a non-null type does not allow; it
    goes up to the parent. -/
partial def complete (env : Env) (decls : List Decl) (vars : Json)
    (path : List Json) (ty : Ty) (sel : List Selection) (j : Json) : ExecM (Option Json) := do
  match ty, j with
  | .optional _, .null => return some .null
  | .optional t, _ => return some ((← complete env decls vars path t sel j).getD .null)
  | _, .null =>
    addError "Cannot return null for non-nullable field." path
    return none
  | .scalar .nat, .num n | .scalar .int, .num n =>
    if (int32? n).isSome then return some j
    addError s!"{j.compress} does not fit an Int, which has 32 bits." path
    return none
  | .scalar .float, .num _ | .scalar .string, .str _ | .scalar .bool, .bool _ => return some j
  | .scalar _, _ =>
    -- `toJson` writes a Float that is NaN or infinite as a string
    addError s!"{j.compress} is not a value of type \"{Schema.GraphQL.ty (.optional ty)}\"." path
    return none
  | .list t, .arr xs =>
    let mut out := #[]
    for (x, i) in xs.toList.zipIdx do
      match ← complete env decls vars (path ++ [.num (JsonNumber.fromNat i)]) t sel x with
      | some v => out := out.push v
      | none => return none
    return some (.arr out)
  | .list _, _ =>
    addError "Expected a list." path
    return none
  | .named n, _ =>
    match decls.find? (·.name == n) with
    | some (.enum ..) => return some j
    | some (.record ..) => object path n j
    | some (.union u cs) =>
      -- `"case"` for a case without arguments, `{"case": payload}` otherwise
      let (c, payload) := match j with
        | .str c => (c, Json.mkObj [])
        | .obj kvs => match kvs.toList with
          | [(c, p)] => (c, p)
          | _ => ("", .null)
        | _ => ("", .null)
      let some (_, fs) := cs.find? (·.1 == c) | do
        addError s!"Not a case of {u}." path
        return none
      let payload := match payload with
        | .arr xs => Json.mkObj ((fs.zip xs.toList).map fun (f, x) => (f.name, x))
        | p => p
      object path (Schema.caseTypeName u c) payload
    | none =>
      addError s!"Unknown type {n}." path
      return none
where
  object (path : List Json) (type : String) (j : Json) : ExecM (Option Json) := do
    let cfs ← match collect env.frags (included vars) (env.names type) sel with
      | .ok cfs => pure cfs
      | .error e => do addError e path; return none
    let defs := (env.objs.lookup type).getD []
    let mut out := []
    for f in cfs do
      if f.name == "__typename" then
        out := (f.key, Json.str type) :: out
        continue
      let some d := defs.find? (·.name == f.name) | continue
      let v := (j.getObjVal? f.name).toOption.getD .null
      match ← complete env decls vars (path ++ [.str f.key]) d.ty f.sel v with
      | some r => out := (f.key, r) :: out
      | none => return none
    return some (Json.mkObj out)

/-- How many values an answer to an introspection query may have. Types
    refer to each other, so a short query that goes back and forth between
    types and their fields could ask for any number. The query tools send
    needs some 100 values for each field of the schema. -/
def maxIntrospection : Nat := 200000

/-- The selected fields of `v`. The state counts the values. -/
partial def select (env : Env) (vars : Json) (sel : List Selection) :
    Val → StateT Nat (Except String) Json
  | .json j => count *> pure j
  | .list xs => do
    count
    return .arr (← xs.mapM (select env vars sel)).toArray
  | .obj type field => do
    count
    let out ← (← collect env.frags (included vars) [type] sel).mapM fun f => do
      let v := if f.name == "__typename" then .json (.str type) else field f.name
      return (f.key, ← select env vars f.sel v)
    return Json.mkObj out
where
  count : StateT Nat (Except String) Unit := do
    modify (· + 1)
    if (← get) > maxIntrospection then
      throw s!"The introspection query asks for more than {maxIntrospection} values."

/-- A root field that is ready to run. -/
inductive Step where
  /-- An answer that needs no resolver: `__typename`, `__schema`, `__type`. -/
  | done (key : String) (value : Json)
  | field (key : String) (ty : Ty) (sel : List Selection) (act : IO Json)

/-- The root fields with their arguments coerced and decoded. Nothing has
    run yet. -/
def plan (api : Api) (env : Env) (op : Operation) (vars : Json) : Except String (List Step) := do
  let root := rootName op.kind
  let roots := (api.roots.lookup root).getD []
  let step (f : CField) : StateT Nat (Except String) Step := do
    if f.name == "__typename" then return .done f.key (← select env vars [] (.json (.str root)))
    -- `validate` has let these two through, so they are allowed here
    if f.name == "__schema" then return .done f.key (← select env vars f.sel api.schemaVal)
    if f.name == "__type" then
      let name : Json := ((f.args.lookup "name").map (·.toJson vars)).getD .null
      return .done f.key (← select env vars f.sel (api.typeVal (name.getStr?.toOption.getD "")))
    let some rf := roots.find? (·.name == f.name)
      | throw s!"Cannot query field \"{f.name}\" on type \"{root}\"."
    let args ← f.args.filterMapM fun (a, v) => do
      let some d := rf.args.find? (·.name == a) | throw s!"Unknown argument \"{a}\"."
      -- a variable that was left out leaves its argument out
      if let .var n := v then if (vars.getObjVal? n).toOption.isNone then return none
      let j ← (coerce env.inputs d.ty (v.toJson vars)).mapError
        fun e => s!"Argument \"{a}\" of Field \"{root}.{f.name}\": {e}."
      return some (a, j)
    let act ← (rf.run (Json.mkObj args)).mapError
      fun e => s!"Invalid arguments for Field \"{root}.{f.name}\": {e}"
    return .field f.key rf.ty f.sel act
  -- one count for the whole request
  return (← ((← collect env.frags (included vars) [root] op.sel).mapM step).run 0).1

/-- Run the root fields in order (§6.2.2: a mutation's fields run one
    after another). -/
def runSteps (api : Api) (env : Env) (vars : Json) (steps : List Step) : ExecM Json := do
  let decls := api.decls
  let mut out := []
  for s in steps do
    match s with
    | .done key j => out := (key, j) :: out
    | .field key ty sel act =>
      let path := [Json.str key]
      let r ← match ← act.toBaseIO with
        | .ok j => complete env decls vars path ty sel j
        | .error e => do
          addError (toString e) path
          pure (if ty matches .optional _ then some .null else none)
      match r with
      | some v => out := (key, v) :: out
      | none => return .null
  return Json.mkObj out

/-- A GraphQL response with only errors (§7.1.2). -/
def errorResponse (msgs : List String) : Json :=
  Json.mkObj [("errors", .arr (msgs.map fun m => Json.mkObj [("message", .str m)]).toArray)]

/-- Execute `query` and give the response object. -/
def execute (api : Api) (query : String) (vars : Json := Json.mkObj [])
    (opName : Option String := none) : IO Json := do
  let ready : Except String (Env × Json × List Step) := do
    let doc ← parse query
    let env := Env.of api doc.frags
    let ops ← validate env doc
    let (op, used) ← match opName, ops with
      | some n, _ => match ops.find? (·.1.name == some n) with
        | some o => pure o
        | none => throw s!"Unknown operation named \"{n}\"."
      | none, [o] => pure o
      | none, _ => throw "Must provide operation name if query contains multiple operations."
    let vars ← coerceVariables env op used vars
    return (env, vars, ← plan api env op vars)
  match ready with
  | .error e => return errorResponse [e]
  | .ok (env, vars, steps) =>
    let (data, errs) ← (runSteps api env vars steps).run #[]
    return Json.mkObj ([("data", data)] ++ if errs.isEmpty then [] else [("errors", Json.arr errs)])

end LeanTea.GraphQL
