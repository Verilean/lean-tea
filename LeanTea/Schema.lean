module

public section

/-! # LeanTea.Schema — one Lean type, many interface schemas

Write the type once and derive its description:

```lean
structure User where
  id    : Nat
  name  : String
  email : Option String
  deriving Schema
```

`Schema User` gives a language-neutral description (records, enums,
unions, `Option` as nullable, `List`/`Array` as lists, scalars). The
GraphQL SDL and the protobuf `.proto` text are both rendered from that one
description, so the two never disagree about a field.

Protobuf field numbers follow declaration order, starting at 1. Moving or
removing a field renumbers the ones after it, which breaks clients that
hold the old `.proto`; keep the rendered `.proto` in a test so such a
change fails there first.

A Lean name is not always a name in the other language (`«名前»`), and two
that differ in Lean may meet there (`ok` and `OK` as proto3 enum values,
two `User` types from different namespaces). Rendering checks the names it
is about to write and returns an error that says which one is wrong; it
never returns a schema that the other language's tools would refuse for
its names.

Recursive types and types with parameters are not derived yet. -/

namespace LeanTea.Schema

/-- The scalars every interface language has. -/
inductive Scalar where
  | bool | nat | int | float | string
  deriving DecidableEq, Repr, Inhabited

/-- How a value appears where it is used: in a field, a list or an argument. -/
inductive Ty where
  | scalar (s : Scalar)
  /-- May be absent (`Option`). -/
  | optional (t : Ty)
  | list (t : Ty)
  /-- A declared type, by name. -/
  | named (name : String)
  deriving DecidableEq, Repr, Inhabited

structure Field where
  name : String
  ty   : Ty
  deriving DecidableEq, Repr, Inhabited

/-- A constructor with its arguments. -/
structure Case where
  name   : String
  fields : List Field
  /-- Some argument has no name in Lean, and is `field1`, `field2`, … here.
      `ToJson` then writes all of them by position: a list, or for a single
      one the value alone. The names cannot tell, as an argument may well be
      called `field1`. -/
  positional : Bool := false
  deriving DecidableEq, Repr, Inhabited

/-- A type that needs a declaration of its own. -/
inductive Decl where
  /-- A structure. -/
  | record (name : String) (fields : List Field)
  /-- An inductive whose constructors take no arguments. -/
  | enum (name : String) (cases : List String)
  /-- An inductive with arguments: one case per constructor. -/
  | union (name : String) (cases : List Case)
  deriving DecidableEq, Repr, Inhabited

def Decl.name : Decl → String
  | .record n _ | .enum n _ | .union n _ => n

end Schema

/-- A type with a schema: how it appears in use, and the declarations it
    needs, its own first and then those of the types it refers to. -/
class Schema (α : Type) where
  ty    : Schema.Ty
  decls : List Schema.Decl := []

namespace Schema

instance : Schema Bool   := ⟨.scalar .bool, []⟩
instance : Schema Nat    := ⟨.scalar .nat, []⟩
instance : Schema Int    := ⟨.scalar .int, []⟩
instance : Schema Float  := ⟨.scalar .float, []⟩
instance : Schema String := ⟨.scalar .string, []⟩
instance [Schema α] : Schema (Option α) := ⟨.optional (Schema.ty α), Schema.decls α⟩
instance [Schema α] : Schema (List α)   := ⟨.list (Schema.ty α), Schema.decls α⟩
instance [Schema α] : Schema (Array α)  := ⟨.list (Schema.ty α), Schema.decls α⟩

/-- The declarations, each once, in the order first met. Two different
    ones with the same name both stay, for the renderers to refuse. -/
def uniqueDecls (ds : List Decl) : List Decl :=
  ds.foldl (fun acc d => if acc.contains d then acc else acc ++ [d]) []

/-- Every declaration `α` needs. -/
def declsOf (α : Type) [Schema α] : List Decl := uniqueDecls (Schema.decls α)

private def capitalize (s : String) : String :=
  match s.toList with
  | c :: cs => String.ofList (c.toUpper :: cs)
  | [] => s

/-- The name a union case's own type gets: `Shape` and `circle` give
    `ShapeCircle`. -/
def caseTypeName (union case_ : String) : String := union ++ capitalize case_

/-! ## Checks both renderers use -/

/-- `[_A-Za-z][_0-9A-Za-z]*`, a name in GraphQL and in proto3. -/
def isIdent (s : String) : Bool :=
  match s.toList with
  | c :: cs => (c.isAlpha || c == '_') && cs.all fun c => c.isAlphanum || c == '_'
  | [] => false

private def firstDup : List String → Option String
  | [] => none
  | x :: xs => if xs.contains x then some x else firstDup xs

/-- Every name is an identifier, not `reserved`, and there once. -/
def checkNames (what : String) (names : List String) (reserved : List String := []) :
    Except String Unit := do
  for n in names do
    unless isIdent n do throw s!"{what}: {repr n} is not a valid name (letters, digits and _ only)"
    if reserved.contains n then throw s!"{what}: \"{n}\" is reserved"
  if let some n := firstDup names then throw s!"{what}: \"{n}\" is there twice"

/-- The types a declaration declares: a union's cases have their own. -/
def Decl.typeNames : Decl → List String
  | .record n _ | .enum n _ => [n]
  | .union n cs => cs.map (caseTypeName n ·.name) ++ [n]

/-- The objects a declaration declares, with their fields. -/
def Decl.objects : Decl → List (String × List Field)
  | .record n fs => [(n, fs)]
  | .enum .. => []
  | .union n cs => cs.map fun c => (caseTypeName n c.name, c.fields)

private def checkNotEmpty : Decl → Except String Unit
  | .enum n [] | .union n [] => throw s!"{n} has no constructors, so no value to describe"
  | _ => pure ()

/-! ## GraphQL SDL -/

namespace GraphQL

def scalar : Scalar → String
  | .bool => "Boolean" | .nat | .int => "Int" | .float => "Float" | .string => "String"

/-- A type reference: non-null unless it is `optional`. -/
partial def ty : Ty → String
  | .optional t => nullable t
  | t => nullable t ++ "!"
where
  nullable : Ty → String
    | .scalar s => scalar s
    | .named n => n
    | .list t => "[" ++ ty t ++ "]"
    | .optional t => nullable t

/-- A GraphQL object needs a field, so one without any gets `_`, which is
    always null. -/
def objectFields (fs : List Field) : List Field :=
  if fs.isEmpty then [⟨"_", .optional (.scalar .bool)⟩] else fs

private def fields (fs : List Field) : String :=
  String.join ((objectFields fs).map fun f => s!"  {f.name}: {ty f.ty}\n")

def decl : Decl → String
  | .record n fs => s!"type {n} \{\n{fields fs}}\n"
  | .enum n cs => s!"enum {n} \{\n{String.join (cs.map (s!"  {·}\n"))}}\n"
  | .union n cs =>
    let types := cs.map fun c =>
      s!"type {caseTypeName n c.name} \{\n{fields c.fields}}\n"
    String.intercalate "\n" types ++ "\n" ++
      s!"union {n} = {" | ".intercalate (cs.map (caseTypeName n ·.name))}\n"

/-- Names of one kind in a GraphQL schema: valid, each there once, and not
    starting with `__`, which belongs to introspection (§2.1.9). Every
    name in a schema goes through this. -/
def checkNames (what : String) (names : List String) (reserved : List String := []) :
    Except String Unit := do
  Schema.checkNames s!"GraphQL {what}" names reserved
  if let some n := names.find? (·.startsWith "__") then
    throw s!"GraphQL {what}: \"{n}\" is reserved (names with __ belong to GraphQL)"

/-- The rules of the October 2021 spec (§3) that a Lean type can break.
    `taken` are type names used elsewhere in the schema. -/
def check (ds : List Decl) (taken : List String := []) : Except String Unit := do
  ds.forM checkNotEmpty
  checkNames "types" (ds.flatMap (·.typeNames)) (["Int", "Float", "String", "Boolean", "ID"] ++ taken)
  for d in ds do
    for (n, fs) in d.objects do
      checkNames s!"fields of {n}" (fs.map (·.name))
    if let .enum n cs := d then
      checkNames s!"values of {n}" cs ["true", "false", "null"]

/-- The SDL for `α` and every type it refers to, or why GraphQL cannot
    say it. -/
def sdl (α : Type) [Schema α] : Except String String := do
  let ds := declsOf α
  check ds
  return "\n".intercalate (ds.map decl)

end GraphQL

/-! ## Protocol Buffers (proto3) -/

namespace Proto

def scalar : Scalar → String
  | .bool => "bool" | .nat => "uint64" | .int => "sint64" | .float => "double"
  | .string => "string"

/-- The field line for `f` numbered `n`, or why proto3 cannot say it. -/
def field (f : Field) (n : Nat) : Except String String :=
  let line (label t : String) := pure s!"  {label}{t} {f.name} = {n};\n"
  match f.ty with
  | .scalar s => line "" (scalar s)
  | .named t => line "" t
  | .optional (.scalar s) => line "optional " (scalar s)
  | .optional (.named t) => line "optional " t
  | .list (.scalar s) => line "repeated " (scalar s)
  | .list (.named t) => line "repeated " t
  | _ => throw s!"field {f.name}: proto3 has no nested optional or list; wrap it in a message"

private def fields (fs : List Field) : Except String String := do
  let mut out := ""
  for (f, i) in fs.zipIdx 1 do
    out := out ++ (← field f i)
  return out

/-- Enum values are prefixed with the type name, as proto3 scopes them
    beside their enum. -/
def enumValue (enum case_ : String) : String := s!"{enum.toUpper}_{case_.toUpper}"

/-- The name `protoc` gives a field in JSON: `foo_bar` is `fooBar`. Two
    fields of a message may not share one. -/
private def jsonName (s : String) : String :=
  String.ofList (s.toList.foldl (fun (acc, up) c =>
    if c == '_' then (acc, true) else ((if up then c.toUpper else c) :: acc, false)) ([], false)).1.reverse

/-- An enum value without its prefix, as `protoc` compares them: words
    capitalized, `_` dropped. -/
private def pascalName (s : String) : String :=
  String.ofList (s.toList.foldl (fun (acc, up) c =>
    if c == '_' then (acc, true) else ((if up then c.toUpper else c.toLower) :: acc, false)) ([], true)).1.reverse

/-- Words that mean something else where a type name can stand. -/
private def reservedTypes : List String :=
  ["double", "float", "int32", "int64", "uint32", "uint64", "sint32", "sint64", "fixed32",
   "fixed64", "sfixed32", "sfixed64", "bool", "string", "bytes", "message", "enum", "option",
   "optional", "required", "repeated", "oneof", "map", "group", "reserved", "extend", "extensions"]

/-- What `protoc` refuses and a Lean type can cause. `taken` are names of
    services, which are in the same scope. -/
def check (ds : List Decl) (taken : List String := []) : Except String Unit := do
  ds.forM checkNotEmpty
  -- enum values are in the same scope as the types
  checkNames "proto3 types" (ds.flatMap (·.typeNames)) reservedTypes
  checkNames "proto3 types and enum values" <| taken ++ ds.flatMap fun d => d.typeNames ++ match d with
    | .enum n cs => cs.map (enumValue n)
    | _ => []
  let messageFields (n : String) (names : List String) : Except String Unit := do
    checkNames s!"proto3 fields of {n}" names
    if let some j := firstDup (names.map jsonName) then
      throw s!"proto3 fields of {n}: two have the JSON name \"{j}\""
  for d in ds do
    for (n, fs) in d.objects do messageFields n (fs.map (·.name))
    match d with
    | .union n cs =>
      messageFields n (cs.map (·.name))
      if cs.any (·.name == "case") then throw s!"proto3 fields of {n}: \"case\" is the name of the oneof"
    | .enum n cs =>
      if let some p := firstDup (cs.map pascalName) then
        throw s!"proto3 values of {n}: two are \"{p}\" once _ and case are ignored"
    | .record .. => pure ()

def decl : Decl → Except String String
  | .record n fs => return s!"message {n} \{\n{← fields fs}}\n"
  | .enum n cs =>
    -- the first is the default and must be 0
    let vals := cs.zipIdx.map fun (c, i) => s!"  {enumValue n c} = {i};\n"
    return s!"enum {n} \{\n{String.join vals}}\n"
  | .union n cs => do
    let mut msgs := ""
    let mut alts := ""
    for (c, i) in cs.zipIdx 1 do
      msgs := msgs ++ s!"message {caseTypeName n c.name} \{\n{← fields c.fields}}\n\n"
      alts := alts ++ s!"    {caseTypeName n c.name} {c.name} = {i};\n"
    return msgs ++ s!"message {n} \{\n  oneof case \{\n{alts}  }\n}\n"

/-- The `.proto` file with `decls`. `taken` are the names of services that
    will be put after them. -/
def render (package : String) (decls : List Decl) (taken : List String := []) : Except String String := do
  unless (package.splitOn ".").all isIdent do throw s!"{repr package} is not a package name"
  check decls taken
  let ds ← decls.mapM decl
  return s!"syntax = \"proto3\";\n\npackage {package};\n\n" ++ "\n".intercalate ds

/-- The `.proto` file for `α` and every type it refers to, or why proto3
    cannot say it. -/
def file (α : Type) [Schema α] (package : String) : Except String String :=
  render package (declsOf α)

end Proto

end LeanTea.Schema
