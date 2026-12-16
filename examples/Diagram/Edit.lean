import Diagram.Flowchart

/-! # Diagram.Edit — changes made on the picture, written into the text

Each `Op` is something a person does with the mouse (or an AI through
MCP): move or resize boxes, add one, link two, rename, change a shape
or an arrow, delete, group and ungroup, move into or out of a group.
`apply` makes the change in the Mermaid text and touches only the lines
it has to: a move rewrites one `%% @pos` comment; a new box or link is
one new line; a rename changes the text inside one pair of brackets.
Statements that must change are written again from what was read, with
the line's indentation.

Groups follow Mermaid's rule (see `Flowchart`): a node belongs to the
first subgraph, by its `end`, that names it. A new group is therefore
written at the start of its parent (or of the chart), so it closes
first and takes the nodes it names; taking a node out of a group
removes the mentions that would keep it there. -/

namespace Diagram

inductive Op where
  | move (moves : Array (String × Int × Int))
  | resize (id : String) (x y : Int) (w h : Nat)
  | addNode (label : String) (shape : Shape) (x y : Int) (group : Option String)
  | connect (src dst : String) (kind : String) (label : Option String)
  /-- A node's text, or a group's title. -/
  | setLabel (id label : String)
  | setShape (id : String) (shape : Shape)
  | setEdge (index : Nat) (kind : String) (label : Option String)
  /-- Nodes and groups (with everything in them) and edges by index. -/
  | delete (ids : Array String) (edges : Array Nat)
  | group (ids : Array String) (title : String)
  | ungroup (gid : String)
  | moveToGroup (ids : Array String) (target : Option String)
  /-- How links are drawn (`routeStyles`); no edges: every link that
      has no style of its own. -/
  | setRoute (edges : Array Nat) (style : String)
  /-- Points a link passes through (none: a plain route again). -/
  | setVia (edge : Nat) (pts : Array (Int × Int))
  /-- The sides a link is glued to (`sides`). -/
  | setPorts (edge : Nat) (out in_ : String)
  /-- Attach an end of a link to another node or group. -/
  | reconnect (edge : Nat) (src dst : String)
  /-- Set style properties (`fill`, `stroke`, `stroke-width`,
      `stroke-dasharray`, `opacity`, `color`, `font-size`, `font-family`,
      `font-weight`, `font-style`, `text-decoration`, `text-align`,
      `vertical-align`) of nodes or groups (`style ID …`) and links
      (`linkStyle N …`); an empty value removes the property. -/
  | setStyle (ids : Array String) (edges : Array Nat) (props : Array (String × String))
  /-- A node written as `id@{ … }` (Mermaid 11): `shape`, `icon`, `form`,
      `img`, `label`, … -/
  | addAttrs (attrs : Array (String × String)) (x y : Int) (group : Option String)
  /-- Any Mermaid 11 shape name (`@{ shape: name }`); the bracket shapes
      keep their brackets. -/
  | setShapeName (id name : String)
  /-- Show a node as an icon (`@{ icon: "pack:name", form: … }`). -/
  | setIcon (id icon : String) (form : Option String)
  /-- Show a group folded (one box) or open. -/
  | setFold (gid : String) (folded : Bool)
  /-- Set how nodes are drawn beyond Mermaid (`%% @look`): `turn`
      (0, 90, 180, 270), `flip` (`h`, `v`), `z` (drawn over lower ones),
      `shadow` (`on`); an empty value removes the property. -/
  | setLook (ids : Array String) (props : Array (String × String))
  /-- An empty group drawn as a frame `w` × `h` at `x`, `y` (a region to
      drop boxes into). -/
  | addFrame (title : String) (x y : Int) (w h : Nat)
  /-- A line on its own (`%% @line`), made with a new id. -/
  | addLine (pts : Array (Int × Int)) (props : Array (String × String))
  /-- Move a line's points (when given) and set its properties; an empty
      value removes one. -/
  | setLine (id : String) (pts : Option (Array (Int × Int))) (props : Array (String × String))
  /-- Where a link's text sits along it, in thousandths from its start
      (none: the middle). -/
  | setLabelAt (edge : Nat) (at_ : Option Nat)
  deriving Repr, Inhabited

/-- The kinds of arrow an edit may write. -/
def arrowKinds : List String :=
  ["-->", "---", "-.->", "-.-", "==>", "===", "--o", "--x", "<-->", "<-.->", "<==>"]

/-- The file's step of indentation: the shortest one its statements
    use, four spaces when none is indented. -/
private def unitOf (d : Doc) : String :=
  let ins := d.lines.filterMap fun l => match l.kind with
    | .stmts _ => if l.indent.isEmpty then none else some l.indent
    | _ => none
  ins.foldl (fun a b => if b.length < a.length then b else a) (ins[0]?.getD "    ")

/-- The indentation of top-level statements. -/
private def topIndent (d : Doc) : String :=
  (d.lines.findSome? fun l => match l.kind with
    | .stmts _ => some l.indent | _ => none).getD (unitOf d)

/-! ## Line primitives -/

private def reparse (d : Doc) : Doc := parse d.render

private def setStmts (d : Doc) (i : Nat) (ss : Array Stmt) : Doc :=
  if h : i < d.lines.size then
    let l := d.lines[i]
    if ss.isEmpty then { d with lines := d.lines.eraseIdx i }
    else { d with lines := d.lines.set i (mkLine l.indent (.stmts ss)) }
  else d

private def insertLines (d : Doc) (i : Nat) (ls : Array Line) : Doc :=
  let i := min i d.lines.size
  { d with lines := d.lines.extract 0 i ++ ls ++ d.lines.extract i d.lines.size }

/-- Where a new top-level statement goes: after the last statement (so
    before the `%% @pos` lines at the end). -/
private def topEnd (d : Doc) : Nat := Id.run do
  let mut at_ := d.lines.size
  let mut found := false
  for i in [0:d.lines.size] do
    match d.lines[i]!.kind with
    | .stmts _ | .header _ => at_ := i + 1; found := true
    | _ => pure ()
  return if found then at_ else d.lines.size

/-- The line after the chart's header (where a new top-level group goes). -/
private def topStart (d : Doc) : Nat :=
  match d.lines.findIdx? (fun l => match l.kind with | .header _ => true | _ => false) with
  | some i => i + 1
  | none => 0

private def stmtLine (indent : String) (s : Stmt) : Line := mkLine indent (.stmts #[s])

/-- The indentation for statements inside group `g`. -/
private def innerIndent (d : Doc) (g : Group) : String :=
  (d.lines[g.first]?.map (·.indent)).getD "" ++ unitOf d

private def setPos (d : Doc) (id : String) (x y : Int) (size : Option (Nat × Nat)) : Doc :=
  let k := LineKind.pos id x y size
  match d.lines.findIdx? (fun l => match l.kind with | .pos i _ _ _ => i == id | _ => false) with
  | some i => { d with lines := d.lines.set! i (mkLine "" k) }
  | none => { d with lines := d.lines.push (mkLine "" k) }

private def dropPos (d : Doc) (ids : Std.HashSet String) : Doc :=
  { d with lines := d.lines.filter fun l =>
      match l.kind with
      | .pos i _ _ _ => !ids.contains i
      | .route a b _ | .via a b _ | .port a b _ _ => !ids.contains a && !ids.contains b
      | .fold gid => !ids.contains gid
      | .labelAt a b _ => !ids.contains a && !ids.contains b
      | .look i _ => !ids.contains i
      | .line i _ _ => !ids.contains i
      | _ => true }

/-- Replace the comment line `same` finds with `k`, or add `k` at the
    end; `none` removes the line. -/
private def setMeta (d : Doc) (same : LineKind → Bool) (k : Option LineKind) : Doc :=
  match d.lines.findIdx? (same ·.kind), k with
  | some i, some k => { d with lines := d.lines.set! i (mkLine "" k) }
  | some i, none => { d with lines := d.lines.eraseIdx! i }
  | none, some k => { d with lines := d.lines.push (mkLine "" k) }
  | none, none => d

private def isVia (a b : String) : LineKind → Bool
  | .via x y _ => x == a && y == b | _ => false
private def isPort (a b : String) : LineKind → Bool
  | .port x y _ _ => x == a && y == b | _ => false
private def isRoute (a b : String) : LineKind → Bool
  | .route x y _ => x == a && y == b | _ => false

/-- Write `%% @route a b style`, replacing the one for `a b`; `elbow`
    for one pair removes its line (elbow is what a link without one gets
    unless `* *` says otherwise). -/
private def setRouteLine (d : Doc) (a b st : String) : Doc :=
  let k := LineKind.route a b st
  match d.lines.findIdx? (fun l => match l.kind with | .route x y _ => x == a && y == b | _ => false) with
  | some i => { d with lines := d.lines.set! i (mkLine "" k) }
  | none => { d with lines := d.lines.push (mkLine "" k) }

/-- An unused id: `pfx1`, `pfx2`, … -/
private def fresh (g : Graph) (pfx : String) : String := Id.run do
  let used : Std.HashSet String :=
    (g.nodes.map (·.id) ++ g.groups.map (·.id) ++ g.lines.map (·.id)).foldl (fun s x => s.insert x) {}
  let mut k := 1
  for _ in [0:g.nodes.size + g.groups.size + g.lines.size + 2] do
    if !used.contains s!"{pfx}{k}" then break
    k := k + 1
  return s!"{pfx}{k}"

/-! ## Mentions -/

/-- The innermost open subgraph at each line: the line of its
    `subgraph`, or `none` at the top. -/
private def contexts (d : Doc) : Array (Option Nat) := Id.run do
  let mut out : Array (Option Nat) := #[]
  let mut stack : Array Nat := #[]
  for i in [0:d.lines.size] do
    out := out.push stack.back?
    if let .stmts ss := d.lines[i]!.kind then
      for s in ss do
        match s with
        | .subgraph _ _ => stack := stack.push i
        | .endSub => stack := stack.pop
        | _ => pure ()
  return out

/-- How many statements mention `id` in each context. -/
private def mentionCount (d : Doc) (ctx : Array (Option Nat)) (id : String) (c : Option Nat) : Nat := Id.run do
  let mut n := 0
  for i in [0:d.lines.size] do
    if ctx[i]! == c then
      if let .stmts ss := d.lines[i]!.kind then
        for s in ss do
          if let .chain ch := s then
            if ch.groups.any (·.any (·.id == id)) then n := n + 1
  return n

/-! ## Rewriting a chain -/

/-- `c` without the nodes in `gone` and the link pairs in `cut`
    (`(link, a, b)`). `keep id` says whether a node left on its own
    must still be written (it is not mentioned elsewhere in the same
    place, or it carries text). -/
private def rewriteChain (c : Chain) (gone : String → Bool) (cut : Array (Nat × Nat × Nat))
    (keep : String → Bool) : Array Stmt := Id.run do
  let touches := c.groups.any (·.any (gone ·.id)) || !cut.isEmpty
  if !touches then return #[.chain c]
  let standalone (r : NodeRef) : Option Stmt :=
    if r.shape.isSome || r.cls.isSome || keep r.id then
      some (.chain { groups := #[#[r]], links := #[] })
    else none
  if cut.isEmpty then
    /- Only nodes go: split the chain where a group empties. -/
    let gs := c.groups.map (·.filter (!gone ·.id))
    let mut out : Array Stmt := #[]
    let mut curG : Array (Array NodeRef) := #[]
    let mut curL : Array Link := #[]
    for i in [0:gs.size] do
      let g := gs[i]!
      if g.isEmpty then
        if curG.size == 1 then
          for r in curG[0]! do
            if let some s := standalone r then out := out.push s
        else if curG.size > 1 then out := out.push (.chain { groups := curG, links := curL })
        curG := #[]; curL := #[]
      else
        if !curG.isEmpty then curL := curL.push c.links[i - 1]!
        curG := curG.push g
    if curG.size == 1 then
      for r in curG[0]! do
        if let some s := standalone r then out := out.push s
    else if curG.size > 1 then out := out.push (.chain { groups := curG, links := curL })
    return out
  /- Some single links go: write the remaining links one by one. -/
  let mut out : Array Stmt := #[]
  let mut written : Std.HashSet String := {}
  for li in [0:c.links.size] do
    let ga := c.groups.getD li #[]
    let gb := c.groups.getD (li + 1) #[]
    for a in [0:ga.size] do
      for b in [0:gb.size] do
        let ra := ga[a]!
        let rb := gb[b]!
        if !gone ra.id && !gone rb.id && !cut.contains (li, a, b) then
          let ra' := if written.contains ra.id then { id := ra.id } else ra
          written := written.insert ra.id
          let rb' := if written.contains rb.id then { id := rb.id } else rb
          written := written.insert rb.id
          out := out.push (.chain { groups := #[#[ra'], #[rb']], links := #[c.links[li]!] })
  for g in c.groups do
    for r in g do
      if !gone r.id && !written.contains r.id then
        written := written.insert r.id
        if let some s := standalone r then out := out.push s
  return out

/-- Apply `rewriteChain` to every statement; `cutAt` gives the link
    pairs to cut in statement `(line, stmt)`. Lines left empty go. -/
private def rewriteAll (d : Doc) (gone : String → Bool)
    (cutAt : Nat → Nat → Array (Nat × Nat × Nat)) : Doc := Id.run do
  let ctx := contexts d
  let mut lines : Array Line := #[]
  for i in [0:d.lines.size] do
    let l := d.lines[i]!
    match l.kind with
    | .stmts ss =>
      let mut out : Array Stmt := #[]
      let mut changed := false
      for si in [0:ss.size] do
        match ss[si]! with
        | .chain c =>
          let keep (id : String) := mentionCount d ctx id ctx[i]! ≤ 1
          let r := rewriteChain c gone (cutAt i si) keep
          if r != #[.chain c] then changed := true
          out := out ++ r
        | .other t =>
          /- `style id …`, `click id …`, `class a,b name` -/
          let ws := (t.splitOn " ").filter (!·.isEmpty)
          match ws with
          | k :: id :: _ =>
            if (k == "style" || k == "click") && gone id then changed := true
            else if k == "class" then
              let ids := id.splitOn ","
              let left := ids.filter (!gone ·)
              if left.length == ids.length then out := out.push (.other t)
              else
                changed := true
                if !left.isEmpty then
                  out := out.push (.other (" ".intercalate (k :: ",".intercalate left :: ws.drop 2)))
            else out := out.push (.other t)
          | _ => out := out.push (.other t)
        | s => out := out.push s
      if !changed then lines := lines.push l
      else if !out.isEmpty then lines := lines.push (mkLine l.indent (.stmts out))
    | _ => lines := lines.push l
  return { d with lines }

/-! ## Groups -/

/-- Remove the `subgraph` and `end` lines of `g` (and a `direction`
    right in it), keeping what is between, one step less indented. -/
private def unwrap (d : Doc) (g : Group) : Doc := Id.run do
  let outer := (d.lines[g.first]?.map (·.indent)).getD ""
  let step := unitOf d
  let mut lines : Array Line := #[]
  for i in [0:d.lines.size] do
    let l := d.lines[i]!
    if i == g.first || i == g.last then
      /- Keep any other statement written on the same line. -/
      if let .stmts ss := l.kind then
        let rest := ss.filter fun s => match s with
          | .subgraph id _ => !(i == g.first && id == g.id)
          | .endSub => i != g.last
          | _ => true
        if !rest.isEmpty then lines := lines.push (mkLine l.indent (.stmts rest))
    else if i > g.first && i < g.last then
      match l.kind with
      | .stmts #[.direction _] => pure ()
      | .stmts ss =>
        let ind := if l.indent.startsWith (outer ++ step) then (l.indent.drop step.length).toString else l.indent
        lines := lines.push (if ind == l.indent then l else mkLine ind (.stmts ss))
      | _ => lines := lines.push l
    else lines := lines.push l
  return { d with lines }

/-- Lines (with their indent) that name `ids` inside a new group. -/
private def groupBlock (unit indent gid title : String) (ids : Array String) : Array Line :=
  #[stmtLine indent (.subgraph gid (some title))] ++
    ids.map (fun id => stmtLine (indent ++ unit) (.chain { groups := #[#[{ id }]], links := #[] })) ++
    #[stmtLine indent .endSub]

/-- Take `ids` out of the blocks for which `drop` holds (by the line of
    their `subgraph`): a mention on its own goes; a link that names
    one of them moves to the top, and the other nodes of that link stay
    named in the block. -/
private def detach (d : Doc) (ids : Array String) (drop : Nat → Bool) : Doc := Id.run do
  let ctx := contexts d
  let mut lines : Array Line := #[]
  let mut moved : Array Line := #[]
  for i in [0:d.lines.size] do
    let l := d.lines[i]!
    match ctx[i]!, l.kind with
    | some c, .stmts ss =>
      if !drop c then lines := lines.push l
      else
        let mut out : Array Stmt := #[]
        let mut changed := false
        for s in ss do
          match s with
          | .chain ch =>
            if !ch.groups.any (·.any (ids.contains ·.id)) then out := out.push s
            else
              changed := true
              if ch.links.isEmpty then
                let left := (ch.groups.getD 0 #[]).filter (!ids.contains ·.id)
                if !left.isEmpty then out := out.push (.chain { groups := #[left], links := #[] })
              else
                moved := moved.push (stmtLine (topIndent d) s)
                for g in ch.groups do
                  for r in g do
                    if !ids.contains r.id then
                      out := out.push (.chain { groups := #[#[{ id := r.id }]], links := #[] })
          | _ => out := out.push s
        if !changed then lines := lines.push l
        else if !out.isEmpty then lines := lines.push (mkLine l.indent (.stmts out))
    | _, _ => lines := lines.push l
  let d := { d with lines }
  return insertLines d (topEnd d) moved

/-! ## Apply -/

private def known (g : Graph) (id : String) : Bool :=
  (g.node? id).isSome || (g.group? id).isSome

/-- `attrs` with `k` set to `v` (in place when present, else at the end). -/
def setAttr (attrs : Array (String × String)) (k v : String) : Array (String × String) :=
  if attrs.any (·.1 == k) then attrs.map fun (a, b) => if a == k then (a, v) else (a, b)
  else attrs.push (k, v)

def dropAttrs (attrs : Array (String × String)) (ks : List String) : Array (String × String) :=
  attrs.filter (!ks.contains ·.1)

/-- Mermaid 11's shape names (`@{ shape: … }`), with the short and the
    long form of each. -/
def shapeNames : List String :=
  ["rect", "rounded", "stadium", "subproc", "cyl", "circle", "dbl-circ", "odd", "diam", "hex",
   "lean-r", "lean-l", "trap-b", "trap-t", "doc", "docs", "notch-rect", "delay", "h-cyl", "lin-cyl",
   "curv-trap", "div-rect", "fork", "hourglass", "bolt", "brace", "brace-r", "braces", "win-pane",
   "f-circ", "lin-doc", "tri", "flip-tri", "sl-rect", "card", "bow-rect", "cross-circ", "tag-doc",
   "tag-rect", "st-rect", "text", "sm-circ", "fr-circ", "fr-rect", "lin-rect", "notch-pent", "flag",
   "bang", "cloud", "das",
   "decision", "process", "event", "terminal", "pill", "database", "document", "documents",
   "manual-input", "manual-file", "manual", "data-input-output", "in-out", "preparation", "extract",
   "collate", "comment", "display", "stored-data", "internal-storage", "multi-process", "paper-tape",
   "junction", "start", "stop", "summary", "lined-document", "divided-process", "loop-limit",
   "delay", "direct-access-storage", "disk", "card", "hard-drive", "odd",
   "round", "double-circle", "cylinder", "subroutine", "lean-right", "lean-left", "trapezoid",
   "trapezoid-alt"]

/-- `pack:name`, letters, digits, `-` and `_`. -/
def validIcon (s : String) : Bool :=
  match s.splitOn ":" with
  | [p, n] => !p.isEmpty && !n.isEmpty && (p ++ n).all (fun c => c.isAlphanum || c == '-' || c == '_')
  | _ => false

/-- Every op but styles, before `linkStyle` numbers are brought up to date. -/
private def applyCore (src : String) (op : Op) : Except String (String × Option String) := do
  let d := parse src
  unless d.isFlowchart do throw "only flowcharts can be edited on the picture"
  let g := d.graph
  match op with
  | .move moves =>
    let mut d := d
    for (id, x, y) in moves do
      unless known g id do throw s!"no node {id}"
      let size := ((g.node? id).bind (·.size)).orElse fun _ => (g.group? id).bind (·.size)
      d := setPos d id x y size
    return (d.render, none)
  | .resize id x y w h =>
    unless known g id do throw s!"no node {id}"
    return ((setPos d id x y (some (max w 20, max h 20))).render, none)
  | .addNode label shape x y grp =>
    let id := fresh g "n"
    let r : NodeRef := { id, shape := some shape, label }
    let line (ind : String) := stmtLine ind (.chain { groups := #[#[r]], links := #[] })
    let d ← match grp with
      | some gid =>
        let some gr := g.group? gid | throw s!"no group {gid}"
        if gr.first == gr.last then throw s!"group {gid} is written on one line; edit it as text"
        pure (insertLines d (gr.first + 1) #[line (innerIndent d gr)])
      | none => pure (insertLines d (topEnd d) #[line (topIndent d)])
    return ((setPos d id x y none).render, some id)
  | .connect a b kind label =>
    unless known g a do throw s!"no node {a}"
    unless known g b do throw s!"no node {b}"
    unless arrowKinds.contains kind do throw s!"unknown arrow {kind}"
    let s := Stmt.chain { groups := #[#[{ id := a }], #[{ id := b }]], links := #[{ kind, label }] }
    return ((insertLines d (topEnd d) #[stmtLine (topIndent d) s]).render, none)
  | .setLabel id label =>
    if let some gr := g.group? id then
      let some l := d.lines[gr.first]? | throw "group line"
      let .stmts ss := l.kind | throw "group line"
      let ss := ss.map fun s => match s with
        | .subgraph i _ => if i == id then .subgraph i (some label) else s
        | s => s
      return ((setStmts d gr.first ss).render, none)
    unless known g id do throw s!"no node {id}"
    let f (r : NodeRef) : NodeRef :=
      if r.attrs.isEmpty then { r with label, quoted := false }
      else { r with attrs := setAttr r.attrs "label" label }
    return (relabel d id f .rect label |>.render, none)
  | .setShape id shape =>
    unless (g.node? id).isSome do throw s!"no node {id}"
    let lab := ((g.node? id).map (·.label)).getD id
    let f (r : NodeRef) : NodeRef :=
      if r.attrs.isEmpty then { r with shape := some shape }
      else { r with attrs := setAttr (dropAttrs r.attrs ["icon", "form", "img"]) "shape" shape.v11 }
    return (relabel d id f shape lab |>.render, none)
  | .setShapeName id name =>
    let some n := g.node? id | throw s!"no node {id}"
    unless shapeNames.contains name do throw s!"unknown shape {name}"
    match Shape.ofName? name with
    | some sh =>
      let f (r : NodeRef) : NodeRef :=
        if r.attrs.isEmpty then { r with shape := some sh }
        else { r with attrs := setAttr (dropAttrs r.attrs ["icon", "form", "img"]) "shape" sh.v11 }
      return (relabel d id f sh n.label |>.render, none)
    | none =>
      let f (r : NodeRef) : NodeRef :=
        { id := r.id, cls := r.cls,
          attrs := setAttr (setAttr (dropAttrs r.attrs ["icon", "form", "img", "shape", "label"]) "shape" name) "label" n.label }
      return (relabel d id f .rect n.label |>.render, none)
  | .setIcon id icon form =>
    let some n := g.node? id | throw s!"no node {id}"
    unless validIcon icon do throw "an icon is pack:name (letters, digits, - and _)"
    let base := setAttr (dropAttrs #[] []) "icon" icon
    let base := match form with | some fm => setAttr base "form" fm | none => base
    let f (r : NodeRef) : NodeRef :=
      { id := r.id, cls := r.cls, attrs := setAttr (base ++ dropAttrs r.attrs ["icon", "form", "img", "shape", "label"]) "label" n.label }
    return (relabel d id f .rect n.label |>.render, none)
  | .addAttrs attrs x y grp =>
    if let some i := (attrs.find? (·.1 == "icon")).map (·.2) then
      unless validIcon i do throw "an icon is pack:name (letters, digits, - and _)"
    if let some sh := (attrs.find? (·.1 == "shape")).map (·.2) then
      unless shapeNames.contains sh do throw s!"unknown shape {sh}"
    let id := fresh g "n"
    let r : NodeRef := { id, attrs }
    let line (ind : String) := stmtLine ind (.chain { groups := #[#[r]], links := #[] })
    let d ← match grp with
      | some gid =>
        let some gr := g.group? gid | throw s!"no group {gid}"
        if gr.first == gr.last then throw s!"group {gid} is written on one line; edit it as text"
        pure (insertLines d (gr.first + 1) #[line (innerIndent d gr)])
      | none => pure (insertLines d (topEnd d) #[line (topIndent d)])
    return ((setPos d id x y none).render, some id)
  | .setEdge i kind label =>
    let some e := g.edges[i]? | throw s!"no edge {i}"
    unless arrowKinds.contains kind || kind == e.kind do throw s!"unknown arrow {kind}"
    let s := e.site
    let some l := d.lines[s.line]? | throw "edge line"
    let .stmts ss := l.kind | throw "edge line"
    let .chain c := ss[s.stmt]! | throw "edge statement"
    if (c.groups.getD s.link #[]).size == 1 && (c.groups.getD (s.link + 1) #[]).size == 1 then
      let c := { c with links := c.links.set! s.link { kind, label } }
      return ((setStmts d s.line (ss.set! s.stmt (.chain c))).render, none)
    /- One pair of an `A & B --> C` link: cut it out, write it alone. -/
    let d := rewriteAll d (fun _ => false)
      (fun li si => if li == s.line && si == s.stmt then #[(s.link, s.a, s.b)] else #[])
    let st := Stmt.chain { groups := #[#[{ id := e.src }], #[{ id := e.dst }]], links := #[{ kind, label }] }
    return ((insertLines d (topEnd d) #[stmtLine (topIndent d) st]).render, none)
  | .delete ids edges =>
    let mut all : Std.HashSet String := {}
    let isLine (id : String) := g.lines.any (·.id == id)
    for id in ids.filter isLine do all := all.insert id
    for id in ids.filter (!isLine ·) do
      unless known g id do throw s!"no node {id}"
      all := all.insert id
      if (g.group? id).isSome then
        for x in g.inside id do all := all.insert x
    let cuts := edges.filterMap (fun i => g.edges[i]?.map (·.site))
    let mut d := rewriteAll d (all.contains ·) fun li si =>
      (cuts.filter (fun s => s.line == li && s.stmt == si)).map (fun s => (s.link, s.a, s.b))
    /- Groups go last, from the inside out, each found again in the
       text as it now is. -/
    for _ in [0:g.groups.size] do
      let gr := d.graph.groups.reverse.find? (all.contains ·.id)
      match gr with
      | some gr => d := reparse (unwrap d gr)
      | none => break
    return ((dropPos d all).render, none)
  | .group ids title =>
    if ids.isEmpty then throw "nothing to group"
    for id in ids do unless known g id do throw s!"no node {id}"
    let gid := fresh g "g"
    let parentOf (id : String) : Option String :=
      match g.node? id with
      | some n => n.parent
      | none => (g.group? id).bind (·.parent)
    let ps := ids.map parentOf
    let common := if ps.all (· == ps[0]!) then ps[0]! else none
    let d ← match common.bind g.group? with
      | some p =>
        if p.first == p.last then throw s!"group {p.id} is written on one line; edit it as text"
        pure (insertLines d (p.first + 1) (groupBlock (unitOf d) (innerIndent d p) gid title ids))
      | none => pure (insertLines d (topStart d) (groupBlock (unitOf d) (topIndent d) gid title ids))
    return (d.render, some gid)
  | .ungroup gid =>
    let some gr := g.group? gid | throw s!"no group {gid}"
    let cut := g.edges.filter (fun e => e.src == gid || e.dst == gid) |>.map (·.site)
    let d := reparse (rewriteAll d (fun _ => false) fun li si =>
      (cut.filter (fun s => s.line == li && s.stmt == si)).map (fun s => (s.link, s.a, s.b)))
    let some gr' := d.graph.group? gid | throw s!"no group {gr.id}"
    return ((dropPos (unwrap d gr') (({} : Std.HashSet String).insert gid)).render, none)
  | .setRoute idxs st =>
    unless routeStyles.contains st do throw s!"unknown line style {st}"
    if idxs.isEmpty then return ((setRouteLine d "*" "*" st).render, none)
    let mut d := d
    for i in idxs do
      let some e := g.edges[i]? | throw s!"no edge {i}"
      d := setRouteLine d e.src e.dst st
    return (d.render, none)
  | .setVia i pts =>
    let some e := g.edges[i]? | throw s!"no edge {i}"
    let k := if pts.isEmpty then none else some (LineKind.via e.src e.dst pts)
    return ((setMeta d (isVia e.src e.dst) k).render, none)
  | .setPorts i o inn =>
    let some e := g.edges[i]? | throw s!"no edge {i}"
    unless isEnd o && isEnd inn do throw s!"a side is one of {sides}, or a pin p0, p1, …"
    let k := if o == "auto" && inn == "auto" then none else some (LineKind.port e.src e.dst o inn)
    return ((setMeta d (isPort e.src e.dst) k).render, none)
  | .reconnect i a b =>
    let some e := g.edges[i]? | throw s!"no edge {i}"
    unless known g a do throw s!"no node {a}"
    unless known g b do throw s!"no node {b}"
    if a == e.src && b == e.dst then return (src, none)
    let s := e.site
    let some l := d.lines[s.line]? | throw "edge line"
    let .stmts ss := l.kind | throw "edge line"
    let .chain c := ss[s.stmt]! | throw "edge statement"
    let one := c.groups.size == 2 && (c.groups.getD 0 #[]).size == 1 && (c.groups.getD 1 #[]).size == 1
    let link := c.links[s.link]!
    let d ←
      if one then
        /- `A --> B` alone: change the ids, keep the text each side had
           (a node whose text was given only here gets it back on its own line). -/
        let ra := (c.groups.getD 0 #[])[0]!
        let rb := (c.groups.getD 1 #[])[0]!
        let na : NodeRef := if a == ra.id then ra else { id := a }
        let nb : NodeRef := if b == rb.id then rb else { id := b }
        let keepA := if a != ra.id && ra.shape.isSome then #[Stmt.chain { groups := #[#[ra]], links := #[] }] else #[]
        let keepB := if b != rb.id && rb.shape.isSome then #[Stmt.chain { groups := #[#[rb]], links := #[] }] else #[]
        let ss := (ss.set! s.stmt (.chain { groups := #[#[na], #[nb]], links := #[link] }))
        pure (setStmts d s.line (keepA ++ keepB ++ ss))
      else
        let d := rewriteAll d (fun _ => false)
          (fun li si => if li == s.line && si == s.stmt then #[(s.link, s.a, s.b)] else #[])
        let st := Stmt.chain { groups := #[#[{ id := a }], #[{ id := b }]], links := #[link] }
        pure (insertLines d (topEnd d) #[stmtLine (topIndent d) st])
    /- The link's drawing goes with it. -/
    let move (same : String → String → LineKind → Bool) (mk : LineKind → Option LineKind) (d : Doc) : Doc :=
      match d.lines.find? (same e.src e.dst ·.kind) with
      | some l => setMeta (setMeta d (same e.src e.dst) none) (same a b) (mk l.kind)
      | none => d
    let d := move isRoute (fun k => match k with | .route _ _ st => some (.route a b st) | _ => none) d
    let d := move isPort (fun k => match k with | .port _ _ o i => some (.port a b o i) | _ => none) d
    let d := setMeta d (isVia e.src e.dst) none
    return (d.render, none)
  | .setStyle .. => throw "styles are set by apply"
  | .setLabelAt i at_ =>
    let some e := g.edges[i]? | throw s!"no edge {i}"
    if at_.any (· > 1000) then throw "a place along a link is 0 to 1000"
    return ((setMeta d (fun k => match k with | .labelAt x y _ => x == e.src && y == e.dst | _ => false)
      (at_.map (LineKind.labelAt e.src e.dst ·))).render, none)
  | .setFold gid folded =>
    unless (g.group? gid).isSome do throw s!"no group {gid}"
    let k := if folded then some (LineKind.fold gid) else none
    return ((setMeta d (fun k => match k with | .fold x => x == gid | _ => false) k).render, none)
  | .setLook ids props =>
    let mut d := d
    for id in ids do
      let some cur := ((g.node? id).map (·.look)).orElse (fun _ => (g.group? id).map (·.look))
        | throw s!"no node {id}"
      let mut ps := cur
      for (k, v) in props do
        ps := ps.filter (·.1 != k)
        unless v.isEmpty do ps := ps.push (k, v)
      ps := ps.qsort (fun a b => a.1 < b.1)
      d := setMeta d (fun k => match k with | .look x _ => x == id | _ => false)
        (if ps.isEmpty then none else some (LineKind.look id ps))
    return (d.render, none)
  | .addFrame title x y w h =>
    let gid := fresh g "g"
    let d := insertLines d (topStart d) (groupBlock (unitOf d) (topIndent d) gid title #[])
    return ((setPos d gid x y (some (max w 80, max h 60))).render, some gid)
  | .addLine pts props =>
    if pts.size < 2 then throw "a line has two points or more"
    let id := fresh g "line"
    return ((d.lines.push (mkLine "" (.line id pts props)) |> fun ls => { d with lines := ls }).render, some id)
  | .setLine id pts props =>
    let some l := g.lines.find? (·.id == id) | throw s!"no line {id}"
    let pts := pts.getD l.pts
    if pts.size < 2 then throw "a line has two points or more"
    let mut ps := l.props
    for (k, v) in props do
      ps := ps.filter (·.1 != k)
      unless v.isEmpty do ps := ps.push (k, v)
    return ((setMeta d (fun k => match k with | .line x _ _ => x == id | _ => false)
      (some (.line id pts ps))).render, none)
  | .moveToGroup ids target =>
    for id in ids do unless known g id do throw s!"no node {id}"
    match target with
    | none =>
      return ((detach d ids (fun _ => true)).render, none)
    | some gid =>
      let some gr := g.group? gid | throw s!"no group {gid}"
      if ids.contains gid || (ids.any fun i => (g.inside i).contains gid) then
        throw "a group cannot go into itself"
      /- Blocks that close before the target would keep the nodes. -/
      let d := reparse (detach d ids (fun first =>
        (g.groups.find? (·.first == first)).any (·.last < gr.last)))
      let some gr := d.graph.group? gid | throw s!"no group {gid}"
      if gr.first == gr.last then throw s!"group {gid} is written on one line; edit it as text"
      let ind := innerIndent d gr
      let ls := ids.map fun id => stmtLine ind (.chain { groups := #[#[{ id }]], links := #[] })
      return ((insertLines d (gr.first + 1) ls).render, none)
where
  /-- Change every mention of `id` that gives it text; when none does,
      give the first mention the shape and text. -/
  relabel (d : Doc) (id : String) (f : NodeRef → NodeRef) (shape : Shape) (label : String) : Doc := Id.run do
    let hasText := d.lines.any fun l => match l.kind with
      | .stmts ss => ss.any fun s => match s with
        | .chain c => c.groups.any (·.any fun r => r.id == id && (r.shape.isSome || !r.attrs.isEmpty))
        | _ => false
      | _ => false
    let mut first := true
    let mut lines : Array Line := #[]
    for l in d.lines do
      match l.kind with
      | .stmts ss =>
        let mut changed := false
        let mut out : Array Stmt := #[]
        for s in ss do
          match s with
          | .chain c =>
            let gs := c.groups.map fun grp => grp.map fun r =>
              if r.id != id then r
              else if r.shape.isSome || !r.attrs.isEmpty then f r
              else if !hasText && first then { r with shape := some shape, label }
              else r
            if c.groups.any (·.any (·.id == id)) && !hasText then first := false
            if gs != c.groups then changed := true
            out := out.push (.chain { c with groups := gs })
          | s => out := out.push s
        lines := lines.push (if changed then mkLine l.indent (.stmts out) else l)
      | _ => lines := lines.push l
    return { d with lines }

/-! ## Styles

Mermaid's own styling: `classDef NAME props`, `class A,B NAME`,
`A:::NAME`, `style ID props` and `linkStyle N[,M] props` (or
`linkStyle default props`). Properties are `key:value` pairs separated by
commas. -/

/-- `fill:#f9f,stroke:#333` → pairs, in order. -/
def parseProps (s : String) : Array (String × String) :=
  (s.splitOn ",").toArray.filterMap fun kv =>
    match kv.splitOn ":" with
    | k :: v => let k := k.trimAscii.toString; let v := (":".intercalate v).trimAscii.toString
                if k.isEmpty then none else some (k, v.dropSuffix ";" |>.toString)
    | [] => none

def printProps (ps : Array (String × String)) : String :=
  ",".intercalate (ps.toList.map fun (k, v) => k ++ ":" ++ v)

/-- `ps` with `more` laid over it; an empty value removes the key. -/
def mergeProps (ps more : Array (String × String)) : Array (String × String) :=
  more.foldl (init := ps) fun acc (k, v) =>
    let acc := acc.filter (·.1 != k)
    if v.isEmpty then acc else acc.push (k, v)

private def words (t : String) : List String := (t.splitOn " ").filter (!·.isEmpty)

/-- The style of every node or group (`classDef` through `class` and
    `:::`, then `style`), and of every link (`linkStyle default`, then
    its own), by the edge numbers of `g`. -/
def styles (d : Doc) (g : Graph) : Std.HashMap String (Array (String × String)) × Array (Array (String × String)) := Id.run do
  let mut defs : Std.HashMap String (Array (String × String)) := {}
  let mut classOf : Std.HashMap String (Array String) := {}
  let mut own : Std.HashMap String (Array (String × String)) := {}
  let mut linkDefault : Array (String × String) := #[]
  let mut linkOwn : Std.HashMap Nat (Array (String × String)) := {}
  for n in g.nodes do
    if let some c := n.cls then classOf := classOf.insert n.id #[c]
  for l in d.lines do
    if let .stmts ss := l.kind then
      for st in ss do
        if let .other t := st then
          match words t with
          | "classDef" :: name :: rest => defs := defs.insert name (parseProps (" ".intercalate rest))
          | "class" :: ids :: name :: _ =>
            for id in ids.splitOn "," do classOf := classOf.insert id ((classOf.getD id #[]).push name)
          | "style" :: id :: rest => own := own.insert id (mergeProps (own.getD id #[]) (parseProps (" ".intercalate rest)))
          | "linkStyle" :: which :: rest =>
            let ps := parseProps (" ".intercalate rest)
            if which == "default" then linkDefault := mergeProps linkDefault ps
            else for w in which.splitOn "," do
              if let some i := w.toNat? then linkOwn := linkOwn.insert i (mergeProps (linkOwn.getD i #[]) ps)
          | _ => pure ()
  let ids := g.nodes.map (·.id) ++ g.groups.map (·.id)
  let mut out : Std.HashMap String (Array (String × String)) := {}
  for id in ids do
    let base := (classOf.getD id #[]).foldl (fun acc c => mergeProps acc (defs.getD c #[])) (defs.getD "default" #[])
    let ps := mergeProps base (own.getD id #[])
    if !ps.isEmpty then out := out.insert id ps
  let links := (List.range g.edges.size).toArray.map fun i => mergeProps linkDefault (linkOwn.getD i #[])
  return (out, links)

/-- Set `props` on nodes and groups (`style` lines) and links
    (`linkStyle` lines, one per link changed). -/
private def setStyles (d : Doc) (g : Graph) (ids : Array String) (edges : Array Nat)
    (props : Array (String × String)) : Except String Doc := do
  let mut d := d
  for id in ids do
    unless (g.node? id).isSome || (g.group? id).isSome do throw s!"no node {id}"
    /- The last `style id` line holds the merged result; others go. -/
    let mut cur : Array (String × String) := #[]
    let mut at_ : Option Nat := none
    let mut lines : Array Line := #[]
    for l in d.lines do
      match l.kind with
      | .stmts #[.other t] =>
        match words t with
        | "style" :: i :: rest =>
          if i == id then
            cur := mergeProps cur (parseProps (" ".intercalate rest))
            if at_.isNone then at_ := some lines.size; lines := lines.push l
          else lines := lines.push l
        | _ => lines := lines.push l
      | _ => lines := lines.push l
    let ps := mergeProps cur props
    let line := mkLine (topIndent d) (.stmts #[.other ("style " ++ id ++ " " ++ printProps ps)])
    d := match at_, ps.isEmpty with
      | some i, true => { d with lines := lines.eraseIdx! i }
      | some i, false => { d with lines := lines.set! i { line with indent := lines[i]!.indent, raw := lines[i]!.indent ++ "style " ++ id ++ " " ++ printProps ps } }
      | none, true => { d with lines }
      | none, false => insertLines { d with lines } (topEnd { d with lines }) #[line]
  for i in edges do
    unless i < g.edges.size do throw s!"no edge {i}"
    let mut cur : Array (String × String) := #[]
    let mut lines : Array Line := #[]
    for l in d.lines do
      match l.kind with
      | .stmts #[.other t] =>
        match words t with
        | "linkStyle" :: which :: rest =>
          let ns := which.splitOn ","
          if ns.contains (toString i) then
            cur := mergeProps cur (parseProps (" ".intercalate rest))
            let left := ns.filter (· != toString i)
            if !left.isEmpty then
              lines := lines.push (mkLine l.indent (.stmts #[.other ("linkStyle " ++ ",".intercalate left ++ " " ++ " ".intercalate rest)]))
          else lines := lines.push l
        | _ => lines := lines.push l
      | _ => lines := lines.push l
    let ps := mergeProps cur props
    let d' : Doc := { d with lines }
    d := if ps.isEmpty then d'
      else insertLines d' (topEnd d') #[mkLine (topIndent d') (.stmts #[.other s!"linkStyle {i} {printProps ps}"])]
  return d

/-- After an edit, `linkStyle` numbers follow their links: each link of
    `old` is found again in `new` (same ends and kind, in order), and a
    style whose link is gone goes with it. `changed` names a link the
    edit itself changed, with its ends and kind now, and whether the edit
    cut it out of a statement such as `A & B --> C`: such a link is
    written alone after every statement, so it is the last link; any
    other stays at its number. -/
private def renumberLinkStyles (old : Graph) (src : String)
    (changed : Option (Nat × String × String × String × Bool)) : String := Id.run do
  let d := parse src
  let neu := d.graph
  if old.edges.size == 0 then return src
  let hasLinkStyle := d.lines.any fun l => match l.kind with
    | .stmts #[.other t] => t.startsWith "linkStyle" | _ => false
  if !hasLinkStyle then return src
  let key (e : Edge) := (e.src, e.dst, e.kind)
  let mut used : Std.HashSet Nat := {}
  let mut map : Std.HashMap Nat Nat := {}
  if let some (j, a, b, k, cut) := changed then
    let n := if cut then neu.edges.size - 1 else j
    let at? := if (neu.edges[n]?.map key) == some (a, b, k) then some n else none
    if let some n := at? then
      used := used.insert n
      map := map.insert j n
  for i in [0:old.edges.size] do
    if (changed.map (·.1)) == some i then continue
    let e := old.edges[i]!
    let found := (List.range neu.edges.size).find? fun k => !used.contains k && key neu.edges[k]! == key e
    if let some k := found then
      used := used.insert k
      map := map.insert i k
  if (List.range old.edges.size).all (fun i => map.get? i == some i) && old.edges.size == neu.edges.size then return src
  let lines := d.lines.filterMap fun l => match l.kind with
    | .stmts #[.other t] =>
      match words t with
      | "linkStyle" :: which :: rest =>
        if which == "default" then some l
        else
          let ns := (which.splitOn ",").filterMap (fun w => w.toNat?.bind map.get?)
          if ns.isEmpty then none
          else some (mkLine l.indent (.stmts #[.other ("linkStyle " ++ ",".intercalate (ns.map toString) ++ " " ++ " ".intercalate rest)]))
      | _ => some l
    | _ => some l
  return { d with lines }.render

/-- Make `op` in the text. Also returns the id of a node or group the
    op made. -/
def apply (src : String) (op : Op) : Except String (String × Option String) := do
  match op with
  | .setStyle ids edges props =>
    let d := parse src
    unless d.isFlowchart do throw "only flowcharts can be edited on the picture"
    return ((← setStyles d d.graph ids edges props).render, none)
  | _ =>
    let old := (parse src).graph
    let (out, id) ← applyCore src op
    let edgeOf (i : Nat) := old.edges[i]?
    /- Whether the edit wrote the link alone at the end (as `applyCore`
       does when the link shares a statement with others). -/
    let groupSizes (e : Edge) : Option (Array Nat × Nat) :=
      match (parse src).lines[e.site.line]? with
      | some { kind := .stmts ss, .. } =>
        match ss[e.site.stmt]? with
        | some (.chain c) => some (c.groups.map (·.size), e.site.link)
        | _ => none
      | _ => none
    let sharesEnds (e : Edge) : Bool := match groupSizes e with
      | some (gs, k) => gs.getD k 1 != 1 || gs.getD (k + 1) 1 != 1
      | none => false
    let notAlone (e : Edge) : Bool := match groupSizes e with
      | some (gs, _) => !(gs.size == 2 && gs.all (· == 1))
      | none => false
    let changed := match op with
      | .reconnect i a b => (edgeOf i).bind fun e =>
        if a == e.src && b == e.dst then none else some (i, a, b, e.kind, notAlone e)
      | .setEdge i kind _ => (edgeOf i).map fun e => (i, e.src, e.dst, kind, sharesEnds e)
      | _ => none
    return (renumberLinkStyles old out changed, id)

end Diagram
