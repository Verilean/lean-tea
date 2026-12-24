import LeanTea.Protobuf.Deriving
import LeanTea.LSpec

/-! # `deriving Protobuf`: the proto3 binary format

The golden bytes are `protoc --encode` output for the same values and the
`.proto` that `Schema.Proto.file` renders. `protobuf_spec DIR` writes that
`.proto` and the messages to DIR, to check them against `protoc` again. -/

open LeanTea LeanTea.LSpec

namespace ProtobufSpec

inductive Role where
  | admin | member
  deriving BEq, Repr, Schema, Protobuf

structure Address where
  city : String
  zip  : Option String
  deriving BEq, Repr, Schema, Protobuf

inductive Shape where
  | circle (radius : Float)
  | rect (width height : Float)
  | dot
  deriving BEq, Repr, Schema, Protobuf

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
  counts  : List Nat
  shapes  : List Shape
  nick    : Option Nat
  roles   : List Role
  deriving BEq, Repr, Schema, Protobuf

structure Basic where
  n : Nat
  deriving Schema, Protobuf, BEq

/-- `User` as an older program knows it. -/
structure OldUser where
  id   : Nat
  name : String
  deriving BEq, Repr, Schema, Protobuf

structure Employee extends Address where
  salary : Nat
  deriving BEq, Repr, Schema, Protobuf

def full : User :=
  { id := 300, name := "é😀", email := some "", role := .member, home := { city := "x", zip := none }
    tags := ["a", "", "b"], scores := #[1.5, -0.0], balance := -3, active := true
    counts := [0, 1, 18446744073709551615], shapes := [.circle 2, .dot, .rect 0 1], nick := some 0
    roles := [.member, .admin] }

def empty : User :=
  { id := 0, name := "", email := none, role := .admin, home := { city := "", zip := none }, tags := []
    scores := #[], balance := 0, active := false, counts := [], shapes := [], nick := none, roles := [] }

def hex (b : ByteArray) : String :=
  String.join (b.toList.map fun x =>
    let d (n : Nat) := ((Nat.toDigits 16 n).headD '0').toString
    d (x.toNat / 16) ++ d (x.toNat % 16))

def fullHex : String := "08ac021206c3a9f09f98801a0020012a030a017832016132003201623a10000000000000f83f000000000000008040054801520c0001ffffffffffffffffff015a0b0a090900000000000000405a021a005a0b120911000000000000f03f60006a020100"

def bytes (l : List UInt8) : ByteArray := ⟨l.toArray⟩

def roundTrip [Protobuf.Message α] [BEq α] (a : α) : Bool :=
  match Protobuf.encode a >>= Protobuf.decode with
  | .ok b => a == b
  | .error _ => false

def decodes [Protobuf.Message α] [BEq α] (l : List UInt8) (a : α) : Bool :=
  match Protobuf.decode (bytes l) with
  | .ok b => a == b
  | .error _ => false

def refused (r : Except String α) (why : String) : Bool :=
  match r with
  | .error e => (e.splitOn why).length > 1
  | .ok _ => false

/-- error: deriving Protobuf: ProtobufSpec.Proof has a field that is a proof; write its instance by hand -/
#guard_msgs in
structure Proof where
  n : Nat
  h : n = n
  deriving Protobuf

def spec : LSpec := group "Protobuf" [
  it "a message with every kind of field is what protoc writes"
    ((Protobuf.encode full).toOption.map hex == some fullHex) (((Protobuf.encode full).toOption.map hex).getD "failed"),
  it "and reads back" (roundTrip full),
  it "default values are left out, but a message field is written" ((Protobuf.encode empty).toOption.map hex == some "2a00"),
  it "and read back from nothing at all" (roundTrip empty && decodes [] empty),
  it "some 0 is not none" (roundTrip { empty with nick := some 0 } && roundTrip { empty with email := some "" }),
  it "integers at their limits"
    ([(0 : Int), -1, 1, 9223372036854775807, -9223372036854775808].all fun i => roundTrip { empty with balance := i }),
  it "an integer past them is an error, not a wrapped number"
    (refused (Protobuf.encode { empty with id := 2 ^ 64 }) "64 bits" &&
      refused (Protobuf.encode { empty with balance := 2 ^ 63 }) "64 bits" &&
      refused (Protobuf.encode { empty with balance := -(2 ^ 63) - 1 }) "64 bits" &&
      refused (Protobuf.encode { empty with counts := [2 ^ 64] }) "64 bits"),
  it "every case of a oneof" ([Shape.circle 0, .rect 1 2, .dot].all roundTrip),
  it "a structure with the fields of the one it extends"
    (roundTrip ({ city := "x", zip := some "1", salary := 5 } : Employee)),
  it "an older reader skips the fields it does not know"
    (match Protobuf.encode full >>= Protobuf.decode (α := OldUser) with
     | .ok u => u == { id := 300, name := "é😀" }
     | .error _ => false),
  it "an unknown group is skipped, with whatever is in it"
    ([[0x08, 1, 0x13, 0x18, 7, 0x14], [0x08, 1, 0x13, 0x1b, 0x20, 9, 0x1c, 0x14], [0x13, 0x14, 0x08, 1],
      [0x13, 0x08, 9, 0x14, 0x08, 1], [0x08, 1, 0x13, 0x0a, 1, 0x14, 0x11, 1, 2, 3, 4, 5, 6, 7, 8, 0x1d, 1, 2, 3, 4, 0x14],
      List.replicate 100 0x13 ++ List.replicate 100 0x14 ++ [0x08, 1]].all fun l => decodes l ({ n := 1 } : Basic)),
  it "a group that is not closed, closes as another, or nests too deep is an error"
    ([([0x08, 1, 0x13], "inside group 2"), ([0x13, 0x1b, 0x1c], "inside group 2"), ([0x13, 0x1c], "ends as 3"),
      ([0x13, 0x1b, 0x14, 0x1c], "ends as 2"), ([0x14], "not open"), ([0x13, 0x14, 0x14], "not open"),
      ([0x13, 0x08, 0x80], "inside a number"), ([0x13, 0x0a, 9, 0x14], "longer than its message"),
      ([0x13, 0x00, 1, 0x14], "not a field number"), ([0x0b, 0x0c], "another wire type"), ([0x16], "no wire type 6"),
      (List.replicate 101 0x13 ++ List.replicate 101 0x14, "nested deeper"),
      (List.replicate 1000000 0x13, "nested deeper")].all fun (l, why) =>
        refused (Protobuf.decode (α := Basic) (bytes l)) why),
  it "numbers of a list may come one by one or packed"
    (decodes [0x50, 1, 0x52, 2, 2, 3, 0x50, 4] { empty with counts := [1, 2, 3, 4] }),
  it "the last of a repeated plain field counts" (decodes [0x08, 1, 0x08, 2] ({ id := 2, name := "" } : OldUser)),
  it "a message that comes in parts is joined"
    (decodes [0x2a, 3, 0x0a, 1, 0x78, 0x2a, 3, 0x12, 1, 0x79] { empty with home := { city := "x", zip := some "y" } }),
  it "the last case of a oneof counts" (decodes [0x1a, 0, 0x0a, 0] (Shape.circle 0)),
  it "a oneof without a case is an error" (refused (Protobuf.decode (α := Shape) .empty) "no case"),
  it "an enum value we do not know is an error" (refused (Protobuf.decode (α := User) (bytes [0x20, 7])) "no value 7"),
  it "cut-off and malformed input is an error"
    ([[0x08], [0x08, 0x80], [0x12, 5, 0x61], [0x00, 1], [0x0b], [0x0a, 0], [0x12, 1, 0xff],
      [0x08] ++ List.replicate 10 0xff, [0x12] ++ List.replicate 9 0xff ++ [1], [0x39, 1, 2]].all fun l =>
        !(Protobuf.decode (α := User) (bytes l)).toBool),
  it "every cut of a real message is an error or a message, never a crash"
    (match Protobuf.encode full with
     | .ok b => (List.range b.size).all fun n =>
        match Protobuf.decode (α := User) (b.extract 0 n) with | .ok u => u != full | .error _ => true
     | .error _ => false)
]

end ProtobufSpec

open ProtobufSpec in
def main (args : List String) : IO UInt32 := do
  if let [dir] := args then
    let get {α : Type} (r : Except String α) : IO α := IO.ofExcept r
    IO.FS.writeFile s!"{dir}/user.proto" (← get (Schema.Proto.file User "test"))
    IO.FS.writeBinFile s!"{dir}/full.bin" (← get (Protobuf.encode full))
    return 0
  lspecIO spec
