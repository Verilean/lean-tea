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
  | num (n : Lean.JsonNumber)
  | str (s : String)
  | bool (b : Bool)
  | null
  | enum (name : String)
  | list (items : List Value)
  | obj (fields : List (String × Value))
  deriving Inhabited, Repr, BEq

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

/-- A variable definition: `$id: Int! = 1`. The type is kept as written. -/
structure VarDef where
  name : String
  type : String
  default : Option Value := none
  deriving Inhabited, Repr, BEq

structure Operation where
  kind : OpKind
  name : Option String := none
  vars : List VarDef := []
  sel  : List Selection
  deriving Inhabited, Repr, BEq

structure Fragment where
  name : String
  typeCond : String
  sel : List Selection
  deriving Inhabited, Repr, BEq

structure Document where
  ops   : List Operation
  frags : List Fragment
  deriving Inhabited, Repr, BEq

end LeanTea.GraphQL
