module

public import LeanTea.GraphQL.Op
public import LeanTea.Net.HttpClient
public import LeanTea.Net.TlsClient
public import LeanTea.Net.WebSocket
public import Std.Sync.Channel

public section

/-! # A GraphQL client whose requests are the Lean types

```lean
structure User where id : Nat; name : String  deriving FromJson, Schema
structure UserArgs where id : Nat             deriving ToJson, Schema

def user : GraphQL.Query UserArgs User := ⟨"user"⟩
def messages : GraphQL.Subscription NoArgs Message := ⟨"messages"⟩

let client : GraphQL.Client := { url := "https://api.example/graphql" }
let u ← client.call user { id := 1 }          -- a `User`, or it throws

let s ← client.subscribe messages {}
while true do
  match ← s.next with
  | some r => IO.println (← r.get).text
  | none => break
```

No GraphQL text is written by hand: `Op.document` makes it from the types
(`LeanTea/GraphQL/Op.lean`). -/

namespace LeanTea.GraphQL

open Lean (Json ToJson FromJson)
open LeanTea.Net

structure Client where
  /-- `http://` or `https://`. -/
  url : String
  /-- For subscriptions: `ws://`. There is no TLS there yet. -/
  wsUrl : String := if url.startsWith "http://" then "ws://" ++ (url.drop 7).toString else ""
  /-- Sent with every request, and when a WebSocket opens. -/
  headers : Array (String × String) := #[]
  /-- The payload of `connection_init`, where many servers look for a
      token. It must be an object. -/
  init : Option Json := none
  /-- For `https://`. -/
  timeoutMs : Nat := 10000

namespace Client

/-- The request object for an operation. -/
def request (op : Op kind α β) [ToJson α] [Schema α] [Schema β] (args : α) : Except String Json := do
  return Json.mkObj [("query", .str (← op.document)), ("operationName", .str op.name),
    ("variables", Lean.toJson args)]

private def orThrow (what : String) : Except String α → IO α
  | .ok a => pure a
  | .error e => throw <| IO.userError s!"GraphQL {what}: {e}"

/-- Any operation, sent over HTTP. -/
private def post (c : Client) (op : Op kind α β) [ToJson α] [Schema α] [Schema β] [FromJson β]
    (args : α) : IO (Reply β) := do
  let body := (← orThrow op.name (request op args)).compress.toUTF8
  let headers := #[("Content-Type", "application/json"),
    ("Accept", "application/graphql-response+json, application/json;q=0.9")] ++ c.headers
  let res ← if c.url.startsWith "https://" then
      TlsClient.requestUrl .post c.url body headers c.timeoutMs
    else do
      let some u := HttpClient.parseUrl c.url | throw <| IO.userError s!"GraphQL: bad URL {c.url}"
      HttpClient.request .post u body headers
  -- a server may send its errors with a status of 4xx or 5xx, so the body decides
  match Json.parse res.bodyText >>= op.reply with
  | .ok r => return r
  | .error e => throw <| IO.userError s!"GraphQL {op.name}: HTTP {res.status}: {e}: {(res.bodyText.take 200).toString}"

/-- An operation that is answered once. -/
class Once (kind : OpKind) where
instance : Once .query := ⟨⟩
instance : Once .mutation := ⟨⟩

/-- Run a query or a mutation. The server's errors are in the reply; it
    throws when there is no answer, or one that does not fit the types. -/
def send (c : Client) (op : Op kind α β) [Once kind] [ToJson α] [Schema α] [Schema β] [FromJson β]
    (args : α) : IO (Reply β) := c.post op args

/-- `send`, for the value alone: any error is thrown. -/
def call (c : Client) (op : Op kind α β) [Once kind] [ToJson α] [Schema α] [Schema β] [FromJson β]
    (args : α) : IO β := do (← c.send op args).get

/-! ## Subscriptions -/

private def message (type : String) (fields : List (String × Json) := []) : String :=
  (Json.mkObj (("type", .str type) :: fields)).compress

/-- Read what the server sends for operation `1` and hand it to `push`,
    until the operation ends or `push` says that no one is reading. -/
private partial def readAll (ws : WebSocket.Conn) (request : Json) (push : Json → IO Bool) : IO Unit := do
  let j ← orThrow "over a WebSocket" (Json.parse (← WebSocket.recvText ws))
  let payload := (j.getObjVal? "payload").toOption
  match (j.getObjValAs? String "type").toOption with
  | some "connection_ack" =>
    WebSocket.sendText ws (message "subscribe" [("id", .str "1"), ("payload", request)])
    readAll ws request push
  | some "ping" =>
    WebSocket.sendText ws (message "pong" (payload.map (("payload", ·))).toList)
    readAll ws request push
  | some "next" => if ← push (payload.getD .null) then readAll ws request push
  | some "error" => discard <| push (Json.mkObj [("errors", payload.getD .null)])
  | some "complete" => pure ()
  | _ => readAll ws request push

/-- Start a subscription over a WebSocket of its own
    (`graphql-transport-ws`). It gives a reply for each event, and closing
    it closes the connection. When the server refuses the operation, the
    last reply has its errors; `next` throws if the connection breaks.

    It returns once the connection is open, so an event right after may
    come too soon for the server to have started. -/
def subscribe (c : Client) (op : Subscription α β) [ToJson α] [Schema α] [Schema β] [FromJson β]
    (args : α) : IO (Source (Reply β)) := do
  let request ← orThrow op.name (request op args)
  unless c.wsUrl.startsWith "ws://" do
    throw <| IO.userError s!"GraphQL {op.name}: a subscription needs a ws:// URL (wsUrl)"
  let ws ← WebSocket.connect c.wsUrl (c.headers.push ("Sec-WebSocket-Protocol", "graphql-transport-ws"))
  -- a reader that is slow holds up the server, not the memory here
  let events ← Std.CloseableChannel.Sync.new (α := Except IO.Error Json) (some 16)
  let push (x : Except IO.Error Json) : IO Bool := do
    match ← (events.send x).toBaseIO with
    | .ok _ => return true
    | .error _ => return false
  let finish : IO Unit := do
    discard events.close.toBaseIO
    try WebSocket.close ws catch _ => pure ()
  try WebSocket.sendText ws (message "connection_init" (c.init.map (("payload", ·))).toList)
  catch e => finish; throw e
  let _ ← IO.asTask (prio := .dedicated) do
    try readAll ws request (push ∘ .ok) catch e => discard (push (.error e))
    finish
  return {
    next := do
      match ← events.recv with
      | none => return none
      | some (.error e) => throw e
      | some (.ok j) => return some (← orThrow op.name (op.reply j))
    close := finish }

end Client

end LeanTea.GraphQL
