import Std.Sync.Mutex
import Lean.Data.Json
import LeanTea.Diagram.Layout
import LeanTea.Os.PrivateFile

/-! # LeanTea.Diagram.Store — named diagrams with revisions, and ops as JSON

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

namespace LeanTea.Diagram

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

/-- Style properties an edit may set (Mermaid's CSS-like ones). -/
def styleKeys : List String :=
  ["fill", "stroke", "stroke-width", "stroke-dasharray", "color", "font-size", "font-weight", "font-style"]

/-- An edit as the page and the MCP tools send it:
    `{"type": "move", "moves": [{"id", "x", "y"}]}`,
    `{"type": "resize", "id", "x", "y", "w", "h"}`,
    `{"type": "add", "label", "shape"? | "icon"? "form"?, "x", "y", "group"?}`,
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
    `{"type": "style", "ids"?, "edges"?, "props": {"fill": "#fde", …}}`. -/
def opOfJson (j : Json) : Except String Op := do
  match ← str? j "type" with
  | "move" =>
    let .ok (.arr ms) := j.getObjVal? "moves" | throw "'moves' must be a list"
    return .move (← ms.mapM fun m => do return (← str? m "id", ← int? m "x", ← int? m "y"))
  | "resize" => return .resize (← str? j "id") (← int? j "x") (← int? j "y") (← nat? j "w") (← nat? j "h")
  | "add" =>
    /- An icon, or a Mermaid 11 shape with no bracket form: `id@{ … }`. -/
    let named := strOpt j "shape"
    if (strOpt j "icon").isSome || (named.isSome && (named.bind Shape.ofName?).isNone) then
      let mut attrs : Array (String × String) := #[]
      if let some i := strOpt j "icon" then
        attrs := attrs.push ("icon", i)
        if let some f := strOpt j "form" then attrs := attrs.push ("form", f)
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
    for (_, v) in props do
      if v.any (fun c => c == ',' || c == ';' || c == '\n') then throw "a style value has no ',' ';' or newline"
    return .setStyle ((strs? j "ids").toOption.getD #[]) ((nats j "edges").toOption.getD #[]) props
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

structure Store where
  entries : Std.Mutex (Std.HashMap String Entry)
  dir : Option System.FilePath
  /-- The last revision handed out. -/
  clock : IO.Ref Nat

private def ownerOnly : IO.FileRight :=
  { user := { read := true, write := true, execution := true } }

private def fileOf (dir : System.FilePath) (name : String) : System.FilePath := dir / (name ++ ".mmd")

/-- A store, with the diagrams found in `dir` (if given). -/
def Store.open (dir : Option System.FilePath) : IO Store := do
  let start ← IO.monoMsNow
  let clock ← IO.mkRef start
  let mut m : Std.HashMap String Entry := {}
  if let some d := dir then
    if ← d.pathExists then
      for e in ← d.readDir do
        let n := e.fileName
        if n.endsWith ".mmd" then
          let name := (n.dropEnd 4).toString
          if validName name then
            let src ← IO.FS.readFile e.path
            m := m.insert name { source := src, rev := start, by_ := "file" }
  return { entries := ← Std.Mutex.new m, dir, clock }

private def Store.nextRev (s : Store) : IO Nat := do
  let now ← IO.monoMsNow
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
        try IO.FS.removeFile (fileOf d name) catch _ => pure ()
      set (m.erase name)
      return .saved 0

/-- Wait (at most `ms`) until `name` is at a revision other than `rev`;
    the revision then, 0 when there is no such diagram. -/
def Store.waitChange (s : Store) (name : String) (rev : Nat) (ms : Nat := 25000) : IO Nat := do
  let deadline := (← IO.monoMsNow) + ms
  repeat
    let now := ((← s.get? name).map (·.rev)).getD 0
    if now != rev || (← IO.monoMsNow) ≥ deadline then return now
    IO.sleep 150
  return rev

end LeanTea.Diagram
