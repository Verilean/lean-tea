module

public import Std.Internal.UV.Timer

public section

/-! # LeanTea.Wake — a counter its waiters sleep on

A pusher (a WebSocket that streams some state, a long poll) needs to run
when that state changes, not every few milliseconds to look. Give the
state a `Wake`, `bump` it on every change, and have the pusher wait:

```
let w ← Wake.new
-- writer, after each change:
w.bump
-- pusher:
let mut seen ← w.get
repeat
  Wake.waitAny [(w, seen)]
  seen ← w.get
  push (← readState)
```

The current value comes with a promise that the next `bump` resolves, so
a bump between reading the value and waiting is never missed: the wait
sees the value has moved and returns at once. A wait also ends after `ms`
(1 s by default, a libuv timer), so a pusher that missed nothing still
wakes up now and then, to notice that its peer has gone.

`waitAny` waits on several at once (an agent's output and the app's
revision, say), returning when the first of them moves. -/

namespace LeanTea

structure Wake where
  /-- The value, and the promise its next bump resolves. -/
  state : IO.Ref (Nat × IO.Promise Unit)

/-- A `Wake` at `start`. -/
def Wake.new (start : Nat := 0) : BaseIO Wake := do
  return { state := ← IO.mkRef (start, ← IO.Promise.new) }

/-- The current value. -/
def Wake.get (w : Wake) : BaseIO Nat := return (← w.state.get).1

/-- Move the value on and wake everyone waiting for it. -/
def Wake.bump (w : Wake) : BaseIO Unit := do
  let next ← IO.Promise.new
  let (_, p) ← w.state.modifyGet fun old => (old, (old.1 + 1, next))
  p.resolve ()

/-- Wait until one of `ws` is no longer at the value given with it, or
    `ms` have passed. Returns at once if one has already moved. -/
def Wake.waitAny (ws : List (Wake × Nat)) (ms : Nat := 1000) : IO Unit := do
  let mut tasks : List (Task (Option Unit)) := []
  for (w, last) in ws do
    let (n, p) ← w.state.get
    if n != last then return
    tasks := p.result? :: tasks
  let timer ← Std.Internal.UV.Timer.mk ms.toUInt64 false
  let tick ← timer.next
  let _ ← IO.waitAny (tick.result? :: tasks)
  timer.stop

/-- Wait until `w` is no longer at `last`, or `ms` have passed; then its
    value. -/
def Wake.wait (w : Wake) (last : Nat) (ms : Nat := 1000) : IO Nat := do
  Wake.waitAny [(w, last)] ms
  w.get

end LeanTea
