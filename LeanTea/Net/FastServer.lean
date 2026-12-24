module

public import LeanTea.Net.Http

public section

/-! # LeanTea.Net.FastServer — POSIX-native HTTP/1.1 with SO_REUSEPORT

An alternative to `LeanTea.Net.Server` (which is `Std.Async.TCP` on
top of libuv). This one calls `socket(2)` / `accept(2)` / `recv(2)` /
`send(2)` directly through `c/leantea_fastnet.c`, then dispatches to
N accept-worker threads bound to the same port via `SO_REUSEPORT`.

## Why bypass `Std.Async.TCP`?

`Std.Async.TCP` returns an `AsyncTask` for every recv/send. Each
`.block` on that task hops through libuv → task wake → Lean fiber.
Under sustained keep-alive load our benchmarks put that hop at
100-500 µs — a hard ceiling around 6-7 k RPS regardless of
`LEAN_NUM_THREADS`.

The blocking model here is simpler and faster:

1. `bindReusePort` on each worker returns its own listener fd, and
   the kernel round-robins accept()s across them.
2. Each worker parks in the kernel on `accept()`, wakes on a client,
   handles it inline (parse → handler → serialize → send), and loops.
3. `LEAN_NUM_THREADS` controls the actual accept-loop count.

The trade: connections are pinned to whichever worker accepted them.
Long-blocking handlers can starve one worker's queue while others
sit idle. That's fine for the stateless request/response pattern the
`Handler` type already assumes. -/

namespace LeanTea.Net.FastServer

open LeanTea.Net.Http

/-! ## POSIX socket primitives — thin `@[extern]` bindings. -/

/-- Create a listener socket with `SO_REUSEADDR + SO_REUSEPORT + TCP_NODELAY`,
    bind to `INADDR_ANY:port`, and `listen(1024)`. Returns the fd. -/
@[extern "lean_ft_bind_reuseport"]
opaque bindReusePort (port : UInt16) : IO UInt32

/-- Block until one client connects, returning its fd. `TCP_NODELAY`
    is applied to the accepted socket too (the listener option doesn't
    propagate on macOS). -/
@[extern "lean_ft_accept_one"]
opaque acceptOne (listener : UInt32) : IO UInt32

/-- One blocking `recv`. Returns whatever the kernel hands over up to
    `max` bytes; empty ByteArray means EOF. -/
@[extern "lean_ft_recv_bytes"]
opaque recvBytes (fd : UInt32) (max : UInt32) : IO ByteArray

/-- Make a blocking `recvBytes` on `fd` fail after `milliseconds`
    (`SO_RCVTIMEO`; must be positive). Sends are not affected. -/
@[extern "lean_ft_set_recv_timeout"]
opaque setRecvTimeout (fd : UInt32) (milliseconds : UInt32) : IO Unit

/-- Make a blocking `sendBytes` on `fd` fail when the client takes no
    bytes for `milliseconds` (`SO_SNDTIMEO`; must be positive). -/
@[extern "lean_ft_set_send_timeout"]
opaque setSendTimeout (fd : UInt32) (milliseconds : UInt32) : IO Unit

/-- Write-all: retries on partial write and EINTR. -/
@[extern "lean_ft_send_bytes"]
opaque sendBytes (fd : UInt32) (bytes : ByteArray) : IO Unit

/-- Half-close the write side. Lets the client read the final response
    bytes before the connection tears down. -/
@[extern "lean_ft_shutdown"]
opaque shutdownFd (fd : UInt32) : IO Unit

/-- Release the descriptor. -/
@[extern "lean_ft_close"]
opaque closeFd (fd : UInt32) : IO Unit

/-! ## Per-connection loop

`readOneRequest` reads until `\r\n\r\n` + Content-Length bytes are in
hand; then we split off the current request, keep the tail as
`leftover` for the next iteration, and call the handler. Same shape
as `Std.Async.TCP` server, just without the async hop. -/

/-- Header section cap (64 KB) and total-request cap (8 MB). Without
    these a client can pin unbounded memory — a huge Content-Length, or
    headers that never terminate — since `acc` grows on every recv. Same
    limits the reactor's C path enforces. -/
private def maxHeaderBytes : Nat := 64 * 1024
private def maxRequestBytes : Nat := 8 * 1024 * 1024

/-- What reading one request ended with (see `Server`'s `Recv`). -/
private inductive Recv where
  | request (raw next : ByteArray)
  | refuse (status : Status)
  | closed

/-- One receive that gives up at `deadline` (monotonic ms): empty on EOF;
    past the deadline the receive fails and the connection is dropped. -/
private def recvBefore (fd : UInt32) (deadline : Nat) : IO ByteArray := do
  let now ← IO.monoMsNow
  if now ≥ deadline then return .empty
  setRecvTimeout fd (min (deadline - now) (UInt32.size - 1)).toUInt32
  recvBytes fd 8192

/-- Read until `acc` holds one whole request, by the absolute `deadline`. -/
private partial def readOneRequest (fd : UInt32) (acc : ByteArray) (deadline : Nat)
    : IO Recv := do
  match splitHeaders acc with
  | some (headersStr, bodySoFar) =>
    let headBytes := headersStr.toUTF8
    if headBytes.size + 4 > maxHeaderBytes then return .refuse .requestHeaderFieldsTooLarge
    match requestBodyLength headersStr with
    | .error status => return .refuse status
    | .ok cl =>
    -- Reject an over-large request rather than buffer it whole.
    if headBytes.size + 4 + cl > maxRequestBytes then return .refuse .contentTooLarge
    if bodySoFar.size ≥ cl then
      let reqEnd := headBytes.size + 4 + cl
      return .request (acc.extract 0 reqEnd) (acc.extract reqEnd acc.size)
    else
      let chunk ← recvBefore fd deadline
      if chunk.size == 0 then return .closed
      readOneRequest fd (acc ++ chunk) deadline
  | none =>
    -- No header terminator yet. Bound the wait so a client that never
    -- sends "\r\n\r\n" can't grow `acc` without limit (slowloris).
    if acc.size > maxHeaderBytes then return .refuse .requestHeaderFieldsTooLarge
    let chunk ← recvBefore fd deadline
    if chunk.size == 0 then return .closed
    readOneRequest fd (acc ++ chunk) deadline

private def wantsClose (req : Request) : Bool :=
  let conn := (req.header? "connection").getD ""
  let l := conn.toLower
  if l.trimAscii.toString == "close" then true
  else if req.version.startsWith "HTTP/1.0" && l != "keep-alive" then true
  else false

private def annotateConnection (resp : Response) (close : Bool) : Response :=
  let already := resp.headers.any (fun (n, _) => n.toLower == "connection")
  if already then resp
  else
    let v := if close then "close" else "keep-alive"
    { resp with headers := resp.headers.push ("connection", v) }

private partial def handleConnLoop (handler : Handler) (fd : UInt32)
    (leftover : ByteArray) (requestTimeoutMs : Nat) : IO Unit := do
  -- 0 means the default, as in `ReactorServer` (not "close at once").
  let deadline := (← IO.monoMsNow) + (if requestTimeoutMs == 0 then 30000 else requestTimeoutMs)
  match ← readOneRequest fd leftover deadline with
  | .closed => shutdownFd fd
  | .refuse status =>
    sendBytes fd (annotateConnection (Response.framingError status) true).toBytes
    shutdownFd fd
  | .request raw next =>
    let body : ByteArray :=
      match baFindSeq raw CRLFCRLF with
      | some h => raw.extract (h + 4) raw.size
      | none   => .empty
    let (resp, close) ← match parseRequest raw body with
      | some req =>
        let c := wantsClose req
        let r ← try handler req
                catch e => pure (Response.serverError s!"handler: {e}")
        pure (r, c)
      | none => pure (Response.badRequest, true)
    let resp := annotateConnection resp close
    sendBytes fd resp.toBytes
    if close then shutdownFd fd
    else handleConnLoop handler fd next requestTimeoutMs

private def handleConn (handler : Handler) (fd : UInt32) (requestTimeoutMs : Nat)
    (sendTimeoutMs : Nat) : IO Unit := do
  try
    if sendTimeoutMs > 0 then setSendTimeout fd sendTimeoutMs.toUInt32
    handleConnLoop handler fd .empty requestTimeoutMs
  catch _ => pure ()
  closeFd fd

/-! ## Accept-worker loops

Two design points behind the loop shape below:

1. Each accepted connection is handed off to a fresh `IO.asTask` so
   the accept worker can immediately return to `accept()`. If we
   handled the connection inline, keep-alive would pin one connection
   per worker and any concurrency past `workers` would deadlock in
   the OS accept queue.
2. The handler task uses the C blocking recv/send — no libuv hop. It
   does spend a worker thread while parked in the kernel, but that's
   also true of the async version; the difference is we avoid
   ~100-500 µs of scheduler overhead per syscall. -/

/-- Hand `client` to its own dedicated thread, or — when `maxConnections`
    are being served already, across all workers — answer `503` and close
    it. The thread is dedicated because the connection blocks in `recv` /
    `send`: on the shared task pool, a few hundred idle clients would take
    every worker and stall the rest of the program. -/
private def admit (active : IO.Ref Nat) (maxConnections : Nat)
    (serveOne : IO Unit) (client : UInt32) : IO Unit := do
  let n ← active.modifyGet fun n => (n, n + 1)
  if n ≥ maxConnections then
    active.modify (· - 1)
    try
      setSendTimeout client 1000
      sendBytes client (annotateConnection { status := .serviceUnavailable, body := "server busy\n".toUTF8 } true).toBytes
      shutdownFd client
    catch _ => pure ()
    closeFd client
  else
    discard <| IO.asTask (prio := .dedicated) (try serveOne finally active.modify (· - 1))

private partial def acceptLoop (listener : UInt32) (handler : Handler) (requestTimeoutMs : Nat)
    (active : IO.Ref Nat) (maxConnections sendTimeoutMs : Nat) : IO Unit := do
  -- A failed accept (out of descriptors, a connection reset while queued)
  -- must not end the loop: wait a little and try again.
  match ← (acceptOne listener).toBaseIO with
  | .ok client =>
    admit active maxConnections
      (handleConn handler client requestTimeoutMs sendTimeoutMs) client
  | .error _ => IO.sleep 50
  acceptLoop listener handler requestTimeoutMs active maxConnections sendTimeoutMs

/-- Serve `handler` on `port` with `workers` accept threads, each
    bound to the port via `SO_REUSEPORT`. The main thread parks on
    the first worker; the rest run as `IO.asTask`s.

    `workers` defaults to `1` — bump it (usually to `LEAN_NUM_THREADS`
    or physical core count) for real load. Above ~core count you get
    diminishing returns as the kernel-level accept queue is already
    saturated.

    `requestTimeoutMs` (0 = the default 30 s) bounds how long one request may take to
    arrive, counted from when the worker starts waiting for it; trickling
    bytes does not extend it.

    At most `maxConnections` connections are served at once (all workers
    together); one more is answered `503` and closed. A client that takes
    no bytes of a response for `sendTimeoutMs` (0 = no limit) loses its
    connection. -/
def serve (port : UInt16 := 8001) (workers : Nat := 1) (handler : Handler)
    (requestTimeoutMs : Nat := 30000) (maxConnections : Nat := 1024)
    (sendTimeoutMs : Nat := 30000)
    : IO Unit := do
  IO.eprintln s!"fastserving on http://0.0.0.0:{port}/ (workers={workers})"
  let active ← IO.mkRef 0
  -- Spawn (workers - 1) background workers, then run one on this thread.
  let tail : Nat := if workers == 0 then 0 else workers - 1
  for _ in [0:tail] do
    let _ ← IO.asTask (prio := .dedicated) do
      let listener ← bindReusePort port
      acceptLoop listener handler requestTimeoutMs active maxConnections sendTimeoutMs
  let listener ← bindReusePort port
  acceptLoop listener handler requestTimeoutMs active maxConnections sendTimeoutMs

end LeanTea.Net.FastServer
