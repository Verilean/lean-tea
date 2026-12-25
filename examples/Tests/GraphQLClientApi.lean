import LeanTea.GraphQL
import LeanTea.GraphQL.Op
import LeanTea.Schema.Deriving

/-! # The operations that the client tests use

Declared once, for the server and for the clients in Lean
(`Tests.GraphQLClientSpec`) and in the browser
(`Tests.GraphQLBrowserSpec`). -/

open Lean (Json ToJson FromJson)
open LeanTea LeanTea.GraphQL

namespace GraphQLClientSpec

inductive Color where
  | red | green
  deriving ToJson, FromJson, Schema, BEq, Repr

/-- Cases whose fields share a name but not a type, one without a field,
    and two whose arguments have no names. -/
inductive Shape where
  | circle (size : Float) (color : Color)
  | label (size : String)
  | empty
  | side : Nat → Shape
  | rect : Nat → Nat → Shape
  deriving ToJson, FromJson, Schema, BEq, Repr

structure Item where
  id : Nat
  «type» : String
  note : Option String
  shapes : List Shape
  best : Option Shape
  deriving ToJson, FromJson, Schema, BEq, Repr

structure Inside where
  field1 : Nat
  deriving ToJson, FromJson, Schema, BEq, Repr

/-- Arguments with and without names, where the names do not tell which. -/
inductive Args where
  | named (field1 : Nat)
  | two (field1 field2 : Nat)
  | record : Inside → Args
  | list : List Nat → Args
  | maybe : Option Nat → Args
  | mixed (a : Nat) : Nat → Args
  deriving ToJson, FromJson, Schema, BEq, Repr

structure Range where
  low : Nat
  high : Option Nat
  deriving ToJson, FromJson, Schema

structure FindArgs where
  range : Range
  colors : List Color
  text : Option String
  deriving ToJson, FromJson, Schema

structure IdArgs where
  id : Nat
  deriving ToJson, FromJson, Schema

/-! ## The operations, once -/

def items : Query NoArgs (List Item) := ⟨"items"⟩
def find : Query FindArgs String := ⟨"find"⟩
def item : Query IdArgs (Option Item) := ⟨"item"⟩
def add : Mutation IdArgs Item := ⟨"add"⟩
def added : Subscription IdArgs Item := ⟨"added"⟩
def ticks : Subscription NoArgs Nat := ⟨"ticks"⟩
def args : Query NoArgs (List Args) := ⟨"args"⟩
def nosuch : Query NoArgs Nat := ⟨"nosuch"⟩

def sample : List Item := [
  { id := 1, type := "a \"quoted\" one", note := none, best := some .empty,
    shapes := [.circle 1.5 .green, .label "big", .empty, .side 3, .rect 4 5] },
  { id := 2, type := "日本", note := some "n", best := none, shapes := [] }]

def sampleArgs : List Args :=
  [.named 7, .two 1 2, .record ⟨9⟩, .list [1, 2], .list [], .maybe none, .maybe (some 3), .mixed 4 5]

def new (id : Nat) : Item := { id, type := "new", note := none, best := some (.side id), shapes := [] }

def api (topic : Topic Item) : Api where
  query := [
    items.serve fun _ => pure sample,
    args.serve fun _ => pure sampleArgs,
    find.serve fun a => pure s!"{a.range.low}-{a.range.high} {repr a.colors} {a.text}",
    item.serve fun a => do
      if a.id == 13 then throw (.userError "unlucky")
      return sample.find? (·.id == a.id)]
  mutation := [add.serve fun a => do topic.publish (new a.id); return new a.id]
  subscription := [
    added.serve fun _ => topic.subscribe,
    ticks.serve fun _ => Source.ofList [1, 2, 3]]

end GraphQLClientSpec
