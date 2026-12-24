module

public import LeanTea.GraphQL.Ast
public import LeanTea.Schema

public section

/-! # The operations a GraphQL server offers

The root fields are Lean functions. Each takes its arguments as one JSON
object and gives its result as JSON (`ToJson`). -/

namespace LeanTea.GraphQL

open Lean (Json)
open LeanTea.Schema (Ty Decl Field)

/-- A field of `Query` or `Mutation`. -/
structure RootField where
  name  : String
  args  : List Field := []
  /-- The declarations the arguments refer to. -/
  argDecls : List Decl := []
  ty    : Ty
  /-- The declarations `ty` refers to (`Schema.decls`). -/
  decls : List Decl := []
  /-- Takes the arguments as one object, already checked against `args`.
      It refuses bad ones here, before any field of the request runs; an
      error while running is one the `IO` action throws. -/
  run   : Json → Except String (IO Json)

namespace RootField

/-- A field whose arguments are the fields of the structure `α`:

    ```lean
    structure UserArgs where id : Nat deriving FromJson, Schema
    RootField.typed "user" fun (a : UserArgs) => findUser a.id
    ```
    The arguments are checked against `α`'s fields and decoded with
    `FromJson` before the call. -/
def typed [Lean.FromJson α] [Schema α] [Lean.ToJson β] [Schema β]
    (name : String) (f : α → IO β) : RootField where
  name
  args := match Schema.decls α with
    | .record _ fs :: _ => fs
    | _ => []
  argDecls := (Schema.decls α).drop 1
  ty := Schema.ty β
  decls := Schema.decls β
  run j := do
    let a ← Lean.FromJson.fromJson? j
    return do return Lean.toJson (← f a)

/-- A field without arguments. -/
def const [Lean.ToJson β] [Schema β] (name : String) (act : IO β) : RootField where
  name
  ty := Schema.ty β
  decls := Schema.decls β
  run _ := return do return Lean.toJson (← act)

end RootField

/-- The operations a server offers. -/
structure Api where
  query    : List RootField
  mutation : List RootField := []
  /-- Whether `__schema` and `__type` may be asked. Turning it off hides the
      schema from tools and the curious; it does not protect any field. -/
  introspection : Bool := true

/-! ## Input types (§3.10)

GraphQL keeps the types of arguments apart from those of results. A
structure used in an argument is an `input` named `FilterInput` for
`Filter`, so that the same structure can also be a result. -/

/-- The name of the `input` for the structure `n`. -/
def inputName (n : String) : String := if n.endsWith "Input" then n else n ++ "Input"

private def isRecord (decls : List Decl) (n : String) : Bool :=
  decls.any fun | .record m _ => m == n | _ => false

/-- An argument's type as GraphQL writes it. -/
partial def inputRef (decls : List Decl) : Ty → TypeRef
  | .optional t => nullable t
  | t => .nonNull (nullable t)
where
  nullable : Ty → TypeRef
    | .scalar s => .named (Schema.GraphQL.scalar s)
    | .named n => .named (if isRecord decls n then inputName n else n)
    | .list t => .list (inputRef decls t)
    | .optional t => nullable t

namespace Api

def roots (api : Api) : List (String × List RootField) :=
  [("Query", api.query)] ++ if api.mutation.isEmpty then [] else [("Mutation", api.mutation)]

/-- The types of results. -/
def decls (api : Api) : List Decl :=
  Schema.uniqueDecls ((api.query ++ api.mutation).flatMap (·.decls))

/-- The types of arguments. -/
def argDecls (api : Api) : List Decl :=
  Schema.uniqueDecls ((api.query ++ api.mutation).flatMap (·.argDecls))

private def rootType (inputs : List Decl) (name : String) (fs : List RootField) : String :=
  let field (f : RootField) :=
    let args := if f.args.isEmpty then ""
      else "(" ++ ", ".intercalate (f.args.map fun a => s!"{a.name}: {inputRef inputs a.ty}") ++ ")"
    s!"  {f.name}{args}: {Schema.GraphQL.ty f.ty}\n"
  s!"type {name} \{\n{String.join (fs.map field)}}\n"

/-- The schema in SDL: the root types, every type they give, then the
    `input` types they take. An error when GraphQL cannot say it: two
    types of one name, say, or an inductive with arguments as an
    argument, since a union cannot be an input. Render it once at
    start-up to find out then. -/
def sdl (api : Api) : Except String String := do
  let args := api.argDecls
  let inputs := args.filterMap fun | .record n fs => some (n, fs) | _ => none
  let enums := args.filter fun | .enum .. => true | _ => false
  if let some n := args.findSome? fun | .union n _ => some n | _ => none then
    throw s!"{n} is a union, which GraphQL does not allow in an argument"
  let ds := Schema.uniqueDecls (api.decls ++ enums)
  let inputNames := inputs.map (inputName ·.1)
  Schema.GraphQL.check ds (["Query", "Mutation", "Subscription"] ++ inputNames)
  Schema.GraphQL.checkNames "input types" inputNames
    ["Query", "Mutation", "Subscription", "Int", "Float", "String", "Boolean", "ID"]
  for (n, fs) in inputs do
    if fs.isEmpty then throw s!"{n} has no fields, which GraphQL does not allow in an argument"
    Schema.GraphQL.checkNames s!"fields of {inputName n}" (fs.map (·.name))
  if api.query.isEmpty then throw "GraphQL needs at least one query field"
  for (root, fs) in api.roots do
    Schema.GraphQL.checkNames s!"fields of {root}" (fs.map (·.name))
    for f in fs do
      Schema.GraphQL.checkNames s!"arguments of {root}.{f.name}" (f.args.map (·.name))
  let input := fun (n, fs) =>
    let lines := fs.map fun (f : Field) => s!"  {f.name}: {inputRef args f.ty}\n"
    s!"input {inputName n} \{\n{String.join lines}}\n"
  return "\n".intercalate
    (api.roots.map (fun (n, fs) => rootType args n fs) ++ ds.map Schema.GraphQL.decl ++ inputs.map input)

end Api

end LeanTea.GraphQL
