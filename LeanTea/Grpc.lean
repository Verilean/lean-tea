module

public import LeanTea.Protobuf
public import LeanTea.Schema
public import LeanTea.Net.Http
public import LeanTea.Crypto.Base64

public section

/-! # LeanTea.Grpc — gRPC services over Lean types

A service is a list of functions from a request to a response:

```lean
structure HelloRequest where name : String deriving Schema, Protobuf
structure HelloReply where message : String deriving Schema, Protobuf

def greeter : Grpc.Service where
  package := "demo"
  name := "Greeter"
  methods := [
    .unary "SayHello" fun (r : HelloRequest) => do
      if r.name.isEmpty then throw <| Grpc.fail .invalidArgument "who?"
      return ({ message := s!"Hello, {r.name}" } : HelloReply) ]
```

`greeter.proto` is the `.proto` file for clients in other languages, and
`greeter.handler` serves it as gRPC-Web, the form of gRPC that works over
HTTP/1.1 and from a browser. A gRPC client that is not a gRPC-Web client
needs HTTP/2, which lean-tea does not speak: put a proxy that translates
in between.

Not supported: streaming, compressed messages, `grpc-timeout` (ignored). -/

namespace LeanTea.Grpc

open LeanTea.Net.Http
open LeanTea.Schema (Decl)

/-! ## Status -/

/-- The status codes of gRPC; the number of each is its place here. -/
inductive Code where
  | ok | cancelled | unknown | invalidArgument | deadlineExceeded | notFound
  | alreadyExists | permissionDenied | resourceExhausted | failedPrecondition
  | aborted | outOfRange | unimplemented | internal | unavailable | dataLoss
  | unauthenticated
  deriving Repr, BEq, DecidableEq, Inhabited

def Code.toNat (c : Code) : Nat := c.ctorIdx

/-- All codes, in order. -/
def Code.all : List Code :=
  [.ok, .cancelled, .unknown, .invalidArgument, .deadlineExceeded, .notFound,
   .alreadyExists, .permissionDenied, .resourceExhausted, .failedPrecondition,
   .aborted, .outOfRange, .unimplemented, .internal, .unavailable, .dataLoss,
   .unauthenticated]

def Code.ofNat? (n : Nat) : Option Code := Code.all[n]?

/-- Why a call failed. -/
structure Error where
  code    : Code
  message : String := ""
  deriving Repr, BEq, Inhabited

/-- Marks an `IO` error made by `fail`. `IO.Error` has no place for a value
    of ours, so the code travels in the number of an `otherError`. -/
private def marker : String := "grpc:"

/-- An error with a status code, for a method to throw. Any other `IO`
    error reaches the client as `UNKNOWN`. -/
def fail (code : Code) (message : String := "") : IO.Error :=
  .otherError code.toNat.toUInt32 (marker ++ message)

/-- The status an `IO` error stands for. -/
def Error.ofIO : IO.Error → Error
  | e@(.otherError n msg) =>
    match Code.ofNat? n.toNat with
    | some c => if msg.startsWith marker && c != .ok then ⟨c, (msg.drop marker.length).toString⟩
      else ⟨.unknown, toString e⟩
    | none => ⟨.unknown, toString e⟩
  | e => ⟨.unknown, toString e⟩

/-! ## Services -/

/-- A method: one request message to one response message, both as bytes. -/
structure Method where
  name  : String
  /-- The messages, by the names they have in the `.proto` file. -/
  input  : String
  output : String
  /-- The declarations both refer to. -/
  decls  : List Decl := []
  run    : ByteArray → IO (Except Error ByteArray)

private def messageName (α : Type) [Schema α] : String :=
  match Schema.ty α with
  | .named n => n
  | _ => ""

/-- A method that is a Lean function. -/
def Method.unary [Schema α] [Protobuf.Message α] [Schema β] [Protobuf.Message β]
    (name : String) (f : α → IO β) : Method where
  name
  input := messageName α
  output := messageName β
  decls := Schema.decls α ++ Schema.decls β
  run b := do
    match Protobuf.decode b with
    | .error e => return .error ⟨.internal, s!"The request is not a {messageName α}: {e}"⟩
    | .ok (a : α) =>
      match ← (f a).toBaseIO with
      | .error e => return .error (Error.ofIO e)
      | .ok r => return (Protobuf.encode r).mapError fun e =>
          ⟨.internal, s!"The response cannot be sent as a {messageName β}: {e}"⟩

structure Service where
  /-- The protobuf package, such as `demo.v1`. -/
  package : String
  name    : String
  methods : List Method

namespace Service

/-- `demo.Greeter`. -/
def fullName (s : Service) : String := s!"{s.package}.{s.name}"

/-- The `.proto` file with the service and every message it uses, or why
    proto3 cannot say it. Render it once at start-up to find out then. -/
def proto (s : Service) : Except String String := do
  let ds := Schema.uniqueDecls (s.methods.flatMap (·.decls))
  let body ← Schema.Proto.render s.package ds [s.name]
  Schema.checkNames s!"methods of {s.name}" (s.methods.map (·.name))
  -- a full name: `rpc Item(Item)` would find the method, not the message
  let rpcs := s.methods.map fun m =>
    s!"  rpc {m.name}(.{s.package}.{m.input}) returns (.{s.package}.{m.output});\n"
  return s!"{body}\nservice {s.name} \{\n{String.join rpcs}}\n"

end Service

/-! ## gRPC-Web framing

A body is a run of frames: a byte of flags, the length in four bytes, big
end first, and that many bytes. The last frame of a response, with the top
bit of its flags set, holds the status as HTTP headers would. -/

structure Frame where
  trailer : Bool := false
  data    : ByteArray

def Frame.put (f : Frame) (out : ByteArray) : ByteArray :=
  let n := f.data.size
  let byte (shift : Nat) : UInt8 := (n >>> shift).toUInt8
  ((((out.push (if f.trailer then 0x80 else 0)).push (byte 24)).push (byte 16)).push (byte 8)).push (byte 0)
    ++ f.data

/-- The frames of a body. -/
def getFrames (b : ByteArray) : Except Error (List Frame) := do
  let mut out := #[]
  let mut pos := 0
  while pos < b.size do
    if pos + 5 > b.size then throw ⟨.internal, "The body ends inside the head of a frame."⟩
    let flags := b[pos]!
    let n := (List.range 4).foldl (fun n i => n * 256 + b[pos + 1 + i]!.toNat) 0
    if flags &&& 0x7f == 1 then throw ⟨.unimplemented, "Compressed messages are not supported."⟩
    if flags &&& 0x7f != 0 then throw ⟨.internal, s!"A frame has unknown flags ({flags})."⟩
    if n > b.size - (pos + 5) then throw ⟨.internal, "The body ends inside a frame."⟩
    out := out.push { trailer := flags ≥ 0x80, data := b.extract (pos + 5) (pos + 5 + n) }
    pos := pos + 5 + n
  return out.toList

/-- `grpc-message` as it goes over the wire: printable ASCII but for `%`,
    everything else as `%XX`. That leaves no line break to end the header. -/
def encodeMessage (s : String) : String :=
  let hex (n : UInt8) : Char := Nat.digitChar n.toNat |>.toUpper
  s.toUTF8.foldl (init := "") fun acc b =>
    if 0x20 ≤ b && b ≤ 0x7e && b != 0x25 then acc.push (Char.ofNat b.toNat)
    else ((acc.push '%').push (hex (b >>> 4))).push (hex (b &&& 15))

/-- A response body: the message, if the call gave one, then the status. -/
def replyBody (r : Except Error ByteArray) : ByteArray :=
  let status (e : Error) : ByteArray :=
    (s!"grpc-status:{e.code.toNat}\r\n" ++
      if e.message.isEmpty then "" else s!"grpc-message:{encodeMessage e.message}\r\n").toUTF8
  match r with
  | .ok m => Frame.put { trailer := true, data := status ⟨.ok, ""⟩ } (Frame.put { data := m } .empty)
  | .error e => Frame.put { trailer := true, data := status e } .empty

/-- The bytes of base64 text. A client may encode each frame on its own, so
    padding can end any group of four, not just the last. -/
def decodeText (b : ByteArray) : Option ByteArray := do
  let cs := (← String.fromUTF8? b).toList.toArray
  guard (cs.size % 4 == 0)
  -- `Base64.decode` skips blanks and stray padding; here they are errors
  guard (cs.all fun c => c.isAlphanum || c == '+' || c == '/' || c == '=')
  let mut out := ByteArray.empty
  let mut start := 0
  for i in [0:cs.size / 4] do
    let stop := 4 * i + 4
    guard (cs[4 * i]! != '=' && cs[4 * i + 1]! != '=' && (cs[4 * i + 2]! != '=' || cs[4 * i + 3]! == '='))
    if cs[4 * i + 3]! == '=' || stop == cs.size then
      out := out ++ (← Crypto.Base64.decode (String.ofList (cs.extract start stop).toList))
      start := stop
  return out

/-! ## Serving -/

/-- The two forms of gRPC-Web, told apart by the content type: as it is,
    or in base64 for clients that cannot read binary. -/
private def textMode? (contentType : String) : Option Bool :=
  let t := ((contentType.splitOn ";").headD "").trimAscii.toString.toLower
  if t == "application/grpc-web" || t == "application/grpc-web+proto" then some false
  else if t == "application/grpc-web-text" || t == "application/grpc-web-text+proto" then some true
  else none

/-- Whether to answer in the text form. A client asks for it with `Accept`,
    apart from the form of its request; one that names neither form there
    gets the form it sent. Of two it names, the one with the higher `q`. -/
def textReply (accept : String) (requestIsText : Bool) : Bool :=
  -- (text form?, quality in thousandths)
  let named : List (Bool × Nat) := (accept.splitOn ",").filterMap fun part => do
    let text ← textMode? part
    let q := (part.splitOn ";").drop 1 |>.findSome? fun p =>
      let p := p.trimAscii.toString.toLower
      if p.startsWith "q=" then some (thousandths (p.drop 2).toString) else none
    return (text, q.getD 1000)
  let best (text : Bool) := (named.filter (·.1 == text)).foldl (fun m (_, q) => max m q) 0
  if best true == best false then requestIsText else best true > best false
where
  /-- `0.5` is 500. What is not a number is 0. -/
  thousandths (s : String) : Nat :=
    match s.splitOn "." with
    | [a] => (a.toNat?.getD 0) * 1000
    | [a, b] => (a.toNat?.getD 0) * 1000 + (((b ++ "000").take 3).toString.toNat?.getD 0)
    | _ => 0

/-- Run the call in `body`, which has one message. -/
def call (m : Method) (body : ByteArray) : IO (Except Error ByteArray) := do
  match getFrames body with
  | .error e => return .error e
  | .ok fs => match fs.filter (!·.trailer) with
    | [f] => m.run f.data
    | ms => return .error ⟨.unimplemented, s!"{m.name} takes one message, not {ms.length}."⟩

/-- Serve the service as gRPC-Web at `/package.Service/Method`; every other
    path goes to `next`.

    A call is a `POST` with a gRPC-Web content type. A browser asks before
    it sends that type to another site, so a page elsewhere cannot make a
    call unless a CORS layer in front allows it. A call that fails is
    still HTTP 200: its status is in the last frame. -/
def Service.handler (s : Service) (next : Handler) : Handler := fun req => do
  let base := s!"/{s.fullName}/"
  unless req.path.startsWith base do return ← next req
  unless req.method == .post do
    return (Response.text .methodNotAllowed "gRPC-Web calls are POST requests\n").setHeader! "allow" "POST"
  let some text := textMode? ((req.header? "content-type").getD "")
    | return Response.text .unsupportedMediaType "The content type must be application/grpc-web or application/grpc-web-text\n"
  let method := (req.path.drop base.length).toString
  let r ← match s.methods.find? (·.name == method), if text then decodeText req.body else some req.body with
    | none, _ => pure (.error ⟨.unimplemented, s!"{s.fullName} has no method {method}."⟩)
    | _, none => pure (.error ⟨.internal, "The body is not base64."⟩)
    | some m, some body => call m body
  let body := replyBody r
  let text := textReply (", ".intercalate ((req.headers.filter (·.1 == "accept")).map (·.2)).toList) text
  return {
    status := .ok
    headers := #[("content-type", if text then "application/grpc-web-text+proto" else "application/grpc-web+proto"),
      ("cache-control", "no-store")]
    body := if text then (Crypto.Base64.encode body).toUTF8 else body }

end LeanTea.Grpc
