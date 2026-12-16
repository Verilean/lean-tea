import Lean.Data.Json
import Diagram.Architecture

/-! # Diagram.Layout — where every box goes, and the picture as JSON

A box placed by hand has its `%% @pos` comment. Every other box gets a
place here:

* when no box is placed, all of them are laid out in ranks along the
  chart's direction (`TB`, `BT`, `LR`, `RL`): a box goes one rank past
  the boxes that link to it (links that close a cycle are left out),
  and boxes of one rank are side by side, those of a group together;
* when some are placed, each other box goes next to a placed box it is
  linked with (after it along the direction), or else past everything
  placed, and moves sideways until it overlaps nothing.

Every place is on a grid of `grid` pixels. A group is the box around
what it holds, with room for its title. `scene` gives all of it as
JSON for the page to draw; `layoutAll` writes the places of every box
into the text (the "tidy up" of the editor). -/

namespace Diagram

open Lean (Json)

def grid : Int := 20

private def snap (v : Int) : Int := ((v + grid / 2) / grid) * grid
private def snapUp (v : Nat) : Nat := ((v + 19) / 20) * 20

structure Box where
  x : Int
  y : Int
  w : Nat
  h : Nat
  deriving Repr, Inhabited, BEq

def Box.right (b : Box) : Int := b.x + b.w
def Box.bottom (b : Box) : Int := b.y + b.h

def Box.overlaps (a b : Box) (gap : Int := 20) : Bool :=
  a.x < b.right + gap && b.x < a.right + gap && a.y < b.bottom + gap && b.y < a.bottom + gap

/-- A box's size from its text: wide characters count double. -/
def defaultSize (n : Node) : Nat × Nat :=
  let lines := n.label.splitOn "\n"
  let width (s : String) : Nat := s.toList.foldl (fun a c => a + if c.toNat < 128 then 8 else 15) 0
  let tw := lines.foldl (fun a l => max a (width l)) 0
  let w := snapUp (min 320 (max 100 (tw + 40)))
  let h := snapUp (40 + 18 * (lines.length - 1))
  if n.icon.isSome || n.img.isSome then
    /- The picture above, the text under it. -/
    (snapUp (max 80 (tw + 16)), snapUp (60 + 18 * lines.length))
  else
  match n.shape with
  | .rhombus => (snapUp (w + 40), snapUp (h + 40))
  | .circle | .dblCircle => let s := max w h; (s, s)
  | .hexagon | .lean | .leanAlt | .trap | .trapAlt => (snapUp (w + 20), h)
  | _ => (w, h)

def Node.dims (n : Node) : Nat × Nat := n.size.getD (defaultSize n)

/-! ## Ranks -/

/-- Links between boxes (not groups) that do not close a cycle, found
    by a depth-first walk in the order the boxes were written. -/
private def forwardEdges (g : Graph) : Array (Nat × Nat) := Id.run do
  let idx : Std.HashMap String Nat := (g.nodes.mapIdx fun i n => (n.id, i)).foldl (fun m (k, v) => m.insert k v) {}
  let pairs := g.edges.filterMap fun e => do
    let a ← idx.get? e.src
    let b ← idx.get? e.dst
    if a == b then none else some (a, b)
  let n := g.nodes.size
  let succ := pairs.foldl (fun (s : Array (Array Nat)) (a, b) => s.modify a (·.push b)) (Array.replicate n #[])
  /- 0 unseen, 1 on the path, 2 done -/
  let mut state := Array.replicate n 0
  let mut back : Std.HashSet (Nat × Nat) := {}
  for root in [0:n] do
    if state[root]! != 0 then continue
    let mut stack : Array (Nat × Nat) := #[(root, 0)]
    state := state.set! root 1
    while !stack.isEmpty do
      let (v, k) := stack.back!
      if h : k < (succ[v]!).size then
        stack := stack.pop.push (v, k + 1)
        let w := (succ[v]!)[k]
        if state[w]! == 1 then back := back.insert (v, w)
        else if state[w]! == 0 then
          state := state.set! w 1
          stack := stack.push (w, 0)
      else
        state := state.set! v 2
        stack := stack.pop
  return pairs.filter (!back.contains ·)

/-- Each box's rank: the longest path of forward links to it. -/
private def ranks (n : Nat) (es : Array (Nat × Nat)) : Array Nat := Id.run do
  let mut r := Array.replicate n 0
  /- A DAG's longest paths settle within n rounds. -/
  for _ in [0:n] do
    let mut changed := false
    for (a, b) in es do
      if r[b]! < r[a]! + 1 then
        r := r.set! b (r[a]! + 1); changed := true
    if !changed then break
  return r

/-- The chain of groups a box is in, outermost first: boxes of one group
    sort together. -/
private def groupPath (g : Graph) (p : Option String) : List String := Id.run do
  let mut out : List String := []
  let mut cur := p
  for _ in [0:g.groups.size + 1] do
    match cur with
    | some q => out := q :: out; cur := (g.group? q).bind (·.parent)
    | none => break
  return out

private def autoAll (g : Graph) : Array Box := Id.run do
  let n := g.nodes.size
  let fwd := forwardEdges g
  let rk := ranks n fwd
  let maxR := rk.foldl max 0
  let horizontal := g.dir == "LR" || g.dir == "RL"
  let reversed := g.dir == "BT" || g.dir == "RL"
  let dims := g.nodes.map Node.dims
  /- Order in a rank: by group, then by where the boxes linking to it sit. -/
  let mut placeIn : Array Nat := Array.replicate n 0
  let mut byRank : Array (Array Nat) := Array.replicate (maxR + 1) #[]
  for r in [0:maxR + 1] do
    let members := (List.range n).filter (rk[·]! == r) |>.toArray
    let key (i : Nat) : String × Nat :=
      let preds := fwd.filter (·.2 == i) |>.map (placeIn[·.1]!)
      let bc := if preds.isEmpty then i * 10 else (preds.foldl (· + ·) 0) * 10 / preds.size
      (String.intercalate "/" (groupPath g g.nodes[i]!.parent), bc)
    let sorted := members.qsort fun a b =>
      let (ga, ba) := key a
      let (gb, bb) := key b
      ga < gb || (ga == gb && ba < bb)
    for k in [0:sorted.size] do placeIn := placeIn.set! sorted[k]! k
    byRank := byRank.set! r sorted
  /- Along the direction: each rank as deep as its largest box. -/
  let depthOf (i : Nat) : Nat := if horizontal then dims[i]!.1 else dims[i]!.2
  let breadthOf (i : Nat) : Nat := if horizontal then dims[i]!.2 else dims[i]!.1
  let mut along : Array Int := #[]
  let mut acc : Int := 0
  for r in [0:maxR + 1] do
    along := along.push acc
    let d := (byRank[r]!).foldl (fun a i => max a (depthOf i)) 0
    acc := acc + d + 80
  let total := acc
  let mut out : Array Box := Array.replicate n default
  for r in [0:maxR + 1] do
    let row := byRank[r]!
    let width : Int := row.foldl (fun a i => a + breadthOf i + 60) 0
    let mut c : Int := -(width / 2)
    for i in row do
      let a := if reversed then total - along[r]! - depthOf i else along[r]!
      let (w, h) := dims[i]!
      out := out.set! i (if horizontal then { x := a, y := c, w, h } else { x := c, y := a, w, h })
      c := c + breadthOf i + 60
  /- A group takes a band across the ranks it spans; a box of those
     ranks that is not in it moves past the band, so no group's box
     covers a box it does not hold. Outer groups first. -/
  let cross (b : Box) : Int × Int := if horizontal then (b.y, b.y + b.h) else (b.x, b.x + b.w)
  let shift (b : Box) (d : Int) : Box := if horizontal then { b with y := b.y + d } else { b with x := b.x + d }
  let inGroup (i : Nat) (gid : String) : Bool := (groupPath g g.nodes[i]!.parent).contains gid
  for _ in [0:3] do
    for gr in g.groups do
      let members := (List.range n).filter (inGroup · gr.id)
      if members.isEmpty then continue
      let lo := members.foldl (fun m i => min m (cross out[i]!).1) (cross out[members[0]!]!).1 - 40
      let hi := members.foldl (fun m i => max m (cross out[i]!).2) (cross out[members[0]!]!).2 + 40
      let r0 := members.foldl (fun m i => min m rk[i]!) rk[members[0]!]!
      let r1 := members.foldl (fun m i => max m rk[i]!) rk[members[0]!]!
      for i in [0:n] do
        if inGroup i gr.id || rk[i]! < r0 || rk[i]! > r1 then continue
        let (a, b) := cross out[i]!
        if b > lo && a < hi then
          /- Past the band, and everything after it in its rank with it. -/
          let d := hi + 20 - a
          for j in [0:n] do
            if rk[j]! == rk[i]! && !inGroup j gr.id && (cross out[j]!).1 ≥ a then
              out := out.set! j (shift out[j]! d)
  /- Move everything to start at (40, 40), on the grid. -/
  let minX := out.foldl (fun m b => min m b.x) 0
  let minY := out.foldl (fun m b => min m b.y) 0
  /- Room for the boxes of nested groups around the outermost boxes. -/
  let depth := (g.nodes.map fun nd => (groupPath g nd.parent).length).foldl max 0
  let mx : Int := 40 + 20 * depth
  let my : Int := 40 + 40 * depth
  return out.map fun b => { b with x := snap (b.x - minX + mx), y := snap (b.y - minY + my) }

/-- Every box's place: its own, or one found for it. -/
def Graph.boxes (g : Graph) : Array Box := Id.run do
  if g.nodes.all (·.pos.isNone) then return autoAll g
  let horizontal := g.dir == "LR" || g.dir == "RL"
  let reversed := g.dir == "BT" || g.dir == "RL"
  let mut out : Array (Option Box) := g.nodes.map fun n =>
    n.pos.map fun (x, y) => let (w, h) := n.dims; { x, y, w, h }
  for i in [0:g.nodes.size] do
    if out[i]!.isSome then continue
    let n := g.nodes[i]!
    let (w, h) := n.dims
    let placed := out.filterMap id
    let idxOf (id : String) := g.nodes.findIdx? (·.id == id)
    /- Next to a placed box it is linked with. -/
    let before := g.edges.findSome? fun e =>
      if e.dst == n.id then (idxOf e.src).bind (out[·]!) else none
    let after := g.edges.findSome? fun e =>
      if e.src == n.id then (idxOf e.dst).bind (out[·]!) else none
    let start : Box :=
      match before, after with
      | some p, _ =>
        if horizontal then
          { x := if reversed then p.x - w - 80 else p.right + 80, y := p.y, w, h }
        else { x := p.x, y := if reversed then p.y - h - 80 else p.bottom + 80, w, h }
      | none, some q =>
        if horizontal then
          { x := if reversed then q.right + 80 else q.x - w - 80, y := q.y, w, h }
        else { x := q.x, y := if reversed then q.bottom + 80 else q.y - h - 80, w, h }
      | none, none =>
        let r := placed.foldl (fun m b => max m b.right) 0
        { x := r + 80, y := 40, w, h }
    /- Sideways until it overlaps nothing placed. -/
    let mut b := { start with x := snap (max 0 start.x), y := snap (max 0 start.y) }
    for _ in [0:200] do
      if !placed.any (·.overlaps b) then break
      b := if horizontal then { b with y := b.y + grid } else { b with x := b.x + grid }
    out := out.set! i (some b)
  return out.map (·.getD default)

/-- Each group's box: around what it holds, with room for the title.
    Inner groups first. -/
def Graph.groupBoxes (g : Graph) (boxes : Array Box) : Array (String × Box) := Id.run do
  let mut done : Std.HashMap String Box := {}
  /- `g.groups` is outermost first; walk it backwards. -/
  for gr in g.groups.reverse do
    let kids := (g.nodes.mapIdx fun i n => (i, n)).filter (·.2.parent == some gr.id) |>.map (boxes[·.1]!)
    let subs := (g.groups.filter (·.parent == some gr.id)).filterMap (done.get? ·.id)
    let all := kids ++ subs
    let held : Option Box :=
      if all.isEmpty then none
      else
        let x0 := all.foldl (fun m b => min m b.x) all[0]!.x
        let y0 := all.foldl (fun m b => min m b.y) all[0]!.y
        let x1 := all.foldl (fun m b => max m b.right) all[0]!.right
        let y1 := all.foldl (fun m b => max m b.bottom) all[0]!.bottom
        some { x := x0 - 20, y := y0 - 40, w := (x1 - x0 + 40).toNat, h := (y1 - y0 + 60).toNat }
    /- A frame drawn by hand, grown to hold what is in it. -/
    let frame : Option Box := match gr.pos, gr.size with
      | some (x, y), some (w, h) => some { x, y, w, h }
      | _, _ => none
    let b : Box := match held, frame with
      | some a, some f =>
        let x0 := min a.x f.x; let y0 := min a.y f.y
        { x := x0, y := y0, w := (max a.right f.right - x0).toNat, h := (max a.bottom f.bottom - y0).toNat }
      | some a, none => a
      | none, some f => f
      | none, none =>
        let r := boxes.foldl (fun m b => max m b.right) 0
        { x := snap (r + 80), y := 40, w := 160, h := 100 }
    done := done.insert gr.id b
  return g.groups.map fun gr => (gr.id, done.getD gr.id default)

/-- An edit, on a flowchart or an architecture diagram. -/
def applyAny (src : String) (op : Op) : Except String (String × Option String) :=
  if Architecture.isArchitecture src then Architecture.apply src op else apply src op

/-- The picture of a text: a flowchart's or an architecture diagram's. -/
def graphOf? (src : String) : Option Graph :=
  if Architecture.isArchitecture src then some (Architecture.graph (Architecture.parse src))
  else
    let d := parse src
    if d.isFlowchart then some d.graph else none

/-! ## JSON -/

private def jStr? : Option String → Json
  | some s => Json.str s
  | none => Json.null

/-- What the page draws: boxes, groups, links, and whether each box was
    placed by hand. -/
def scene (src : String) : Json :=
  match graphOf? src with
  | none => Json.mkObj [("flowchart", false)]
  | some g =>
    let arch := Architecture.isArchitecture src
    let bs := g.boxes
    let gbs := g.groupBoxes bs
    let (nodeStyles, linkStyles) := if arch then ({}, #[]) else styles (parse src) g
    let sj (ps : Array (String × String)) : Json := Json.mkObj (ps.toList.map fun (k, v) => (k, Json.str v))
    let nodes := (g.nodes.zip bs).map fun (n, b) =>
      Json.mkObj [("id", n.id), ("label", n.label), ("shape", n.shapeName.getD n.shape.name),
        ("icon", jStr? n.icon), ("form", jStr? n.form), ("img", jStr? n.img),
        ("cls", jStr? n.cls), ("parent", jStr? n.parent),
        ("x", b.x), ("y", b.y), ("w", b.w), ("h", b.h), ("placed", n.pos.isSome),
        ("style", sj (nodeStyles.getD n.id #[])), ("look", sj n.look)]
    let groups := (g.groups.zip gbs).map fun (gr, (_, b)) =>
      Json.mkObj [("id", gr.id), ("title", gr.title), ("parent", jStr? gr.parent),
        ("x", b.x), ("y", b.y), ("w", b.w), ("h", b.h), ("style", sj (nodeStyles.getD gr.id #[])),
        ("folded", gr.folded), ("look", sj gr.look),
        ("frame", match gr.pos, gr.size with
          | some (x, y), some (w, h) => Json.mkObj [("x", x), ("y", y), ("w", w), ("h", h)]
          | _, _ => Json.null)]
    let edges := g.edges.mapIdx fun i e =>
      Json.mkObj [("i", i), ("src", e.src), ("dst", e.dst), ("kind", e.kind), ("label", jStr? e.label), ("route", e.route),
        ("via", Json.arr (e.via.map fun (x, y) => Json.mkObj [("x", x), ("y", y)])),
        ("out", e.ports.1), ("in", e.ports.2), ("style", sj (linkStyles.getD i #[])),
        ("labelAt", match e.labelAt with | some k => (k : Json) | none => Json.null)]
    Json.mkObj [("flowchart", true), ("kind", if arch then "architecture" else "flowchart"), ("dir", g.dir), ("grid", grid),
      ("nodes", Json.arr nodes), ("groups", Json.arr groups), ("edges", Json.arr edges),
      ("lines", Json.arr (g.lines.map fun l => Json.mkObj [("id", l.id),
        ("points", Json.arr (l.pts.map fun (x, y) => Json.mkObj [("x", x), ("y", y)])), ("style", sj l.props)]))]

/-- Write every box's place as it is now shown (the boxes placed by hand
    keep theirs; the others get the ones found for them). With `fresh`,
    all boxes are laid out again from scratch. -/
def layoutAll (src : String) (fresh : Bool := false) : Except String String := do
  let some g := graphOf? src | throw "only flowcharts and architecture diagrams can be laid out"
  let g := if fresh then { g with nodes := g.nodes.map ({ · with pos := none }) } else g
  let bs := g.boxes
  let moves := (g.nodes.zip bs).map fun (n, b) => (n.id, b.x, b.y)
  let (out, _) ← applyAny src (.move moves)
  return out

/-- Lay out only the boxes `ids` (and the links among them) again, in
    ranks along the direction, keeping the top-left corner of what they
    cover where it was. -/
def layoutSome (src : String) (ids : Array String) : Except String String := do
  let some g := graphOf? src | throw "only flowcharts and architecture diagrams can be laid out"
  let now := g.boxes
  let pick := (List.range g.nodes.size).filter (fun i => ids.contains g.nodes[i]!.id) |>.toArray
  if pick.isEmpty then throw "select the boxes to lay out"
  let sub : Graph := { g with
    nodes := pick.map fun i => { g.nodes[i]! with pos := none },
    edges := g.edges.filter fun e => ids.contains e.src && ids.contains e.dst }
  let fresh := sub.boxes
  let x0 := pick.foldl (fun m i => min m now[i]!.x) now[pick[0]!]!.x
  let y0 := pick.foldl (fun m i => min m now[i]!.y) now[pick[0]!]!.y
  let fx := fresh.foldl (fun m b => min m b.x) fresh[0]!.x
  let fy := fresh.foldl (fun m b => min m b.y) fresh[0]!.y
  let moves := (sub.nodes.zip fresh).map fun (n, b) => (n.id, b.x - fx + x0, b.y - fy + y0)
  let (out, _) ← applyAny src (.move moves)
  return out

end Diagram
