import LeanTea.Grpc
import LeanTea.Protobuf.Deriving
import LeanTea.Net.Server
import LeanTea.Net.HttpClient
import LeanTea.LSpec

/-! # gRPC services over gRPC-Web

`grpc_spec DIR` writes the `.proto` file of the service, to give to
`protoc`. -/

open LeanTea LeanTea.LSpec LeanTea.Net.Http

namespace GrpcSpec

structure HelloRequest where
  name  : String
  times : Option Nat
  deriving BEq, Repr, Schema, Protobuf

structure HelloReply where
  message : String
  deriving BEq, Repr, Schema, Protobuf

inductive Shape where
  | circle (radius : Float)
  | dot
  deriving BEq, Repr, Schema, Protobuf

structure Area where
  shape : Shape
  size  : Nat
  deriving BEq, Repr, Schema, Protobuf

def greeter (calls : IO.Ref Nat) : Grpc.Service where
  package := "demo.v1"
  name := "Greeter"
  methods := [
    .unary "SayHello" fun (r : HelloRequest) => do
      calls.modify (· + 1)
      if r.name.isEmpty then throw <| Grpc.fail .invalidArgument "who?\r\ngrpc-status:0 é 100%"
      return ({ message := s!"Hello, {r.name}" } : HelloReply),
    .unary "Measure" fun (s : Shape) => pure ({ shape := s, size := 1 } : Area),
    -- a method named as a message: the .proto must still find the message
    .unary "Area" fun (a : Area) => pure a,
    .unary "Broken" fun (_ : HelloRequest) => (throw (.userError "disk on fire") : IO HelloReply),
    .unary "TooBig" fun (r : HelloRequest) => pure { r with times := some (2 ^ 64) } ]

def protoFile : String := "syntax = \"proto3\";

package demo.v1;

message HelloRequest {
  string name = 1;
  optional uint64 times = 2;
}

message HelloReply {
  string message = 1;
}

message ShapeCircle {
  double radius = 1;
}

message ShapeDot {
}

message Shape {
  oneof case {
    ShapeCircle circle = 1;
    ShapeDot dot = 2;
  }
}

message Area {
  Shape shape = 1;
  uint64 size = 2;
}

service Greeter {
  rpc SayHello(.demo.v1.HelloRequest) returns (.demo.v1.HelloReply);
  rpc Measure(.demo.v1.Shape) returns (.demo.v1.Area);
  rpc Area(.demo.v1.Area) returns (.demo.v1.Area);
  rpc Broken(.demo.v1.HelloRequest) returns (.demo.v1.HelloReply);
  rpc TooBig(.demo.v1.HelloRequest) returns (.demo.v1.HelloRequest);
}
"

def bytes (l : List UInt8) : ByteArray := ⟨l.toArray⟩

def ok {α : Type} [Inhabited α] (r : Except String α) : α := r.toOption.get!

def frame (b : ByteArray) : ByteArray := Grpc.Frame.put { data := b } .empty

/-- A raw request through the handler: status, content type and body. -/
def http (path : String) (body : ByteArray) (contentType := "application/grpc-web+proto")
    (method := "POST") : IO (Nat × String × ByteArray × Nat) := do
  let calls ← IO.mkRef 0
  let head := s!"{method} {path} HTTP/1.1\r\nHost: x\r\nContent-Type: {contentType}\r\nContent-Length: {body.size}\r\n\r\n"
  let some req := parseRequest head.toUTF8 body | return (0, "unparsed", .empty, 0)
  let r ← (greeter calls).handler (fun _ => pure Response.notFound) req
  return (r.status.code, (r.headers.toList.lookup "content-type").getD "", r.body, ← calls.get)

/-- The messages of a response, and the text of its trailer. -/
def reply (body : ByteArray) : List (List UInt8) × String :=
  match Grpc.getFrames body with
  | .ok fs => ((fs.filter (!·.trailer)).map (·.data.toList),
      String.join ((fs.filter (·.trailer)).map fun f => String.fromUTF8! f.data))
  | .error e => ([], s!"bad frames: {e.message}")

/-- Serve the greeter on a free port of 127.0.0.1 and give its address. The
    socket listens before this returns, so a client can connect at once. -/
def startServer : IO Net.HttpClient.Url := do
  let server ← Std.Async.TCP.Socket.Server.mk
  server.bind (.v4 { addr := .ofParts 127 0 0 1, port := 0 })
  server.listen 16
  let handler := (greeter (← IO.mkRef 0)).handler fun _ => pure Response.notFound
  let _ ← IO.asTask (prio := .dedicated) (Net.Server.serveLoopConcurrent server handler)
  return { host := "127.0.0.1", port := (← server.getSockName).port, path := "/demo.v1.Greeter/SayHello" }

def refused (r : Except String α) (why : String) : Bool :=
  match r with
  | .error e => (e.splitOn why).length > 1
  | .ok _ => false

def spec : IO LSpec := do
  let calls ← IO.mkRef 0
  let svc := greeter calls
  let hello := "/demo.v1.Greeter/SayHello"
  let ada := ok (Protobuf.encode ({ name := "ada", times := none } : HelloRequest))
  let r ← http hello (frame ada)
  let plain ← http hello (frame ada) "application/grpc-web"
  -- the text form, with the frame's head and its message padded apart
  let text := (Crypto.Base64.encode (bytes [0, 0, 0, 0, 5]) ++ Crypto.Base64.encode ada).toUTF8
  let t ← http hello text "Application/gRPC-Web-Text; charset=utf-8"
  let tBody := (Grpc.decodeText t.2.2.1).getD .empty
  let shape ← http "/demo.v1.Greeter/Measure" (frame (ok (Protobuf.encode (Shape.circle 1.5))))
  let denied ← http hello (frame .empty)
  let broken ← http "/demo.v1.Greeter/Broken" (frame ada)
  let tooBig ← http "/demo.v1.Greeter/TooBig" (frame ada)
  let missing ← http "/demo.v1.Greeter/Nope" (frame ada)
  let other ← http "/demo.v1.GreeterX/SayHello" (frame ada)
  let get ← http hello .empty (method := "GET")
  let json ← http hello (frame ada) "application/grpc-web+json"
  let form ← http hello (frame ada) "text/plain"
  let native ← http hello (frame ada) "application/grpc"
  let bad ← [(ByteArray.empty, "grpc-status:12"), (frame ada ++ frame ada, "grpc-status:12"),
      (bytes [1, 0, 0, 0, 0], "grpc-status:12"), (bytes [0, 0, 0], "grpc-status:13"),
      (bytes [0, 0, 0, 0, 9, 1], "grpc-status:13"), (bytes [0, 0xff, 0xff, 0xff, 0xff], "grpc-status:13"),
      (bytes [2, 0, 0, 0, 0], "grpc-status:13"), (frame (bytes [0x0a, 9]), "grpc-status:13")].filterMapM
    fun (body, want) => do
      let r ← http hello body
      let (ms, tr) := reply r.2.2.1
      return if r.1 == 200 && ms.isEmpty && tr.startsWith want && r.2.2.2 == 0 then none else some tr
  let badText ← ["AAAA=", "A===", "AA=A", "AAA", "AA A", "é!!!"].filterM fun s => do
    let r ← http hello s.toUTF8 "application/grpc-web-text"
    return !(reply ((Grpc.decodeText r.2.2.1).getD .empty)).2.startsWith "grpc-status:13"
  let done := "grpc-status:0\r\n"
  -- over a socket: every form of request with every form of answer
  let url ← startServer
  let bin := "application/grpc-web+proto"
  let txt := "application/grpc-web-text"
  let wrongForm ← [(bin, none, false), (txt, none, true), (bin, some txt, true), (bin, some (txt ++ "+proto"), true),
      (txt, some bin, false), (txt, some txt, true), (bin, some "*/*", false), (txt, some "*/*", true),
      (bin, some s!"application/json, {txt};q=0.9, */*;q=0.1", true), (bin, some s!"{bin};q=0.5, {txt}", true),
      (bin, some s!"{bin}, {txt};q=0.5", false), (bin, some s!"{txt};q=0", false)].filterMapM
    fun (ct, accept, wantText) => do
      let body := if ct == bin then frame ada else text
      let r ← Net.HttpClient.request .post url body
        (#[("Content-Type", ct)] ++ (accept.map fun a => ("Accept", a)).toList.toArray)
      let got := if wantText then Grpc.decodeText r.body else some r.body
      let type := if wantText then "application/grpc-web-text+proto" else bin
      return if r.status == 200 && r.header? "content-type" == some type &&
          got.map reply == some ([(0x0a : UInt8) :: 10 :: "Hello, ada".toUTF8.toList], done)
        then none else some s!"{ct}, Accept {accept}: {r.header? "content-type"}"
  let failedText ← Net.HttpClient.request .post url (frame .empty) #[("Content-Type", bin), ("Accept", txt)]
  return group "gRPC" [
    it "the .proto file has the messages and the service" (svc.proto.toOption == some protoFile) (svc.proto.toOption.getD ""),
    it "a bad service is refused when the file is rendered"
      (refused { svc with name := "Area" }.proto "Area" && refused { svc with name := "a b" }.proto "not a valid name"
        && refused { svc with package := "" }.proto "package name"
        && refused { svc with methods := svc.methods ++ svc.methods }.proto "there twice"),
    it "a call: the frames and the status, byte for byte"
      (r.1 == 200 && r.2.1 == "application/grpc-web+proto" && r.2.2.2 == 1 && r.2.2.1.toList ==
        [0, 0, 0, 0, 12, 0x0a, 10] ++ "Hello, ada".toUTF8.toList ++ [0x80, 0, 0, 0, 15] ++ done.toUTF8.toList)
      (toString r.2.2.1),
    it "the content type may leave out +proto" (plain.1 == 200 && plain.2.2.1 == r.2.2.1),
    it "the text form, padded inside" (t.1 == 200 && t.2.1 == "application/grpc-web-text+proto" && tBody == r.2.2.1),
    it "Accept picks the form of the answer, apart from the request's (over HTTP)" wrongForm.isEmpty (toString wrongForm),
    it "an error is answered in that form too"
      (((Grpc.decodeText failedText.body).map fun b => (reply b).2.startsWith "grpc-status:3") == some true),
    it "a oneof as a whole message, both ways"
      (reply shape.2.2.1 == ([(ok (Protobuf.encode ({ shape := .circle 1.5, size := 1 } : Area))).toList], done)),
    it "an error a method throws keeps its code; its message cannot add a header"
      (reply denied.2.2.1 == ([], "grpc-status:3\r\ngrpc-message:who?%0D%0Agrpc-status:0 %C3%A9 100%25\r\n") && denied.1 == 200)
      (reply denied.2.2.1).2,
    it "any other error is UNKNOWN" (reply broken.2.2.1 == ([], "grpc-status:2\r\ngrpc-message:disk on fire\r\n")),
    it "a response that has no encoding is INTERNAL" ((reply tooBig.2.2.1).2.startsWith "grpc-status:13"),
    it "an unknown method is UNIMPLEMENTED" ((reply missing.2.2.1).2.startsWith "grpc-status:12"),
    it "another path goes on to the next handler" (other.1 == 404),
    it "only POST with a gRPC-Web content type is a call, so a form on another site cannot make one"
      (get.1 == 405 && json.1 == 415 && form.1 == 415 && native.1 == 415
        && [get, json, form, native].all (·.2.2.2 == 0)),
    it "a malformed or compressed body, or not one message, is an error and no call" bad.isEmpty (toString bad),
    it "text that is not base64 is an error" badText.isEmpty (toString badText),
    it "every code keeps its number"
      (Grpc.Code.all.zipIdx.all fun (c, i) => c.toNat == i && (Grpc.Error.ofIO (Grpc.fail c "m")).code == (if i == 0 then .unknown else c))
  ]

end GrpcSpec

def main (args : List String) : IO UInt32 := do
  if let [dir] := args then
    IO.FS.writeFile s!"{dir}/greeter.proto" (← IO.ofExcept (GrpcSpec.greeter (← IO.mkRef 0)).proto)
    return 0
  -- the server's thread is still accepting, so returning would not end the process
  IO.Process.exit (← lspecIO (← GrpcSpec.spec)).toUInt8
