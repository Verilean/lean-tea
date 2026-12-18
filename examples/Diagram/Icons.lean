import Lean.Data.Json
import LeanTea
import Diagram.Store

/-! # Icon packs added from the page

A person adds their own symbols in the page: SVG files, or a pack in
Iconify's JSON. They join a pack named by a plain name (not one of the
built-in packs or those given with `--icons`), are kept in
`DIR/.icons/PREFIX.json` with `--data` (only while the server runs
without it), and are served like every other pack.

An icon's body is checked here before it is kept: only the plain shape
elements and attributes the page draws icons with (`ICON_TAGS` and
`ICON_ATTRS` in `diagram.js`), with no `url(`, `javascript:` or
`expression` in a value, no comments, processing instructions, entities
or text. The page draws only those anyway; checking here as well keeps
anything else from being stored and handed to another page. -/

namespace Diagram.Icons

open Lean (Json)

/-- The elements an icon may use. -/
def tags : List String := ["g", "path", "circle", "ellipse", "rect", "line", "polyline", "polygon"]

/-- The attributes an icon may use. -/
def attrs : List String :=
  ["d", "cx", "cy", "r", "rx", "ry", "x", "y", "width", "height", "x1", "y1", "x2", "y2",
   "points", "fill", "stroke", "stroke-width", "stroke-linecap", "stroke-linejoin", "stroke-dasharray",
   "stroke-miterlimit", "fill-rule", "clip-rule", "opacity", "fill-opacity", "stroke-opacity", "transform"]

/-- The most an added icon's body may hold, and the most icons a pack. -/
def maxBody : Nat := 64 * 1024
def maxIcons : Nat := 500

private def nameChar (c : Char) : Bool := c.isAlphanum || c == '-' || c == '_' || c == ':'

private def badValue (v : String) : Bool :=
  let l := v.toLower
  (l.splitOn "url(").length > 1 || (l.splitOn "javascript:").length > 1 ||
    (l.splitOn "expression").length > 1 || v.any (· == '&')

/-- Check an icon's body: elements of `tags` only, with attributes of
    `attrs` only, quoted values with nothing active in them, and only
    white space between elements. Gives why when it is not. -/
partial def check (body : String) : Except String Unit := do
  if body.utf8ByteSize > maxBody then throw s!"an icon is at most {maxBody} bytes"
  let cs := body.toList.toArray
  let n := cs.size
  let skipWs (i : Nat) : Nat := Id.run do
    let mut j := i
    while j < n && cs[j]!.isWhitespace do j := j + 1
    return j
  let readName (i : Nat) : Nat × String := Id.run do
    let mut j := i
    let mut s := ""
    while j < n && nameChar cs[j]! do
      s := s.push cs[j]!
      j := j + 1
    return (j, s)
  let mut i := 0
  let mut open_ : List String := []
  while i < n do
    let c := cs[i]!
    if c.isWhitespace then i := i + 1; continue
    if c != '<' then throw "an icon holds only shape elements, no text"
    i := i + 1
    if i < n && cs[i]! == '/' then
      let (j, nm) := readName (i + 1)
      let j := skipWs j
      unless j < n && cs[j]! == '>' do throw s!"a broken end of <{nm}>"
      match open_ with
      | top :: rest => if top == nm then open_ := rest else throw s!"</{nm}> ends <{top}>"
      | [] => throw s!"</{nm}> ends nothing"
      i := j + 1
      continue
    let (j, tag) := readName i
    unless tags.contains tag do
      throw s!"<{if tag.isEmpty then (if i < n then cs[i]!.toString else "") else tag}> is not a shape element an icon may use"
    i := skipWs j
    let mut closed := false
    let mut ended := false
    while !ended do
      if i ≥ n then throw s!"<{tag}> is not closed"
      let d := cs[i]!
      if d == '>' then i := i + 1; ended := true
      else if d == '/' then
        unless i + 1 < n && cs[i + 1]! == '>' do throw s!"a broken <{tag}>"
        i := i + 2; closed := true; ended := true
      else
        let (k, an) := readName i
        if an.isEmpty then throw s!"a broken attribute in <{tag}>"
        unless attrs.contains an do throw s!"the attribute {an} is not one an icon may use"
        let k := skipWs k
        unless k < n && cs[k]! == '=' do throw s!"{an} has no value"
        let k := skipWs (k + 1)
        unless k < n && (cs[k]! == '"' || cs[k]! == '\'') do throw s!"the value of {an} is not quoted"
        let q := cs[k]!
        let mut m := k + 1
        let mut v := ""
        while m < n && cs[m]! != q do
          v := v.push cs[m]!
          m := m + 1
        if m ≥ n then throw s!"the value of {an} is not closed"
        if badValue v || v.any (· == '<') then throw s!"the value of {an} is not allowed"
        i := skipWs (m + 1)
    unless closed do open_ := tag :: open_
  unless open_.isEmpty do throw s!"<{open_.head!}> is not closed"

/-- A name for an icon from a file name: letters and digits, the rest
    `-`, lower case, at most 64. -/
def iconName (file : String) : String :=
  let base := if file.toLower.endsWith ".svg" then (file.dropEnd 4).toString else file
  let s := String.mk (base.toLower.toList.map fun c => if c.isAlphanum then c else '-')
  let parts := (s.splitOn "-").filter (!·.isEmpty)
  ("-".intercalate parts).take 64 |>.toString

/-- A whole number in `j` at `f`, within `lo`..`hi`. -/
private def intAt (j : Json) (f : String) (lo hi : Int) : Option Int :=
  match j.getObjVal? f with
  | .ok (.num n) => if n.exponent == 0 && lo ≤ n.mantissa && n.mantissa ≤ hi then some n.mantissa else none
  | _ => none

/-- Icons added by people, by pack. -/
structure Added where
  dir : Option System.FilePath
  packs : Std.Mutex (List (String × Json))
  /-- Goes up whenever a pack is added to, and never comes back (from the
      clock, and past every pack's stamp read from disk), so a page that
      waits on it learns of each added pack, across restarts too. -/
  stamp : IO.Ref Nat
  /-- Woken on every change, for those waiting. -/
  wake : LeanTea.Wake

private def packFile (d : System.FilePath) (pfx : String) : System.FilePath := d / ".icons" / (pfx ++ ".json")

/-- The packs added before, read from `DIR/.icons`. -/
def Added.open (dir : Option System.FilePath) (wake : Option LeanTea.Wake := none) : IO Added := do
  let mut found : List (String × Json) := []
  if let some d := dir then
    let id := d / ".icons"
    if ← id.pathExists then
      for e in ← id.readDir do
        if e.fileName.endsWith ".json" then
          if let .ok j := Json.parse (← IO.FS.readFile e.path) then
            if let .ok (.str pfx) := j.getObjVal? "prefix" then
              if Diagram.validName pfx then found := found ++ [(pfx, j)]
  let kept := found.foldl (fun a (_, j) => max a ((intAt j "stamp" 0 (2 ^ 62)).getD 0).toNat) 0
  return { dir, packs := ← Std.Mutex.new found, stamp := ← IO.mkRef kept,
           wake := ← match wake with | some w => pure w | none => LeanTea.Wake.new }

def Added.list (a : Added) : IO (List (String × Json)) := a.packs.atomically get

/-- The stamp of a pack added to (0 for one not added). -/
def packStamp (j : Json) : Nat := ((intAt j "stamp" 0 (2 ^ 62)).getD 0).toNat

/-- The icons of a JSON object `{name: {body, width?, height?, left?, top?}}`,
    each checked; why when one is not right. `pack` is the pack they come
    in (its `width`, `height`, `left` and `top` are each icon's unless it
    has its own; 24 by 24 at 0,0 when neither says). Every icon is kept
    with its own size, its view moved to 0,0, so it draws the same in any
    pack it joins and adding to a pack never changes the icons there. -/
def iconsOf (j : Json) (pack : Json := Json.null) : Except String (Array (String × Json)) := do
  let .obj kvs := j | throw "'icons' must be an object"
  let mut out := #[]
  for (k, v) in kvs.toArray do
    unless Diagram.validName k && !k.contains '.' do throw s!"the icon name {k} is not a plain name"
    let .ok (.str body) := v.getObjVal? "body" | throw s!"the icon {k} has no body"
    match check body with
    | .error e => throw s!"the icon {k}: {e}"
    | .ok () => pure ()
    let size (f : String) : Int := ((intAt v f 1 4096).orElse fun _ => intAt pack f 1 4096).getD 24
    let at_ (f : String) : Int := ((intAt v f (-100000) 100000).orElse fun _ => intAt pack f (-100000) 100000).getD 0
    let (l, t) := (at_ "left", at_ "top")
    let body := if l == 0 && t == 0 then body else s!"<g transform=\"translate({-l},{-t})\">{body}</g>"
    out := out.push (k, Json.mkObj [("body", .str body), ("width", size "width"), ("height", size "height")])
  return out

/-- Add `icons` to the pack `pfx` (made if new), an icon of the same name
    replaced. `taken` are prefixes that cannot be used (the built-in and
    `--icons` packs). Written to disk first with a directory: when that
    fails nothing changes. Gives how many icons the pack has. -/
def Added.add (a : Added) (taken : List String) (pfx : String) (icons : Array (String × Json)) :
    IO (Except String Nat) := do
  unless Diagram.validName pfx && !pfx.contains '.' do return .error "a pack's name is letters, digits, '-' and '_'"
  if taken.contains pfx then return .error s!"{pfx} is a pack the server has already; choose another name"
  if icons.isEmpty then return .error "no icons"
  a.packs.atomically do
    let m ← get
    let old : List (String × Json) := match m.lookup pfx with
      | some j => match j.getObjVal? "icons" with
        | .ok (.obj kvs) => kvs.toList
        | _ => []
      | none => []
    let keep := old.filter fun (k, _) => !icons.any (·.1 == k)
    let all := keep ++ icons.toList
    if all.length > maxIcons then return .error s!"a pack holds at most {maxIcons} icons"
    let now := (← Std.Time.Timestamp.now).toMillisecondsSinceUnixEpoch.val.toNat
    let st := max ((← a.stamp.get) + 1) now
    let pack := Json.mkObj [("prefix", pfx), ("width", (24 : Nat)), ("height", (24 : Nat)),
      ("stamp", st), ("icons", Json.mkObj all)]
    if let some d := a.dir then
      try
        let id := d / ".icons"
        unless ← id.pathExists do
          IO.FS.createDirAll id
          IO.setAccessRights id { user := { read := true, write := true, execution := true } }
        let tmp : System.FilePath := (packFile d pfx).toString ++ ".tmp"
        LeanTea.Os.writePrivateFile tmp pack.compress.toUTF8
        IO.FS.rename tmp (packFile d pfx)
      catch e => return .error s!"could not keep the icons: {e}"
    set ((m.filter (·.1 != pfx)) ++ [(pfx, pack)])
    a.stamp.set st
    a.wake.bump
    return .ok all.length

end Diagram.Icons
