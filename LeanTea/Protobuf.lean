module

public section

/-! # LeanTea.Protobuf — the proto3 binary format for Lean types

```lean
structure User where
  id   : Nat
  name : String
  deriving Schema, Protobuf

Protobuf.encode user          -- Except String ByteArray
Protobuf.decode (α := User) b -- Except String User
```

The bytes are those of the message `Schema.Proto.file` declares: fields
are numbered in declaration order, `Nat` is `uint64`, `Int` is `sint64`,
`Float` is `double`, and an inductive with arguments is a `oneof`.

* Encoding fails for a `Nat` or `Int` that does not fit 64 bits, rather
  than wrap around.
* Decoding ignores fields it does not know, as proto3 asks. An enum value
  or a `oneof` case it does not know is an error: the Lean type has no
  value for it.
* A field type is a scalar, an enum or a message, or an `Option`, `List`
  or `Array` of one. proto3 has nothing deeper, and there is no instance
  for it, so a `List (List Nat)` field does not compile. -/

namespace LeanTea.Protobuf

/-! ## Wire format -/

/-- A field's value as it is on the wire. -/
inductive Wire where
  | varint (n : UInt64)
  | i64 (n : UInt64)
  | len (b : ByteArray)
  | i32 (n : UInt32)
  /-- A group, which proto3 cannot declare but the wire format still has.
      No Lean type reads one, so its fields are not kept. -/
  | group
  deriving Inhabited

partial def putVarint (n : UInt64) (out : ByteArray) : ByteArray :=
  if n < 128 then out.push n.toUInt8
  else putVarint (n >>> 7) (out.push ((n &&& 127) ||| 128).toUInt8)

def putTag (field wireType : Nat) (out : ByteArray) : ByteArray :=
  putVarint (field * 8 + wireType).toUInt64 out

def putBytes (field : Nat) (b : ByteArray) (out : ByteArray) : ByteArray :=
  putVarint b.size.toUInt64 (putTag field 2 out) ++ b

def putFixed (bytes : Nat) (n : UInt64) (out : ByteArray) : ByteArray :=
  (List.range bytes).foldl (fun o i => o.push (n >>> (8 * i).toUInt64).toUInt8) out

/-- The varint at `pos` and the position after it. -/
def getVarint (b : ByteArray) (pos : Nat) : Except String (UInt64 × Nat) := do
  let mut n : UInt64 := 0
  for i in [0:10] do
    let some x := b[pos + i]? | throw "protobuf: the message ends inside a number"
    -- the tenth byte has room for one bit
    if i == 9 && x > 1 then throw "protobuf: a number longer than 64 bits"
    n := n ||| ((x &&& 127).toUInt64 <<< (7 * i).toUInt64)
    if x < 128 then return (n, pos + i + 1)
  throw "protobuf: a number longer than 64 bits"

def getFixed (bytes : Nat) (b : ByteArray) (pos : Nat) : Except String (UInt64 × Nat) := do
  if pos + bytes > b.size then throw "protobuf: the message ends inside a number"
  let n := (List.range bytes).foldl
    (fun (n : UInt64) i => n ||| (b[pos + i]!.toUInt64 <<< (8 * i).toUInt64)) 0
  return (n, pos + bytes)

/-- How deep groups may nest, as protoc has it. -/
def maxGroupDepth : Nat := 100

/-- The fields of a message, in the order they came. What is inside a
    group is checked and left out. -/
def getFields (b : ByteArray) : Except String (Array (Nat × Wire)) := do
  let mut out := #[]
  let mut pos := 0
  -- the field numbers of the groups that are open, innermost first
  let mut groups : List Nat := []
  let mut depth := 0
  while pos < b.size do
    let (tag, p) ← getVarint b pos
    let field := (tag >>> 3).toNat
    if field == 0 || field ≥ 2 ^ 29 then throw s!"protobuf: {field} is not a field number"
    let mut wire := Wire.group
    match tag &&& 7 with
    | 0 => let (n, p) ← getVarint b p; wire := .varint n; pos := p
    | 1 => let (n, p) ← getFixed 8 b p; wire := .i64 n; pos := p
    | 2 =>
      let (n, p) ← getVarint b p
      if n.toNat > b.size - p then throw "protobuf: a field is longer than its message"
      if groups.isEmpty then wire := .len (b.extract p (p + n.toNat))
      pos := p + n.toNat
    | 5 => let (n, p) ← getFixed 4 b p; wire := .i32 n.toUInt32; pos := p
    | 3 =>
      if depth == maxGroupDepth then throw s!"protobuf: groups nested deeper than {maxGroupDepth}"
      groups := field :: groups; depth := depth + 1; pos := p
    | 4 =>
      let open_ :: rest := groups | throw s!"protobuf: the end of group {field}, which is not open"
      if open_ != field then throw s!"protobuf: group {open_} ends as {field}"
      groups := rest; depth := depth - 1; pos := p
    | t => throw s!"protobuf: there is no wire type {t}"
    -- a group counts as one field, once it is closed
    if groups.isEmpty then out := out.push (field, wire)
  if let g :: _ := groups then throw s!"protobuf: the message ends inside group {g}"
  return out

/-! ## Values -/

/-- How a number is written without a tag, for a packed list. -/
structure Packed (α : Type) where
  write : α → ByteArray → Except String ByteArray
  read  : ByteArray → Nat → Except String (Wire × Nat)

/-- A type with one value per field: a scalar, an enum or a message. -/
class Elem (α : Type) where
  /-- Write the value with its tag. -/
  write : Nat → α → ByteArray → Except String ByteArray
  /-- A plain field leaves out the value that a reader assumes anyway. -/
  isDefault : α → Bool
  /-- The value from everything that came for the field; nothing gives the
      default. -/
  read : List Wire → Except String α
  /-- `some` for numbers: a list of them is one packed field. -/
  packed : Option (Packed α) := none

def wrongType {α : Type} (want : String) : Except String α :=
  throw s!"protobuf: a field that should be {want} has another wire type"

/-- A number written as a varint. `ofWire` may refuse one. -/
@[reducible] def varintElem (toWire : α → Except String UInt64) (ofWire : UInt64 → Except String α)
    (isDefault : α → Bool) : Elem α where
  write f a out := return putVarint (← toWire a) (putTag f 0 out)
  isDefault
  read ws := match ws.getLast? with
    | none => ofWire 0
    | some (.varint n) => ofWire n
    | some _ => wrongType "a varint"
  packed := some {
    write := fun a out => return putVarint (← toWire a) out
    read := fun b p => do let (n, p) ← getVarint b p; return (.varint n, p) }

def fit (what : String) (n : Nat) : Except String UInt64 :=
  if n < 2 ^ 64 then return n.toUInt64 else throw s!"protobuf: {what} does not fit 64 bits"

instance : Elem Nat := varintElem (fun n => fit s!"{n}" n) (fun n => return n.toNat) (· == 0)

/-- `sint64`: 0, -1, 1, -2, … are 0, 1, 2, 3, … -/
instance : Elem Int := varintElem
  (fun i => fit s!"{i}" (if i ≥ 0 then 2 * i.toNat else 2 * (-i).toNat - 1))
  (fun n => return if n % 2 == 0 then Int.ofNat (n / 2).toNat else -(Int.ofNat (n / 2).toNat) - 1)
  (· == 0)

instance : Elem Bool := varintElem (fun b => return if b then 1 else 0) (fun n => return n != 0) (!·)

instance : Elem Float where
  write f a out := return putFixed 8 a.toBits (putTag f 1 out)
  -- `-0.0 == 0.0`, but only the zero of all-zero bits is the default
  isDefault a := a.toBits == 0
  read ws := match ws.getLast? with
    | none => return 0
    | some (.i64 n) => return Float.ofBits n
    | some _ => wrongType "a double"
  packed := some {
    write := fun a out => return putFixed 8 a.toBits out
    read := fun b p => do let (n, p) ← getFixed 8 b p; return (.i64 n, p) }

instance : Elem String where
  write f a out := return putBytes f a.toUTF8 out
  isDefault a := a.isEmpty
  read ws := match ws.getLast? with
    | none => return ""
    | some (.len b) => match String.fromUTF8? b with
      | some s => return s
      | none => throw "protobuf: a string is not UTF-8"
    | some _ => wrongType "a string"

/-- An enum, as the index of its case. -/
@[reducible] def enumElem (name : String) (index : α → Nat) (cases : Array α) : Elem α :=
  varintElem (fun a => return (index a).toUInt64)
    (fun n => match cases[n.toNat]? with
      | some a => return a
      | none => throw s!"protobuf: {name} has no value {n}")
    (index · == 0)

/-! ## Fields -/

end Protobuf

/-- The type of a message's field: a value, or an `Option`, `List` or
    `Array` of one. `deriving Protobuf` makes a type a value. -/
class Protobuf (α : Type) where
  put : Nat → α → ByteArray → Except String ByteArray
  get : List Protobuf.Wire → Except String α

namespace Protobuf

instance [Elem α] : Protobuf α where
  put f a out := if Elem.isDefault a then return out else Elem.write f a out
  get := Elem.read

/-- Written even when it is the default: that is what tells it from `none`. -/
instance [Elem α] : Protobuf (Option α) where
  put f a out := match a with
    | none => return out
    | some a => Elem.write f a out
  get ws := if ws.isEmpty then return none else some <$> Elem.read ws

def putArray [Elem α] (f : Nat) (xs : Array α) (out : ByteArray) : Except String ByteArray := do
  if xs.isEmpty then return out
  match Elem.packed (α := α) with
  | some p => return putBytes f (← xs.foldlM (fun o x => p.write x o) .empty) out
  | none => xs.foldlM (fun o x => Elem.write f x o) out

/-- Numbers may come packed, one by one, or both. -/
def getArray [Elem α] (ws : List Wire) : Except String (Array α) := do
  let mut out := #[]
  for w in ws do
    match Elem.packed (α := α), w with
    | some p, .len b =>
      let mut pos := 0
      while pos < b.size do
        let (w, next) ← p.read b pos
        out := out.push (← Elem.read [w])
        pos := next
    | _, w => out := out.push (← Elem.read [w])
  return out

instance [Elem α] : Protobuf (Array α) := ⟨putArray, getArray⟩
instance [Elem α] : Protobuf (List α) :=
  ⟨fun f xs => putArray f xs.toArray, fun ws => return (← getArray ws).toList⟩

/-! ## Messages -/

/-- A type that is a message of its own: a structure, or an inductive
    with arguments. -/
class Message (α : Type) where
  body : α → Except String ByteArray
  ofFields : Array (Nat × Wire) → Except String α

/-- The message in a field. One that came in parts is the parts together,
    so its bytes are simply joined. -/
def joined (ws : List Wire) : Except String ByteArray :=
  ws.foldlM (init := .empty) fun acc w => match w with
    | .len b => return acc ++ b
    | _ => wrongType "a message"

instance [Message α] : Elem α where
  write f a out := return putBytes f (← Message.body a) out
  isDefault _ := false
  read ws := do Message.ofFields (← getFields (← joined ws))

/-- Everything that came for field `f`. -/
def field [Protobuf α] (fs : Array (Nat × Wire)) (f : Nat) : Except String α :=
  Protobuf.get (fs.toList.filterMap fun (g, w) => if g == f then some w else none)

/-- The case of a `oneof` with `n` cases that came last, and its fields.
    Fields with other numbers are ones we do not know. -/
def lastCase (name : String) (n : Nat) (fs : Array (Nat × Wire)) :
    Except String (Nat × Array (Nat × Wire)) := do
  let known := fs.toList.reverse.filter (·.1 ≤ n)
  let some (c, _) := known.head? | throw s!"protobuf: {name} has no case this version knows"
  let parts := (known.takeWhile (·.1 == c)).reverse.map (·.2)
  return (c, ← getFields (← joined parts))

def encode [Message α] (a : α) : Except String ByteArray := Message.body a

def decode [Message α] (b : ByteArray) : Except String α := do Message.ofFields (← getFields b)

end Protobuf

end LeanTea
