import Std.Sync.Mutex
import Std.Time
import Lean.Data.Json
import Diagram.Layout
import LeanTea.Os.PrivateFile
import LeanTea.Wake
import LeanTea.Crypto.Sha256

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
    to accept or reject it. With a directory, kept in
    `DIR/.proposals/NAME.json` across restarts. -/
structure Proposal where
  id : Nat
  /-- The revision it was made from; accepting it is a save from there. -/
  baseRev : Nat
  source : String
  by_ : String
  at_ : Nat
  /-- The SHA-256 (hex) of the text it was made from, "" for a new
      diagram: after a restart, which gives every diagram a new
      revision, a proposal whose diagram still has that text is made
      from the new revision. -/
  baseHash : String := ""
  /-- Set, with who and when, while it is being accepted: written down
      before the diagram is saved, so that a decision that could not be
      written after the save is found again (`settle`). -/
  accepting : Option (String × Nat) := none
  deriving Inhabited

/-- How many proposals each diagram holds; the oldest goes past it. -/
def proposalLimit : Nat := 20

/-- What became of a proposal, and who decided: `accepted` (saved as
    revision `rev`), `rejected`, or `dropped` (pushed out by newer ones,
    `decidedBy` then `limit`). -/
structure Decision where
  id : Nat
  baseRev : Nat
  /-- Who proposed it, and when. -/
  by_ : String
  at_ : Nat
  outcome : String
  decidedBy : String
  decidedAt : Nat
  rev : Nat := 0
  deriving Inhabited

/-- How many decisions each diagram keeps, the latest. -/
def decisionLimit : Nat := 50

/-- The proposals of one diagram: those waiting, what became of the
    latest others, and a stamp that goes up whenever either changes. -/
structure Proposals where
  pending : Array Proposal := #[]
  decided : Array Decision := #[]
  stamp : Nat := 0
  /-- How many decisions went past `decisionLimit` and are no longer
      kept: with `decided`, how many were ever made. -/
  forgotten : Nat := 0
  /-- Whether `forgotten` is exact. A file written before it was counted
      holds no count, and one whose 50 decisions were full may have lost
      older ones uncounted: read from such a file it is false, and stays
      so (the count is then the fewest decisions there were). -/
  totalExact : Bool := true
  deriving Inhabited

/-- How many decisions were ever made on these proposals, those no
    longer kept counted. -/
def Proposals.decidedTotal (ps : Proposals) : Nat := ps.forgotten + ps.decided.size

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
  /-- Proposed changes by diagram, oldest first, and their outcomes. -/
  pending : Std.Mutex (Std.HashMap String Proposals)
  lastProposal : IO.Ref Nat
  /-- Run by an accept between saving the diagram and writing the
      decision; for tests, to make that write fail. -/
  afterAcceptSave : IO.Ref (IO Unit)

private def ownerOnly : IO.FileRight :=
  { user := { read := true, write := true, execution := true } }

private def fileOf (dir : System.FilePath) (name : String) : System.FilePath := dir / (name ++ ".mmd")

/-- `DIR/.history/NAME.jsonl`: one revision a line, the last
    `historyLimit` kept. -/
private def historyFile (dir : System.FilePath) (name : String) : System.FilePath :=
  dir / ".history" / (name ++ ".jsonl")

private def revisionJson (r : Revision) : Json :=
  Json.mkObj [("rev", r.rev), ("by", r.by_), ("at", r.at_), ("source", r.source)]

/-- `DIR/.proposals/NAME.json`: the proposals waiting on `NAME` and the
    latest decisions on others. -/
private def proposalsFile (dir : System.FilePath) (name : String) : System.FilePath :=
  dir / ".proposals" / (name ++ ".json")

def proposalJson (p : Proposal) : Json :=
  Json.mkObj [("id", p.id), ("baseRev", p.baseRev), ("by", p.by_), ("at", p.at_), ("source", p.source)]

private def proposalFileJson (p : Proposal) : Json :=
  Json.mkObj ([("id", (p.id : Json)), ("baseRev", p.baseRev), ("by", p.by_), ("at", p.at_), ("source", p.source),
    ("baseHash", p.baseHash)] ++
    match p.accepting with
    | some (b, a) => [("accepting", Json.mkObj [("by", b), ("at", a)])]
    | none => [])

def decisionJson (d : Decision) : Json :=
  Json.mkObj ([("id", (d.id : Json)), ("baseRev", d.baseRev), ("by", d.by_), ("at", d.at_), ("outcome", d.outcome),
    ("decidedBy", d.decidedBy), ("decidedAt", d.decidedAt)] ++ (if d.outcome == "accepted" then [("rev", (d.rev : Json))] else []))

private def natOf? (j : Json) (k : String) : Option Nat :=
  match j.getObjVal? k with
  | .ok (.num n) => if n.exponent == 0 && n.mantissa ≥ 0 then some n.mantissa.toNat else none
  | _ => none

private def strOf? (j : Json) (k : String) : Option String :=
  match j.getObjVal? k with
  | .ok (.str s) => some s
  | _ => none

private def proposalOf? (j : Json) : Option Proposal := do
  return { id := ← natOf? j "id", baseRev := ← natOf? j "baseRev", by_ := ← strOf? j "by",
           at_ := ← natOf? j "at", source := ← strOf? j "source", baseHash := (strOf? j "baseHash").getD "",
           accepting := match j.getObjVal? "accepting" with
             | .ok a => do return (← strOf? a "by", ← natOf? a "at")
             | .error _ => none }

private def decisionOf? (j : Json) : Option Decision := do
  return { id := ← natOf? j "id", baseRev := ← natOf? j "baseRev", by_ := ← strOf? j "by", at_ := ← natOf? j "at",
           outcome := ← strOf? j "outcome", decidedBy := ← strOf? j "decidedBy",
           decidedAt := ← natOf? j "decidedAt", rev := (natOf? j "rev").getD 0 }

private def proposalsJson (ps : Proposals) : Json :=
  Json.mkObj [("stamp", ps.stamp), ("pending", Json.arr (ps.pending.map proposalFileJson)),
    ("decided", Json.arr (ps.decided.map decisionJson)), ("forgotten", ps.forgotten),
    ("totalExact", ps.totalExact)]

private def proposalsOf? (j : Json) : Option Proposals := do
  let arr (k : String) : Array Json := match j.getObjVal? k with
    | .ok (.arr xs) => xs
    | _ => #[]
  return { stamp := (natOf? j "stamp").getD 0, pending := (arr "pending").filterMap proposalOf?,
           decided := (arr "decided").filterMap decisionOf?, forgotten := (natOf? j "forgotten").getD 0,
           totalExact := match j.getObjVal? "totalExact", natOf? j "forgotten" with
             | .ok (.bool b), _ => b
             | _, some _ => true
             /- Written before decisions were counted: exact only if none
                can have gone, that is fewer than the limit were kept. -/
             | _, none => (arr "decided").size < decisionLimit }

private def revisionOf? (j : Json) : Option Revision := do
  let .ok (.num rv) := j.getObjVal? "rev" | none
  let .ok (.str b) := j.getObjVal? "by" | none
  let .ok (.num a) := j.getObjVal? "at" | none
  let .ok (.str src) := j.getObjVal? "source" | none
  return { rev := rv.mantissa.toNat, by_ := b, at_ := a.mantissa.toNat, source := src }

private def nowMs : IO Nat := do
  let t ← Std.Time.Timestamp.now
  return t.toMillisecondsSinceUnixEpoch.val.toNat

/-- Settle the proposals that were being accepted: one whose save is in
    `revs` (its text, saved at or after the accept began, as made by its
    proposer and accepted by the one who began it; the earliest such) is
    recorded as accepted with that revision. One whose save is not there
    stays waiting; with `clear`, as on opening (the save never
    happened), it is no longer being accepted. Only a proposal with an
    accept begun is ever decided here: the same text saved otherwise
    decides nothing. Gives the proposals and whether they changed. -/
def settle (revs : Array Revision) (ps : Proposals) (clear : Bool) : Proposals × Bool := Id.run do
  let mut pending := #[]
  let mut decided := ps.decided
  let mut moved := false
  for p in ps.pending do
    match p.accepting with
    | none => pending := pending.push p
    | some (who, began) =>
      let tag := s!"{p.by_} (accepted by {who})"
      match revs.find? fun r => r.source == p.source && r.at_ ≥ began && r.by_ == tag with
      | some r =>
        let dc : Decision := { id := p.id, baseRev := p.baseRev, by_ := p.by_, at_ := p.at_,
                               outcome := "accepted", decidedBy := who, decidedAt := r.at_, rev := r.rev }
        decided := decided.push dc
        moved := true
      | none =>
        if clear then
          pending := pending.push { p with accepting := none }
          moved := true
        else pending := pending.push p
  return ({ ps with pending, decided }, moved)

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
  /- Proposals kept on disk: their stamps count as revisions do (a stamp
     read before a restart is never handed out again), and new ids go on
     from the largest one seen. -/
  let mut props : Std.HashMap String Proposals := {}
  let mut lastId := 0
  if let some d := dir then
    let pd := d / ".proposals"
    if ← pd.pathExists then
      for e in ← pd.readDir do
        let n := e.fileName
        if n.endsWith ".json" then
          let name := (n.dropEnd 5).toString
          if validName name then
            match (Json.parse (← IO.FS.readFile e.path)).toOption.bind proposalsOf? with
            | some ps =>
              props := props.insert name ps
              kept := max kept ps.stamp
              lastId := ps.pending.foldl (fun a p => max a p.id) (ps.decided.foldl (fun a x => max a x.id) lastId)
            | none => IO.eprintln s!"diagram: {e.path}: not a proposals file"
  let start := max (← nowMs) (kept + 1)
  for (name, src) in found do
    m := m.insert name { source := src, rev := start, by_ := "file" }
  /- Accepts begun before the stop are settled first (`settle`). Then,
     every diagram having a new revision, a proposal whose diagram still
     has the text it was made from is made from that new revision; one
     whose diagram changed (on disk too, while stopped) stays as it was,
     and can only be rejected. A proposal for a new diagram stays one
     while the name is still free. -/
  if let some d := dir then
    for (name, ps0) in props.toList do
      let (ps, moved) := settle (h.getD name #[]) ps0 true
      let cur := m.get? name
      let curHash := (cur.map fun e => LeanTea.Crypto.Sha256.hashHex e.source).getD ""
      let pending := ps.pending.map fun p =>
        match cur with
        | some e => if p.baseRev != 0 && !p.baseHash.isEmpty && p.baseHash == curHash then { p with baseRev := e.rev } else p
        | none => p
      if moved then
        /- What was settled is written back, with a stamp past every
           earlier one; if that fails, it is left as it was on disk. -/
        let ps' : Proposals := { ps with pending, stamp := start }
        try
          let tmp : System.FilePath := (proposalsFile d name).toString ++ ".tmp"
          LeanTea.Os.writePrivateFile tmp (proposalsJson ps').compress.toUTF8
          IO.FS.rename tmp (proposalsFile d name)
          props := props.insert name ps'
        catch e =>
          IO.eprintln s!"diagram: could not keep the proposals of {name}: {e}"
          props := props.insert name { ps0 with pending := ps0.pending.map fun p =>
            match cur with
            | some e => if p.baseRev != 0 && !p.baseHash.isEmpty && p.baseHash == curHash then { p with baseRev := e.rev } else p
            | none => p }
      else props := props.insert name { ps with pending }
  let clock ← IO.mkRef start
  let changed ← LeanTea.Wake.new
  let pending ← Std.Mutex.new props
  let lastProposal ← IO.mkRef lastId
  let afterAcceptSave ← IO.mkRef (pure () : IO Unit)
  return { entries := ← Std.Mutex.new m, history := ← Std.Mutex.new h, dir, clock, changed, pending, lastProposal,
           afterAcceptSave }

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

/-- The proposals of `name`: waiting, decided, and their stamp. -/
def Store.proposalsOf (s : Store) (name : String) : IO Proposals := do
  return (← s.pending.atomically get).getD name {}

/-- The proposals waiting on `name`, oldest first. -/
def Store.proposals (s : Store) (name : String) : IO (Array Proposal) := do
  return (← s.proposalsOf name).pending

/-- What became of the latest proposals on `name`, oldest first. -/
def Store.decisions (s : Store) (name : String) : IO (Array Decision) := do
  return (← s.proposalsOf name).decided

/-- A number that goes up whenever the proposals on `name` change (one
    is made, accepted, rejected or dropped); 0 before any. It is taken
    from the revision clock, so it never comes back, even after a
    restart. -/
def Store.proposalStamp (s : Store) (name : String) : IO Nat := do
  return (← s.proposalsOf name).stamp

/-- A number that goes up whenever the proposals on any diagram change,
    one not saved yet included (the largest of their stamps). -/
def Store.allProposalStamp (s : Store) : IO Nat := do
  return (← s.pending.atomically get).fold (fun a _ ps => max a ps.stamp) 0

/-- The names with proposals waiting, and how many: a name not saved
    yet (a new diagram an AI proposed) among them. -/
def Store.pendingCounts (s : Store) : IO (Array (String × Nat)) := do
  let m ← s.pending.atomically get
  return (m.toArray.filterMap fun (n, ps) => if ps.pending.isEmpty then none else some (n, ps.pending.size)).qsort (·.1 < ·.1)

/-- Every name with proposals or decisions kept, saved or not: how many
    wait, how many were decided, and its proposals' stamp. A host keeping
    an audit of decisions reads it, so a decision on a name that was
    never saved (a new diagram an AI proposed, then rejected) is found
    too, though no diagram lists it. -/
def Store.proposalNames (s : Store) : IO (Array (String × Proposals)) := do
  let m ← s.pending.atomically get
  return (m.toArray.filter fun (_, ps) => !(ps.pending.isEmpty && ps.decided.isEmpty)).qsort (·.1 < ·.1)

/-- The diagrams, and the names that only have proposals (revision 0),
    with how many proposals wait on each. -/
def Store.listAll (s : Store) : IO (Array (String × Nat × Nat)) := do
  let saved ← s.list
  let counts ← s.pendingCounts
  let count (n : String) := ((counts.find? (·.1 == n)).map (·.2)).getD 0
  let only : Array (String × Nat × Nat) :=
    (counts.filter fun (n, _) => !saved.any (·.1 == n)).map fun (n, c) => (n, 0, c)
  let withCounts : Array (String × Nat × Nat) := saved.map fun (n, r) => (n, r, count n)
  return (withCounts ++ only).qsort (·.1 < ·.1)

/-- Change the proposals of `name` with `f`, which answers what to give
    back, or `none` to leave them as they were. A change gets a new
    stamp and, with a directory, is written to disk first: only once
    the file holds it is it made here and those waiting woken, so what a
    page or an AI was told is never lost on a restart, and the stamp
    never goes back. When the file cannot be written, nothing changes
    and the error says why. An accept whose save is in the history but
    whose decision is not written yet is settled on the way (`settle`). -/
private def Store.changeProposals (s : Store) (name : String)
    (f : Proposals → Option (Proposals × α)) : IO (Except String (Option α)) := do
  let revs ← s.revisions name
  let r ← s.pending.atomically do
    let m ← get
    let (cur, _) := settle revs (m.getD name {}) false
    match f cur with
    | none => return .ok none
    | some (ps, a) =>
      let over := ps.decided.size - min ps.decided.size decisionLimit
      let ps := { ps with stamp := ← s.nextRev, forgotten := ps.forgotten + over,
                          decided := ps.decided.extract over ps.decided.size }
      if let some d := s.dir then
        try
          let pd := d / ".proposals"
          unless ← pd.pathExists do
            IO.FS.createDirAll pd
            IO.setAccessRights pd ownerOnly
          let tmp : System.FilePath := (proposalsFile d name).toString ++ ".tmp"
          LeanTea.Os.writePrivateFile tmp (proposalsJson ps).compress.toUTF8
          IO.FS.rename tmp (proposalsFile d name)
        catch e => return .error s!"could not keep the proposals of {name}: {e}"
      set (m.insert name ps)
      return .ok (some a)
  if let .ok (some _) := r then s.changed.bump
  return r

private def decide (p : Proposal) (outcome decidedBy : String) (at_ : Nat) (rev : Nat := 0) : Decision :=
  { id := p.id, baseRev := p.baseRev, by_ := p.by_, at_ := p.at_, outcome, decidedBy, decidedAt := at_, rev }

/-- Propose `source` for `name`, made from `baseRev`, instead of saving
    it: refused as a save would be (a stale revision, a bad name, too
    big) or when it cannot be kept; the proposal's id otherwise. Past
    `proposalLimit`, the oldest is dropped. -/
def Store.propose (s : Store) (name source : String) (baseRev : Nat) (by_ : String) : IO (Except SaveResult Nat) := do
  unless validName name do return .error (.refused "a name is letters, digits, '-', '_' and '.', at most 64")
  if source.utf8ByteSize > maxSource then return .error (.refused s!"a diagram is at most {maxSource} bytes")
  let baseHash ← match ← s.get? name with
    | some e =>
      if e.rev != baseRev then return .error (.conflict (some e))
      pure (LeanTea.Crypto.Sha256.hashHex e.source)
    | none =>
      if baseRev != 0 then return .error (.conflict none)
      pure ""
  let id ← s.lastProposal.modifyGet fun n => (n + 1, n + 1)
  let now ← nowMs
  let p : Proposal := { id, baseRev, source, by_, at_ := now, baseHash }
  match ← s.changeProposals name fun ps =>
    let all := ps.pending.push p
    let over := all.size - min all.size proposalLimit
    some ({ ps with pending := all.extract over all.size,
                    decided := ps.decided ++ (all.extract 0 over).map (decide · "dropped" "limit" now) }, ()) with
  | .ok _ => return .ok id
  | .error e => return .error (.refused e)

/-- What became of an accept. -/
inductive AcceptResult where
  /-- Saved as `rev`, and recorded as accepted. -/
  | accepted (rev : Nat)
  /-- Not saved: the diagram moved on, or it was refused (no such
      proposal, the save refused, the accept could not be begun). -/
  | notSaved (r : SaveResult)
  /-- Saved as `rev`, but the decision could not be written: it is
      still listed as being accepted, and the next change to the
      diagram's proposals (or opening the store again) records it as
      accepted with `rev`. -/
  | unrecorded (rev : Nat) (why : String)

/-- Accept a proposal, as `by_`: saved as made from the revision it was
    proposed on, so a change made meanwhile is not written over (then it
    stays, to be rejected), and kept as made by its proposer, accepted by
    `by_`. In three steps, each written down before the next: the accept
    is begun on the proposal (refused, with nothing changed, when that
    cannot be written); the diagram is saved; the decision is written.
    When the last fails, the save is found again from the history (see
    `settle`), never from the text alone. -/
def Store.accept (s : Store) (name : String) (id : Nat) (by_ : String) : IO AcceptResult := do
  let began ← nowMs
  let begin ← s.changeProposals name fun ps =>
    match ps.pending.find? (·.id == id) with
    | some p => some ({ ps with pending := ps.pending.map fun q =>
                          if q.id == id then { q with accepting := some (by_, began) } else q }, p)
    | none => none
  let p ← match begin with
    | .ok (some p) => pure p
    | .ok none => return .notSaved (.refused s!"no proposal {id}")
    | .error e => return .notSaved (.refused e)
  let r ← s.save name p.source p.baseRev s!"{p.by_} (accepted by {by_})"
  let .saved rev := r | do
    /- Not saved: it is no longer being accepted (if that cannot be
       written, opening the store again clears it, as no save is found). -/
    discard <| s.changeProposals name fun ps =>
      if ps.pending.any (·.id == id) then
        some ({ ps with pending := ps.pending.map fun q => if q.id == id then { q with accepting := none } else q }, ())
      else none
    return .notSaved r
  (← s.afterAcceptSave.get)
  let now ← nowMs
  match ← s.changeProposals name fun ps =>
      if ps.pending.any (·.id == id) then
        some ({ ps with pending := ps.pending.filter (·.id != id),
                        decided := ps.decided.push (decide p "accepted" by_ now rev) }, ())
      /- Already settled on the way, from the history. -/
      else if ps.decided.any (·.id == id) then some (ps, ())
      else none with
  | .ok _ => return .accepted rev
  | .error e => return .unrecorded rev e

/-- Reject a proposal, as `by_`: false when there is no such one, an
    error when the decision cannot be kept (then it is still waiting). -/
def Store.reject (s : Store) (name : String) (id : Nat) (by_ : String) : IO (Except String Bool) := do
  let now ← nowMs
  let r ← s.changeProposals name fun ps =>
    match ps.pending.find? (·.id == id) with
    | some p => some ({ ps with pending := ps.pending.filter (·.id != id),
                                decided := ps.decided.push (decide p "rejected" by_ now) }, ())
    | none => none
  return r.map (·.isSome)

/-- Wait (at most `ms`) until `name` is at a revision other than `rev`,
    or its proposals move on from `stamp`, or those of any diagram from
    `all`; the revision then, 0 when there is no such diagram. -/
def Store.waitChange (s : Store) (name : String) (rev : Nat) (ms : Nat := 25000)
    (stamp : Option Nat := none) (all : Option Nat := none) (elsewhere : IO Bool := pure false) : IO Nat := do
  let deadline := (← IO.monoMsNow) + ms
  repeat
    /- What the wake was at before looking: a save after the look wakes
       the wait below at once. -/
    let seen ← s.changed.get
    let now := ((← s.get? name).map (·.rev)).getD 0
    let moved : Bool ← match stamp with
      | some st => do let now ← s.proposalStamp name; pure (now != st)
      | none => pure false
    let movedAll : Bool ← match all with
      | some st => do let now ← s.allProposalStamp; pure (now != st)
      | none => pure false
    let other ← elsewhere
    let t ← IO.monoMsNow
    if now != rev || moved || movedAll || other || t ≥ deadline then return now
    LeanTea.Wake.waitAny [(s.changed, seen)] (deadline - t)
  return rev

end Diagram
