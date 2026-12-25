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
  serial  : Nat := 0
  /-- The operations the client still wants to hear of. -/
  ops     : Std.HashMap String Running := {}
  /-- Threads at work. One whose operation the client has completed counts
      until it is done: a resolver cannot be interrupted. -/
  workers : Nat := 0

structure Options where
  /-- Looks at the request that opened the connection and the payload of
      `connection_init`; `false` closes the connection (4403). Browsers
      cannot set headers on a WebSocket, so tokens tend to come here. -/
  accept : Request → Json → IO Bool := fun _ _ => pure true
  /-- How long the client may take for `connection_init`. -/
  initTimeoutMs : Nat := 10000
  /-- How many operations a connection may have at once; one more gets an
      `error`. Each has a thread. An operation that the client completes
      counts until its resolver returns. -/
  maxOperations : Nat := 100
  /-- A client that takes nothing in for this long is dropped. -/
  sendTimeoutMs : Nat := 30000

private def message (type : String) (fields : List (String × Json) := []) : String :=
  (Json.mkObj (("type", .str type) :: fields)).compress

private def message' (id type : String) (payload : Option Json := none) : String :=
  message type ([("id", .str id)] ++ (payload.map (("payload", ·))).toList)

private def errorMessage (id why : String) : String :=
  message' id "error" (some (.arr #[Json.mkObj [("message", .str why)]]))

/-- Run one operation and send what it gives, all but its last message:
    that is the result. -/
private partial def serveOp (api : Api) (conn : WebSocketServer.Conn) (id query : String) (vars : Json)
    (opName : Option String) (op : Running) (running : IO Bool) : IO String := do
  let next (r : Json) : IO Unit := do if ← running then conn.sendText (message' id "next" (some r))
  let done := message' id "complete"
  let rec pump (s : Source Json) : IO String := do
    unless ← running do return done
    match ← s.next with
    | none => return done
    | some r => next r; pump s
  match ← request api query vars opName with
  | .error e => return errorMessage id e
  | .ok (.once r) => next r; return done
  | .ok (.stream s) =>
    try
      -- `pump` looks first whether the client has stopped it before there
      -- was a stream to stop
      op.stop.set s.close
      pump s
    finally s.close

/-- A member that is an object or null, or not there. -/
private def object? (j : Json) (k : String) : Except String (Option Json) :=
  match j.getObjVal? k with
  | .ok (.obj o) => .ok (some (.obj o))
  | .ok .null | .error _ => .ok none
  | .ok _ => .error s!"{k} must be an object"

/-- What a client may say. -/
private inductive ClientMessage where
  | init (payload : Option Json)
  | ping (payload : Option Json)
  | pong
  | subscribe (id query : String) (vars : Json) (opName : Option String)
  | complete (id : String)

private def ClientMessage.parse (t : String) : Except String ClientMessage := do
  let j ← (Json.parse t).mapError fun _ => "The message is not JSON"
  unless j matches .obj _ do throw "The message is not an object"
  let id : Except String String := match j.getObjVal? "id" with
    | .ok (.str s) => if s.isEmpty then throw "id is empty" else pure s
    | _ => throw "id must be a string"
  match j.getObjVal? "type" with
  | .ok (.str "connection_init") => return .init (← object? j "payload")
  | .ok (.str "ping") => return .ping (← object? j "payload")
  | .ok (.str "pong") => discard <| object? j "payload"; return .pong
  | .ok (.str "complete") => return .complete (← id)
  | .ok (.str "subscribe") =>
    let id ← id
    let some p ← object? j "payload" | throw "subscribe needs a payload"
    let .ok (.str query) := p.getObjVal? "query" | throw "query must be a string"
    let opName ← match p.getObjVal? "operationName" with
      | .ok (.str n) => pure (some n)
      | .ok .null | .error _ => pure none
      | .ok _ => throw "operationName must be a string"
    discard <| object? p "extensions"
    return .subscribe id query ((← object? p "variables").getD .null) opName
  | _ => throw "Unknown type of message"

/-- Serve one connection. -/
partial def session (api : Api) (opts : Options := {}) : WebSocketServer.Session := fun conn => do
  conn.io.setSendTimeout opts.sendTimeoutMs
  let state ← Std.Mutex.new ({} : State)
  let running (id : String) (serial : Nat) : IO Bool :=
    state.atomically do return (← get).ops[id]?.any (·.serial == serial)
  let ended ← Std.Condvar.new
  -- The lock is held while `last` goes out, so a client that has read it
  -- finds the id and the place free.
  let release (id : String) (serial : Nat) (last : String) : IO Unit := do
    state.atomically do
      let s ← get
      let was := s.ops[id]?.any (·.serial == serial)
      set { s with workers := s.workers - 1, ops := if was then s.ops.erase id else s.ops }
      -- it fails when the connection is gone, and there is no one to tell
      if was then discard (conn.sendText last).toBaseIO
    ended.notifyAll
  let subscribe (id query : String) (vars : Json) (opName : Option String) : IO Unit := do
    let stop ← IO.mkRef (pure () : IO Unit)
    let added : Except (IO Unit) Running ← state.atomically do
      let s ← get
      if s.ops.contains id then
        return .error (conn.close 4409 s!"Subscriber for {id.take 20} already exists")
      if s.workers ≥ opts.maxOperations then
        return .error (conn.sendText (errorMessage id "Too many operations are running."))
      let op : Running := { serial := s.serial, stop }
      set { serial := s.serial + 1, ops := s.ops.insert id op, workers := s.workers + 1 : State }
      return .ok op
    match added with
    | .error refuse => refuse
    | .ok op =>
      discard <| IO.asTask (prio := .dedicated) do
        let last ← try serveOp api conn id query vars opName op (running id op.serial)
          catch e => pure (errorMessage id (toString e))
        release id op.serial last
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
    match ← conn.recv deadline with
    | none => unless ← conn.isClosed do conn.close 4408 "Connection initialisation timeout"
    | some (.binary _) => conn.close 4400 "Messages are text"
    | some (.text t) =>
      match ClientMessage.parse t with
      | .error why => conn.close 4400 why
      | .ok (.init payload) =>
        if ready then conn.close 4429 "Too many initialisation requests"
        else if ← opts.accept conn.request (payload.getD .null) then
          conn.sendText (message "connection_ack")
          loop 0 true
        else conn.close 4403 "Forbidden"
      | .ok (.ping payload) =>
        conn.sendText (message "pong" (payload.map (("payload", ·))).toList)
        loop deadline ready
      | .ok .pong => loop deadline ready
      | .ok (.subscribe id query vars opName) =>
        unless ready do return ← conn.close 4401 "Unauthorized"
        subscribe id query vars opName
        unless ← conn.isClosed do loop deadline ready
      | .ok (.complete id) => complete id; loop deadline ready
  try loop ((← IO.monoMsNow) + opts.initTimeoutMs) false
  finally
    let ops ← state.atomically <| modifyGet fun s => (s.ops.toList, { s with ops := {} })
    for (_, op) in ops do
      let stop ← op.stop.get
      try stop catch _ => pure ()
    conn.close
    conn.io.close
    -- The connection counts towards the server's `maxConnections` until its
    -- last resolver returns, or connecting again and again would get round
    -- `maxOperations`.
    state.atomicallyOnce ended (return (← get).workers == 0) (pure ())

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
