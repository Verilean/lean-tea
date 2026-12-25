module

public import LeanTea.GraphQL.Api

public section

/-! # Introspection (§4)

`__schema` and `__type` say what a server offers, which is how GraphQL
tools know what to complete and check.

Types refer to each other in circles, so the answer cannot be built and
then picked from, as a resolver's is. It is a `Val`, whose objects give a
field only when a query asks for it. -/

namespace LeanTea.GraphQL

open Lean (Json)
open LeanTea.Schema (Ty Decl Field)

/-- A field as the schema has it. -/
structure FieldDef where
  name : String
  args : List Field := []
  ty   : Ty

/-! ## The types of introspection itself (§4.2) -/

private def str : Ty := .scalar .string
private def bool : Ty := .scalar .bool
private def deprecated : List Field := [⟨"includeDeprecated", .optional bool⟩]

/-- The two fields of `Query` that every schema has. They are not listed in
    it. -/
def metaFields : List FieldDef := [
  { name := "__schema", ty := .named "__Schema" },
  { name := "__type", args := [⟨"name", str⟩], ty := .optional (.named "__Type") }]

def metaObjects : List (String × List FieldDef) := [
  ("__Schema", [
    { name := "description", ty := .optional str },
    { name := "types", ty := .list (.named "__Type") },
    { name := "queryType", ty := .named "__Type" },
    { name := "mutationType", ty := .optional (.named "__Type") },
    { name := "subscriptionType", ty := .optional (.named "__Type") },
    { name := "directives", ty := .list (.named "__Directive") }]),
  ("__Type", [
    { name := "kind", ty := .named "__TypeKind" },
    { name := "name", ty := .optional str },
    { name := "description", ty := .optional str },
    { name := "fields", args := deprecated, ty := .optional (.list (.named "__Field")) },
    { name := "interfaces", ty := .optional (.list (.named "__Type")) },
    { name := "possibleTypes", ty := .optional (.list (.named "__Type")) },
    { name := "enumValues", args := deprecated, ty := .optional (.list (.named "__EnumValue")) },
    { name := "inputFields", ty := .optional (.list (.named "__InputValue")) },
    { name := "ofType", ty := .optional (.named "__Type") },
    { name := "specifiedByURL", ty := .optional str }]),
  ("__Field", [
    { name := "name", ty := str },
    { name := "description", ty := .optional str },
    { name := "args", ty := .list (.named "__InputValue") },
    { name := "type", ty := .named "__Type" },
    { name := "isDeprecated", ty := bool },
    { name := "deprecationReason", ty := .optional str }]),
  ("__InputValue", [
    { name := "name", ty := str },
    { name := "description", ty := .optional str },
    { name := "type", ty := .named "__Type" },
    { name := "defaultValue", ty := .optional str }]),
  ("__EnumValue", [
    { name := "name", ty := str },
    { name := "description", ty := .optional str },
    { name := "isDeprecated", ty := bool },
    { name := "deprecationReason", ty := .optional str }]),
  ("__Directive", [
    { name := "name", ty := str },
    { name := "description", ty := .optional str },
    { name := "locations", ty := .list (.named "__DirectiveLocation") },
    { name := "args", ty := .list (.named "__InputValue") },
    { name := "isRepeatable", ty := bool }])]

def metaEnums : List (String × List String) := [
  ("__TypeKind", ["SCALAR", "OBJECT", "INTERFACE", "UNION", "ENUM", "INPUT_OBJECT", "LIST", "NON_NULL"]),
  ("__DirectiveLocation", ["QUERY", "MUTATION", "SUBSCRIPTION", "FIELD", "FRAGMENT_DEFINITION",
    "FRAGMENT_SPREAD", "INLINE_FRAGMENT", "VARIABLE_DEFINITION", "SCHEMA", "SCALAR", "OBJECT",
    "FIELD_DEFINITION", "ARGUMENT_DEFINITION", "INTERFACE", "UNION", "ENUM", "ENUM_VALUE",
    "INPUT_OBJECT", "INPUT_FIELD_DEFINITION"])]

/-! ## The schema as a list of named types -/

/-- What a named type is made of. -/
inductive Shape where
  | scalar
  | object (fields : List FieldDef)
  | union (cases : List String)
  | enum (values : List String)
  | input (fields : List Field)

/-- A result's type as GraphQL writes it. -/
def outputRef : Ty → TypeRef
  | .optional t => nullable t
  | t => .nonNull (nullable t)
where
  nullable : Ty → TypeRef
    | .scalar s => .named (Schema.GraphQL.scalar s)
    | .named n => .named n
    | .list (.optional t) => .list (nullable t)
    | .list t => .list (.nonNull (nullable t))
    | .optional t => nullable t

private def ofObjects (os : List (String × List Field)) : List (String × Shape) :=
  os.map fun (n, fs) => (n, .object ((Schema.GraphQL.objectFields fs).map fun f => { f with }))

/-- Every type of the schema by its name, those of introspection last. -/
def Api.types (api : Api) : List (String × Shape) :=
  let args := api.argDecls
  let results := api.decls.flatMap fun
    | .enum n cs => [(n, .enum cs)]
    | .record n fs => ofObjects [(n, fs)]
    | .union n cs =>
      ofObjects (cs.map fun c => (Schema.caseTypeName n c.name, c.fields)) ++
        [(n, .union (cs.map (Schema.caseTypeName n ·.name)))]
  let inputs := args.filterMap fun
    | .enum n cs => if results.any (·.1 == n) then none else some (n, .enum cs)
    | .record n fs => some (inputName n, .input fs)
    | .union .. => none
  api.roots.map (fun (n, fs) => (n, .object (fs.map fun f => { f with }))) ++ results ++ inputs ++
    ["Int", "Float", "String", "Boolean"].map (·, .scalar) ++
    metaObjects.map (fun (n, fs) => (n, .object fs)) ++ metaEnums.map fun (n, cs) => (n, .enum cs)

/-! ## Values -/

/-- A value whose objects are made field by field, as they are asked for. -/
inductive Val where
  | json (j : Json)
  | list (xs : List Val)
  | obj (type : String) (field : String → Val)

instance : Inhabited Val := ⟨.json .null⟩

private def text (s : String) : Val := .json (.str s)
private def null : Val := .json .null

section
variable (inputs : List Decl) (types : List (String × Shape))

private partial def typeVal (t : TypeRef) : Val :=
  let wrapper (kind : String) (of_ : TypeRef) := Val.obj "__Type" fun
    | "kind" => text kind
    | "ofType" => typeVal of_
    | _ => null
  let named (n : String) := typeVal (.named n)
  let inputValue (f : Field) (default : Val := null) := Val.obj "__InputValue" fun
    | "name" => text f.name
    | "type" => typeVal (inputRef inputs f.ty)
    | "defaultValue" => default
    | _ => null
  match t with
  | .nonNull t => wrapper "NON_NULL" t
  | .list t => wrapper "LIST" t
  | .named n => .obj "__Type" fun f =>
    match f, types.lookup n with
    | "name", _ => text n
    | "kind", some .scalar => text "SCALAR"
    | "kind", some (.object _) => text "OBJECT"
    | "kind", some (.union _) => text "UNION"
    | "kind", some (.enum _) => text "ENUM"
    | "kind", some (.input _) => text "INPUT_OBJECT"
    | "interfaces", some (.object _) => .list []
    | "fields", some (.object fs) => .list <| fs.map fun f => .obj "__Field" fun
      | "name" => text f.name
      -- `includeDeprecated` is the one argument with a default
      | "args" => .list (f.args.map fun a => inputValue a (if n.startsWith "__" then text "false" else null))
      | "type" => typeVal (outputRef f.ty)
      | "isDeprecated" => .json false
      | _ => null
    | "possibleTypes", some (.union cs) => .list (cs.map named)
    | "enumValues", some (.enum cs) => .list <| cs.map fun c => .obj "__EnumValue" fun
      | "name" => text c
      | "isDeprecated" => .json false
      | _ => null
    | "inputFields", some (.input fs) => .list (fs.map (inputValue ·))
    | _, _ => null

private def directive (name : String) : Val := .obj "__Directive" fun
  | "name" => text name
  | "locations" => .list (["FIELD", "FRAGMENT_SPREAD", "INLINE_FRAGMENT"].map text)
  | "args" => .list [.obj "__InputValue" fun
    | "name" => text "if"
    | "type" => typeVal inputs types (.nonNull (.named "Boolean"))
    | _ => null]
  | "isRepeatable" => .json false
  | _ => null

end

/-- `__schema`. -/
def Api.schemaVal (api : Api) : Val :=
  let types := api.types
  let named (n : String) := typeVal api.argDecls types (.named n)
  .obj "__Schema" fun
    | "types" => .list (types.map (named ·.1))
    | "queryType" => named "Query"
    | "mutationType" => if api.mutation.isEmpty then null else named "Mutation"
    | "subscriptionType" => if api.subscription.isEmpty then null else named "Subscription"
    | "directives" => .list (["skip", "include"].map (directive api.argDecls types))
    | _ => null

/-- `__type(name:)`; `null` for a name the schema does not have. -/
def Api.typeVal (api : Api) (name : String) : Val :=
  let types := api.types
  if types.any (·.1 == name) then GraphQL.typeVal api.argDecls types (.named name) else null

end LeanTea.GraphQL
