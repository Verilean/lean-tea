import LeanTea.GraphQL
import LeanTea.GraphQL.Client
import LeanTea.Schema.Deriving
import LeanTea.Net.Server
import LeanTea.LSpec

/-! # The GraphQL client, against our server and against scripted answers

The operations are declared once and used on both sides, over real HTTP
and WebSocket connections on 127.0.0.1. -/

open Lean (Json ToJson FromJson)
open LeanTea LeanTea.LSpec LeanTea.GraphQL
open LeanTea.Net.Http (Response Handler)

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

/-! ## A type that contains itself -/

structure Loop where
  deriving FromJson
instance : Schema Loop := ⟨.named "Loop", [.record "Loop" [⟨"next", .optional (.named "Loop")⟩]]⟩

def hasSub (s sub : String) : Bool := (s.splitOn sub).length > 1

/-- What `act` throws, or "" if it does not. -/
def thrown (act : IO α) : IO String := do
  try discard act; return "" catch e => return toString e

/-- `act` within five seconds, or an error. -/
def soon (act : IO α) : IO α := do
  let t ← IO.asTask (prio := .dedicated) act
  for _ in [0:500] do
    if ← IO.hasFinished t then return ← IO.ofExcept t.get
    IO.sleep 10
  throw <| IO.userError "nothing came"

/-- Answers that our server would not give. -/
def scripted : Handler := fun req => do
  let json (status : Net.Http.Status) (s : String) : Response :=
    { status, headers := #[("content-type", "application/json")], body := s.toUTF8 }
  return match req.path with
  | "/refused" => json .badRequest "{\"errors\":[{\"message\":\"no token\",\"extensions\":{\"code\":\"UNAUTHENTICATED\"}}]}"
  | "/partial" => json .ok "{\"data\":{\"item\":{\"id\":1,\"type\":\"t\",\"note\":null,\"shapes\":[],\"best\":null}},\"errors\":[{\"message\":\"m\",\"path\":[\"item\",\"shapes\",0]}]}"
  | "/case" => json .ok "{\"data\":{\"item\":{\"id\":1,\"type\":\"t\",\"shapes\":[],\"best\":{\"__typename\":\"ShapeStar\"}}}}"
  | "/wrong" => json .ok "{\"data\":{\"item\":{\"id\":\"one\",\"type\":\"t\",\"shapes\":[]}}}"
  | "/html" => Response.html .badGateway "<h1>proxy</h1>"
  | "/headers" => json .ok s!"\{\"data\":\{\"find\":\"{(req.header? "authorization").getD "none"}\"}}"
  | _ => Response.notFound

/-- Sends each event in pieces, pings, and speaks unasked. -/
def pieces : Net.WebSocketServer.Session := fun conn => do
  let next (n : Nat) := s!"\{\"type\":\"next\",\"id\":\"1\",\"payload\":\{\"data\":\{\"ticks\":{n}}}}".toUTF8
  discard conn.recv
  conn.sendText "{\"type\":\"connection_ack\"}"
  discard conn.recv
  let e := next 7
  conn.io.send (Net.WebSocketFrame.encode 1 (e.extract 0 9) (fin := false))
  conn.io.send (Net.WebSocketFrame.encode 9 "hi".toUTF8)
  conn.io.send (Net.WebSocketFrame.encode 0 (e.extract 9 20) (fin := false))
  conn.io.send (Net.WebSocketFrame.encode 0 (e.extract 20 e.size))
  conn.sendText "{\"type\":\"ping\"}"
  let pong ← conn.recv
  if pong matches some (.text "{\"type\":\"pong\"}") then conn.sendText (String.fromUTF8! (next 8))
  conn.close 4500 "bye"

def startServer (topic : Topic Item) : IO UInt16 := do
  let server ← Std.Async.TCP.Socket.Server.mk
  server.bind (.v4 { addr := .ofParts 127 0 0 1, port := 0 })
  server.listen 64
  let opts : Ws.Options := { accept := fun _ j => return (j.getObjVal? "token").toOption.isNone }
  let ws : Net.WebSocketServer.Router := fun req => do
    if req.path == "/pieces" then return some (.ok pieces Ws.protocol)
    (router (api topic) (opts := opts)) req
  let _ ← IO.asTask (prio := .dedicated)
    (Net.Server.serveLoopConcurrent server (handler (api topic) (next := scripted)) (ws := ws))
  return (← server.getSockName).port

def spec : IO LSpec := do
  let topic ← Topic.new
  let port ← startServer topic
  let at_ (path : String) : Client := { url := s!"http://127.0.0.1:{port}{path}" }
  let c := at_ "/graphql"
  let args : FindArgs := { range := { low := 1, high := none }, colors := [.red, .green], text := some "a\"b" }
  let all ← c.call items {}
  let allArgs ← c.call GraphQLClientSpec.args {}
  let found ← c.call find args
  let some_ ← c.call item { id := 2 }
  let none_ ← c.call item { id := 3 }
  let unlucky ← c.send item { id := 13 }
  let unknown ← c.send nosuch {}
  let made ← c.call add { id := 5 }
  -- subscriptions
  let ticking ← c.subscribe ticks {}
  let counted ← soon <| (List.range 4).mapM fun _ => do (← ticking.next).mapM (·.get)
  let events ← c.subscribe added { id := 0 }
  for _ in [0:500] do
    if (← topic.size) == 1 then break
    IO.sleep 10
  discard <| c.call add { id := 6 }
  let event ← soon do (← events.next).mapM (·.get)
  let waiting ← IO.asTask (prio := .dedicated) events.next
  IO.sleep 50
  events.close; events.close
  let woke ← soon (IO.ofExcept (← IO.wait waiting))
  let mut left ← topic.size
  for _ in [0:500] do
    if left == 0 then break
    IO.sleep 10
    left ← topic.size
  let bad : Subscription NoArgs Nat := ⟨"nosuch"⟩
  let refused ← c.subscribe bad {}
  let refusal ← soon <| (List.range 2).mapM fun _ => refused.next
  let kept ← { c with init := some (Json.mkObj [("token", "wrong")]) }.subscribe ticks {}
  let forbidden ← thrown (soon kept.next)
  let inPieces ← { c with wsUrl := s!"ws://127.0.0.1:{port}/pieces" }.subscribe ticks {}
  let whole ← soon <| (List.range 2).mapM fun _ => do (← inPieces.next).mapM (·.get)
  let broken ← thrown (soon inPieces.next)
  -- scripted answers
  let deny ← (at_ "/refused").send item { id := 1 }
  let part ← (at_ "/partial").send item { id := 1 }
  let partThrown ← thrown ((at_ "/partial").call item { id := 1 })
  let star ← thrown ((at_ "/case").call item { id := 1 })
  let wrong ← thrown ((at_ "/wrong").call item { id := 1 })
  let html ← thrown ((at_ "/html").call item { id := 1 })
  let token ← { at_ "/headers" with headers := #[("Authorization", "Bearer t")] }.call find args
  let doc (d : Except String String) (s : String) := match d with | .ok t => t == s | .error _ => false
  let err (d : Except String String) (s : String) := match d with | .ok _ => false | .error e => hasSub e s
  return group "GraphQL client" [
    it "the document has every argument as a variable" (doc find.document
      "query find($range: RangeInput!, $colors: [Color!]!, $text: String) { find(range: $range, colors: $colors, text: $text) }"),
    it "it selects every field, and a union's under names of their own" (doc items.document
      ("query items { items { id type note shapes { __typename ... on ShapeCircle { c0_size: size c0_color: color } "
        ++ "... on ShapeLabel { c1_size: size } ... on ShapeSide { c3_field1: field1 } ... on ShapeRect { c4_field1: field1 c4_field2: field2 } } "
        ++ "best { __typename ... on ShapeCircle { c0_size: size c0_color: color } ... on ShapeLabel { c1_size: size } "
        ++ "... on ShapeSide { c3_field1: field1 } ... on ShapeRect { c4_field1: field1 c4_field2: field2 } } } }"))
      (repr items.document).pretty,
    it "a type that contains itself is refused" (err (⟨"loop"⟩ : Query NoArgs Loop).document "contains itself"),
    it "a name that is not one is refused" (err (⟨"a { b } #"⟩ : Query NoArgs Nat).document "not a valid name"),
    it "a union as an argument is refused"
      (err (⟨"q"⟩ : Query Item Nat).document "Shape is a union"),
    it "values of every kind come back as they were" (all == sample) (repr all).pretty,
    it "a case's arguments come back, named `field1` or not named" (allArgs == sampleArgs) (repr allArgs).pretty,
    it "arguments arrive as they were" (found == s!"1-none {repr [Color.red, .green]} (some a\"b)") found,
    it "a null result is none" (some_ == sample[1]? && none_ == none),
    it "a mutation" (made == new 5),
    it "an error in a resolver is in the reply, with its path"
      (unlucky.data matches some none && unlucky.errors.map toString == ["unlucky (at item)"]) (toString unlucky.errors),
    it "a request the server refuses" (unknown.data.isNone && unknown.errors.any (hasSub ·.message "Cannot query field")),
    it "a subscription gives each value, then ends" (counted == [some 1, some 2, some 3, none]) (toString counted),
    it "an event of a subscription is a value of its type" (event == some (new 6)) (repr event).pretty,
    it "closing it wakes the reader and tells the server" (woke.isNone && left == 0),
    it "a refused subscription ends with the errors"
      (match refusal with | [some r, none] => r.errors.any (hasSub ·.message "Cannot query field") | _ => false),
    it "the server sees `init`, and why it closed is in the error" (hasSub forbidden "4403 Forbidden") forbidden,
    it "messages in pieces and pings of both kinds" (whole == [some 7, some 8]) (toString whole),
    it "a connection that breaks is an error, not the end" (hasSub broken "4500 bye") broken,
    it "errors with a 4xx status are read" (deny.data.isNone && deny.errors.map (·.message) == ["no token"]
      && deny.errors.map (·.extensions.compress) == ["{\"code\":\"UNAUTHENTICATED\"}"]),
    it "a value and errors: send gives both, call throws"
      ((part.data.bind id).any (·.id == 1) && part.errors.length == 1 && hasSub partThrown "m (at item.shapes.0)") partThrown,
    it "a case that the type does not have is an error" (hasSub star "ShapeStar is not a case of Shape") star,
    it "a value of another type is an error" (hasSub wrong "GraphQL item: HTTP 200" && hasSub wrong "id") wrong,
    it "what is not GraphQL is an error with its status" (hasSub html "HTTP 502" && hasSub html "<h1>proxy") html,
    it "headers are sent" (token == "Bearer t") token
  ]

end GraphQLClientSpec

-- the server's threads are still running, so returning would not end the process
def main : IO Unit := do IO.Process.exit (← lspecIO (← GraphQLClientSpec.spec)).toUInt8
