module

public import LeanTea.GraphQL.Parse
public import LeanTea.Schema

public section

/-! # Executing GraphQL against Lean types

The root fields are Lean functions. Each takes its arguments as one JSON
object and returns its result as JSON (`ToJson`). The result type's
`Schema` says which fields a query may select, and the executor picks
them out of the returned JSON. A query is validated against the schema
before any resolver runs, so a mistyped field never runs a mutation.

Errors follow the spec (§7.1): a request that does not parse or validate
gets `errors` and no `data`; a resolver that fails gets `null` in its
place and an error with the path. A `null` in a non-null position goes up
to the nearest nullable parent (§6.4.4). -/

namespace LeanTea.GraphQL

open Lean (Json JsonNumber)
open LeanTea.Schema (Ty Decl Field)

/-- A field of `Query` or `Mutation`. -/
structure RootField where
  name  : String
  args  : List Field := []
  ty    : Ty
  /-- The declarations `ty` refers to (`Schema.decls`). -/
  decls : List Decl := []
  /-- Takes the arguments as one object; fails with a message. -/
  run   : Json → IO (Except String Json)

namespace RootField

/-- A field whose arguments are the fields of the structure `α`:

    ```lean
    structure UserArgs where id : Nat deriving FromJson, Schema
    RootField.typed "user" fun (a : UserArgs) => findUser a.id
    ```
    The arguments are checked against `α`'s fields before the call and
    decoded with `FromJson`. -/
def typed [Lean.FromJson α] [Schema α] [Lean.ToJson β] [Schema β]
    (name : String) (f : α → IO β) : RootField where
  name
  args := match Schema.decls α with
    | .record _ fs :: _ => fs
    | _ => []
  ty := Schema.ty β
  decls := Schema.decls β ++ (Schema.decls α).drop 1
  run j := do
    match Lean.FromJson.fromJson? j with
    | .ok a => return .ok (Lean.toJson (← f a))
    | .error e => return .error s!"Invalid arguments for \"{name}\": {e}"

/-- A field without arguments. -/
def const [Lean.ToJson β] [Schema β] (name : String) (act : IO β) : RootField where
  name
  ty := Schema.ty β
  decls := Schema.decls β
  run _ := return .ok (Lean.toJson (← act))

end RootField

/-- The operations a server offers. -/
structure Api where
  query    : List RootField
  mutation : List RootField := []

namespace Api

def decls (api : Api) : List Decl :=
  Schema.uniqueDecls ((api.query ++ api.mutation).flatMap (·.decls))

private def rootType (name : String) (fs : List RootField) : String :=
  let field (f : RootField) :=
    let args := if f.args.isEmpty then ""
      else "(" ++ ", ".intercalate (f.args.map fun a => s!"{a.name}: {Schema.GraphQL.ty a.ty}") ++ ")"
    s!"  {f.name}{args}: {Schema.GraphQL.ty f.ty}\n"
  s!"type {name} \{\n{String.join (fs.map field)}}\n"

/-- The schema in SDL: the root types, then every type they use. An error
    when GraphQL cannot say it (`Schema.GraphQL.check`): two types of one
    name, say. Render it once at start-up to find out then. -/
def sdl (api : Api) : Except String String := do
  let ds := api.decls
  Schema.GraphQL.check ds ["Query", "Mutation", "Subscription"]
  if api.query.isEmpty then throw "GraphQL needs at least one query field"
  for (root, fs) in [("Query", api.query), ("Mutation", api.mutation)] do
    Schema.GraphQL.checkNames s!"fields of {root}" (fs.map (·.name))
    for f in fs do
      Schema.GraphQL.checkNames s!"arguments of {root}.{f.name}" (f.args.map (·.name))
  let roots := [rootType "Query" api.query] ++
    (if api.mutation.isEmpty then [] else [rootType "Mutation" api.mutation])
  return "\n".intercalate (roots ++ ds.map Schema.GraphQL.decl)

end Api

/-! ## Values and directives -/

/-- An argument value as JSON, with variables filled in. -/
partial def Value.toJson (vars : Json) : Value → Json
  | .var n => (vars.getObjVal? n).toOption.getD .null
  | .num n => .num n
  | .str s => .str s
  | .bool b => .bool b
  | .null => .null
  | .enum e => .str e
  | .list xs => .arr (xs.map (Value.toJson vars)).toArray
  | .obj fs => Json.mkObj (fs.map fun (k, v) => (k, Value.toJson vars v))

/-- `@skip(if:)` and `@include(if:)` (§3.13). -/
def included (vars : Json) (ds : List Directive) : Bool :=
  let flag (d : Directive) := match (d.args.lookup "if").map (Value.toJson vars) with
    | some (.bool b) => b
    | _ => false
  !(ds.any fun d => d.name == "skip" && flag d) &&
    ds.all fun d => d.name != "include" || flag d

/-! ## Field collection (§6.3.2) -/

/-- A field after fragments are expanded: its response key and the
    selections merged from every place it was asked for. -/
structure CField where
  key  : String
  name : String
  args : List (String × Value)
  sel  : List Selection

/-- How many selections a query may have once its fragments are expanded. -/
def maxSelections : Nat := 10000

/-- Refuse a fragment that spreads itself (§5.5.2.2), directly or through
    others, and a query that fragments make too large: ten short ones that
    each spread the next one ten times ask for 10^10 fields. The rest of
    the executor expands fragments without looking again. -/
partial def checkFragments (frags : List Fragment) (sel : List Selection) : Except String Unit := do
  discard <| (go [] 0 sel).run 0
where
  go (path : List String) (depth : Nat) (sel : List Selection) : StateT Nat (Except String) Unit := do
    if depth > maxDepth then throw s!"The query is nested deeper than {maxDepth} levels."
    for s in sel do
      modify (· + 1)
      if (← get) > maxSelections then
        throw s!"The query selects more than {maxSelections} fields."
      match s with
      | .field _ _ _ _ sub | .inline _ _ sub => go path (depth + 1) sub
      | .spread n _ =>
        if path.contains n then throw s!"Cannot spread fragment \"{n}\" within itself."
        let some f := frags.find? (·.name == n) | throw s!"Unknown fragment \"{n}\"."
        go (n :: path) (depth + 1) f.sel

/-- Add a field, or merge it with the one that has its key. Two fields can
    share a key only if they ask for the same thing (§5.3.2). -/
private def addField (out : Array CField) (f : CField) : Except String (Array CField) := do
  match out.find? (·.key == f.key) with
  | none => return out.push f
  | some g =>
    unless g.name == f.name && g.args == f.args do
      throw s!"Fields \"{f.key}\" conflict: they ask for different things. Use different aliases."
    return out.map fun g => if g.key == f.key then { g with sel := g.sel ++ f.sel } else g

/-- The fields `sel` asks of an object of one of `types` (the type's own
    name, and the union it is a case of). -/
partial def collect (frags : List Fragment) (vars : Json) (types : List String)
    (sel : List Selection) : Except String (List CField) := do
  let mut out : Array CField := #[]
  for s in sel do
    match s with
    | .field alias name args ds sub =>
      unless included vars ds do continue
      out ← addField out { key := alias.getD name, name, args, sel := sub }
    | .spread n ds =>
      unless included vars ds do continue
      let some f := frags.find? (·.name == n) | throw s!"Unknown fragment \"{n}\"."
      if types.contains f.typeCond then
        out ← (← collect frags vars types f.sel).foldlM addField out
    | .inline cond ds sub =>
      unless included vars ds do continue
      if cond.all types.contains then
        out ← (← collect frags vars types sub).foldlM addField out
  return out.toList

/-! ## Validation (before any resolver runs) -/

private def findDecl (decls : List Decl) (n : String) : Except String Decl :=
  match decls.find? (·.name == n) with
  | some d => pure d
  | none => throw s!"Unknown type \"{n}\"."

private def isLeaf (decls : List Decl) : Ty → Bool
  | .scalar _ => true
  | .optional t | .list t => isLeaf decls t
  | .named n => decls.any fun | .enum m _ => m == n | _ => false

private def namedOf : Ty → Option String
  | .named n => some n
  | .optional t | .list t => namedOf t
  | .scalar _ => none

/-- The type names an object of declared type `n` answers to: for a
    union, every case's own type. -/
private def caseTypes (d : Decl) : List String :=
  match d with
  | .union n cs => n :: cs.map (Schema.caseTypeName n ·.1)
  | d => [d.name]

partial def validate (decls : List Decl) (frags : List Fragment) (vars : Json)
    (parent : String) (ty : Ty) (sel : List Selection) : Except String Unit := do
  if isLeaf decls ty then
    unless sel.isEmpty do throw s!"Field of type \"{parent}\" must not have a selection."
    return
  let some n := namedOf ty | return
  if sel.isEmpty then throw s!"Field of type \"{n}\" must have a selection of subfields."
  let d ← findDecl decls n
  let fieldsOf : String → Except String (List Field) := fun tn => do
    match d with
    | .record _ fs => pure (Schema.GraphQL.objectFields fs)
    | .union u cs => pure ((cs.find? (Schema.caseTypeName u ·.1 == tn)).map (fun c => Schema.GraphQL.objectFields c.2) |>.getD [])
    | .enum .. => pure []
  for tn in (match d with | .union .. => (caseTypes d).drop 1 | _ => [n]) do
    let types := match d with | .union u _ => [u, tn] | _ => [tn]
    let fs ← fieldsOf tn
    for f in ← collect frags vars types sel do
      if f.name == "__typename" then continue
      match fs.find? (·.name == f.name) with
      | some fd => validate decls frags vars tn fd.ty f.sel
      | none => throw s!"Cannot query field \"{f.name}\" on type \"{tn}\"."

/-! ## Execution -/

abbrev ExecM := StateT (Array Json) IO

private def addError (msg : String) (path : List Json) : ExecM Unit :=
  modify (·.push (Json.mkObj [("message", .str msg), ("path", .arr path.toArray)]))

/-- The value for `ty` from the resolver's JSON, with only the selected
    fields. `none` is a `null` that a non-null type does not allow; it
    goes up to the parent. -/
partial def complete (decls : List Decl) (frags : List Fragment) (vars : Json)
    (path : List Json) (ty : Ty) (sel : List Selection) (j : Json) : ExecM (Option Json) := do
  match ty, j with
  | .optional _, .null => return some .null
  | .optional t, _ => return some ((← complete decls frags vars path t sel j).getD .null)
  | _, .null =>
    addError "Cannot return null for non-nullable field." path
    return none
  | .scalar _, _ => return some j
  | .list t, .arr xs =>
    let mut out := #[]
    for (x, i) in xs.toList.zipIdx do
      match ← complete decls frags vars (path ++ [.num (JsonNumber.fromNat i)]) t sel x with
      | some v => out := out.push v
      | none => return none
    return some (.arr out)
  | .list _, _ =>
    addError "Expected a list." path
    return none
  | .named n, _ =>
    match decls.find? (·.name == n) with
    | some (.enum ..) => return some j
    | some (.record _ fs) => object path [n] n ((Schema.GraphQL.objectFields fs).map fun f => (f.name, f.ty)) j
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
      let tn := Schema.caseTypeName u c
      let payload := match payload with
        | .arr xs => Json.mkObj ((fs.zip xs.toList).map fun (f, x) => (f.name, x))
        | p => p
      object path [u, tn] tn ((Schema.GraphQL.objectFields fs).map fun f => (f.name, f.ty)) payload
    | none =>
      addError s!"Unknown type {n}." path
      return none
where
  object (path : List Json) (types : List String) (tn : String)
      (fs : List (String × Ty)) (j : Json) : ExecM (Option Json) := do
    let .ok cfs := collect frags vars types sel | return none
    let mut out := #[]
    for f in cfs do
      if f.name == "__typename" then
        out := out.push (f.key, Json.str tn)
        continue
      let some fty := fs.lookup f.name | continue
      let v := (j.getObjVal? f.name).toOption.getD .null
      match ← complete decls frags vars (path ++ [.str f.key]) fty f.sel v with
      | some r => out := out.push (f.key, r)
      | none => return none
    return some (Json.mkObj out.toList)

/-- Run one operation's root fields, in order (§6.2.2: a mutation's
    fields run one after another). -/
def runRoot (api : Api) (doc : Document) (op : Operation) (vars : Json) : ExecM Json := do
  let (rootName, roots) := match op.kind with
    | .mutation => ("Mutation", api.mutation)
    | _ => ("Query", api.query)
  let .ok cfs := collect doc.frags vars [rootName] op.sel | return .null
  let mut out := #[]
  for f in cfs do
    if f.name == "__typename" then
      out := out.push (f.key, Json.str rootName)
      continue
    let some rf := roots.find? (·.name == f.name) | continue
    let args := Json.mkObj (f.args.map fun (k, v) => (k, v.toJson vars))
    let path := [Json.str f.key]
    let r ← match ← (rf.run args).toBaseIO with
      | .ok (.ok j) => complete api.decls doc.frags vars path rf.ty f.sel j
      | .ok (.error msg) => do addError msg path; pure (if rf.ty matches .optional _ then some .null else none)
      | .error e => do addError (toString e) path; pure (if rf.ty matches .optional _ then some .null else none)
    match r with
    | some v => out := out.push (f.key, v)
    | none => return .null
  return Json.mkObj out.toList

/-- A GraphQL response with only errors (§7.1.2). -/
def errorResponse (msgs : List String) : Json :=
  Json.mkObj [("errors", .arr (msgs.map fun m => Json.mkObj [("message", .str m)]).toArray)]

/-- Check the operation before running it: the fields, arguments and
    variables it uses. -/
def check (api : Api) (doc : Document) (op : Operation) (vars : Json) : Except String Unit := do
  let (rootName, roots) := match op.kind with
    | .query => ("Query", api.query)
    | .mutation => ("Mutation", api.mutation)
    | .subscription => ("Subscription", [])
  if op.kind == .subscription then throw "Subscriptions are not supported over this transport."
  if op.kind == .mutation && roots.isEmpty then throw "The schema has no mutations."
  for v in op.vars do
    if v.type.endsWith "!" && v.default.isNone &&
        ((vars.getObjVal? v.name).toOption.getD .null).isNull then
      throw s!"Variable \"${v.name}\" of required type \"{v.type}\" was not provided."
  checkFragments doc.frags op.sel
  for f in ← collect doc.frags vars [rootName] op.sel do
    if f.name == "__typename" then continue
    let some rf := roots.find? (·.name == f.name)
      | throw s!"Cannot query field \"{f.name}\" on type \"{rootName}\"."
    for (a, _) in f.args do
      unless rf.args.any (·.name == a) do
        throw s!"Unknown argument \"{a}\" on field \"{rootName}.{f.name}\"."
    for a in rf.args do
      let given := (f.args.lookup a.name).map (Value.toJson vars) |>.getD .null
      if !(a.ty matches .optional _) && given.isNull then
        throw s!"Field \"{f.name}\" argument \"{a.name}\" of type \"{Schema.GraphQL.ty a.ty}\" is required, but it was not provided."
    validate api.decls doc.frags vars rootName rf.ty f.sel

/-- The variables after defaults (§6.1.2). -/
def withDefaults (op : Operation) (vars : Json) : Json :=
  op.vars.foldl (fun acc v =>
    match (acc.getObjVal? v.name).toOption, v.default with
    | none, some d => acc.setObjVal! v.name (d.toJson .null)
    | _, _ => acc) (match vars with | .obj _ => vars | _ => Json.mkObj [])

/-- Execute `query` and give the response object. -/
def execute (api : Api) (query : String) (vars : Json := Json.mkObj [])
    (opName : Option String := none) : IO Json := do
  let doc ← match parse query with
    | .ok d => pure d
    | .error e => return errorResponse [e]
  let op? := match opName with
    | some n => doc.ops.find? (fun (o : Operation) => o.name == some n)
    | none => if doc.ops.length == 1 then doc.ops.head? else none
  let some op := op?
    | return errorResponse [match opName with
        | some n => s!"Unknown operation named \"{n}\"."
        | none => "Must provide operation name if query contains multiple operations."]
  let vars := withDefaults op vars
  if let .error e := check api doc op vars then return errorResponse [e]
  let (data, errs) ← (runRoot api doc op vars).run #[]
  return Json.mkObj ([("data", data)] ++ if errs.isEmpty then [] else [("errors", Json.arr errs)])

end LeanTea.GraphQL
