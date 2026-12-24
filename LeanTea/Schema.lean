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

/-- A type that needs a declaration of its own. -/
inductive Decl where
  /-- A structure. -/
  | record (name : String) (fields : List Field)
  /-- An inductive whose constructors take no arguments. -/
  | enum (name : String) (cases : List String)
  /-- An inductive with arguments: one case per constructor. -/
  | union (name : String) (cases : List (String × List Field))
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

/-- The declarations, each once, in the order first met. -/
def uniqueDecls (ds : List Decl) : List Decl :=
  ds.foldl (fun acc d => if acc.any (·.name == d.name) then acc else acc ++ [d]) []

/-- Every declaration `α` needs. -/
def declsOf (α : Type) [Schema α] : List Decl := uniqueDecls (Schema.decls α)

private def capitalize (s : String) : String :=
  match s.toList with
  | c :: cs => String.ofList (c.toUpper :: cs)
  | [] => s

/-- The name a union case's own type gets: `Shape` and `circle` give
    `ShapeCircle`. -/
def caseTypeName (union case_ : String) : String := union ++ capitalize case_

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

private def fields (fs : List Field) : String :=
  String.join (fs.map fun f => s!"  {f.name}: {ty f.ty}\n")

def decl : Decl → String
  | .record n fs => s!"type {n} \{\n{fields fs}}\n"
  | .enum n cs => s!"enum {n} \{\n{String.join (cs.map (s!"  {·}\n"))}}\n"
  | .union n cs =>
    let types := cs.map fun (c, fs) =>
      let body := if fs.isEmpty then "  _: Boolean\n" else fields fs
      s!"type {caseTypeName n c} \{\n{body}}\n"
    String.intercalate "\n" types ++ "\n" ++
      s!"union {n} = {" | ".intercalate (cs.map (caseTypeName n ·.1))}\n"

/-- The SDL for `α` and every type it refers to. -/
def sdl (α : Type) [Schema α] : String :=
  "\n".intercalate ((declsOf α).map decl)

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
    beside their enum; the first is the default and must be 0. -/
def decl : Decl → Except String String
  | .record n fs => return s!"message {n} \{\n{← fields fs}}\n"
  | .enum n cs =>
    let up := fun (s : String) => s.toUpper
    let vals := (cs.zipIdx).map fun (c, i) => s!"  {up n}_{up c} = {i};\n"
    return s!"enum {n} \{\n{String.join vals}}\n"
  | .union n cs => do
    let mut msgs := ""
    let mut alts := ""
    for ((c, fs), i) in cs.zipIdx 1 do
      msgs := msgs ++ s!"message {caseTypeName n c} \{\n{← fields fs}}\n\n"
      alts := alts ++ s!"    {caseTypeName n c} {c} = {i};\n"
    return msgs ++ s!"message {n} \{\n  oneof case \{\n{alts}  }\n}\n"

/-- The `.proto` file for `α` and every type it refers to. -/
def file (α : Type) [Schema α] (package : String) : Except String String := do
  let ds ← (declsOf α).mapM decl
  return s!"syntax = \"proto3\";\n\npackage {package};\n\n" ++ "\n".intercalate ds

end Proto

end LeanTea.Schema
