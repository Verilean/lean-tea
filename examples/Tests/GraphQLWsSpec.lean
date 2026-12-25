import LeanTea.GraphQL
import LeanTea.Schema.Deriving
import LeanTea.Net.Server
import LeanTea.Net.WebSocket
import LeanTea.LSpec

/-! # GraphQL subscriptions, over a real WebSocket

A server in this process on a free port of 127.0.0.1, and
`LeanTea.Net.WebSocket` as the client. -/

open Lean (Json ToJson FromJson)
open LeanTea LeanTea.LSpec LeanTea.GraphQL

namespace GraphQLWsSpec

structure Message where
  room : String
  text : String
  deriving ToJson, FromJson, Schema

structure RoomArgs where
  room : String
  deriving FromJson, Schema

structure UpTo where
  n : Nat
  deriving FromJson, Schema

/-- Only the messages of one room. -/
partial def inRoom (room : String) (s : Source Message) : Source Message where
  next := do
    match ← s.next with
    | some m => if m.room == room then return some m else (inRoom room s).next
    | none => return none
  close := s.close

/-- Resolvers that wait until `opened` is set, and how many are waiting. -/
structure Gate where
  opened  : IO.Ref Bool
  waiting : IO.Ref Nat

partial def Gate.wait (g : Gate) : IO Nat := do
  g.waiting.modify (· + 1)
  let rec go : IO Unit := do
    unless ← g.opened.get do IO.sleep 5; go
  go
  g.waiting.modify (· - 1)
  return 1

def chat (messages : Topic Message) (gate : Gate) : Api where
  query := [.const "hello" (pure "hi"), .const "wait" gate.wait]
  mutation := [.typed "say" fun (m : Message) => do messages.publish m; pure m]
  subscription := [
    .typed "messages" fun (a : RoomArgs) => return inRoom a.room (← messages.subscribe),
    .typed "count" fun (a : UpTo) => Source.ofList ((List.range a.n).map (· + 1)),
    .const "nulls" (Source.ofList [some 1, none]),
    .const "breaks" (do
      let s ← Source.ofList [1]
      return { s with next := do match ← s.next with | some x => return some x | none => throw (.userError "the feed broke") }),
    .const "slowStart" (do discard gate.wait; Source.ofList [1]),
    .const "refuses" (throw (.userError "no feed") : IO (Source Nat)) ]

/-! ## Client -/

abbrev Client := Net.WebSocket.Conn

def _root_.LeanTea.Net.WebSocket.Conn.say (c : Client) (s : String) : IO Unit := Net.WebSocket.sendText c s

/-- The next message, or how the connection ended; an error if neither
    comes within five seconds. -/
def get (c : Client) : IO String := do
  let t ← IO.asTask (prio := .dedicated) do
    try Net.WebSocket.recvText c catch e => return toString e
  for _ in [0:500] do
    if ← IO.hasFinished t then return ← IO.ofExcept t.get
    IO.sleep 10
  return "nothing came"

def gets (c : Client) (n : Nat) : IO (List String) := (List.range n).mapM fun _ => get c

/-- `subscribe` for `query`. -/
def sub (id query : String) (vars : Json := .null) : String :=
  (Json.mkObj [("type", "subscribe"), ("id", .str id),
    ("payload", Json.mkObj [("query", .str query), ("variables", vars)])]).compress

def next (id data : String) : String := s!"\{\"id\":\"{id}\",\"payload\":\{\"data\":{data}},\"type\":\"next\"}"
def complete (id : String) : String := s!"\{\"id\":\"{id}\",\"type\":\"complete\"}"
def failed (id msg : String) : String := s!"\{\"id\":\"{id}\",\"payload\":[\{\"message\":\"{msg}\"}],\"type\":\"error\"}"
def init : String := "{\"type\":\"connection_init\"}"
def ack : String := "{\"type\":\"connection_ack\"}"

def hasSub (s sub : String) : Bool := (s.splitOn sub).length > 1

/-- Wait until `p`, for at most five seconds. -/
def eventually (p : IO Bool) : IO Bool := do
  for _ in [0:500] do
    if ← p then return true
    IO.sleep 10
  return false

def startServer (active : IO.Ref Nat) (ws : Net.WebSocketServer.Router) (h : Net.Http.Handler) : IO UInt16 := do
  let server ← Std.Async.TCP.Socket.Server.mk
  server.bind (.v4 { addr := .ofParts 127 0 0 1, port := 0 })
  server.listen 64
  let _ ← IO.asTask (prio := .dedicated) (Net.Server.serveLoopConcurrent server h (ws := ws) (active := some active))
  return (← server.getSockName).port

def spec : IO LSpec := do
  let messages ← Topic.new
  let gate : Gate := { opened := ← IO.mkRef false, waiting := ← IO.mkRef 0 }
  let active ← IO.mkRef 0
  let api := chat messages gate
  let accept (_ : Net.Http.Request) (init : Json) : IO Bool := return init.compress != "{\"token\":\"bad\"}"
  let port ← startServer active (GraphQL.router api (opts := { accept, initTimeoutMs := 500, maxOperations := 3 }))
    fun _ => pure Net.Http.Response.notFound
  let url := s!"ws://127.0.0.1:{port}/graphql"
  let offer := #[("Sec-WebSocket-Protocol", s!"other, {Ws.protocol}")]
  let open_ : IO Client := Net.WebSocket.connect url offer
  let ready : IO Client := do
    let c ← open_; c.say init; discard (get c); return c
  -- one connection through a normal life
  let c ← open_
  c.say init
  let acked ← get c
  c.say (sub "a" "subscription { count(n: 3) }")
  let counted ← gets c 4
  c.say (sub "q" "query($r: String!) { hello x: __typename @skip(if: false) } " .null)
  let badQuery ← get c
  c.say (sub "q" "{ hello }")
  let queried ← gets c 2
  c.say "{\"type\":\"ping\",\"payload\":{\"n\":1}}"
  let ponged ← get c
  -- two rooms at once, published to by a mutation
  c.say (sub "r1" "subscription($r: String!) { messages(room: $r) { text } }" (Json.mkObj [("r", "red")]))
  let _ ← eventually (return (← messages.size) == 1)
  c.say (sub "r2" "subscription { m: messages(room: \"blue\") { room text } }")
  let subscribed ← eventually (return (← messages.size) == 2)
  messages.publish { room := "red", text := "one" }
  let one ← get c
  messages.publish { room := "blue", text := "two" }
  let two ← get c
  -- after `complete` the stream is closed and the id can be used again
  c.say (complete "r1")
  let stopped ← eventually (return (← messages.size) == 1)
  messages.publish { room := "red", text := "unheard" }
  c.say (sub "r1" "subscription { count(n: 1) }")
  let reused ← gets c 2
  -- the connection going away closes what is left
  Net.WebSocket.close c
  let cleaned ← eventually (return (← messages.size) == 0)
  -- streams that end badly
  let c ← ready
  c.say (sub "b" "subscription { breaks }")
  let broke ← gets c 2
  c.say (sub "f" "subscription { refuses }")
  let refused ← get c
  c.say (sub "n" "subscription { nulls }")
  let nulls ← gets c 3
  let invalid ← [("subscription { nosuch }", "Cannot query field"), ("subscription { count(n: -1) }", "is negative"),
      ("subscription { a: count(n: 1) b: count(n: 1) }", "must select one field"),
      ("subscription { count(n: 1) @skip(if: true) }", "must select one field"),
      ("subscription { __typename }", "cannot select __typename"), ("{", "Syntax Error")].filterMapM fun (q, why) => do
    c.say (sub "x" q)
    let r ← get c
    return if hasSub r why && hasSub r "\"type\":\"error\"" then none else some (q, r)
  -- a connection used wrongly is closed with the protocol's code
  let closes ← [([sub "a" "{ hello }"], "4401"), ([init, init], "4429"), (["{\"type\":\"nonsense\"}"], "4400"),
      (["not json"], "4400"), ([init, "{\"type\":\"subscribe\",\"payload\":{\"query\":\"{hello}\"}}"], "4400"),
      ([init, sub "s" "subscription { messages(room: \"x\") { text } }", sub "s" "{ hello }"], "4409"),
      (["{\"type\":\"connection_init\",\"payload\":{\"token\":\"bad\"}}"], "4403"), ([], "4408")].filterMapM fun (ms, code) => do
    let c ← open_
    for m in ms do try c.say m catch _ => pure ()
    let mut last ← get c
    for _ in [0:5] do
      if !hasSub last "closed connection" then last ← get c
    return if hasSub last code then none else some (ms, last)
  -- messages whose members have the wrong type
  let payload (p : String) := s!"\{\"type\":\"subscribe\",\"id\":\"a\",\"payload\":{p}}"
  let shapes ← ["{\"type\":\"connection_init\",\"payload\":42}", "{\"type\":\"connection_init\",\"payload\":[]}",
      "{\"type\":\"ping\",\"payload\":true}", "{\"type\":\"pong\",\"payload\":\"x\"}", "[]", "{\"type\":1}",
      "{\"type\":\"complete\"}", "{\"type\":\"complete\",\"id\":1}", "{\"type\":\"subscribe\",\"id\":7,\"payload\":{\"query\":\"{hello}\"}}",
      payload "\"{hello}\"", payload "null", payload "{\"query\":1}", payload "{\"query\":\"{hello}\",\"variables\":[]}",
      payload "{\"query\":\"{hello}\",\"operationName\":3}", payload "{\"query\":\"{hello}\",\"extensions\":\"e\"}"].filterMapM fun m => do
    let c ← if hasSub m "connection_init" then open_ else ready
    c.say m
    let r ← get c
    return if hasSub r "(4400 " then none else some (m, r)
  -- null is as good as absent
  let c ← open_
  c.say "{\"type\":\"connection_init\",\"payload\":null}"
  let nullInit ← get c
  c.say (payload "{\"query\":\"{hello}\",\"variables\":null,\"operationName\":null,\"extensions\":null}")
  let nullMembers ← gets c 2
  Net.WebSocket.close c
  let allGone ← eventually (return (← messages.size) == 0)
  -- a resolver that has not returned takes its place, wanted or not
  let quiet ← eventually (return (← active.get) == 0)
  let c ← ready
  for (id, q) in [("w1", "{ wait }"), ("w2", "{ wait }"), ("w3", "subscription { slowStart }")] do
    c.say (sub id q)
    c.say (complete id)
  let full ← eventually (return (← gate.waiting.get) == 3)
  c.say (sub "w1" "{ wait }")
  let refusedMore ← get c
  Net.WebSocket.close c
  IO.sleep 100
  let held := ((← active.get), (← gate.waiting.get))
  gate.opened.set true
  let freed ← eventually (return (← active.get) == 0 && (← gate.waiting.get) == 0)
  -- at the limit, the place of an operation that has completed is free
  let c ← ready
  for i in [0:3] do c.say (sub s!"s{i}" "subscription { messages(room: \"x\") { text } }")
  let three ← eventually (return (← messages.size) == 3)
  c.say (sub "s3" "{ hello }")
  let fourth ← get c
  c.say (complete "s0")
  let freePlace ← eventually (return (← messages.size) == 2)
  IO.sleep 50
  let mut sequence : List String := []
  for i in [0:50] do
    c.say (sub s!"q{i}" "{ hello }")
    let got ← gets c 2
    if got != [next s!"q{i}" "{\"hello\":\"hi\"}", complete s!"q{i}"] then sequence := got ++ sequence
  Net.WebSocket.close c
  -- the handshake
  let handshake (hs : Array (String × String)) : IO String := do
    try let c ← Net.WebSocket.connect url hs; Net.WebSocket.close c; return "open" catch e => return toString e
  let noProtocol ← handshake #[]
  let foreign ← handshake (offer.push ("Origin", "https://elsewhere.example"))
  let own ← handshake (offer.push ("Origin", s!"http://127.0.0.1:{port}"))
  let head (hs : List (String × String)) := (Net.WebSocketServer.handshake (protocol := some "p")
    { method := .get, path := "/", query := "", body := .empty, headers := (hs ++
      [("sec-websocket-version", "13"), ("sec-websocket-key", "dGhlIHNhbXBsZSBub25jZQ==")]).toArray }).toOption.map String.fromUTF8!
  -- without a socket
  let http ← execute api "subscription { count(n: 1) }"
  let slow ← Topic.new (capacity := 2)
  let reader ← slow.subscribe
  for i in [1, 2, 3, 4] do slow.publish i
  let got ← (List.range 3).mapM fun _ => reader.next.toBaseIO
  let waiting ← Topic.new (α := Nat)
  let blocked ← waiting.subscribe
  let task ← IO.asTask (prio := .dedicated) blocked.next
  IO.sleep 50
  blocked.close; blocked.close
  let woke ← eventually (IO.hasFinished task)
  return group "GraphQL subscriptions" [
    it "connection_init is acknowledged" (acked == ack) acked,
    it "a subscription gives one response for each value, then completes"
      (counted == [next "a" "{\"count\":1}", next "a" "{\"count\":2}", next "a" "{\"count\":3}", complete "a"]) (toString counted),
    it "a query gives one response" (queried == [next "q" "{\"hello\":\"hi\"}", complete "q"]) (toString queried),
    it "an operation that is not valid gives an error and leaves the connection open"
      (hasSub badQuery "\"type\":\"error\"" && invalid.isEmpty) (toString invalid),
    it "ping is answered with its payload" (ponged == "{\"payload\":{\"n\":1},\"type\":\"pong\"}") ponged,
    it "what is published reaches the subscriptions that want it, with their selection"
      (subscribed && one == next "r1" "{\"messages\":{\"text\":\"one\"}}"
        && two == next "r2" "{\"m\":{\"room\":\"blue\",\"text\":\"two\"}}") s!"{one} {two}",
    it "complete closes the stream, and the id is free again"
      (stopped && reused == [next "r1" "{\"count\":1}", complete "r1"]) (toString reused),
    it "closing the connection closes its streams" (cleaned && allGone),
    it "a stream that fails ends with its error"
      (broke == [next "b" "{\"breaks\":1}", failed "b" "the feed broke"] && refused == failed "f" "no feed") s!"{broke} {refused}",
    it "a null value does not end the stream"
      (nulls == [next "n" "{\"nulls\":1}", next "n" "{\"nulls\":null}", complete "n"]) (toString nulls),
    it "wrong use of the protocol closes with its code" closes.isEmpty (toString closes),
    it "a member of the wrong type closes with 4400" shapes.isEmpty (toString shapes),
    it "null counts as absent" (nullInit == ack && nullMembers == [next "a" "{\"hello\":\"hi\"}", complete "a"]) (toString nullMembers),
    it "an operation completed while its resolver runs still counts towards the limit"
      (full && refusedMore == failed "w1" "Too many operations are running.") refusedMore,
    it "a closed connection counts for the server until its resolvers return"
      (quiet && held == (1, 3) && freed) (toString held),
    it "one operation over the limit is refused, and the connection stays"
      (three && freePlace && fourth == failed "s3" "Too many operations are running.") fourth,
    it "after `complete` arrives, the place is free" sequence.isEmpty (toString sequence),
    it "the subprotocol must be offered, and another site's page may not connect"
      (hasSub noProtocol "400" && hasSub foreign "403" && own == "open") s!"{noProtocol} | {foreign} | {own}",
    it "the 101 names the subprotocol if the client offered it"
      ((head [("sec-websocket-protocol", "o, p")]).any (hasSub · "Sec-WebSocket-Protocol: p\r\n")
        && (head []).any (!hasSub · "WebSocket-Protocol") && (head [("sec-websocket-protocol", "o")]).any (!hasSub · "WebSocket-Protocol")),
    it "over HTTP a subscription is refused" (hasSub http.compress "over a WebSocket only") http.compress,
    it "a subscriber that falls behind is cut off with an error"
      (match got with | [.ok (some 1), .ok (some 2), .error e] => hasSub (toString e) "Too many values" | _ => false),
    it "it is no longer counted" ((← slow.size) == 0),
    it "closing a stream wakes whoever waits for it" (woke && (← waiting.size) == 0),
    it "the schema has the subscriptions"
      (hasSub (api.sdl.toOption.getD "") "type Subscription {\n  messages(room: String!): Message!\n  count(n: Int!): Int!"
        && hasSub (← execute api "{ __schema { subscriptionType { name } } }").compress "\"name\":\"Subscription\"")
  ]

end GraphQLWsSpec

-- the server's threads are still running, so returning would not end the process
def main : IO Unit := do IO.Process.exit (← lspecIO (← GraphQLWsSpec.spec)).toUInt8
