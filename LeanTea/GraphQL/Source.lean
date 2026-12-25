module

public import Std.Sync.Channel
public import Std.Sync.Mutex

public section

/-! # Streams of values, for subscriptions -/

namespace LeanTea.GraphQL

/-- Values that come over time. One reader takes them with `next`. -/
structure Source (α : Type) where
  /-- Wait for the next value; `none` is the end. An error it throws ends
      the stream too. -/
  next  : IO (Option α)
  /-- The reader wants no more. It may be called while `next` is waiting,
      which must then return, or its thread waits for ever; and more than
      once. -/
  close : IO Unit := pure ()

namespace Source

def mapM (s : Source α) (f : α → IO β) : Source β where
  next := do (← s.next).mapM f
  close := s.close

def map (s : Source α) (f : α → β) : Source β := s.mapM fun a => pure (f a)

/-- The values of a list, at once. -/
def ofList (xs : List α) : IO (Source α) := do
  let rest ← IO.mkRef xs
  return { next := rest.modifyGet fun | [] => (none, []) | x :: xs => (some x, xs) }

end Source

private structure Subscriber (α : Type) where
  id      : Nat
  channel : Std.CloseableChannel.Sync α
  /-- It took its values too slowly, and one was lost. -/
  behind  : IO.Ref Bool

/-- What is published to a topic goes to everyone who is subscribed then:

    ```lean
    let messages : Topic Message ← Topic.new
    -- in a mutation:      messages.publish m
    -- as a subscription:  .const "messages" messages.subscribe
    ``` -/
structure Topic (α : Type) where
  private mk ::
  private subscribers : Std.Mutex (Nat × List (Subscriber α))
  private capacity : Nat

namespace Topic

/-- A subscriber may have `capacity` values waiting. One that falls further
    behind is cut off with an error, so that a client which does not read
    cannot fill the memory. -/
def new (capacity : Nat := 1000) : BaseIO (Topic α) :=
  return { subscribers := ← Std.Mutex.new (0, []), capacity := max capacity 1 }

def publish (t : Topic α) (a : α) : IO Unit :=
  t.subscribers.atomically do
    let (next, subs) ← get
    let kept ← subs.filterM fun s => do
      if ← s.channel.trySend a then return true
      s.behind.set true
      discard s.channel.close.toBaseIO
      return false
    set (next, kept)

/-- The values published from now on. -/
def subscribe (t : Topic α) : IO (Source α) := do
  let channel ← Std.CloseableChannel.Sync.new (some t.capacity)
  let behind ← IO.mkRef false
  let id ← t.subscribers.atomically <| modifyGet fun (next, subs) =>
    (next, (next + 1, ⟨next, channel, behind⟩ :: subs))
  return {
    next := do
      let v ← channel.recv
      if v.isNone && (← behind.get) then throw <| IO.userError "Too many values were waiting to be read."
      return v
    close := do
      t.subscribers.atomically <| modify fun (next, subs) => (next, subs.filter (·.id != id))
      discard channel.close.toBaseIO }

/-- How many are subscribed. -/
def size (t : Topic α) : IO Nat :=
  t.subscribers.atomically do return (← get).2.length

end Topic

end LeanTea.GraphQL
