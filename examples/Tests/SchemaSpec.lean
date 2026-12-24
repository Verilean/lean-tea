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
    (Schema.GraphQL.sdl User == userSdl),
  it "the same structure as proto3, numbered in declaration order"
    ((Schema.Proto.file User "test").toOption == some userProto),
  it "a union with arguments becomes one type per case"
    (Schema.GraphQL.sdl Shape == shapeSdl),
  it "and a oneof in proto3"
    ((Schema.Proto.file Shape "test").toOption == some shapeProto),
  it "each type is declared once"
    ((Schema.declsOf User).length == 3),
  it "a list of lists is refused by proto3, with the field named"
    (match Schema.Proto.file Nested "test" with
     | .error e => (e.splitOn "grid").length > 1
     | .ok _ => false),
  it "and is fine in GraphQL" (Schema.GraphQL.sdl Nested == "type Nested {\n  grid: [[Int!]!]!\n}\n")
]

end SchemaSpec

def main : IO UInt32 := lspecIO SchemaSpec.spec
