import LeanTea.Schema.Deriving
import LeanTea.LSpec

/-! # `deriving Schema` → GraphQL SDL and proto3

The rendered texts are golden: a change to a type, or to the renderers,
shows up here as a diff before it reaches a client. -/

open LeanTea LeanTea.LSpec

namespace SchemaSpec

inductive Role where
  | admin | member
  deriving Schema

structure Address where
  city : String
  zip  : Option String
  deriving Schema

structure User where
  id      : Nat
  name    : String
  email   : Option String
  role    : Role
  home    : Address
  tags    : List String
  scores  : Array Float
  balance : Int
  active  : Bool
  deriving Schema

inductive Shape where
  | circle (radius : Float)
  | rect (width height : Float)
  | dot
  deriving Schema

structure Nested where
  grid : List (List Nat)
  deriving Schema

/-! Lean types whose names do not carry over, or have nothing to say. -/

inductive EnumClash where
  | ok | OK
  deriving Schema

inductive SumClash where
  | foo (n : Nat)
  | Foo (s : String)
  deriving Schema

structure UnicodeField where
  «名前» : String
  deriving Schema

structure Quoted where
  «type» : String
  deriving Schema

structure Empty where
  deriving Schema

structure JsonClash where
  foo_bar : Nat
  fooBar  : Nat
  deriving Schema

inductive Answer where
  | yes | null
  deriving Schema

inductive ReservedEnum where
  | normal | __hidden
  deriving Schema

inductive ReservedCase where
  | __x (n : Nat)
  deriving Schema

structure __Type where
  n : Nat
  deriving Schema

structure ReservedField where
  __typename : String
  deriving Schema

namespace Other
structure Address where
  street : String
  deriving Schema
end Other

structure TwoAddresses where
  a : Address
  b : Other.Address
  deriving Schema

structure Employee extends Address where
  salary : Nat
  deriving Schema

/-- What an inductive without constructors would describe; `deriving`
    refuses one. -/
def noCase : List Schema.Decl := [.enum "NoCase" []]

/-- error: deriving Schema: SchemaSpec.NoCase has no constructors, so no value to describe -/
#guard_msgs in
inductive NoCase where
  deriving Schema

def refused (r : Except String α) (why : String) : Bool :=
  match r with
  | .error e => (e.splitOn why).length > 1
  | .ok _ => false

def userSdl : String := "type User {
  id: Int!
  name: String!
  email: String
  role: Role!
  home: Address!
  tags: [String!]!
  scores: [Float!]!
  balance: Int!
  active: Boolean!
}

enum Role {
  admin
  member
}

type Address {
  city: String!
  zip: String
}
"

def userProto : String := "syntax = \"proto3\";

package test;

message User {
  uint64 id = 1;
  string name = 2;
  optional string email = 3;
  Role role = 4;
  Address home = 5;
  repeated string tags = 6;
  repeated double scores = 7;
  sint64 balance = 8;
  bool active = 9;
}

enum Role {
  ROLE_ADMIN = 0;
  ROLE_MEMBER = 1;
}

message Address {
  string city = 1;
  optional string zip = 2;
}
"

def shapeSdl : String := "type ShapeCircle {
  radius: Float!
}

type ShapeRect {
  width: Float!
  height: Float!
}

type ShapeDot {
  _: Boolean
}

union Shape = ShapeCircle | ShapeRect | ShapeDot
"

def shapeProto : String := "syntax = \"proto3\";

package test;

message ShapeCircle {
  double radius = 1;
}

message ShapeRect {
  double width = 1;
  double height = 2;
}

message ShapeDot {
}

message Shape {
  oneof case {
    ShapeCircle circle = 1;
    ShapeRect rect = 2;
    ShapeDot dot = 3;
  }
}
"

def spec : LSpec := group "Schema" [
  it "a structure's SDL lists its fields, then the types they use"
    ((Schema.GraphQL.sdl User).toOption == some userSdl),
  it "the same structure as proto3, numbered in declaration order"
    ((Schema.Proto.file User "test").toOption == some userProto),
  it "a union with arguments becomes one type per case"
    ((Schema.GraphQL.sdl Shape).toOption == some shapeSdl),
  it "and a oneof in proto3"
    ((Schema.Proto.file Shape "test").toOption == some shapeProto),
  it "each type is declared once"
    ((Schema.declsOf User).length == 3),
  it "a list of lists is refused by proto3, with the field named"
    (match Schema.Proto.file Nested "test" with
     | .error e => (e.splitOn "grid").length > 1
     | .ok _ => false),
  it "and is fine in GraphQL" ((Schema.GraphQL.sdl Nested).toOption == some "type Nested {\n  grid: [[Int!]!]!\n}\n"),
  it "ok and OK are one proto3 enum value: refused; GraphQL tells them apart"
    (refused (Schema.Proto.file EnumClash "test") "ENUMCLASH_OK" &&
      (Schema.GraphQL.sdl EnumClash).toOption == some "enum EnumClash {\n  ok\n  OK\n}\n"),
  it "foo and Foo give a union two cases of one name: refused by both"
    (refused (Schema.GraphQL.sdl SumClash) "SumClashFoo" && refused (Schema.Proto.file SumClash "test") "SumClashFoo"),
  it "a name outside ASCII is refused by both"
    (refused (Schema.GraphQL.sdl UnicodeField) "not a valid name" &&
      refused (Schema.Proto.file UnicodeField "test") "not a valid name"),
  it "a quoted Lean keyword is a plain name"
    ((Schema.GraphQL.sdl Quoted).toOption == some "type Quoted {\n  type: String!\n}\n"),
  it "an empty structure gets a null field in GraphQL and is an empty message in proto3"
    ((Schema.GraphQL.sdl Empty).toOption == some "type Empty {\n  _: Boolean\n}\n" &&
      (Schema.Proto.file Empty "test").toOption == some "syntax = \"proto3\";\n\npackage test;\n\nmessage Empty {\n}\n"),
  it "an enum without values is refused by both"
    (refused (Schema.GraphQL.check noCase) "no constructors" && refused (Schema.Proto.check noCase) "no constructors"),
  it "fields that share a JSON name are refused by proto3"
    (refused (Schema.Proto.file JsonClash "test") "fooBar" && (Schema.GraphQL.sdl JsonClash).toOption.isSome),
  it "null is not a GraphQL enum value" (refused (Schema.GraphQL.sdl Answer) "reserved"),
  it "GraphQL keeps names with __ for itself: types, fields and enum values are refused"
    (refused (Schema.GraphQL.sdl ReservedEnum) "__hidden" && refused (Schema.GraphQL.sdl __Type) "__Type" &&
      refused (Schema.GraphQL.sdl ReservedField) "__typename"),
  it "but a name that only has __ inside is fine, and proto3 takes them all"
    ((Schema.GraphQL.sdl ReservedCase).toOption.isSome && (Schema.Proto.file ReservedEnum "test").toOption.isSome &&
      (Schema.Proto.file ReservedField "test").toOption.isSome),
  it "two types of one name from different namespaces are refused"
    (refused (Schema.GraphQL.sdl TwoAddresses) "\"Address\" is there twice" &&
      refused (Schema.Proto.file TwoAddresses "test") "\"Address\" is there twice"),
  it "a structure has the fields of the one it extends"
    ((Schema.GraphQL.sdl Employee).toOption == some "type Employee {\n  city: String!\n  zip: String\n  salary: Int!\n}\n"),
  it "a package name is checked" (refused (Schema.Proto.file User "a b") "package")
]

end SchemaSpec

def main : IO UInt32 := lspecIO SchemaSpec.spec
