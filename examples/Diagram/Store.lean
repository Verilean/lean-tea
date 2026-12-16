import Std.Sync.Mutex
import Std.Time
import Lean.Data.Json
import Diagram.Layout
import LeanTea.Os.PrivateFile
import LeanTea.Wake

/-! # Diagram.Store — named diagrams with revisions, and ops as JSON

A `Store` keeps diagrams by name, each with its text and a revision. A
change is made from the revision its author read (`baseRev`); once the
diagram has moved on, the change is refused with what is there now, so
nobody — a person in the page or an AI over MCP — writes over a change
they have not seen. With a directory, each diagram is also the file
`DIR/NAME.mmd` (0600, written through a temporary file and renamed).

Revisions count up from the time the store started, in milliseconds,
so a revision read before a restart never matches one after it.

`opOfJson` reads an edit (`Op`) from the JSON the page and the MCP
tools send. -/

namespace Diagram

open Lean (Json)

/-! ## Ops as JSON -/

private def str? (j : Json) (k : String) : Except String String :=
  match j.getObjVal? k with
  | .ok (.str s) => .ok s
  | _ => .error s!"'{k}' must be a string"

private def strOpt (j : Json) (k : String) : Option String :=
  match j.getObjVal? k with
  | .ok (.str s) => if s.isEmpty then none else some s
  | _ => none

private def int? (j : Json) (k : String) : Except String Int :=
  match j.getObjVal? k with
  | .ok (.num n) =>
    if n.exponent == 0 then .ok n.mantissa
    else
      let f := n.toFloat
      if f.floor == f then .ok f.toInt64.toInt else .error s!"'{k}' must be a whole number"
  | _ => .error s!"'{k}' must be a number"

private def nat? (j : Json) (k : String) : Except String Nat := do
  let i ← int? j k
  if i < 0 then throw s!"'{k}' must not be negative"
  return i.toNat

private def strs? (j : Json) (k : String) : Except String (Array String) :=
  match j.getObjVal? k with
  | .ok (.arr xs) => xs.mapM fun x => match x with
    | .str s => .ok s
    | _ => .error s!"'{k}' must be a list of strings"
  | _ => .error s!"'{k}' must be a list of strings"

private def nats (j : Json) (k : String) : Except String (Array Nat) :=
  match j.getObjVal? k with
  | .ok (.arr xs) => xs.mapM fun x => match x with
    | .num n => if n.exponent == 0 && n.mantissa ≥ 0 then .ok n.mantissa.toNat
                else .error s!"'{k}' must be a list of edge numbers"
    | _ => .error s!"'{k}' must be a list of edge numbers"
  | _ => .ok #[]

private def shape? (j : Json) (k : String) : Except String Shape := do
  let s ← str? j k
  match Shape.ofName? s with
  | some sh => return sh
  | none => throw s!"unknown shape '{s}' (one of {", ".intercalate (Shape.all.map Shape.name)})"

/-- Who made a change, as kept with its revision: `kind` (`page`, `mcp`)
    and, when the host names the author (`X-Diagram-Author`), `kind:author`.
    A name is 1 to 64 printable characters, with no `:` of its own at the
    start; anything else is left out. -/
def authorBy (kind : String) (author : Option String) : String :=
  match author with
  | some raw =>
    let a : String := raw.trimAscii.toString
    let bad : Bool := a.isEmpty || a.length > 64 || a.startsWith ":" ||
      a.toList.any (fun c => c.toNat < 32 || c.toNat == 127)
    if bad then kind else kind ++ ":" ++ a
  | none => kind

/-- Style properties an edit may set (Mermaid's CSS-like ones).
    `text-align` and `vertical-align` place a node's text in its box. -/
def styleKeys : List String :=
  ["fill", "stroke", "stroke-width", "stroke-dasharray", "opacity", "rx", "color", "font-size", "font-family",
   "font-weight", "font-style", "text-decoration", "text-align", "vertical-align"]

/-- The values a property with a fixed set takes ("" removes it). -/
def styleChoices : List (String × List String) :=
  [("text-align", ["left", "center", "right"]), ("vertical-align", ["top", "middle", "bottom"]),
   ("text-decoration", ["underline", "line-through", "none"]), ("font-style", ["italic", "normal"]),
   ("rx", ["0px", "4px", "8px", "16px"])]

/-- Properties of a line on its own (`%% @line`). -/
def lineKeys : List String := ["stroke", "stroke-width", "stroke-dasharray", "opacity"]

/-- `%% @look` properties and the values each takes; `z` is a whole
    number. -/
private def isIconRef (v : String) : Bool :=
  match v.splitOn ":" with
  | [p, n] => !p.isEmpty && !n.isEmpty && (p ++ n).all fun c => c.isAlphanum || c == '-' || c == '_'
  | _ => false

def lookChoices : List (String × List String) :=
  [("turn", ["0", "90", "180", "270"]), ("flip", ["h", "v"]), ("shadow", ["on"])]

private def isZ (v : String) : Bool :=
  let digits := if v.startsWith "-" then (v.drop 1).toString else v
  !digits.isEmpty && digits.length ≤ 6 && digits.all Char.isDigit

/-- An edit as the page and the MCP tools send it:
    `{"type": "move", "moves": [{"id", "x", "y"}]}`,
    `{"type": "resize", "id", "x", "y", "w", "h"}`,
    `{"type": "add", "label", "shape"? | "icon"? "form"? | "img"?, "x", "y", "group"?}`,
    `{"type": "connect", "src", "dst", "kind"?, "label"?}`,
    `{"type": "label", "id", "label"}`, `{"type": "shape", "id", "shape"}`
    (any Mermaid 11 shape name), `{"type": "icon", "id", "icon", "form"?}`,
    `{"type": "edge", "index", "kind", "label"?}`,
    `{"type": "delete", "ids"?, "edges"?}`, `{"type": "group", "ids", "title"}`,
    `{"type": "ungroup", "id"}`, `{"type": "moveTo", "ids", "group"?}`,
    `{"type": "route", "edges"?, "style"}`,
    `{"type": "via", "index", "points": [{"x", "y"}]}`,
    `{"type": "ports", "index", "out"?, "in"?}`,
    `{"type": "reconnect", "index", "src", "dst"}`,
    `{"type": "style", "ids"?, "edges"?, "props": {"fill": "#fde", …}}`,
    `{"type": "look", "ids", "props": {"turn": "90", "flip": "h", "z": "2", "shadow": "on"}}`,
    `{"type": "line", "id"?, "points"?: [{"x", "y"}], "props"?: {"stroke", …}}` (no id: a new line). -/
def opOfJson (j : Json) : Except String Op := do
  match ← str? j "type" with
  | "move" =>
    let .ok (.arr ms) := j.getObjVal? "moves" | throw "'moves' must be a list"
    return .move (← ms.mapM fun m => do return (← str? m "id", ← int? m "x", ← int? m "y"))
  | "resize" => return .resize (← str? j "id") (← int? j "x") (← int? j "y") (← nat? j "w") (← nat? j "h")
  | "add" =>
    /- An icon, or a Mermaid 11 shape with no bracket form: `id@{ … }`. -/
    let named := strOpt j "shape"
    if (strOpt j "icon").isSome || (strOpt j "img").isSome || (named.isSome && (named.bind Shape.ofName?).isNone) then
      let mut attrs : Array (String × String) := #[]
      if let some i := strOpt j "icon" then
        attrs := attrs.push ("icon", i)
        if let some f := strOpt j "form" then attrs := attrs.push ("form", f)
      else if let some im := strOpt j "img" then attrs := attrs.push ("img", im)
      else if let some sh := named then attrs := attrs.push ("shape", sh)
      attrs := attrs.push ("label", (strOpt j "label").getD "")
      return .addAttrs attrs ((int? j "x").toOption.getD 40) ((int? j "y").toOption.getD 40) (strOpt j "group")
    let shape := (shape? j "shape").toOption.getD .rect
    return .addNode (← str? j "label") shape ((int? j "x").toOption.getD 40)
      ((int? j "y").toOption.getD 40) (strOpt j "group")
  | "connect" =>
    return .connect (← str? j "src") (← str? j "dst") ((strOpt j "kind").getD "-->") (strOpt j "label")
  | "label" => return .setLabel (← str? j "id") (← str? j "label")
  | "shape" => return .setShapeName (← str? j "id") (← str? j "shape")
  | "icon" => return .setIcon (← str? j "id") (← str? j "icon") (strOpt j "form")
  | "labelAt" =>
    let at_ := match j.getObjVal? "at" with
      | .ok (.num n) => if n.exponent == 0 && n.mantissa ≥ 0 then some n.mantissa.toNat else none
      | _ => none
    return .setLabelAt (← nat? j "index") at_
  | "fold" =>
    let folded := match j.getObjVal? "folded" with | .ok (.bool b) => b | _ => true
    return .setFold (← str? j "id") folded
  | "edge" => return .setEdge (← nat? j "index") (← str? j "kind") (strOpt j "label")
  | "delete" =>
    let ids := (strs? j "ids").toOption.getD #[]
    return .delete ids (← nats j "edges")
  | "group" => return .group (← strs? j "ids") ((strOpt j "title").getD "Group")
  | "ungroup" => return .ungroup (← str? j "id")
  | "moveTo" => return .moveToGroup (← strs? j "ids") (strOpt j "group")
  | "route" => return .setRoute ((nats j "edges").toOption.getD #[]) (← str? j "style")
  | "via" =>
    let pts ← match j.getObjVal? "points" with
      | .ok (.arr ps) => ps.mapM fun p => do return (← int? p "x", ← int? p "y")
      | _ => pure #[]
    return .setVia (← nat? j "index") pts
  | "ports" => return .setPorts (← nat? j "index") ((strOpt j "out").getD "auto") ((strOpt j "in").getD "auto")
  | "reconnect" => return .reconnect (← nat? j "index") (← str? j "src") (← str? j "dst")
  | "style" =>
    let props ← match j.getObjVal? "props" with
      | .ok (.obj kvs) => kvs.toList.toArray.mapM fun (k, v) => match v with
        | .str s => if styleKeys.contains k then pure (k, s) else throw s!"unknown style property '{k}'"
        | _ => throw "style values are strings"
      | _ => throw "'props' must be an object"
    for (k, v) in props do
      if v.any (fun c => c == ',' || c == ';' || c == '\n') then throw "a style value has no ',' ';' or newline"
      if let some vs := styleChoices.lookup k then
        unless v.isEmpty || vs.contains v do throw s!"{k} is one of {", ".intercalate vs}"
    return .setStyle ((strs? j "ids").toOption.getD #[]) ((nats j "edges").toOption.getD #[]) props
  | "line" =>
    let pts ← match j.getObjVal? "points" with
      | .ok (.arr ps) => (ps.mapM fun p => do return (← int? p "x", ← int? p "y")).map some
      | _ => pure none
    let props ← match j.getObjVal? "props" with
      | .ok (.obj kvs) => kvs.toList.toArray.mapM fun (k, v) => match v with
        | .str s => if lineKeys.contains k then pure (k, s) else throw s!"unknown line property '{k}'"
        | _ => throw "line values are strings"
      | _ => pure #[]
    for (_, v) in props do
      unless v.all (fun c => c.isAlphanum || c == '#' || c == '.' || c == ',' || c == '-') do
        throw "a line value is letters, digits and # . , - only"
    match strOpt j "id" with
    | some id => return .setLine id pts props
    | none => return .addLine (pts.getD #[]) props
  | "frame" =>
    return .addFrame ((strOpt j "title").getD "Region") ((int? j "x").toOption.getD 40) ((int? j "y").toOption.getD 40)
      ((nat? j "w").toOption.getD 400) ((nat? j "h").toOption.getD 260)
  | "look" =>
    let props ← match j.getObjVal? "props" with
      | .ok (.obj kvs) => kvs.toList.toArray.mapM fun (k, v) => match v with
        | .str s => pure (k, s)
        | _ => throw "look values are strings"
      | _ => throw "'props' must be an object"
    for (k, v) in props do
      if v.isEmpty then continue
      if k == "z" then
        unless isZ v do throw "z is a whole number"
      else if k == "icon" then
        unless isIconRef v do throw "icon is pack:name"
      else match lookChoices.lookup k with
        | some vs => unless vs.contains v do throw s!"{k} is one of {", ".intercalate vs}"
        | none => throw s!"unknown look property '{k}'"
    return .setLook (← strs? j "ids") props
  | t => throw s!"unknown edit '{t}'"

/-- `"$k"` in an op stands for the id op `k` of the same list made. -/
private partial def resolveRefs (made : Std.HashMap Nat String) : Json → Json
  | .str s =>
    if s.startsWith "$" then
      match (s.drop 1).toString.toNat? with
      | some k => .str (made.getD k s)
      | none => .str s
    else .str s
  | .arr xs => .arr (xs.map (resolveRefs made))
  | .obj kvs => Json.mkObj (kvs.toList.map fun (k, v) => (k, resolveRefs made v))
  | j => j

/-- Make `ops` in order on `src`, as one change. An op may name a node
    or group an earlier op of the list made as `"$k"`. Gives the text
    and, for each op that made something, its number and the new id. -/
def applyOps (src : String) (ops : Array Json) : Except String (String × Array (Nat × String)) := do
  let mut text := src
  let mut made : Std.HashMap Nat String := {}
  let mut list : Array (Nat × String) := #[]
  for i in [0:ops.size] do
    match (opOfJson (resolveRefs made ops[i]!)).bind (applyAny text ·) with
    | .ok (t, id) =>
      text := t
      if let some id := id then
        made := made.insert i id
        list := list.push (i, id)
    | .error e => throw s!"op {i}: {e}"
  return (text, list)

/-! ## The store -/

/-- Letters, digits, `-`, `_` and `.`, at most 64, not starting with `.`. -/
def validName (n : String) : Bool :=
  !n.isEmpty && n.length ≤ 64 && !n.startsWith "." &&
    n.all fun c => c.isAlphanum || c == '-' || c == '_' || c == '.'

/-- The largest text a diagram may have. -/
def maxSource : Nat := 256 * 1024

structure Entry where
  source : String
  rev : Nat
  /-- Who made the last change (`page`, `mcp`, …). -/
  by_ : String
  deriving Inhabited

/-- One saved revision of a diagram, for the history. -/
structure Revision where
  rev : Nat
  by_ : String
  /-- When, in milliseconds since 1970. -/
  at_ : Nat
  source : String
  deriving Inhabited

/-- A change an AI proposed instead of making it, waiting for a person
    to accept or reject it. Kept while the server runs. -/
structure Proposal where
  id : Nat
  /-- The revision it was made from; accepting it is a save from there. -/
  baseRev : Nat
  source : String
  by_ : String
  at_ : Nat
  deriving Inhabited

/-- How many proposals each diagram holds; the oldest goes past it. -/
def proposalLimit : Nat := 20

/-- How many revisions of each diagram the history keeps. -/
def historyLimit : Nat := 100

structure Store where
  entries : Std.Mutex (Std.HashMap String Entry)
  history : Std.Mutex (Std.HashMap String (Array Revision))
  dir : Option System.FilePath
  /-- The last revision handed out. -/
  clock : IO.Ref Nat
  /-- Bumped on every save and remove; those waiting for a change sleep
      on it. -/
  changed : LeanTea.Wake
  /-- Proposed changes by diagram, oldest first. -/
  pending : Std.Mutex (Std.HashMap String (Array Proposal))
  lastProposal : IO.Ref Nat

private def ownerOnly : IO.FileRight :=
  { user := { read := true, write := true, execution := true } }

private def fileOf (dir : System.FilePath) (name : String) : System.FilePath := dir / (name ++ ".mmd")

/-- `DIR/.history/NAME.jsonl`: one revision a line, the last
    `historyLimit` kept. -/
private def historyFile (dir : System.FilePath) (name : String) : System.FilePath :=
  dir / ".history" / (name ++ ".jsonl")

private def revisionJson (r : Revision) : Json :=
  Json.mkObj [("rev", r.rev), ("by", r.by_), ("at", r.at_), ("source", r.source)]

private def revisionOf? (j : Json) : Option Revision := do
  let .ok (.num rv) := j.getObjVal? "rev" | none
  let .ok (.str b) := j.getObjVal? "by" | none
  let .ok (.num a) := j.getObjVal? "at" | none
  let .ok (.str src) := j.getObjVal? "source" | none
  return { rev := rv.mantissa.toNat, by_ := b, at_ := a.mantissa.toNat, source := src }

private def nowMs : IO Nat := do
  let t ← Std.Time.Timestamp.now
  return t.toMillisecondsSinceUnixEpoch.val.toNat

/-- A store, with the diagrams found in `dir` (if given).

    Revisions are numbered from the wall clock in milliseconds, and never
    at or below one kept in the history on disk, so a revision read
    before a restart (of the process or the machine) never matches one
    handed out after it, even if the clock went back. -/
def Store.open (dir : Option System.FilePath) : IO Store := do
  let mut m : Std.HashMap String Entry := {}
  let mut h : Std.HashMap String (Array Revision) := {}
  let mut found : Array (String × String) := #[]
  if let some d := dir then
    if ← d.pathExists then
      for e in ← d.readDir do
        let n := e.fileName
        if n.endsWith ".mmd" then
          let name := (n.dropEnd 4).toString
          if validName name then
            found := found.push (name, ← IO.FS.readFile e.path)
            let hf := historyFile d name
            if ← hf.pathExists then
              let revs := ((← IO.FS.readFile hf).splitOn "\n").toArray.filterMap fun l =>
                (Json.parse l).toOption.bind revisionOf?
              h := h.insert name (revs.extract (revs.size - min revs.size historyLimit) revs.size)
  /- Every history on disk counts, a removed diagram's too (its history
     stays), so a revision it had is never handed out again. -/
  let mut kept := h.fold (fun acc _ revs => revs.foldl (fun a r => max a r.rev) acc) 0
  if let some d := dir then
    let hd := d / ".history"
    if ← hd.pathExists then
      for e in ← hd.readDir do
        if e.fileName.endsWith ".jsonl" then
          for l in (← IO.FS.readFile e.path).splitOn "\n" do
            if let some r := (Json.parse l).toOption.bind revisionOf? then kept := max kept r.rev
  let start := max (← nowMs) (kept + 1)
  for (name, src) in found do
    m := m.insert name { source := src, rev := start, by_ := "file" }
  let clock ← IO.mkRef start
  let changed ← LeanTea.Wake.new
  let pending ← Std.Mutex.new ({} : Std.HashMap String (Array Proposal))
  let lastProposal ← IO.mkRef 0
  return { entries := ← Std.Mutex.new m, history := ← Std.Mutex.new h, dir, clock, changed, pending, lastProposal }

/-- The revisions kept of `name`, oldest first. -/
def Store.revisions (s : Store) (name : String) : IO (Array Revision) := do
  return (← s.history.atomically get).getD name #[]

private def Store.remember (s : Store) (name : String) (r : Revision) : IO Unit := do
  let kept ← s.history.atomically do
    let m ← get
    let revs := (m.getD name #[]).push r
    let revs := revs.extract (revs.size - min revs.size historyLimit) revs.size
    set (m.insert name revs)
    return revs
  if let some d := s.dir then
    try
      let hd := d / ".history"
      unless ← hd.pathExists do
        IO.FS.createDirAll hd
        IO.setAccessRights hd ownerOnly
      let text := String.join (kept.toList.map fun r => (revisionJson r).compress ++ "\n")
      let tmp : System.FilePath := (historyFile d name).toString ++ ".tmp"
      LeanTea.Os.writePrivateFile tmp text.toUTF8
      IO.FS.rename tmp (historyFile d name)
    catch e => IO.eprintln s!"diagram: could not keep the history of {name}: {e}"

private def Store.nextRev (s : Store) : IO Nat := do
  let now ← nowMs
  s.clock.modifyGet fun c => let r := max (c + 1) now; (r, r)

def Store.list (s : Store) : IO (Array (String × Nat)) := do
  let m ← s.entries.atomically get
  return (m.toArray.map fun (k, e) => (k, e.rev)).qsort (·.1 < ·.1)

def Store.get? (s : Store) (name : String) : IO (Option Entry) := do
  return (← s.entries.atomically get).get? name

inductive SaveResult where
  | saved (rev : Nat)
  /-- The diagram moved on: what is there now. `none` when it is gone. -/
  | conflict (now : Option Entry)
  | refused (why : String)

/-- Write `source` as `name`, made from revision `baseRev` (0: a new
    diagram). Text that does not change makes no new revision. -/
def Store.save (s : Store) (name source : String) (baseRev : Nat) (by_ : String) : IO SaveResult := do
  unless validName name do return .refused "a name is letters, digits, '-', '_' and '.', at most 64"
  if source.utf8ByteSize > maxSource then return .refused s!"a diagram is at most {maxSource} bytes"
  s.entries.atomically do
    let m ← get
    match m.get? name with
    | some e =>
      if e.rev != baseRev then return .conflict (some e)
      if e.source == source then return .saved e.rev
    | none => if baseRev != 0 then return .conflict none
    let rev ← s.nextRev
    if let some d := s.dir then
      try
        unless ← d.pathExists do
          IO.FS.createDirAll d
          IO.setAccessRights d ownerOnly
        let tmp : System.FilePath := (fileOf d name).toString ++ ".tmp"
        LeanTea.Os.writePrivateFile tmp source.toUTF8
        IO.FS.rename tmp (fileOf d name)
      catch e => return .refused s!"could not save: {e}"
    set (m.insert name { source, rev, by_ })
    s.remember name { rev, by_, at_ := ← nowMs, source }
    s.changed.bump
    return .saved rev

/-- Remove `name` if it is still at `baseRev`. -/
def Store.remove (s : Store) (name : String) (baseRev : Nat) : IO SaveResult := do
  s.entries.atomically do
    let m ← get
    match m.get? name with
    | none => return .conflict none
    | some e =>
      if e.rev != baseRev then return .conflict (some e)
      if let some d := s.dir then
        -- The file goes first: when it cannot, the diagram stays, here and
        -- on disk, and the remove is refused.
        if ← (fileOf d name).pathExists then
          try IO.FS.removeFile (fileOf d name)
          catch e => return .refused s!"could not remove: {e}"
      set (m.erase name)
      s.changed.bump
      return .saved 0

/-- The proposals waiting on `name`, oldest first. -/
def Store.proposals (s : Store) (name : String) : IO (Array Proposal) := do
  return (← s.pending.atomically get).getD name #[]

/-- A number that moves whenever the proposals on `name` change. -/
def Store.proposalStamp (s : Store) (name : String) : IO Nat := do
  let ps ← s.proposals name
  return ps.foldl (fun a p => a + p.id) ps.size

/-- Propose `source` for `name`, made from `baseRev`, instead of saving
    it: refused as a save would be (a stale revision, a bad name, too
    big); the proposal's id otherwise. -/
def Store.propose (s : Store) (name source : String) (baseRev : Nat) (by_ : String) : IO (Except SaveResult Nat) := do
  unless validName name do return .error (.refused "a name is letters, digits, '-', '_' and '.', at most 64")
  if source.utf8ByteSize > maxSource then return .error (.refused s!"a diagram is at most {maxSource} bytes")
  match ← s.get? name with
  | some e => if e.rev != baseRev then return .error (.conflict (some e))
  | none => if baseRev != 0 then return .error (.conflict none)
  let id ← s.lastProposal.modifyGet fun n => (n + 1, n + 1)
  let p : Proposal := { id, baseRev, source, by_, at_ := ← nowMs }
  s.pending.atomically do
    let m ← get
    let ps := (m.getD name #[]).push p
    set (m.insert name (ps.extract (ps.size - min ps.size proposalLimit) ps.size))
  s.changed.bump
  return .ok id

private def Store.dropProposal (s : Store) (name : String) (id : Nat) : IO (Option Proposal) := do
  let found ← s.pending.atomically do
    let m ← get
    let ps := m.getD name #[]
    match ps.find? (·.id == id) with
    | some p => set (m.insert name (ps.filter (·.id != id))); return some p
    | none => return none
  if found.isSome then s.changed.bump
  return found

/-- Accept a proposal: saved as made from the revision it was proposed
    on, so a change made meanwhile is not written over (then it stays,
    to be rejected). Kept as made by its proposer, accepted by `by_`. -/
def Store.accept (s : Store) (name : String) (id : Nat) (by_ : String) : IO SaveResult := do
  let some p := (← s.proposals name).find? (·.id == id) | return .refused s!"no proposal {id}"
  let r ← s.save name p.source p.baseRev s!"{p.by_} (accepted by {by_})"
  if let .saved _ := r then discard <| s.dropProposal name id
  return r

/-- Reject a proposal; false when there is no such one. -/
def Store.reject (s : Store) (name : String) (id : Nat) : IO Bool := do
  return (← s.dropProposal name id).isSome

/-- Wait (at most `ms`) until `name` is at a revision other than `rev`;
    the revision then, 0 when there is no such diagram. -/
def Store.waitChange (s : Store) (name : String) (rev : Nat) (ms : Nat := 25000)
    (stamp : Option Nat := none) : IO Nat := do
  let deadline := (← IO.monoMsNow) + ms
  repeat
    /- What the wake was at before looking: a save after the look wakes
       the wait below at once. -/
    let seen ← s.changed.get
    let now := ((← s.get? name).map (·.rev)).getD 0
    let moved : Bool ← match stamp with
      | some st => do let now ← s.proposalStamp name; pure (now != st)
      | none => pure false
    let t ← IO.monoMsNow
    if now != rev || moved || t ≥ deadline then return now
    LeanTea.Wake.waitAny [(s.changed, seen)] (deadline - t)
  return rev

end Diagram
