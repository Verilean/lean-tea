module

public import Std.Async.TCP
public import Std.Async.Timer
public import Std.Sync.CancellationToken
public import LeanTea.Net.Sock

public section

/-! # LeanTea.Net.Transport — one connected byte stream, TCP or Unix

The HTTP server loop, the WebSocket server and the proxy read and write
through this, so the same code serves a libuv TCP socket (`ofTcp`) and a
plain descriptor, Unix or TCP (`ofFd`, `LeanTea.Net.Sock`, blocking).

They differ in one way that matters to a relay: `close` on a descriptor
wakes a task blocked in `send` (a peer that stopped reading), while a
libuv socket cannot interrupt a send already under way (`Std.Async.TCP`
has no close). `LeanTea.Auth.Proxy` therefore runs on descriptors. -/

namespace LeanTea.Net

open Std.Async
open Std.Async.TCP

structure Transport where
  /-- One receive. `none` when the peer closed, on an error, or once
      `deadline` (monotonic ms, `IO.monoMsNow`; 0 = no deadline) passes. -/
  recv     : (deadline : Nat) → IO (Option ByteArray)
  send     : ByteArray → IO Unit
  /-- Stop sending; the peer then reads end of stream. -/
  shutdownWrite : IO Unit
  /-- Done with the connection, both ways. -/
  close    : IO Unit
  /-- The user id of the peer, on a Unix socket. -/
  peerUid  : Option Nat := none
  /-- Make a `send` the peer does not take in for this many ms fail
      (0: no limit). On a libuv socket the send that timed out keeps its
      buffer until the socket goes, but the caller is free to close. -/
  setSendTimeout : Nat → IO Unit := fun _ => pure ()

namespace Transport

/-- A TCP connection accepted or opened through `Std.Async.TCP`.

    `close` cancels a token every `recv` also waits on, so a task waiting
    to receive returns `none` at once instead of waiting for the peer.
    It starts the shutdown without waiting for it, since the shutdown
    waits for queued sends. What it cannot do is interrupt a `send`
    already waiting for a peer that does not read: `Std.Async.TCP` has no
    close, and the socket is released only when no longer referenced.
    Use `ofFd` where that matters. -/
def ofTcp (client : Socket.Client) : IO Transport := do
  let closed ← Std.CancellationToken.new
  let sendLimitMs ← IO.mkRef (0 : Nat)
  -- Set when a send timed out with part of it possibly queued.
  let broken ← IO.mkRef false
  return {
    recv := fun deadline => do
      if ← closed.isCancelled then return none
      try
        let now ← IO.monoMsNow
        if deadline != 0 && now ≥ deadline then return none
        let wait : Async (Option ByteArray) := do
          let stop := Selectable.case closed.selector (fun _ => pure none)
          let data := Selectable.case (client.recvSelector 65536) pure
          if deadline == 0 then
            Selectable.one #[data, stop]
          else
            let timer ← Selector.sleep (Std.Time.Millisecond.Offset.ofNat (deadline - now))
            -- The selector cancels whichever cases lose.
            Selectable.one #[data, stop, .case timer (fun _ => pure none)]
        wait.block
      catch _ => return none
    send := fun b => do
      if ← closed.isCancelled then throw (IO.userError "send: connection closed")
      if ← broken.get then throw (IO.userError "send: an earlier send timed out")
      let ms ← sendLimitMs.get
      if ms == 0 then (client.send b).block
      else
        /- Each 64 KiB must go within `ms` (a floor on the rate, about
           2 KiB/s at the default 30 s), not all of `b`: a large answer to
           a client that reads steadily must not be cut off. So the bytes
           go in chunks, each with its own limit. The send runs in the background and ends a
           token; the select waits for the token or the timer, and drops
           the timer when the send wins. -/
        let chunk := 64 * 1024
        let mut off := 0
        while off < b.size do
          let piece := b.extract off (off + chunk)
          let failed ← IO.mkRef (none : Option IO.Error)
          let sent : Async Bool := do
            let done ← Std.CancellationToken.new
            discard <| MonadAsync.async (t := AsyncTask) (do
              try client.send piece catch e => failed.set (some e)
              done.cancel)
            let timer ← Selector.sleep (Std.Time.Millisecond.Offset.ofNat ms)
            Selectable.one #[.case done.selector (fun _ => pure true),
                             .case timer (fun _ => pure false)]
          unless ← sent.block do
            -- Part of `b` may be queued: nothing may follow it on this
            -- stream, or the peer would read a broken message.
            broken.set true
            throw (IO.userError s!"send: the peer took nothing in for {ms} ms")
          if let some e ← failed.get then throw e
          off := off + chunk
    setSendTimeout := fun ms => sendLimitMs.set ms
    shutdownWrite := try (client.shutdown).block catch _ => pure ()
    close := do
      if ← closed.isCancelled then return
      closed.cancel
      -- Started, not awaited: it completes after queued sends.
      try discard client.native.shutdown catch _ => pure () }

/-- The descriptor calls `ofFd` makes; tests replace them to control the
    order in which concurrent calls finish. -/
structure FdOps where
  recv           : UInt32 → UInt32 → UInt32 → IO ByteArray := fun fd n t => Sock.recv fd n t
  send           : UInt32 → ByteArray → IO Unit := fun fd b => Sock.send fd b
  shutdown       : UInt32 → UInt8 → IO Unit := fun fd how => Sock.shutdown fd how
  close          : UInt32 → IO Unit := fun fd => Sock.close fd
  setSendTimeout : UInt32 → UInt32 → IO Unit := fun fd ms => Sock.setSendTimeout fd ms

/-- State of a descriptor shared by every call on it and `close`. -/
private structure FdState where
  closed   : Bool := false
  users    : Nat := 0
  released : Bool := false

/-- A connected descriptor, Unix or TCP; `close` releases it.

    `close` may run while another task waits in `recv` or `send` (a relay
    closes both ends when one side finishes). It shuts the socket down,
    which wakes that task, and the descriptor is released only once no
    task is inside `recv` or `send`, and `close` itself has finished its
    shutdown: a descriptor number closed while still in use could be
    reused by another connection, and the call would reach that one. -/
def ofFd (fd : UInt32) (peerUid : Option Nat := none) (ops : FdOps := {}) : IO Transport := do
  let st ← IO.mkRef ({} : FdState)
  let release : IO Unit := do
    let go ← st.modifyGet fun s =>
      if s.closed && s.users == 0 && !s.released then (true, { s with released := true })
      else (false, s)
    if go then try ops.close fd catch _ => pure ()
  -- Every call that uses the descriptor holds it between `enter` and
  -- `leave`; it is released when closed and no longer held.
  let enter : IO Bool := st.modifyGet fun s =>
    if s.closed then (false, s) else (true, { s with users := s.users + 1 })
  let leave : IO Unit := do
    st.modify fun s => { s with users := s.users - 1 }
    release
  let recvOnce (deadline : Nat) : IO (Option ByteArray) := do
    let timeout ← if deadline == 0 then pure 0 else do
      let now ← IO.monoMsNow
      pure (if now ≥ deadline then 0 else deadline - now)
    if deadline != 0 && timeout == 0 then return none
    try
      let b ← ops.recv fd 65536 timeout.toUInt32
      return if b.isEmpty then none else some b
    catch _ => return none
  return {
    recv := fun deadline => do
      if !(← enter) then return none
      try recvOnce deadline finally leave
    send := fun b => do
      if !(← enter) then throw (IO.userError "send: connection closed")
      try ops.send fd b finally leave
    shutdownWrite := do
      if ← enter then
        try ops.shutdown fd 1 catch _ => pure ()
        leave
    close := do
      -- Marking it closed and taking a hold for the shutdown is one step,
      -- so a call finishing meanwhile cannot release it under us.
      let first ← st.modifyGet fun s =>
        if s.closed then (false, s) else (true, { s with closed := true, users := s.users + 1 })
      if !first then return
      try ops.shutdown fd 2 catch _ => pure ()
      leave
    peerUid
    setSendTimeout := fun ms => do
      if ← enter then
        try ops.setSendTimeout fd ms.toUInt32 finally leave }

/-- Connect to the Unix socket at `path`. -/
def connectUnix (path : String) : IO Transport := do
  ofFd (← Sock.connectUnix path)

/-- Connect over TCP to an IPv4 address, as a descriptor. -/
def connectTcp (host : String) (port : UInt16) : IO Transport := do
  ofFd (← Sock.connectTcp host port)

end Transport

end LeanTea.Net
