module

public import Lean.Data.Json

public section

/-! # GraphQL documents

The executable part of the GraphQL language (October 2021 spec, §2):
operations, selections, fragments, variables and directives. Type system
definitions (SDL) are not parsed; the schema comes from Lean types
(`LeanTea.Schema`). -/

namespace LeanTea.GraphQL

/-- An input value as written in a document. Numbers keep their exact
    text as a JSON number. -/
inductive Value where
  | var (name : String)
  | int (n : Int)
  /-- Written with a fraction or an exponent. `2.0` is not an `Int`
      (§3.5.1), so the two are kept apart. -/
  | float (n : Lean.JsonNumber)
  | str (s : String)
  | bool (b : Bool)
  | null
  | enum (name : String)
  | list (items : List Value)
  | obj (fields : List (String × Value))
  deriving Inhabited, Repr, BEq

/-- A type as a document or a schema refers to it: `[Int!]!`. -/
inductive TypeRef where
  | named (name : String)
  | list (t : TypeRef)
  | nonNull (t : TypeRef)
  deriving Inhabited, Repr, BEq

protected def TypeRef.toString : TypeRef → String
  | .named n => n
  | .list t => "[" ++ t.toString ++ "]"
  | .nonNull t => t.toString ++ "!"

instance : ToString TypeRef := ⟨TypeRef.toString⟩

/-- The value with the fields of its objects in order of name. How they are
    written means nothing (§2.9.8), so values are compared like this. -/
partial def Value.sorted : Value → Value
  | .list xs => .list (xs.map Value.sorted)
  | .obj fs => .obj ((fs.map fun (k, v) => (k, v.sorted)).mergeSort fun a b => a.1 ≤ b.1)
  | v => v

/-- Arguments in order of name, for comparing: they are unordered (§2.6). -/
def sortedArgs (args : List (String × Value)) : List (String × Value) :=
  (args.map fun (k, v) => (k, v.sorted)).mergeSort fun a b => a.1 ≤ b.1

structure Directive where
  name : String
  args : List (String × Value) := []
  deriving Inhabited, Repr, BEq

inductive Selection where
  | field (alias : Option String) (name : String) (args : List (String × Value))
      (directives : List Directive) (sel : List Selection)
  | spread (name : String) (directives : List Directive)
  | inline (typeCond : Option String) (directives : List Directive) (sel : List Selection)
  deriving Inhabited, Repr, BEq

inductive OpKind where
  | query | mutation | subscription
  deriving Inhabited, Repr, BEq, DecidableEq

/-- A variable definition: `$id: Int! = 1`. -/
structure VarDef where
  name : String
  type : TypeRef
  default : Option Value := none
  directives : List Directive := []
  deriving Inhabited, Repr, BEq

structure Operation where
  kind : OpKind
  name : Option String := none
  vars : List VarDef := []
  directives : List Directive := []
  sel  : List Selection
  deriving Inhabited, Repr, BEq

structure Fragment where
  name : String
  typeCond : String
  directives : List Directive := []
  sel : List Selection
  deriving Inhabited, Repr, BEq

structure Document where
  ops   : List Operation
  frags : List Fragment
  deriving Inhabited, Repr, BEq

end LeanTea.GraphQL
