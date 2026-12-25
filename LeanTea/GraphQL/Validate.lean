module

public import LeanTea.GraphQL.Introspect
public import LeanTea.GraphQL.Parse
public import Std.Data.HashMap
public import Std.Data.HashSet

public section

/-! # Validation (§5)

A document is checked against the schema as a whole before anything runs:
fields, arguments and their values, variables, directives and fragments,
in every operation it has and whether or not `@skip` leaves a part out.

One rule of the spec is not checked: two cases of a union may give one
response key values of different types (§5.3.2, SameResponseShape). -/

namespace LeanTea.GraphQL

open Lean (Json JsonNumber)
open LeanTea.Schema (Ty Decl Field)

/-! ## Input values (§3.5, §6.1.2) -/

/-- An argument value as JSON, with variables filled in. -/
partial def Value.toJson (vars : Json) : Value → Json
  | .var n => (vars.getObjVal? n).toOption.getD .null
  | .int n => .num (JsonNumber.fromInt n)
  | .float n => .num n
  | .str s => .str s
  | .bool b => .bool b
  | .null => .null
  | .enum e => .str e
  | .list xs => .arr (xs.map (Value.toJson vars)).toArray
  | .obj fs => Json.mkObj (fs.map fun (k, v) => (k, Value.toJson vars v))

/-- `n` as a GraphQL `Int`: whole and within 32 bits (§3.5.1). JSON has one
    kind of number, so a variable given as `2.0` is the integer 2. -/
def int32? (n : JsonNumber) : Option Int :=
  let v? := if n.exponent == 0 then some n.mantissa
    else if n.exponent > 40 then none
    else
      let d : Int := (10 ^ n.exponent : Nat)
      if n.mantissa % d == 0 then some (n.mantissa / d) else none
  v?.filter fun v => -(2 ^ 31) ≤ v && v < 2 ^ 31

private def firstDup (names : List String) : Option String := Id.run do
  let mut seen : Std.HashSet String := {}
  for n in names do
    if seen.contains n then return some n
    seen := seen.insert n
  return none

private def shown (j : Json) : String :=
  let s := j.compress
  if s.length > 60 then (s.take 60).toString ++ "…" else s

private def fieldsOf (decls : List Decl) (n : String) : Option (List Field) :=
  decls.findSome? fun | .record m fs => if m == n then some fs else none | _ => none

private def casesOf (decls : List Decl) (n : String) : Option (List String) :=
  decls.findSome? fun | .enum m cs => if m == n then some cs else none | _ => none

/-- `j` as a value of the input type `ty`, or why it is not one. A single
    value stands for a list of one (§3.11). -/
partial def coerce (decls : List Decl) (ty : Ty) (j : Json) : Except String Json := do
  let bad : Except String Json := throw s!"{shown j} is not a value of type \"{inputRef decls ty}\""
  match ty, j with
  | .optional _, .null => return .null
  | .optional t, _ => coerce decls t j
  | _, .null => bad
  | .scalar .bool, .bool _ | .scalar .string, .str _ => return j
  | .scalar .float, .num n => if n.toFloat.isFinite then return j else bad
  | .scalar .int, .num n => match int32? n with
    | some i => return .num (JsonNumber.fromInt i)
    | none => bad
  | .scalar .nat, .num n => match int32? n with
    | some i => if i < 0 then throw s!"{shown j} is negative" else return .num (JsonNumber.fromInt i)
    | none => bad
  | .scalar _, _ => bad
  | .list t, .arr xs => return .arr (← xs.mapM (coerce decls t))
  | .list t, _ => return .arr #[← coerce decls t j]
  | .named n, _ =>
    if let some cs := casesOf decls n then
      match j with
      | .str c => if cs.contains c then return j else bad
      | _ => bad
    else if let some fs := fieldsOf decls n then
      let .obj kvs := j | bad
      for (k, _) in kvs.toList do
        unless fs.any (·.name == k) do throw s!"\"{inputName n}\" has no field \"{k}\""
      let mut out := []
      for f in fs do
        match j.getObjVal? f.name with
        | .ok v => out := (f.name, ← coerce decls f.ty v) :: out
        | .error _ =>
          unless f.ty matches .optional _ do
            throw s!"field \"{f.name}\" of \"{inputName n}\" is required"
      return Json.mkObj out
    else throw s!"{n} cannot be used in an argument"

/-! ## The schema, as the rules below look at it -/

structure Env where
  /-- The types of arguments. -/
  inputs : List Decl
  /-- Every object type with its fields. -/
  objs   : List (String × List FieldDef)
  /-- Every union with the object types it is made of. -/
  unions : List (String × List String)
  frags  : List Fragment

def Env.of (api : Api) (frags : List Fragment) : Env where
  inputs := api.argDecls
  objs := api.roots.map (fun (n, fs) => (n, (fs.map fun f => { f with }) ++
      if n == "Query" && api.introspection then metaFields else [])) ++
    (if api.introspection then metaObjects else []) ++ api.decls.flatMap fun d => d.objects.map fun (n, fs) =>
      (n, (Schema.GraphQL.objectFields fs).map fun f => { f with })
  unions := api.decls.filterMap fun
    | .union n cs => some (n, cs.map (Schema.caseTypeName n ·.name))
    | _ => none
  frags

/-- The object types a value of type `t` can have; none if `t` is not an
    object or a union. -/
def Env.possible (env : Env) (t : String) : List String :=
  (env.unions.lookup t).getD (if env.objs.any (·.1 == t) then [t] else [])

/-- The names an object of type `t` goes by: its own and its unions'. -/
def Env.names (env : Env) (t : String) : List String :=
  t :: (env.unions.filter (·.2.contains t)).map (·.1)

private def namedOf : Ty → Option String
  | .named n => some n
  | .optional t | .list t => namedOf t
  | .scalar _ => none

/-- The object or union a field gives, if it does not give a leaf. -/
def Env.composite (env : Env) (ty : Ty) : Option String :=
  (namedOf ty).filter fun n => !(env.possible n).isEmpty

/-! ## Selections -/

/-- A variable where it is used, and the type wanted there. -/
structure Usage where
  name : String
  type : TypeRef

abbrev Check := StateT (Array Usage) (Except String)

/-- `v` is a value of type `ty`, as far as can be said without the
    variables' values; the variables in it are noted. -/
partial def checkValue (env : Env) (ty : Ty) (v : Value) : Check Unit := do
  let bad : Check Unit :=
    throw s!"{shown (v.toJson .null)} is not a value of type \"{inputRef env.inputs ty}\""
  match ty, v with
  | _, .var n => modify (·.push ⟨n, inputRef env.inputs ty⟩)
  | .optional _, .null => return
  | .optional t, _ => checkValue env t v
  | _, .null => bad
  | .list t, .list xs => xs.forM (checkValue env t)
  | .list t, _ => checkValue env t v
  | .scalar .int, .float _ | .scalar .nat, .float _ =>
    throw s!"a number with a fraction or an exponent is not a value of type \"{inputRef env.inputs ty}\""
  | .scalar _, .enum _ | .scalar _, .list _ | .scalar _, .obj _ => bad
  | .scalar _, _ => discard <| (coerce env.inputs ty (v.toJson .null) : Except String Json)
  | .named n, _ =>
    if let some cs := casesOf env.inputs n then
      match v with
      | .enum c => unless cs.contains c do bad
      | _ => bad
    else if let some fs := fieldsOf env.inputs n then
      let .obj kvs := v | bad
      if let some k := firstDup (kvs.map (·.1)) then throw s!"field \"{k}\" is given twice"
      for (k, v) in kvs do
        let some f := fs.find? (·.name == k) | throw s!"\"{inputName n}\" has no field \"{k}\""
        checkValue env f.ty v
      for f in fs do
        unless f.ty matches .optional _ || kvs.any (·.1 == f.name) do
          throw s!"field \"{f.name}\" of \"{inputName n}\" is required"
    else throw s!"{n} cannot be used in an argument"

/-- The arguments given to `what` are the ones it takes (§5.4). -/
def checkArgs (env : Env) (what : String) (defs : List Field) (args : List (String × Value)) :
    Check Unit := do
  if let some a := firstDup (args.map (·.1)) then throw s!"Argument \"{a}\" of {what} is given twice."
  for (a, v) in args do
    let some d := defs.find? (·.name == a) | throw s!"Unknown argument \"{a}\" on {what}."
    let noted ← get
    match (checkValue env d.ty v).run noted with
    | .ok (_, s) => set s
    | .error e => throw s!"Argument \"{a}\" of {what}: {e}."
  for d in defs do
    unless d.ty matches .optional _ || args.any (·.1 == d.name) do
      throw s!"{what} argument \"{d.name}\" of type \"{inputRef env.inputs d.ty}\" is required, but it was not provided."

/-- `@skip` and `@include` are the directives there are, and they stand on
    fields and fragments (§5.7). A server that passed over one it does
    not know would run what the client meant to leave out. -/
def checkDirectives (env : Env) (onSelection : Bool) (ds : List Directive) : Check Unit := do
  for d in ds do
    unless d.name == "skip" || d.name == "include" do throw s!"Unknown directive \"@{d.name}\"."
    unless onSelection do throw s!"Directive \"@{d.name}\" may only be on a field or a fragment."
    checkArgs env s!"directive \"@{d.name}\"" [⟨"if", .scalar .bool⟩] d.args
  if let some n := firstDup (ds.map (·.name)) then throw s!"Directive \"@{n}\" is given twice."

/-- A fragment on `cond` can apply where the type is `parent` (§5.5). -/
private def checkCond (env : Env) (parent cond : String) : Except String Unit := do
  let ts := env.possible cond
  if ts.isEmpty then throw s!"A fragment cannot be on \"{cond}\": it is not an object or a union of the schema."
  unless ts.any (env.possible parent).contains do
    throw s!"A fragment on \"{cond}\" can never apply to \"{parent}\"."

/-- Check a selection of an object or union. Fragments are checked where
    they are defined, so a spread is only looked up. -/
partial def checkSelection (env : Env) (parent : String) (sel : List Selection) : Check Unit := do
  for s in sel do
    match s with
    | .field _ name args ds sub =>
      checkDirectives env true ds
      let what := s!"Field \"{parent}.{name}\""
      let d : FieldDef ← if name == "__typename" then pure { name, ty := .scalar .string } else
        match (env.objs.lookup parent).bind (·.find? (·.name == name)) with
        | some d => pure d
        | none => throw s!"Cannot query field \"{name}\" on type \"{parent}\"."
      checkArgs env what d.args args
      match env.composite d.ty with
      | none => unless sub.isEmpty do throw s!"{what} must not have a selection."
      | some t =>
        if sub.isEmpty then throw s!"{what} must have a selection of subfields."
        checkSelection env t sub
    | .spread n ds =>
      checkDirectives env true ds
      let some f := env.frags.find? (·.name == n) | throw s!"Unknown fragment \"{n}\"."
      checkCond env parent f.typeCond
    | .inline cond ds sub =>
      checkDirectives env true ds
      if let some c := cond then checkCond env parent c
      checkSelection env (cond.getD parent) sub

/-! ## Limits -/

/-- How many selections a document may have once its fragments are expanded. -/
def maxSelections : Nat := 10000

/-- How many operations and fragments a document may have, and how many
    variables an operation. -/
def maxDefinitions : Nat := 1000

/-- Refuse a fragment that spreads itself (§5.5.2.2), directly or through
    others, and a query that fragments make too large: ten short ones that
    each spread the next one ten times ask for 10^10 fields. What comes
    after expands fragments without looking again. The state counts the
    selections of the whole document. Gives the fragments used. -/
partial def checkFragments (frags : List Fragment) (sel : List Selection) :
    StateT (Nat × Std.HashSet String) (Except String) Unit :=
  go [] 0 sel
where
  go (path : List String) (depth : Nat) (sel : List Selection) :
      StateT (Nat × Std.HashSet String) (Except String) Unit := do
    if depth > maxDepth then throw s!"The query is nested deeper than {maxDepth} levels."
    for s in sel do
      modify fun (n, used) => (n + 1, used)
      if (← get).1 > maxSelections then
        throw s!"The query selects more than {maxSelections} fields."
      match s with
      | .field _ _ _ _ sub | .inline _ _ sub => go path (depth + 1) sub
      | .spread n _ =>
        if path.contains n then throw s!"Cannot spread fragment \"{n}\" within itself."
        let some f := frags.find? (·.name == n) | throw s!"Unknown fragment \"{n}\"."
        modify fun (c, used) => (c, used.insert n)
        go (n :: path) (depth + 1) f.sel

/-! ## Field collection (§6.3.2) -/

/-- A field after fragments are expanded: its response key and the
    selections merged from every place it was asked for. -/
structure CField where
  key  : String
  name : String
  /-- In order of name (`sortedArgs`). -/
  args : List (String × Value)
  sel  : List Selection

/-- The fields so far, and where each key is. -/
private structure Fields where
  out   : Array CField := #[]
  index : Std.HashMap String Nat := {}

/-- Add a field, or merge it with the one that has its key. Two fields can
    share a key only if they ask for the same thing (§5.3.2). -/
private def Fields.add (s : Fields) (f : CField) : Except String Fields := do
  match s.index[f.key]? with
  | none => return { out := s.out.push f, index := s.index.insert f.key s.out.size }
  | some i =>
    if let some g := s.out[i]? then
      unless g.name == f.name && g.args == f.args do
        throw s!"Fields \"{f.key}\" conflict: they ask for different things. Use different aliases."
    return { s with out := s.out.modify i fun g => { g with sel := g.sel ++ f.sel } }

/-- The fields `sel` asks of an object that goes by `types`. `keep` says
    whether directives leave a part in. -/
partial def collect (frags : List Fragment) (keep : List Directive → Bool) (types : List String)
    (sel : List Selection) : Except String (List CField) := do
  return (← go {} sel).out.toList
where
  go (acc : Fields) (sel : List Selection) : Except String Fields := do
    let mut acc := acc
    for s in sel do
      match s with
      | .field alias name args ds sub =>
        if keep ds then acc ← acc.add { key := alias.getD name, name, args := sortedArgs args, sel := sub }
      | .spread n ds =>
        let some f := frags.find? (·.name == n) | throw s!"Unknown fragment \"{n}\"."
        if keep ds && types.contains f.typeCond then acc ← go acc f.sel
      | .inline cond ds sub =>
        if keep ds && cond.all types.contains then acc ← go acc sub
    return acc

/-- No two fields of an answer want the same key, with every directive
    left out of account. The state bounds the work: a selection on a union
    is looked at once for each case. -/
partial def checkMerge (env : Env) (parent : String) (sel : List Selection) :
    StateT Nat (Except String) Unit := do
  for t in env.possible parent do
    for f in ← (collect env.frags (fun _ => true) (env.names t) sel : Except String _) do
      modify (· + 1)
      if (← get) > 10 * maxSelections then throw "The query is too large."
      let d := (env.objs.lookup t).bind (·.find? (·.name == f.name))
      if let some c := d.bind (env.composite ·.ty) then checkMerge env c f.sel

/-! ## Variables (§5.8) -/

/-- The input type `t` names, if there is one. -/
def Env.inputTy (env : Env) (t : TypeRef) : Option Ty :=
  match t with
  | .nonNull t => bare t
  | t => (bare t).map .optional
where
  bare : TypeRef → Option Ty
    | .named "Int" => some (.scalar .int)
    | .named "Float" => some (.scalar .float)
    | .named "String" | .named "ID" => some (.scalar .string)
    | .named "Boolean" => some (.scalar .bool)
    | .named n => env.inputs.findSome? fun
      | .record m _ => if inputName m == n then some (.named m) else none
      | .enum m _ => if m == n then some (.named m) else none
      | .union .. => none
    | .list t => (match t with
      | .nonNull t => bare t
      | t => (bare t).map .optional).map .list
    | .nonNull t => bare t

/-- A variable of type `v` can stand where `want` is wanted. -/
private def fits : TypeRef → TypeRef → Bool
  | .nonNull v, .nonNull w => fits v w
  | _, .nonNull _ => false
  | .nonNull v, w => fits v w
  | .list v, .list w => fits v w
  | .named v, .named w => v == w
  | _, _ => false

private def checkVariables (env : Env) (vars : List VarDef) (used : List Usage) : Except String Unit := do
  if vars.length > maxDefinitions then throw s!"An operation may have {maxDefinitions} variables."
  if let some n := firstDup (vars.map (·.name)) then throw s!"Variable \"${n}\" is defined twice."
  for v in vars do
    let some ty := env.inputTy v.type | throw s!"Variable \"${v.name}\": \"{v.type}\" is not an input type."
    if let some d := v.default then
      match (checkValue env ty d).run #[] with
      | .ok _ => pure ()
      | .error e => throw s!"The default of variable \"${v.name}\": {e}."
    unless used.any (·.name == v.name) do throw s!"Variable \"${v.name}\" is never used."
  for u in used do
    let some v := vars.find? (·.name == u.name) | throw s!"Variable \"${u.name}\" is not defined."
    -- a default that is not null makes up for a nullable variable
    let fine : Bool := match u.type, v.type, v.default with
      | .nonNull _, .nonNull _, _ => fits v.type u.type
      | .nonNull w, t, some d => d != .null && fits t w
      | w, t, _ => fits t w
    unless fine do
      throw s!"Variable \"${u.name}\" of type \"{v.type}\" is used where \"{u.type}\" is expected."

/-! ## The whole document -/

def rootName : OpKind → String
  | .query => "Query" | .mutation => "Mutation" | .subscription => "Subscription"

/-- Check every operation and fragment. Gives each operation with the
    variables it uses, those in its fragments included. -/
def validate (env : Env) (doc : Document) : Except String (List (Operation × List Usage)) := do
  if doc.ops.length + doc.frags.length > maxDefinitions then
    throw s!"A document may have {maxDefinitions} operations and fragments."
  if let some n := firstDup (doc.ops.filterMap (·.name)) then
    throw s!"There can be only one operation named \"{n}\"."
  if doc.ops.length > 1 && doc.ops.any (·.name.isNone) then
    throw "An operation without a name must be the only operation."
  if let some n := firstDup (doc.frags.map (·.name)) then
    throw s!"There can be only one fragment named \"{n}\"."
  let mut size := 0
  let mut merges := 0
  let mut usedAnywhere : Std.HashSet String := {}
  let mut fragsOf := []
  for op in doc.ops do
    let (_, (n, used)) ← (checkFragments doc.frags op.sel).run (size, {})
    size := n
    usedAnywhere := usedAnywhere.insertMany used.toList
    fragsOf := fragsOf ++ [used]
  for f in doc.frags do
    unless usedAnywhere.contains f.name do throw s!"Fragment \"{f.name}\" is never used."
  let inFrag ← doc.frags.mapM fun f => do
    if (env.possible f.typeCond).isEmpty then
      throw s!"Fragment \"{f.name}\" cannot be on \"{f.typeCond}\": it is not an object or a union of the schema."
    let check : Check Unit := do
      checkDirectives env false f.directives
      checkSelection env f.typeCond f.sel
    let (_, us) ← check.run #[]
    return (f.name, us.toList)
  let mut out := []
  for (op, used) in doc.ops.zip fragsOf do
    let root := rootName op.kind
    if (env.possible root).isEmpty then
      throw s!"The schema has no {root.map Char.toLower}s."
    let check : Check Unit := do
      checkDirectives env false op.directives
      for v in op.vars do checkDirectives env false v.directives
      checkSelection env root op.sel
    let (_, us) ← check.run #[]
    let us := us.toList ++ (inFrag.filter fun f => used.contains f.1).flatMap (·.2)
    checkVariables env op.vars us
    let (_, n) ← (checkMerge env root op.sel).run merges
    merges := n
    -- one stream per operation (§5.2.3.1), whatever @skip says
    if op.kind == .subscription then
      match ← collect doc.frags (fun _ => true) [root] op.sel with
      | [f] => if f.name.startsWith "__" then throw s!"A subscription cannot select {f.name}."
      | _ => throw "A subscription must select one field."
    out := out ++ [(op, us)]
  return out

/-- The variables' values as their types want them, with defaults filled
    in (§6.1.2). One that was left out and has no default stays out. -/
def coerceVariables (env : Env) (op : Operation) (usages : List Usage) (vars : Json) : Except String Json := do
  let given ← match vars with
    | .obj _ => pure vars
    | .null => pure (Json.mkObj [])
    | _ => throw "The variables are not an object."
  let mut out := []
  for v in op.vars do
    let some ty := env.inputTy v.type | throw s!"\"{v.type}\" is not an input type."
    match given.getObjVal? v.name, v.default with
    | .ok j, _ => match coerce env.inputs ty j with
      | .ok j => out := (v.name, j) :: out
      | .error e => throw s!"Variable \"${v.name}\": {e}."
    | .error _, some d => out := (v.name, ← coerce env.inputs ty (d.toJson .null)) :: out
    | .error _, none =>
      if v.type matches .nonNull _ then
        throw s!"Variable \"${v.name}\" of required type \"{v.type}\" was not provided."
  let vars := Json.mkObj out
  -- a variable with a default can still be given as null
  for u in usages do
    if u.type matches .nonNull _ && ((vars.getObjVal? u.name).toOption.getD .null).isNull then
      throw s!"Variable \"${u.name}\" is null where \"{u.type}\" is expected."
  return vars

end LeanTea.GraphQL
