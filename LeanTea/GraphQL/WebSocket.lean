module

public import LeanTea.GraphQL.Exec
public import LeanTea.Net.WebSocketServer
public import Std.Data.HashMap

public section

/-! # GraphQL over a WebSocket

The `graphql-transport-ws` protocol, which the usual clients speak. One
connection carries many operations, each under an id of the client's:

    client                          server
    connection_init {payload?}  →
                                ←   connection_ack
    subscribe {id, payload}     →
                                ←   next {id, payload}, any number
    complete {id}   →    or     ←   complete {id} or error {id, payload}

Queries and mutations work too; they give one `next`. -/

namespace LeanTea.GraphQL

open Lean (Json)
open LeanTea.Net LeanTea.Net.Http

namespace Ws

def protocol : String := "graphql-transport-ws"

/-- An operation that is running. -/
private structure Running where
  serial : Nat
  /-- Unblocks its stream, once it has one. -/
  stop   : IO.Ref (IO Unit)

private structure State where
  serial : Nat := 0
  ops    : Std.HashMap String Running := {}

structure Options where
  /-- Looks at the request that opened the connection and the payload of
      `connection_init`; `false` closes the connection (4403). Browsers
      cannot set headers on a WebSocket, so tokens tend to come here. -/
  accept : Request → Json → IO Bool := fun _ _ => pure true
  /-- How long the client may take for `connection_init`. -/
  initTimeoutMs : Nat := 10000
  /-- How many operations a connection may have at once. Each has a thread. -/
  maxOperations : Nat := 100
  /-- A client that takes nothing in for this long is dropped. -/
  sendTimeoutMs : Nat := 30000

private def message (type : String) (fields : List (String × Json) := []) : String :=
  (Json.mkObj (("type", .str type) :: fields)).compress

/-- Run one operation and send what it gives. `finish` says whether the
    operation was still running, and ends it; only then may its last
    message go out. -/
private partial def serveOp (api : Api) (conn : WebSocketServer.Conn) (id query : String) (vars : Json)
    (opName : Option String) (op : Running) (running finish : IO Bool) : IO Unit := do
  let send (type : String) (payload : Option Json) : IO Unit :=
    conn.sendText (message type ([("id", .str id)] ++ (payload.map (("payload", ·))).toList))
  let fail (e : String) : IO Unit := do
    if ← finish then send "error" (some (.arr #[Json.mkObj [("message", .str e)]]))
  let rec pump (s : Source Json) : IO Unit := do
    match ← s.next.toBaseIO with
    | .error e => fail (toString e)
    | .ok none => if ← finish then send "complete" none
    | .ok (some r) => if ← running then do send "next" (some r); pump s
  match ← request api query vars opName with
  | .error e => fail e
  | .ok (.once r) => if ← running then do
      send "next" (some r)
      if ← finish then send "complete" none
  | .ok (.stream s) =>
    try
      op.stop.set s.close
      -- the client may have stopped it before there was a stream to stop
      if ← running then pump s
    finally s.close

/-- Serve one connection. -/
partial def session (api : Api) (opts : Options := {}) : WebSocketServer.Session := fun conn => do
  conn.io.setSendTimeout opts.sendTimeoutMs
  let state ← Std.Mutex.new ({} : State)
  let running (id : String) (serial : Nat) : IO Bool :=
    state.atomically do return (← get).ops[id]?.any (·.serial == serial)
  let finish (id : String) (serial : Nat) : IO Bool :=
    state.atomically do
      let was := (← get).ops[id]?.any (·.serial == serial)
      if was then modify fun s => { s with ops := s.ops.erase id }
      return was
  let subscribe (id query : String) (vars : Json) (opName : Option String) : IO Unit := do
    let stop ← IO.mkRef (pure () : IO Unit)
    let added : Except (Nat × String) Running ← state.atomically do
      let s ← get
      if s.ops.contains id then return .error (4409, s!"Subscriber for {id.take 40} already exists")
      if s.ops.size ≥ opts.maxOperations then return .error (4429, "Too many operations")
      let op : Running := { serial := s.serial, stop }
      set { serial := s.serial + 1, ops := s.ops.insert id op : State }
      return .ok op
    match added with
    | .error (code, why) => conn.close code why
    | .ok op =>
      let run := serveOp api conn id query vars opName op (running id op.serial) (finish id op.serial)
      discard <| IO.asTask (prio := .dedicated) do
        -- it fails when the connection is gone, and there is no one to tell
        try run catch _ => discard (finish id op.serial)
  let complete (id : String) : IO Unit := do
    let op ← state.atomically do
      let s ← get
      set { s with ops := s.ops.erase id }
      return s.ops[id]?
    match op with
    | some op =>
      let stop ← op.stop.get
      stop
    | none => pure ()
  let rec loop (deadline : Nat) (ready : Bool) : IO Unit := do
    let bad (why : String) : IO Unit := conn.close 4400 why
    match ← conn.recv deadline with
    | none => unless ← conn.isClosed do conn.close 4408 "Connection initialisation timeout"
    | some (.binary _) => bad "Messages are text"
    | some (.text t) =>
      let .ok j := Json.parse t | bad "The message is not JSON"
      let str (k : String) := (j.getObjValAs? String k).toOption
      let payload := j.getObjVal? "payload" |>.toOption
      match str "type" with
      | some "connection_init" =>
        if ready then conn.close 4429 "Too many initialisation requests"
        else if ← opts.accept conn.request (payload.getD .null) then
          conn.sendText (message "connection_ack")
          loop 0 true
        else conn.close 4403 "Forbidden"
      | some "ping" => conn.sendText (message "pong" (payload.map (("payload", ·))).toList); loop deadline ready
      | some "pong" => loop deadline ready
      | some "subscribe" =>
        unless ready do return ← conn.close 4401 "Unauthorized"
        let some id := (str "id").filter (!·.isEmpty) | bad "subscribe needs an id"
        let some p := payload | bad "subscribe needs a payload"
        let .ok query := p.getObjValAs? String "query" | bad "The payload has no query"
        subscribe id query ((p.getObjVal? "variables").toOption.getD .null)
          (p.getObjValAs? String "operationName").toOption
        loop deadline ready
      | some "complete" =>
        let some id := str "id" | bad "complete needs an id"
        complete id
        loop deadline ready
      | _ => bad "Unknown type of message"
  try loop ((← IO.monoMsNow) + opts.initTimeoutMs) false
  finally
    let ops ← state.atomically <| modifyGet fun s => (s.ops.toList, { s with ops := {} })
    for (_, op) in ops do
      let stop ← op.stop.get
      try stop catch _ => pure ()

end Ws

/-- Serve `api` over a WebSocket at `path`; give it to the server as `ws`:

    ```lean
    serveConcurrent 8080 "127.0.0.1" (GraphQL.handler api next) (ws := GraphQL.router api)
    ```
    A browser sends the user's cookies along when any page opens a socket,
    so only pages of the server's own origin may, or those in `origins`
    (`https://app.example`) if it is not empty. -/
def router (api : Api) (path : String := "/graphql") (origins : List String := [])
    (opts : Ws.Options := {}) : WebSocketServer.Router := fun req => do
  if req.path != path then return none
  let refused := Response.text .badRequest s!"websocket: this server speaks {Ws.protocol}\n"
  let answer : WebSocketServer.Router := fun req =>
    if (WebSocketServer.offeredProtocols req).contains Ws.protocol then
      pure (some (.ok (Ws.session api opts) Ws.protocol))
    else pure (some (.error refused))
  if origins.isEmpty then (answer.sameOrigin) req else answer.allowOrigins origins req

end LeanTea.GraphQL
