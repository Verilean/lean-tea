import Diagram.Edit

/-! # Diagram.Architecture — Mermaid `architecture-beta` diagrams

Mermaid's diagram for cloud and network architecture:

    architecture-beta
        group api(cloud)[API]
        service db(database)[Database] in api
        service server(server)[Server] in api
        junction j in api
        db:L -- R:server
        server:T --> B:j
        gw:R --> L:db{group}

Groups, services (an icon and a title) and junctions, each optionally
`in` a group; links between sides (`L`, `R`, `T`, `B`) with an arrow at
either end (`<`, `>`). A link to or from a group is written on a
service in it, `db{group}` (Mermaid does not take a group's own id
there); it is read, and drawn, as the group's. An icon is one of Mermaid's (`cloud`, `database`,
`disk`, `internet`, `server`) or `pack:name` from a registered pack.

The diagram is read into the same `Graph` a flowchart gives (services
and junctions as nodes, groups, links with their sides), so the editor
and the layout treat both alike. Places are `%% @pos` comments as in a
flowchart. Edits (`apply`) rewrite only the lines they must. -/

namespace Diagram.Architecture

structure Item where
  kind : String   -- "group", "service", "junction"
  id : String
  icon : Option String := none
  title : Option String := none
  parent : Option String := none
  deriving Repr, Inhabited, BEq

structure Link where
  a : String
  aSide : String
  aGroup : Bool := false
  b : String
  bSide : String
  bGroup : Bool := false
  arrowA : Bool := false
  arrowB : Bool := false
  deriving Repr, Inhabited, BEq

inductive Stmt where
  | item (i : Item)
  | link (l : Link)
  | other (text : String)
  deriving Repr, Inhabited, BEq

private def isWs (c : Char) : Bool := c == ' ' || c == '\t'
private def idChar (c : Char) : Bool := c.isAlphanum || c == '_' || c == '-' || c.toNat > 127

private def takeWhile' (p : Char → Bool) (cs : List Char) : String × List Char :=
  (String.ofList (cs.takeWhile p), cs.dropWhile p)

private def trimL (cs : List Char) : List Char := cs.dropWhile isWs

/-- `kind id(icon)[title] in parent` -/
private def parseItem (kind : String) (rest : List Char) : Option Item := do
  let (id, rest) := takeWhile' idChar (trimL rest)
  if id.isEmpty then none
  let (icon, rest) ← match rest with
    | '(' :: more =>
      let (ic, after) := takeWhile' (· != ')') more
      match after with
      | ')' :: after => some (some ic.trimAscii.toString, after)
      | _ => none
    | _ => some (none, rest)
  let (title, rest) ← match rest with
    | '[' :: more =>
      let (t, after) := takeWhile' (· != ']') more
      match after with
      | ']' :: after => some (some t, after)
      | _ => none
    | _ => some (none, rest)
  let rest := trimL rest
  let parent ← match (String.ofList rest).splitOn " " |>.filter (!·.isEmpty) with
    | [] => some none
    | ["in", p] => some (some p)
    | _ => none
  return { kind, id, icon, title, parent }

/-- `a:S -- S:b`, `a{group}:S --> S:b`, … -/
private def parseLink (t : String) : Option Link := do
  let arrows := ["<-->", "-->", "<--", "--"]
  let arrow ← arrows.find? (fun a => (t.splitOn a).length == 2)
  match t.splitOn arrow with
  | [l, r] =>
    let l := l.trimAscii.toString
    let r := r.trimAscii.toString
    let (aPart, aSide) ← match l.splitOn ":" with
      | [x, s] => some (x, s.trimAscii.toString)
      | _ => none
    let (bSide, bPart) ← match r.splitOn ":" with
      | [s, x] => some (s.trimAscii.toString, x)
      | _ => none
    let sides := ["L", "R", "T", "B"]
    unless sides.contains aSide && sides.contains bSide do none
    let grp (x : String) : String × Bool :=
      if x.endsWith "{group}" then ((x.dropEnd 7).toString.trimAscii.toString, true) else (x.trimAscii.toString, false)
    let (a, ag) := grp aPart
    let (b, bg) := grp bPart
    if a.isEmpty || b.isEmpty then none
    return { a, aSide, aGroup := ag, b, bSide, bGroup := bg,
             arrowA := arrow.startsWith "<", arrowB := arrow.endsWith ">" }
  | _ => none

def parseStmt (t : String) : Stmt :=
  let t := t.trimAscii.toString
  let cs := t.toList
  let word := String.ofList (cs.takeWhile (!isWs ·))
  let rest := cs.drop word.length
  match word with
  | "group" | "service" | "junction" =>
    match parseItem word rest with
    | some i => .item i
    | none => .other t
  | _ => match parseLink t with
    | some l => .link l
    | none => .other t

def Item.print (i : Item) : String :=
  i.kind ++ " " ++ i.id ++ (i.icon.map (s!"({·})") |>.getD "") ++ (i.title.map (s!"[{·}]") |>.getD "") ++
    (i.parent.map (" in " ++ ·) |>.getD "")

def Link.print (l : Link) : String :=
  let arrow := (if l.arrowA then "<" else "") ++ "--" ++ (if l.arrowB then ">" else "")
  l.a ++ (if l.aGroup then "{group}" else "") ++ ":" ++ l.aSide ++ " " ++ arrow ++ " " ++
    l.bSide ++ ":" ++ l.b ++ (if l.bGroup then "{group}" else "")

def Stmt.print : Stmt → String
  | .item i => i.print
  | .link l => l.print
  | .other t => t

/-- A line of an architecture diagram: as written, its indentation, and
    what it says (`none` for the header, blanks, comments). -/
structure Line where
  raw : String
  indent : String
  stmt : Option Stmt
  /-- `%% @pos` and the like, read as in a flowchart. -/
  kind : LineKind
  deriving Inhabited

def isArchitecture (src : String) : Bool :=
  ((src.splitOn "\n").find? (fun l => let t := l.trimAscii.toString; !t.isEmpty && !t.startsWith "%%")).any
    (·.trimAscii.toString.startsWith "architecture-beta")

def parse (src : String) : Array Line := Id.run do
  let raws := (src.splitOn "\n").map (fun l => if l.endsWith "\r" then (l.dropEnd 1).toString else l)
  let raws := if raws.getLast? == some "" && raws.length > 1 then raws.dropLast else raws
  let mut out : Array Line := #[]
  for r in raws do
    let t := r.trimAscii.toString
    let indent := String.ofList (r.toList.takeWhile isWs)
    if t.isEmpty || t.startsWith "architecture-beta" then
      out := out.push { raw := r, indent, stmt := none, kind := .blank }
    else if t.startsWith "%%" then
      out := out.push { raw := r, indent, stmt := none, kind := parseLine r true }
    else
      out := out.push { raw := r, indent, stmt := some (parseStmt t), kind := .blank }
  return out

def render (ls : Array Line) : String := String.join (ls.toList.map (·.raw ++ "\n"))

/-- Mermaid's own architecture icons, drawn with the built-in pack. -/
def iconRef (ic : Option String) : Option String :=
  match ic with
  | some "cloud" => some "infra:cloud" | some "database" => some "infra:database"
  | some "disk" => some "infra:disk" | some "internet" => some "infra:internet"
  | some "server" => some "infra:server"
  | some s => if (s.splitOn ":").length == 2 then some s else some "infra:server"
  | none => none

/-- The picture, in the shape a flowchart's has. Junctions are small
    dots; links carry their sides as glued ports. -/
def graph (ls : Array Line) : Graph := Id.run do
  let mut nodes : Array Node := #[]
  let mut groups : Array Group := #[]
  let mut edges : Array Edge := #[]
  let mut pos : Std.HashMap String ((Int × Int) × Option (Nat × Nat)) := {}
  let mut routes : Std.HashMap (String × String) String := {}
  let mut vias : Std.HashMap (String × String) (Array (Int × Int)) := {}
  let mut folds : Std.HashSet String := {}
  let mut links : Array (Nat × Link) := #[]
  for i in [0:ls.size] do
    match ls[i]!.kind with
    | .pos id x y sz => pos := pos.insert id ((x, y), sz)
    | .route a b st => routes := routes.insert (a, b) st
    | .via a b pts => vias := vias.insert (a, b) pts
    | .fold gid => folds := folds.insert gid
    | _ => pure ()
    match ls[i]!.stmt with
    | some (.item it) =>
      if it.kind == "group" then
        groups := groups.push { id := it.id, title := it.title.getD it.id, parent := it.parent, first := i, last := i }
      else if it.kind == "junction" then
        nodes := nodes.push { id := it.id, label := "", shapeName := some "f-circ", parent := it.parent }
      else
        let n : Node := { id := it.id, label := it.title.getD it.id, icon := iconRef it.icon, parent := it.parent }
        nodes := nodes.push n
    | some (.link l) => links := links.push (i, l)
    | _ => pure ()
  /- `x{group}` is the group x is in (or x itself, written the old way). -/
  let parentOf (x : String) : Option String :=
    ((nodes.find? (·.id == x)).bind (·.parent))
  let isGroup (x : String) := groups.any (·.id == x)
  let resolve (x : String) (grp : Bool) : String :=
    if grp && !isGroup x then (parentOf x).getD x else x
  for (i, l) in links do
    let kind := (if l.arrowA then "<" else "") ++ (if l.arrowB then "-->" else "---")
    let kind := if kind == "<---" then "<--" else kind
    let site : Site := { line := i, stmt := 0, link := 0, a := 0, b := 0 }
    edges := edges.push { src := resolve l.a l.aGroup, dst := resolve l.b l.bGroup, kind, label := none, site,
                          ports := (l.aSide, l.bSide) }
  nodes := nodes.map fun n =>
    let p := pos.get? n.id
    let n := { n with pos := p.map (·.1), size := p.bind (·.2) }
    if n.shapeName == some "f-circ" && n.size.isNone then { n with size := some (20, 20) } else n
  let dflt := routes.getD ("*", "*") "elbow"
  edges := edges.map fun e => { e with route := routes.getD (e.src, e.dst) dflt, via := vias.getD (e.src, e.dst) #[] }
  /- Outermost groups first, as for a flowchart. -/
  let depth (g : Group) : Nat := Id.run do
    let mut k := 0
    let mut p := g.parent
    for _ in [0:groups.size] do
      match p with
      | some q => k := k + 1; p := (groups.find? (·.id == q)).bind (·.parent)
      | none => break
    return k
  groups := groups.map fun gr => { gr with folded := folds.contains gr.id }
  return { dir := "LR", nodes, groups := groups.qsort (fun a b => depth a < depth b), edges }

/-! ## Edits -/

private def mk (indent : String) (st : Stmt) : Line :=
  { raw := indent ++ st.print, indent, stmt := some st, kind := .blank }

private def metaLine (k : LineKind) : Line := { raw := k.print "", indent := "", stmt := none, kind := k }

private def unit (ls : Array Line) : String :=
  (ls.findSome? fun l => if l.stmt.isSome && !l.indent.isEmpty then some l.indent else none).getD "    "

/-- After the last statement (before the comments at the end). -/
private def stmtEnd (ls : Array Line) : Nat := Id.run do
  let mut at_ := ls.size
  let mut found := false
  for i in [0:ls.size] do
    if ls[i]!.stmt.isSome || ls[i]!.raw.trimAscii.toString.startsWith "architecture-beta" then
      at_ := i + 1; found := true
  return if found then at_ else ls.size

/-- Before the first statement (where a new group goes). -/
private def stmtStart (ls : Array Line) : Nat :=
  ((List.range ls.size).find? (fun i => ls[i]!.stmt.isSome)).getD ls.size

private def insertAt (ls : Array Line) (i : Nat) (new : Array Line) : Array Line :=
  ls.extract 0 i ++ new ++ ls.extract i ls.size

private def setMetaLine (ls : Array Line) (same : LineKind → Bool) (k : Option LineKind) : Array Line :=
  match ls.findIdx? (same ·.kind), k with
  | some i, some k => ls.set! i (metaLine k)
  | some i, none => ls.eraseIdx! i
  | none, some k => ls.push (metaLine k)
  | none, none => ls

private def mapItems (ls : Array Line) (f : Item → Item) : Array Line :=
  ls.map fun l => match l.stmt with
    | some (.item it) => let it' := f it; if it' == it then l else mk l.indent (.item it')
    | _ => l

/-- Mermaid's own icon name for one of the built-in pack's, else the
    `pack:name` as it is. -/
def iconName (ref : String) : String :=
  match ref with
  | "infra:cloud" => "cloud" | "infra:database" => "database" | "infra:disk" => "disk"
  | "infra:internet" => "internet" | "infra:server" => "server" | r => r

private def freshId (g : Graph) (pfx : String) : String := Id.run do
  let used := g.nodes.map (·.id) ++ g.groups.map (·.id)
  let mut k := 1
  for _ in [0:used.size + 2] do
    if !used.contains s!"{pfx}{k}" then break
    k := k + 1
  return s!"{pfx}{k}"

private def sidesFor (g : Graph) (a b : String) : String × String :=
  match (g.node? a).bind (·.pos), (g.node? b).bind (·.pos) with
  | some (ax, ay), some (bx, by_) =>
    let dx := bx - ax
    let dy := by_ - ay
    if dx.natAbs ≥ dy.natAbs then (if dx ≥ 0 then ("R", "L") else ("L", "R"))
    else (if dy ≥ 0 then ("B", "T") else ("T", "B"))
  | _, _ => ("R", "L")

private def items (ls : Array Line) : Array Item :=
  ls.filterMap fun l => match l.stmt with | some (.item it) => some it | _ => none

/-- How a link names the end `x` (a service, junction or group) in Mermaid:
    a group through a service in it, `svc{group}`, keeping `w` (the
    service written there now) when it still is in it. `none` when it
    cannot be named: `x` is gone, or no service is in the group. -/
private def nameEnd (its : Array Item) (x w : String) : Option (String × Bool) :=
  match its.find? (·.id == x) with
  | some it =>
    if it.kind == "group" then
      if its.any (fun s => s.id == w && s.kind == "service" && s.parent == some x) then some (w, true)
      else match its.find? (fun s => s.kind == "service" && s.parent == some x) with
        | some s => some (s.id, true)
        | none => if w == x then some (x, true) else none
    else some (x, false)
  | none => none

private def noEnd (x : String) : String :=
  s!"a link to the group {x} is written on a service in it; put one in it first"

/-- A title goes in `[…]` and cannot hold a bracket. -/
private def checkTitle (t : String) : Except String Unit := do
  if t.any (fun c => c == '[' || c == ']' || c == '\n') then
    throw "a title in an architecture diagram cannot hold [ or ] or a line break"

/-- After the groups changed: every link names its ends as it did before
    (`old`, read as `og`), through a service still in each group; a link
    whose end has gone, or whose group holds no service now, goes. -/
private def keepEnds (old : Array Line) (og : Graph) (out : Array Line) : Array Line := Id.run do
  let mut was : Std.HashMap String (Array (String × String)) := {}
  for e in og.edges do
    let t := old[e.site.line]!.raw.trimAscii.toString
    was := was.insert t ((was.getD t #[]).push (e.src, e.dst))
  let its := items out
  let mut res : Array Line := #[]
  for l in out do
    match l.stmt with
    | some (.link lk) =>
      let t := l.raw.trimAscii.toString
      match (was.getD t #[])[0]? with
      | some (x, y) =>
        was := was.insert t ((was.getD t #[]).extract 1 (was.getD t #[]).size)
        match nameEnd its x lk.a, nameEnd its y lk.b with
        | some (a, ag), some (b, bg) =>
          let lk' := { lk with a, aGroup := ag, b, bGroup := bg }
          res := res.push (if lk' == lk then l else mk l.indent (.link lk'))
        | _, _ => pure ()
      | none => res := res.push l
    | _ => res := res.push l
  return res

private def applyCore (src : String) (op : Op) : Except String (String × Option String) := do
  let ls := parse src
  let g := graph ls
  let known (id : String) := (g.node? id).isSome || (g.group? id).isSome
  let u := unit ls
  match op with
  | .move moves =>
    let mut ls := ls
    for (id, x, y) in moves do
      unless known id do throw s!"no node {id}"
      let size := (g.node? id).bind (·.size)
      ls := setMetaLine ls (fun k => match k with | .pos i _ _ _ => i == id | _ => false) (some (.pos id x y size))
    return (render ls, none)
  | .resize id x y w h =>
    unless known id do throw s!"no node {id}"
    return (render (setMetaLine ls (fun k => match k with | .pos i _ _ _ => i == id | _ => false)
      (some (.pos id x y (some (max w 20, max h 20))))), none)
  | .addNode label _ x y grp | .addAttrs #[("label", label)] x y grp =>
    checkTitle label
    let id := freshId g "s"
    if let some gid := grp then unless (g.group? gid).isSome do throw s!"no group {gid}"
    let st := Stmt.item { kind := "service", id, icon := some "server", title := some label, parent := grp }
    let ls := insertAt ls (stmtEnd ls) #[mk u st]
    return (render (ls.push (metaLine (.pos id x y none))), some id)
  | .addAttrs attrs x y grp =>
    let at_ (k : String) := (attrs.find? (·.1 == k)).map (·.2)
    let junction := at_ "shape" == some "f-circ" || at_ "shape" == some "junction"
    if let some t := at_ "label" then checkTitle t
    let id := freshId g (if junction then "j" else "s")
    if let some gid := grp then unless (g.group? gid).isSome do throw s!"no group {gid}"
    let it : Item := if junction then { kind := "junction", id, parent := grp }
      else { kind := "service", id, icon := some (iconName ((at_ "icon").getD "infra:server")),
             title := some ((at_ "label").getD id), parent := grp }
    let ls := insertAt ls (stmtEnd ls) #[mk u (.item it)]
    return (render (ls.push (metaLine (.pos id x y none))), some id)
  | .connect a b kind _ =>
    unless known a do throw s!"no node {a}"
    unless known b do throw s!"no node {b}"
    let (sa, sb) := sidesFor g a b
    let its := items ls
    let some (a', ag) := nameEnd its a "" | throw (noEnd a)
    let some (b', bg) := nameEnd its b "" | throw (noEnd b)
    let l : Link := { a := a', aSide := sa, aGroup := ag, b := b', bSide := sb, bGroup := bg,
                      arrowA := kind.startsWith "<", arrowB := kind.endsWith ">" }
    return (render (insertAt ls (stmtEnd ls) #[mk u (.link l)]), none)
  | .setLabel id label =>
    unless known id do throw s!"no node {id}"
    if (g.node? id).any (·.shapeName == some "f-circ") then throw "a junction has no title"
    checkTitle label
    return (render (mapItems ls fun it => if it.id == id then { it with title := some label } else it), none)
  | .setIcon id icon _ =>
    unless (g.node? id).isSome do throw s!"no service {id}"
    unless validIcon icon do throw "an icon is pack:name"
    return (render (mapItems ls fun it => if it.id == id && it.kind == "service" then { it with icon := some (iconName icon) } else it), none)
  | .setEdge i kind _ =>
    let some e := g.edges[i]? | throw s!"no edge {i}"
    let ls := ls.set! e.site.line (match ls[e.site.line]!.stmt with
      | some (.link l) => mk ls[e.site.line]!.indent (.link { l with arrowA := kind.startsWith "<", arrowB := kind.endsWith ">" })
      | _ => ls[e.site.line]!)
    return (render ls, none)
  | .setPorts i o inn =>
    let some e := g.edges[i]? | throw s!"no edge {i}"
    let ls := ls.set! e.site.line (match ls[e.site.line]!.stmt with
      | some (.link l) => mk ls[e.site.line]!.indent (.link { l with
          aSide := if o == "auto" then l.aSide else o, bSide := if inn == "auto" then l.bSide else inn })
      | _ => ls[e.site.line]!)
    return (render ls, none)
  | .reconnect i a b =>
    let some e := g.edges[i]? | throw s!"no edge {i}"
    unless known a do throw s!"no node {a}"
    unless known b do throw s!"no node {b}"
    let its := items ls
    let some (a', ag) := nameEnd its a "" | throw (noEnd a)
    let some (b', bg) := nameEnd its b "" | throw (noEnd b)
    let ls := ls.set! e.site.line (match ls[e.site.line]!.stmt with
      | some (.link l) => mk ls[e.site.line]!.indent (.link { l with a := a', b := b', aGroup := ag, bGroup := bg })
      | _ => ls[e.site.line]!)
    return (render ls, none)
  | .setRoute idxs st =>
    unless routeStyles.contains st do throw s!"unknown line style {st}"
    if idxs.isEmpty then
      return (render (setMetaLine ls (fun k => match k with | .route "*" "*" _ => true | _ => false) (some (.route "*" "*" st))), none)
    let mut ls := ls
    for i in idxs do
      let some e := g.edges[i]? | throw s!"no edge {i}"
      ls := setMetaLine ls (fun k => match k with | .route x y _ => x == e.src && y == e.dst | _ => false) (some (.route e.src e.dst st))
    return (render ls, none)
  | .setVia i pts =>
    let some e := g.edges[i]? | throw s!"no edge {i}"
    return (render (setMetaLine ls (fun k => match k with | .via x y _ => x == e.src && y == e.dst | _ => false)
      (if pts.isEmpty then none else some (.via e.src e.dst pts))), none)
  | .delete ids edges =>
    let mut gone : Std.HashSet String := {}
    for id in ids do
      unless known id do throw s!"no node {id}"
      gone := gone.insert id
      if (g.group? id).isSome then for x in g.inside id do gone := gone.insert x
    let cut := edges.filterMap (g.edges[·]?) |>.map (·.site.line)
    let ls := (List.range ls.size).toArray.filterMap fun i =>
      let l := ls[i]!
      match l.stmt, l.kind with
      | some (.item it), _ => if gone.contains it.id then none else some l
      | some (.link _), _ =>
        match g.edges.find? (·.site.line == i) with
        | some e => if gone.contains e.src || gone.contains e.dst || cut.contains i then none else some l
        | none => some l
      | _, .pos id _ _ _ => if gone.contains id then none else some l
      | _, .route a b _ | _, .via a b _ => if gone.contains a || gone.contains b then none else some l
      | _, _ => some l
    return (render ls, none)
  | .group ids title =>
    if ids.isEmpty then throw "nothing to group"
    checkTitle title
    for id in ids do unless known id do throw s!"no node {id}"
    let gid := freshId g "g"
    let parentOf (id : String) := match g.node? id with
      | some n => n.parent
      | none => (g.group? id).bind (·.parent)
    let ps := ids.map parentOf
    let common := if ps.all (· == ps[0]!) then ps[0]! else none
    let ls := mapItems ls fun it => if ids.contains it.id then { it with parent := some gid } else it
    let grp := Stmt.item { kind := "group", id := gid, icon := some "cloud", title := some title, parent := common }
    return (render (insertAt ls (stmtStart ls) #[mk u grp]), some gid)
  | .ungroup gid =>
    let some gr := g.group? gid | throw s!"no group {gid}"
    let ls := mapItems ls fun it => if it.parent == some gid then { it with parent := gr.parent } else it
    let ls := ls.filter fun l => match l.stmt with
      | some (.item it) => it.id != gid
      | some (.link lk) => lk.a != gid && lk.b != gid
      | _ => true
    return (render ls, none)
  | .moveToGroup ids target =>
    for id in ids do unless known id do throw s!"no node {id}"
    if let some t := target then
      unless (g.group? t).isSome do throw s!"no group {t}"
      if ids.contains t || ids.any (fun i => (g.inside i).contains t) then throw "a group cannot go into itself"
    return (render (mapItems ls fun it => if ids.contains it.id then { it with parent := target } else it), none)
  | .setShapeName .. | .setShape .. => throw "an architecture service is drawn by its icon; change the icon"
  | .setLabelAt .. => throw "architecture links have no text"
  | .setFold gid folded =>
    unless (g.group? gid).isSome do throw s!"no group {gid}"
    return (render (setMetaLine ls (fun k => match k with | .fold x => x == gid | _ => false)
      (if folded then some (.fold gid) else none)), none)
  | .setStyle .. => throw "architecture diagrams have no styles"
  | .setLook .. => throw "architecture services are not turned, layered or shadowed"
  | .addLine .. | .setLine .. => throw "architecture diagrams have no free lines"
  | .addFrame .. => throw "add a group to an architecture diagram with group"

/-- Make `op` in an architecture diagram. -/
def apply (src : String) (op : Op) : Except String (String × Option String) := do
  let (out, id) ← applyCore src op
  match op with
  | .group .. | .ungroup .. | .moveToGroup .. | .delete .. =>
    let old := parse src
    return (render (keepEnds old (graph old) (parse out)), id)
  | _ => return (out, id)

end Diagram.Architecture
