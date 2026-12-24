import LeanTea
import Diagram.Layout
import Diagram.Mcp
import Diagram.Guard
import Diagram.Icons

/-! # diagram_spec — flowchart text, edits on the picture, layout

Reading Mermaid flowcharts and writing them back unchanged; the picture
they describe (nodes, links, groups, with Mermaid's rule for which group
a node is in); each edit and the exact text it leaves; and the places
found for boxes nobody placed. -/

open Diagram LeanTea.LSpec

namespace DiagramSpec

def sample : String :=
  "flowchart LR\n" ++
  "  %% a comment\n" ++
  "  A[Start] --> B{Is it?}\n" ++
  "  B -- Yes --> C(OK)\n" ++
  "  B -->|No| D[(DB)] & E\n" ++
  "  subgraph g1 [My group]\n" ++
  "    C\n" ++
  "    subgraph g2\n" ++
  "      E\n" ++
  "    end\n" ++
  "  end\n" ++
  "  A -.-> E; E ==> A\n" ++
  "  style B fill:#f9f\n" ++
  "  classDef hot fill:#f00\n" ++
  "%% @pos A 20 40\n"

def g := (parse sample).graph

def ok (r : Except String (String × Option String)) : String :=
  match r with | .ok (s, _) => s | .error e => "ERROR " ++ e

def newId (r : Except String (String × Option String)) : Option String :=
  match r with | .ok (_, i) => i | .error _ => none

def parents (src : String) : List (String × Option String) :=
  ((parse src).graph.nodes.map fun n => (n.id, n.parent)).toList

def nodeOf (src id : String) : Option Node := (parse src).graph.node? id

/-- `sample` with `old` (one whole line, or several) replaced by `new`. -/
def with_ (old new : String) : String := sample.replace old new

def reading : LSpec := group "Reading" [
  it "text is written back exactly as it was read" ((parse sample).render == sample),
  it "CRLF line ends and a missing final newline read the same"
    ((parse "flowchart TD\r\n  A --> B").graph.edges.size == 1),
  it "the direction, with TD as TB" (g.dir == "LR" && (parse "graph TD\nA-->B").graph.dir == "TB"),
  it "nodes in the order they first appear, with text and shape"
    ((g.nodes.map fun n => (n.id, n.label, n.shape.name)).toList ==
      [("A", "Start", "rect"), ("B", "Is it?", "decision"), ("C", "OK", "round"),
       ("D", "DB", "cylinder"), ("E", "E", "rect")]),
  it "every shape's brackets read back as that shape"
    (Shape.all.all fun sh =>
      let (o, c) := sh.delims
      ((parse s!"flowchart TB\n  X{o}hi{c}").graph.node? "X").map (·.shape) == some sh),
  it "quoted text with brackets, and #quot;"
    ((nodeOf "flowchart TB\n  X[\"a [b] #quot;c#quot;\"]" "X").map (·.label) == some "a [b] \"c\""),
  it "links: kinds, |text| and -- text --> forms, & fans out"
    ((g.edges.map fun e => (e.src, e.dst, e.kind, e.label)).toList ==
      [("A", "B", "-->", none), ("B", "C", "-->", some "Yes"), ("B", "D", "-->", some "No"),
       ("B", "E", "-->", some "No"), ("A", "E", "-.->", none), ("E", "A", "==>", none)]),
  it "dotted and thick text forms"
    (((parse "flowchart TB\n  A -. maybe .-> B\n  C == big ==> D").graph.edges.map
      fun e => (e.kind, e.label)).toList == [("-.->", some "maybe"), ("==>", some "big")]),
  it "a dash inside an id, and a class suffix"
    (((parse "flowchart TB\n  a-b:::hot --> c").graph.nodes.map fun n => (n.id, n.cls)).toList ==
      [("a-b", some "hot"), ("c", none)]),
  it "groups, nested, with titles" ((g.groups.map fun x => (x.id, x.title, x.parent)).toList ==
      [("g1", "My group", none), ("g2", "g2", some "g1")]),
  it "a node is in the inner group, not the outer one" (parents sample ==
      [("A", none), ("B", none), ("C", some "g1"), ("D", none), ("E", some "g2")]),
  it "named in two sibling groups, a node stays in the first to end"
    (parents "flowchart TB\n  subgraph a\n    X\n  end\n  subgraph b\n    X\n  end\n" == [("X", some "a")]),
  it "a group named in another group is nested in it"
    (((parse "flowchart TB\n  subgraph a\n    X\n  end\n  subgraph b\n    a\n  end\n").graph.group? "a").bind (·.parent) == some "b"),
  it "positions come from %% @pos" ((g.node? "A").bind (·.pos) == some (20, 40)),
  it "other diagrams are kept as text and have no picture"
    (!(parse "sequenceDiagram\n  A->>B: hi\n").isFlowchart &&
      (parse "sequenceDiagram\n  A->>B: hi\n").render == "sequenceDiagram\n  A->>B: hi\n")
]

def editing : LSpec := group "Edits write only what they must" [
  it "move: one @pos line per box, the rest untouched"
    (ok (apply sample (.move #[("A", 40, 60), ("B", 200, 60)])) ==
      with_ "%% @pos A 20 40\n" "%% @pos A 40 60\n%% @pos B 200 60\n"),
  it "resize keeps the place and writes the size"
    (ok (apply sample (.resize "A" 20 40 160 60)) == with_ "%% @pos A 20 40\n" "%% @pos A 20 40 160 60\n"),
  it "add: a line in the group, at its indentation, and its place"
    (ok (apply sample (.addNode "New box" .rect 100 100 (some "g2"))) ==
      (with_ "    subgraph g2\n" "    subgraph g2\n      n1[New box]\n") ++ "%% @pos n1 100 100\n" &&
     newId (apply sample (.addNode "x" .rect 0 0 none)) == some "n1"),
  it "connect: one line after the last statement"
    (ok (apply sample (.connect "C" "D" "-->" (some "go"))) ==
      with_ "  classDef hot fill:#f00\n" "  classDef hot fill:#f00\n  C -->|go| D\n"),
  it "rename: the text inside the brackets, quoted when it needs quotes"
    (ok (apply sample (.setLabel "B" "Really [sure]?")) ==
      with_ "B{Is it?}" "B{\"Really [sure]?\"}"),
  it "rename a node that had no text gives its first mention one"
    (ok (apply "flowchart TB\n  A --> B\n  B --> C\n" (.setLabel "B" "Bee")) ==
      "flowchart TB\n  A --> B[Bee]\n  B --> C\n"),
  it "rename a group: its title" (ok (apply sample (.setLabel "g1" "Renamed")) ==
      with_ "subgraph g1 [My group]" "subgraph g1 [Renamed]"),
  it "shape change keeps the text" (ok (apply sample (.setShape "B" .hexagon)) ==
      with_ "B{Is it?}" "B{{Is it?}}"),
  it "arrow change on a one-to-one link rewrites that statement"
    (ok (apply sample (.setEdge 0 "-.->" (some "maybe"))) ==
      with_ "  A[Start] --> B{Is it?}\n" "  A[Start] -.->|maybe| B{Is it?}\n"),
  it "delete a node: its links, its style and its place go; nodes it linked stay"
    (ok (apply sample (.delete #["B"] #[])) ==
      "flowchart LR\n  %% a comment\n  A[Start]\n  C(OK)\n  D[(DB)]\n  subgraph g1 [My group]\n    C\n" ++
      "    subgraph g2\n      E\n    end\n  end\n  A -.-> E; E ==> A\n  classDef hot fill:#f00\n%% @pos A 20 40\n"),
  it "delete one link of an & fan-out"
    (ok (apply sample (.delete #[] #[3])) == with_ "  B -->|No| D[(DB)] & E\n" "  B -->|No| D[(DB)]\n"),
  it "delete a group with what is in it"
    ((parse (ok (apply sample (.delete #["g1"] #[])))).graph.nodes.map (·.id) == #["A", "B", "D"] &&
     (parse (ok (apply sample (.delete #["g1"] #[])))).graph.groups.isEmpty),
  it "group: a new block at the top takes the nodes"
    (parents (ok (apply sample (.group #["A", "D"] "Pair"))) ==
      [("A", some "g3"), ("D", some "g3"), ("B", none), ("C", some "g1"), ("E", some "g2")] &&
     newId (apply sample (.group #["A", "D"] "Pair")) == some "g3"),
  it "group nodes of one group: the new group is inside it"
    (((parse (ok (apply sample (.group #["C"] "Inner")))).graph.group? "g3").bind (·.parent) == some "g1"),
  it "ungroup: the block's lines stay, one step less indented"
    (ok (apply sample (.ungroup "g2")) == with_ "    subgraph g2\n      E\n    end\n" "    E\n"),
  it "move into a group from an inner one"
    (parents (ok (apply sample (.moveToGroup #["E"] (some "g1")))) ==
      [("A", none), ("B", none), ("C", some "g1"), ("D", none), ("E", some "g1")]),
  it "move out of every group"
    (parents (ok (apply sample (.moveToGroup #["C"] none))) ==
      [("A", none), ("B", none), ("C", none), ("D", none), ("E", some "g2")]),
  it "a link inside a group that names the node moves out; the other end stays"
    (parents (ok (apply "flowchart TB\n  subgraph a\n    X --> Y\n  end\n" (.moveToGroup #["X"] none))) ==
      [("Y", some "a"), ("X", none)]),
  it "unknown ids and arrows are refused"
    ((ok (apply sample (.connect "A" "Z" "-->" none))).startsWith "ERROR" &&
     (ok (apply sample (.connect "A" "B" "~~>" none))).startsWith "ERROR" &&
     (ok (apply sample (.moveToGroup #["g1"] (some "g2")))).startsWith "ERROR"),
  it "waypoints and sides are comments, read back on the link"
    (let t := ok (apply (ok (apply sample (.setVia 0 #[(100, 200), (160, -20)]))) (.setPorts 0 "B" "T"))
     t == sample ++ "%% @via A B 100,200 160,-20\n%% @port A B B T\n" &&
     ((parse t).graph.edges[0]?.map fun e => (e.via, e.ports)) == some (#[(100, 200), (160, -20)], ("B", "T"))),
  it "no waypoints and auto sides remove the comments"
    (ok (apply (ok (apply (sample ++ "%% @via A B 1,2\n%% @port A B L R\n") (.setVia 0 #[]))) (.setPorts 0 "auto" "auto")) == sample),
  it "reconnect a one-to-one link: the ids change, the text of the old end stays"
    (ok (apply sample (.reconnect 0 "A" "D")) ==
      with_ "  A[Start] --> B{Is it?}\n" "  B{Is it?}\n  A[Start] --> D\n"),
  it "reconnect one link of a fan-out: it is written on its own line, its route moves with it"
    (let t := ok (apply (sample ++ "%% @route B E straight\n") (.reconnect 3 "B" "C"))
     ((parse t).graph.edges.map fun e => (e.src, e.dst)).toList.contains ("B", "C") &&
     !((parse t).graph.edges.map fun e => (e.src, e.dst)).toList.contains ("B", "E") &&
     (t.splitOn "%% @route B C straight").length == 2),
  it "deleting a node removes the comments of its links"
    (((ok (apply (sample ++ "%% @via A B 1,2\n%% @port A B L R\n") (.delete #["B"] #[]))).splitOn "%% @").length == 2),
  it "several ops as one change, naming what an earlier one made as $k"
    (match applyOps sample #[
        Lean.Json.mkObj [("type", "add"), ("label", "X"), ("x", 0), ("y", 0)],
        Lean.Json.mkObj [("type", "add"), ("label", "Y"), ("x", 0), ("y", 100)],
        Lean.Json.mkObj [("type", "connect"), ("src", "$0"), ("dst", "$1")]] with
     | .ok (t, made) => made == #[(0, "n1"), (1, "n2")] && (t.splitOn "  n1 --> n2\n").length == 2
     | .error _ => false),
  it "a failing op in a list names its number"
    (match applyOps sample #[Lean.Json.mkObj [("type", "label"), ("id", "nope"), ("label", "x")]] with
     | .error e => e.startsWith "op 0:"
     | .ok _ => false),
  it "laying out only some boxes keeps where they start and moves nothing else"
    (match layoutSome sample #["A", "B"] with
     | .ok t =>
       let g2 := (parse t).graph
       let corner (bs : Array Box) := (min bs[0]!.x bs[1]!.x, min bs[0]!.y bs[1]!.y)
       (g2.node? "C").bind (·.pos) == none &&
         corner (g2.boxes.extract 0 2) == corner (g.boxes.extract 0 2) &&
         ((g2.boxes)[0]!.x < (g2.boxes)[1]!.x)
     | .error _ => false),
  it "style: the existing style line is merged, an empty value removes a property"
    (ok (apply sample (.setStyle #["B"] #[] #[("stroke", "#333"), ("fill", "")])) ==
      with_ "  style B fill:#f9f\n" "  style B stroke:#333\n"),
  it "style: a node without one gets a line after the statements"
    (ok (apply sample (.setStyle #["A"] #[] #[("fill", "#fde")])) ==
      with_ "  classDef hot fill:#f00\n" "  classDef hot fill:#f00\n  style A fill:#fde\n"),
  it "style: text placement, no fill, opacity and type are Mermaid style properties"
    (ok (apply sample (.setStyle #["A"] #[] #[("text-align", "left"), ("vertical-align", "bottom"),
        ("fill", "transparent"), ("opacity", "0.5"), ("font-family", "serif"), ("text-decoration", "underline")])) ==
      with_ "  classDef hot fill:#f00\n" ("  classDef hot fill:#f00\n  style A text-align:left,vertical-align:bottom," ++
        "fill:transparent,opacity:0.5,font-family:serif,text-decoration:underline\n")),
  it "style edits: text placement takes only its own values; unknown properties are refused"
    (let mk (k v : String) := opOfJson (Lean.Json.mkObj [("type", "style"), ("ids", Lean.Json.arr #["A"]),
        ("props", Lean.Json.mkObj [(k, Lean.Json.str v)])])
     let isOk (r : Except String Op) := match r with | .ok _ => true | .error _ => false
     isOk (mk "text-align" "right") && isOk (mk "vertical-align" "top") && isOk (mk "text-align" "") &&
       !isOk (mk "text-align" "justify") && !isOk (mk "vertical-align" "baseline") && !isOk (mk "rotate" "90deg") &&
       isOk (mk "rx" "8px") && !isOk (mk "rx" "9px")),
  it "look: turn, flip, z and shadow in one %% @look line, kept in name order; an empty value removes one"
    (let t1 := ok (apply sample (.setLook #["A", "B"] #[("turn", "90"), ("flip", "h"), ("shadow", "on")]))
     let t2 := ok (apply t1 (.setLook #["A"] #[("turn", ""), ("shadow", ""), ("flip", "")]))
     let t3 := ok (apply t1 (.setLook #["B"] #[("z", "-2")]))
     t1 == sample ++ "%% @look A flip:h shadow:on turn:90\n%% @look B flip:h shadow:on turn:90\n" &&
       t2 == sample ++ "%% @look B flip:h shadow:on turn:90\n" &&
       t3 == sample ++ "%% @look A flip:h shadow:on turn:90\n%% @look B flip:h shadow:on turn:90 z:-2\n" &&
       (((parse t3).graph.node? "B").map (·.look)) == some #[("flip", "h"), ("shadow", "on"), ("turn", "90"), ("z", "-2")]),
  it "look: deleting a node takes its look line"
    (let t1 := ok (apply sample (.setLook #["E"] #[("turn", "180")]))
     ((ok (apply t1 (.delete #["E"] #[]))).splitOn "@look").length == 1),
  it "look edits: each property takes only its own values"
    (let mk (k v : String) := opOfJson (Lean.Json.mkObj [("type", "look"), ("ids", Lean.Json.arr #["A"]),
        ("props", Lean.Json.mkObj [(k, Lean.Json.str v)])])
     let isOk (r : Except String Op) := match r with | .ok _ => true | .error _ => false
     isOk (mk "turn" "270") && isOk (mk "z" "-12") && isOk (mk "flip" "v") && isOk (mk "turn" "") &&
       !isOk (mk "turn" "45") && !isOk (mk "z" "1.5") && !isOk (mk "flip" "x") && !isOk (mk "color" "red")),
  it "a link glued to pins of icons: %% @port with p0, p1, …"
    (let t := ok (apply sample (.setPorts 0 "p2" "p0"))
     t == sample ++ "%% @port A B p2 p0\n" && ((parse t).graph.edges[0]!.ports == ("p2", "p0")) &&
       (match apply sample (.setPorts 0 "p" "x1") with | .ok _ => false | .error _ => true)),
  it "a line on its own: made with a new id, moved, styled, and deleted by its id"
    (let r := apply sample (.addLine #[(0, 40), (20, 40), (20, 0), (60, 0)] #[("stroke", "#c00")])
     let t1 := ok r
     let t2 := ok (apply t1 (.setLine "line1" (some #[(10, 50), (30, 50)]) #[("stroke-dasharray", "6,4"), ("stroke", "")]))
     let g2 := (parse t2).graph
     newId r == some "line1" &&
       t1 == sample ++ "%% @line line1 0,40 20,40 20,0 60,0 stroke:#c00\n" &&
       t2 == sample ++ "%% @line line1 10,50 30,50 stroke-dasharray:6,4\n" &&
       (g2.lines.map (·.pts)) == #[#[(10, 50), (30, 50)]] && g2.nodes.size == g.nodes.size &&
       ok (apply t2 (.delete #["line1"] #[])) == sample),
  it "a frame: an empty group with its place and size, kept when it is moved"
    (let r := apply sample (.addFrame "Tokyo region" 400 40 480 300)
     let t1 := ok r
     let gid := (newId r).getD ""
     let t2 := ok (apply t1 (.move #[(gid, 420, 60)]))
     let gg := (parse t2).graph
     let has (t p : String) := (t.splitOn p).length > 1
     gid == "g3" && has t1 "  subgraph g3 [Tokyo region]\n  end\n" && has t1 "%% @pos g3 400 40 480 300" &&
       has t2 "%% @pos g3 420 60 480 300" &&
       ((gg.group? "g3").map fun gr => (gr.pos, gr.size)) == some (some (420, 60), some (480, 300))),
  it "a group is drawn at least as big as its frame, and grows to hold what is in it"
    (let t := "flowchart LR\n  subgraph r [Region]\n    A\n  end\n%% @pos A 100 100 80 40\n%% @pos r 40 40 400 300\n"
     let gg := (parse t).graph
     let big := (gg.groupBoxes gg.boxes).find? (·.1 == "r") |>.map (·.2)
     let t2 := t.replace "%% @pos A 100 100" "%% @pos A 600 100"
     let g2 := (parse t2).graph
     let grown := (g2.groupBoxes g2.boxes).find? (·.1 == "r") |>.map (·.2)
     (big.map fun b => (b.x, b.y, b.w, b.h)) == some (40, 40, 400, 300) &&
       (grown.map fun b => (b.x, b.y, b.right)) == some (40, 40, 700)),
  it "an icon by a group's title: %% @look with a pack:name value"
    (let t := ok (apply sample (.setLook #["g1"] #[("icon", "infra:server")]))
     (t.splitOn "%% @look g1 icon:infra:server").length > 1 &&
       (((parse t).graph.group? "g1").map (·.look)) == some #[("icon", "infra:server")] &&
       (match opOfJson (Lean.Json.mkObj [("type", "look"), ("ids", Lean.Json.arr #["g1"]),
          ("props", Lean.Json.mkObj [("icon", "bad icon")])]) with | .ok _ => false | .error _ => true)),
  it "line edits: one point is not a line; values are plain"
    (let mk (props : List (String × Lean.Json)) := opOfJson (Lean.Json.mkObj ([("type", Lean.Json.str "line")] ++ props))
     let isOk (r : Except String Op) := match r with | .ok _ => true | .error _ => false
     let pt (x y : Int) := Lean.Json.mkObj [("x", Lean.toJson x), ("y", Lean.toJson y)]
     let pts := Lean.Json.arr #[pt 0 0, pt 5 0]
     isOk (mk [("points", pts), ("props", Lean.Json.mkObj [("stroke", "#123456")])]) &&
       !isOk (mk [("points", pts), ("props", Lean.Json.mkObj [("stroke", "red;x")])]) &&
       !isOk (mk [("points", pts), ("props", Lean.Json.mkObj [("fill", "red")])]) &&
       (match apply sample (.addLine #[(0, 0)] #[]) with | .ok _ => false | .error _ => true)),
  it "style of a link: one linkStyle line per link"
    (ok (apply sample (.setStyle #[] #[2] #[("stroke", "red"), ("stroke-width", "3px")])) ==
      with_ "  classDef hot fill:#f00\n" "  classDef hot fill:#f00\n  linkStyle 2 stroke:red,stroke-width:3px\n"),
  it "styles are read through classDef, class, ::: and style"
    (let t := "flowchart TB\n  A:::hot --> B\n  C\n  classDef hot fill:#f00,color:#fff\n  class C hot\n  style A color:#000\n"
     let (ns, _) := styles (parse t) (parse t).graph
     ns.get? "A" == some #[("fill", "#f00"), ("color", "#000")] && ns.get? "C" == some #[("fill", "#f00"), ("color", "#fff")] &&
       (ns.get? "B").isNone),
  it "linkStyle numbers follow their links when an earlier link is deleted"
    (let t := "flowchart TB\n  A --> B\n  B --> C\n  C --> D\n  linkStyle 2 stroke:red\n  linkStyle 0 stroke:blue\n"
     ok (apply t (.delete #[] #[1])) ==
       "flowchart TB\n  A --> B\n  C --> D\n  linkStyle 1 stroke:red\n  linkStyle 0 stroke:blue\n"),
  it "a linkStyle of a deleted link goes"
    (let t := "flowchart TB\n  A --> B\n  B --> C\n  linkStyle 1 stroke:red\n"
     ok (apply t (.delete #[] #[1])) == "flowchart TB\n  A --> B\n  C\n"),
  it "Mermaid 11 nodes: id@{ … } read, with label, shape and icon, and written back as they were"
    (let t := "flowchart LR\n  a@{ shape: doc, label: \"Spec, v2\" } --> b@{ icon: \"infra:server\", form: square, label: \"API\" }\n"
     let gg := (parse t).graph
     (parse t).render == t &&
       ((gg.node? "a").map fun n => (n.label, n.shapeName)) == some ("Spec, v2", some "doc") &&
       ((gg.node? "b").map fun n => (n.label, n.icon, n.form)) == some ("API", some "infra:server", some "square")),
  it "rename a Mermaid 11 node: its label attribute"
    (ok (apply "flowchart LR\n  a@{ shape: doc, label: \"Spec\" }\n" (.setLabel "a" "New spec")) ==
      "flowchart LR\n  a@{ shape: doc, label: \"New spec\" }\n"),
  it "a shape with no bracket form turns the node into id@{ shape, label }"
    (ok (apply sample (.setShapeName "A" "doc")) == with_ "A[Start]" "A@{ shape: doc, label: Start }"),
  it "a bracket shape keeps the brackets"
    (ok (apply sample (.setShapeName "A" "decision")) == with_ "A[Start]" "A{Start}"),
  it "an icon replaces the shape and keeps the text"
    (ok (apply sample (.setIcon "A" "infra:user" (some "circle"))) ==
      with_ "A[Start]" "A@{ icon: \"infra:user\", form: circle, label: Start }"),
  it "a new icon node, and bad icon names refused"
    (newId (apply sample (.addAttrs #[("icon", "circuit:resistor"), ("label", "R1")] 0 0 none)) == some "n1" &&
     (ok (apply sample (.setIcon "A" "<script>" none))).startsWith "ERROR" &&
     (ok (apply sample (.setShapeName "A" "nope"))).startsWith "ERROR"),
  it "fold and open a group: one comment"
    (ok (apply sample (.setFold "g1" true)) == sample ++ "%% @fold g1\n" &&
     ok (apply (sample ++ "%% @fold g1\n") (.setFold "g1" false)) == sample &&
     ((parse (sample ++ "%% @fold g1\n")).graph.group? "g1").map (·.folded) == some true),
  it "where a link's text sits: one comment, read back on the link"
    (let t := ok (apply sample (.setLabelAt 1 (some 250)))
     t == sample ++ "%% @label B C 250\n" && ((parse t).graph.edges[1]?.bind (·.labelAt)) == some 250 &&
     ok (apply t (.setLabelAt 1 none)) == sample &&
     (ok (apply sample (.setLabelAt 1 (some 1001)))).startsWith "ERROR"),
  it "a link keeps its linkStyle when its kind changes"
    (let t := "flowchart LR\n  A --> B\n  B --> C\n  linkStyle 0 stroke:#ff0000\n"
     ok (apply t (.setEdge 0 "==>" none)) == "flowchart LR\n  A ==> B\n  B --> C\n  linkStyle 0 stroke:#ff0000\n"),
  it "a link cut out of A & B --> C by a new kind keeps its linkStyle"
    (let t := "flowchart LR\n  A & B --> C\n  D --> E\n  linkStyle 0 stroke:red\n  linkStyle 1 stroke:blue\n"
     let out := ok (apply t (.setEdge 0 "==>" none))
     let gg := (parse out).graph
     let red := (List.range gg.edges.size).filter fun k => (out.splitOn s!"linkStyle {k} stroke:red").length > 1
     red.map (fun k => gg.edges[k]!.src ++ gg.edges[k]!.kind ++ gg.edges[k]!.dst) == ["A==>C"] &&
       (out.splitOn "stroke:blue").length == 2),
  it "a link cut out of A & B --> C keeps its style beside a link like it already there"
    (let t := "flowchart LR\n  A & B --> C\n  B ==>|Existing| C\n  linkStyle 1 stroke:red\n  linkStyle 2 stroke:blue\n"
     let out := ok (apply t (.setEdge 1 "==>" (some "Changed")))
     let gg := (parse out).graph
     let styleOf (lab : String) := (List.range gg.edges.size).find? (fun k => gg.edges[k]!.label == some lab) |>.bind fun k =>
       if (out.splitOn s!"linkStyle {k} stroke:red").length > 1 then some "red"
       else if (out.splitOn s!"linkStyle {k} stroke:blue").length > 1 then some "blue" else none
     styleOf "Changed" == some "red" && styleOf "Existing" == some "blue"),
  it "a link reconnected out of A & B --> C keeps its linkStyle"
    (let t := "flowchart LR\n  A & B --> C\n  D\n  linkStyle 1 stroke:red\n"
     let out := ok (apply t (.reconnect 1 "B" "D"))
     let gg := (parse out).graph
     let red := (List.range gg.edges.size).filter fun k => (out.splitOn s!"linkStyle {k} stroke:red").length > 1
     red.map (fun k => gg.edges[k]!.src ++ gg.edges[k]!.dst) == ["BD"]),
  it "a link keeps its linkStyle when its kind changes and a twin follows it"
    (let t := "flowchart LR\n  A --> B\n  A --> B\n  linkStyle 0 stroke:red\n  linkStyle 1 stroke:blue\n"
     ok (apply t (.setEdge 0 "-.->" none)) == "flowchart LR\n  A -.-> B\n  A --> B\n  linkStyle 0 stroke:red\n  linkStyle 1 stroke:blue\n"),
  it "other diagrams are not edited on the picture"
    ((ok (apply "sequenceDiagram\n  A->>B: hi\n" (.move #[("A", 0, 0)]))).startsWith "ERROR")
]

def arch : String :=
  "architecture-beta\n" ++
  "    group api(cloud)[API]\n" ++
  "    service db(database)[Database] in api\n" ++
  "    service server(server)[Server] in api\n" ++
  "    junction j in api\n" ++
  "    service gw(internet)[Gateway]\n" ++
  "    db:L -- R:server\n" ++
  "    server:T --> B:j\n" ++
  "    gw:R --> L:db{group}\n"

def archOk (op : Op) : String := ok (applyAny arch op)

def lastEdge (src : String) : Option (String × String) :=
  (graphOf? src).bind fun gg => gg.edges.back?.map fun e => (e.src, e.dst)

def architecture : LSpec :=
  let ag := (graphOf? arch).getD default
  group "Architecture diagrams" [
    it "read: services with icons and titles, junctions, groups, links with their sides"
      ((ag.nodes.map fun n => (n.id, n.label, n.icon, n.parent)).toList ==
        [("db", "Database", some "infra:database", some "api"), ("server", "Server", some "infra:server", some "api"),
         ("j", "", none, some "api"), ("gw", "Gateway", some "infra:internet", none)] &&
       (ag.edges.map fun e => (e.src, e.dst, e.kind, e.ports)).toList ==
        [("db", "server", "---", ("L", "R")), ("server", "j", "-->", ("T", "B")), ("gw", "api", "-->", ("R", "L"))] &&
       (ag.groups.map (·.id)).toList == ["api"]),
    it "written back exactly" (Architecture.render (Architecture.parse arch) == arch),
    it "move writes a place comment" (archOk (.move #[("db", 40, 60)]) == arch ++ "%% @pos db 40 60\n"),
    it "add a service with an icon, in a group"
      (archOk (.addAttrs #[("icon", "infra:queue"), ("label", "Jobs")] 0 0 (some "api")) ==
        (arch.replace "    gw:R --> L:db{group}\n" "    gw:R --> L:db{group}\n    service s1(infra:queue)[Jobs] in api\n") ++ "%% @pos s1 0 0\n"),
    it "connect writes sides and arrows"
      (archOk (.connect "gw" "db" "<-->" none) == arch ++ "    gw:R <--> L:db\n"),
    it "rename and change the icon (the built-in ones by Mermaid's name)"
      (archOk (.setLabel "db" "Primary") == arch.replace "[Database]" "[Primary]" &&
       archOk (.setIcon "gw" "infra:cloud" none) == arch.replace "gw(internet)" "gw(cloud)"),
    it "glue a link to other sides" (archOk (.setPorts 0 "B" "auto") == arch.replace "db:L -- R:server" "db:B -- R:server"),
    it "group two services: a new group line, and in it"
      (let t := archOk (.group #["db", "server"] "Data")
       t.startsWith "architecture-beta\n    group g1(cloud)[Data] in api\n" &&
       ((graphOf? t).bind (·.node? "db")).bind (·.parent) == some "g1"),
    it "ungroup: members go to the group's parent, links to the group go"
      (let t := archOk (.ungroup "api")
       !((t.splitOn "group api").length > 1) && !((t.splitOn "{group}").length > 1) &&
       ((graphOf? t).bind (·.node? "db")).bind (·.parent) == none),
    it "delete a service: its links and places go"
      (archOk (.delete #["server"] #[]) ==
        "architecture-beta\n    group api(cloud)[API]\n    service db(database)[Database] in api\n    junction j in api\n    service gw(internet)[Gateway]\n    gw:R --> L:db{group}\n"),
    it "a link to a group is written on a service in it, and read as the group's"
      (archOk (.connect "gw" "api" "<--" none) == arch ++ "    gw:R <-- L:db{group}\n" &&
       lastEdge (arch ++ "    gw:R <-- L:db{group}\n") == some ("gw", "api")),
    it "a link from a group written the old way, on the group's own id, is still the group's"
      (lastEdge (arch ++ "    api{group}:B --> T:gw\n") == some ("api", "gw")),
    it "a group with no service in it cannot be linked"
      ((ok (applyAny "architecture-beta\n    group e(cloud)[Empty]\n    service s(server)[S]\n" (.connect "s" "e" "-->" none))).startsWith "ERROR"),
    it "the service a group link is written on goes: the link is written on another one"
      (let t := archOk (.delete #["db"] #[])
       ((t.splitOn "gw:R --> L:server{group}").length > 1) &&
         lastEdge t == some ("gw", "api")),
    it "the service a group link is written on leaves the group: the link stays the group's"
      (let t := archOk (.moveToGroup #["db"] none)
       ((t.splitOn "gw:R --> L:server{group}").length > 1)),
    it "titles with brackets are refused, the diagram is kept"
      ((archOk (.setLabel "db" "API [primary]")).startsWith "ERROR" &&
       (archOk (.addNode "a]b" .rect 0 0 none)).startsWith "ERROR" &&
       (archOk (.group #["gw"] "[x]")).startsWith "ERROR"),
    it "styles and flowchart shapes are refused"
      ((archOk (.setStyle #["db"] #[] #[("fill", "red")])).startsWith "ERROR" &&
       (archOk (.setShapeName "db" "doc")).startsWith "ERROR"),
    it "the scene says what kind of diagram it is"
      ((scene arch).getObjValD "kind" == Lean.Json.str "architecture")
  ]

def onGrid (b : Box) : Bool := b.x % 20 == 0 && b.y % 20 == 0

def noOverlap (bs : Array Box) : Bool :=
  (List.range bs.size).all fun i => (List.range bs.size).all fun j =>
    i == j || !(bs[i]!.overlaps bs[j]! 0)

def chain10 : String :=
  "flowchart TB\n" ++ String.join ((List.range 9).map fun i => s!"  n{i} --> n{i + 1}\n") ++
  "  n0 --> n5\n  n3 --> n1\n"

def layout : LSpec :=
  let bs := g.boxes
  let auto := (parse chain10).graph
  let ab := auto.boxes
  let mixed := (parse "flowchart TB\n  A --> B\n  A --> C\n  A --> D\n%% @pos A 100 100\n").graph
  let mb := mixed.boxes
  let gb := g.groupBoxes bs
  let inside (outer inner : Box) := outer.x ≤ inner.x && outer.y ≤ inner.y &&
    inner.right ≤ outer.right && inner.bottom ≤ outer.bottom
  group "Layout" [
    it "boxes on the grid, none overlapping" (bs.all onGrid && noOverlap bs),
    it "a placed box stays where it was put" (bs[0]! == { x := 20, y := 40, w := 100, h := 40 }),
    it "ten boxes with a cycle: ranks along the direction, no overlap"
      (ab.all onGrid && noOverlap ab && (List.range 9).all fun i => ab[i]!.y < ab[i + 1]!.y),
    it "boxes linked from a placed box go after it, side by side"
      (mb.all onGrid && noOverlap mb && (mb.extract 1 4).all (·.y > 100)),
    it "a group's box holds its nodes and its inner groups"
      (match gb.find? (·.1 == "g1"), gb.find? (·.1 == "g2") with
       | some (_, b1), some (_, b2) => inside b1 b2 && inside b2 bs[4]! && inside b1 bs[2]!
       | _, _ => false),
    it "boxes of nested groups stay on the page"
      (let gg := (parse "flowchart TB\n  subgraph a\n    subgraph b\n      X --> Y\n    end\n  end\n").graph
       (gg.groupBoxes gg.boxes).all fun (_, b) => b.x ≥ 0 && b.y ≥ 0),
    it "no group's box covers a box it does not hold"
      (let t := "flowchart LR\n  U --> C --> L\n  subgraph v [Net]\n    L --> A & B\n    A --> D\n    B --> D\n  end\n  R --> X --> G\n"
       let gg := (parse t).graph
       let bs := gg.boxes
       let gbs := gg.groupBoxes bs
       (gg.nodes.zip bs).all fun (nd, b) =>
         gbs.all fun (gid, gb) => (gg.inside gid).contains nd.id || !(gb.overlaps b 0)),
    it "a decision box is larger than its text alone"
      (defaultSize { id := "x", label := "Is it?", shape := .rhombus } == (140, 80)),
    it "layoutAll writes every place and reads back the same boxes"
      (match layoutAll sample with
       | .ok s => (parse s).graph.boxes == bs && (parse s).graph.nodes.all (·.pos.isSome)
       | .error _ => false),
    it "the scene lists nodes, groups and links"
      (((scene sample).getObjValD "nodes").getArr?.toOption.map (·.size) == some 5 &&
       ((scene sample).getObjValD "groups").getArr?.toOption.map (·.size) == some 2 &&
       ((scene sample).getObjValD "edges").getArr?.toOption.map (·.size) == some 6)
  ]

/-- The text of an MCP answer, and whether it is an error. -/
def mcpText (j : Lean.Json) : String × Bool :=
  let t := match (j.getObjValD "content").getArrVal? 0 with
    | .ok c => match c.getObjVal? "text" with | .ok (.str s) => s | _ => ""
    | .error _ => ""
  (t, match j.getObjVal? "isError" with | .ok (.bool b) => b | _ => false)

def mcp : IO LSpec := do
  let st ← Store.open none
  let call (tool : String) (args : List (String × Lean.Json)) :=
    McpTools.callTool st "mcp" false tool (Lean.Json.mkObj args)
  let (_, e0) := mcpText (← call "diagram_set" [("name", "m"), ("source", "flowchart TB\n  A --> B\n"), ("baseRev", 0)])
  let rev : Nat := ((← st.get? "m").map (·.rev)).getD 0
  let ops := Lean.Json.arr #[Lean.Json.mkObj [("type", "add"), ("label", "C"), ("x", 200), ("y", 40)],
    Lean.Json.mkObj [("type", "connect"), ("src", "B"), ("dst", "n1")]]
  let (t1, e1) := mcpText (← call "diagram_edit" [("name", "m"), ("baseRev", (rev : Lean.Json)), ("ops", ops)])
  let after := ((← st.get? "m").map (·.source)).getD ""
  let (t2, e2) := mcpText (← call "diagram_edit" [("name", "m"), ("baseRev", (rev : Lean.Json)), ("ops", ops)])
  let rev2 : Nat := ((← st.get? "m").map (·.rev)).getD 0
  let bad := Lean.Json.arr #[Lean.Json.mkObj [("type", "add"), ("label", "D")],
    Lean.Json.mkObj [("type", "connect"), ("src", "A"), ("dst", "nope")]]
  let (t3, e3) := mcpText (← call "diagram_edit" [("name", "m"), ("baseRev", (rev2 : Lean.Json)), ("ops", bad)])
  let (t4, _) := mcpText (← call "diagram_get" [("name", "m")])
  let by_ := ((← st.get? "m").map (·.by_)).getD ""
  let rev3 : Nat := ((← st.get? "m").map (·.rev)).getD 0
  /- A host that names the AI: kept with the revision and in the history. -/
  let (_, e5) := mcpText (← McpTools.callTool st "mcp:agent-7" false "diagram_set"
    (Lean.Json.mkObj [("name", "m"), ("source", "flowchart TB\n  Z\n"), ("baseRev", (rev3 : Lean.Json))]))
  let named := ((← st.get? "m").map (·.by_)).getD ""
  let kept := ((← st.revisions "m").back?.map (·.by_)).getD ""
  return group "MCP" [
    it "diagram_set makes a diagram from revision 0" (!e0),
    it "diagram_edit makes the ops in order and names what it made"
      (!e1 && contains' t1 "\"id\": \"n1\"" && contains' after "  B --> n1\n" && contains' after "n1[C]") t1,
    it "an edit from an old revision is refused" (e2 && contains' t2 "not") t2,
    it "an op that fails saves nothing" (e3 && contains' t3 "op 1" && rev3 == rev2) t3,
    it "diagram_get gives the text and the picture" (contains' t4 "\"picture\"" && contains' t4 "\"rev\""),
    it "changes are recorded as made by mcp" (by_ == "mcp"),
    it "or by the author the host names, in the history too" (!e5 && named == "mcp:agent-7" && kept == "mcp:agent-7"),
    it "an author name: printable, 1 to 64 characters, else only the kind"
      (authorBy "page" (some " alice@example ") == "page:alice@example" && authorBy "page" none == "page" &&
       authorBy "page" (some "") == "page" && authorBy "page" (some "a\nb") == "page" &&
       authorBy "mcp" (some (String.ofList (List.replicate 65 'x'))) == "mcp" &&
       authorBy "mcp" (some ":x") == "mcp" && authorBy "mcp" (some "日本語 ok") == "mcp:日本語 ok")
  ]
where
  contains' (s part : String) : Bool := (s.splitOn part).length > 1

/-- A remove the disk refuses (a directory that cannot be written)
    leaves the diagram in the store and in the file; one it allows takes
    it from both. Either way the store read again agrees with the one
    that removed. -/
def disk : IO LSpec := do
  let dir : System.FilePath := s!"/tmp/diagram-spec-{← IO.monoNanosNow}"
  let st ← Store.open (some dir)
  let _ ← st.save "d" "flowchart TB\n  A --> B\n" 0 "test"
  let rev : Nat := ((← st.get? "d").map (·.rev)).getD 0
  IO.setAccessRights dir { user := { read := true, execution := true } }
  let r ← st.remove "d" rev
  IO.setAccessRights dir { user := { read := true, write := true, execution := true } }
  let inMemory := (← st.get? "d").isSome
  let onDisk ← (dir / "d.mmd").pathExists
  let again := (← (← Store.open (some dir)).get? "d").isSome
  let refused := match r with | .refused _ => true | _ => false
  let removed := match r with | .saved _ => true | _ => false
  IO.FS.removeDirAll dir
  return group "Store on disk" [
    it "a remove the disk refuses keeps the diagram; one it allows takes it"
      ((refused && inMemory && onDisk) || (removed && !inMemory && !onDisk)),
    it "the store read again agrees" (again == inMemory)
  ]

/-- Revisions after the store is opened again (a restart) never match
    ones from before, even when the history holds one ahead of the
    clock (the clock went back). -/
def restart : IO LSpec := do
  let dir : System.FilePath := s!"/tmp/diagram-spec-rev-{← IO.monoNanosNow}"
  let st ← Store.open (some dir)
  let r1 := match ← st.save "d" "flowchart TB\n  A\n" 0 "test" with | .saved r => r | _ => 0
  let r2 := match ← st.save "d" "flowchart TB\n  B\n" r1 "test" with | .saved r => r | _ => 0
  let st2 ← Store.open (some dir)
  let read2 := ((← st2.get? "d").map (·.rev)).getD 0
  let r3 := match ← st2.save "d" "flowchart TB\n  C\n" read2 "test" with | .saved r => r | _ => 0
  /- A revision far ahead in the history, as if the clock went back. -/
  let ahead : Nat := r3 + 1000000000
  let hf := dir / ".history" / "d.jsonl"
  IO.FS.writeFile hf ((← IO.FS.readFile hf) ++
    (Lean.Json.mkObj [("rev", Lean.toJson ahead), ("by", "test"), ("at", Lean.toJson (0 : Nat)), ("source", "flowchart TB\n  D\n")]).compress ++ "\n")
  let st3 ← Store.open (some dir)
  let read3 := ((← st3.get? "d").map (·.rev)).getD 0
  let r4 := match ← st3.save "d" "flowchart TB\n  E\n" read3 "test" with | .saved r => r | _ => 0
  let stale := match ← st3.save "d" "flowchart TB\n  F\n" r2 "test" with | .conflict _ => true | _ => false
  /- A diagram removed with the highest revision, then the clock back:
     made again after a restart, it starts past that revision. -/
  let read4 := ((← st3.get? "d").map (·.rev)).getD 0
  let rd := match ← st3.save "d" "flowchart TB\n  G\n" read4 "test" with | .saved r => r | _ => 0
  let gone := match ← st3.remove "d" rd with | .saved _ => true | _ => false
  let st4 ← Store.open (some dir)
  let again := match ← st4.save "d" "flowchart TB\n  H\n" 0 "test" with | .saved r => r | _ => 0
  let staleAfter := match ← st4.save "d" "flowchart TB\n  I\n" rd "test" with | .conflict _ => true | _ => false
  IO.FS.removeDirAll dir
  return group "Revisions across a restart" [
    it "saves are numbered upward" (0 < r1 && r1 < r2),
    it "opened again, the diagram and the next save are past every earlier revision"
      (r2 < read2 && read2 < r3),
    it "past one the history holds ahead of the clock too" (ahead < read3 && read3 < r4),
    it "a save from before the restart is refused" stale,
    it "a diagram removed with the highest revision and made again after a restart starts past it; a save from before is refused"
      (gone && rd > ahead && again > rd && staleAfter) s!"{rd} {again}"
  ]

/-- A wait for a change wakes when the diagram is saved, not on a timer;
    a save of another diagram does not end it; nothing saved, it ends at
    its time. -/
def waiting : IO LSpec := do
  let st ← Store.open none
  let r0 := match ← st.save "a" "flowchart TB\n  A\n" 0 "test" with | .saved r => r | _ => 0
  let _ ← st.save "b" "flowchart TB\n  B\n" 0 "test"
  -- Saved meanwhile: back as soon as it is.
  let t0 ← IO.monoMsNow
  let w ← IO.asTask (st.waitChange "a" r0 5000)
  IO.sleep 100
  let r1 := match ← st.save "a" "flowchart TB\n  A2\n" r0 "test" with | .saved r => r | _ => 0
  let got ← IO.ofExcept w.get
  let took := (← IO.monoMsNow) - t0
  -- Another diagram saved meanwhile: still waiting, until its time.
  let t1 ← IO.monoMsNow
  let w2 ← IO.asTask (st.waitChange "a" r1 400)
  IO.sleep 100
  let rb := ((← st.get? "b").map (·.rev)).getD 0
  let _ ← st.save "b" "flowchart TB\n  B2\n" rb "test"
  let got2 ← IO.ofExcept w2.get
  let took2 := (← IO.monoMsNow) - t1
  return group "Waiting for a change" [
    it "a save wakes the wait at once, with the new revision" (got == r1 && took < 1000) s!"{took} ms",
    it "a save of another diagram does not end it; it ends at its time"
      (got2 == r1 && took2 ≥ 400 && took2 < 2000) s!"{took2} ms"
  ]

/-- A reject that answered yes. -/
def isTrue : Except String Bool → Bool
  | .ok b => b
  | .error _ => false

/-- With proposals on, an AI's writes wait for a person: nothing changes
    until one is accepted (a save from the revision it was made on) or
    rejected; a wait on the proposals wakes when one comes. -/
def proposing : IO LSpec := do
  let st ← Store.open none
  let call (tool : String) (args : List (String × Lean.Json)) :=
    McpTools.callTool st "mcp" true tool (Lean.Json.mkObj args)
  let src := "flowchart TB\n  A --> B\n"
  let r0 := match ← st.save "p" src 0 "page" with | .saved r => r | _ => 0
  -- A wait on the proposals, woken by one.
  let stamp0 ← st.proposalStamp "p"
  let w ← IO.asTask (st.waitChange "p" r0 5000 (stamp := some stamp0))
  IO.sleep 100
  let t0 ← IO.monoMsNow
  let ops := Lean.Json.arr #[Lean.Json.mkObj [("type", "label"), ("id", "A"), ("label", "Alpha")]]
  let (t1, e1) := mcpText (← call "diagram_edit" [("name", "p"), ("baseRev", (r0 : Lean.Json)), ("ops", ops)])
  let woke ← IO.ofExcept w.get
  let took := (← IO.monoMsNow) - t0
  let unchanged := ((← st.get? "p").map (·.source)) == some src
  let held ← st.proposals "p"
  let pid := (held[0]?.map (·.id)).getD 0
  let accepted ← st.accept "p" pid "page"
  let now ← st.get? "p"
  let afterAccept ← st.proposals "p"
  -- One proposed, then the diagram moves on: it cannot be taken, only rejected.
  let r1 : Nat := (now.map (·.rev)).getD 0
  let _ ← call "diagram_set" [("name", "p"), ("source", "flowchart TB\n  Z\n"), ("baseRev", (r1 : Lean.Json))]
  let _ ← st.save "p" "flowchart TB\n  A[Alpha] --> B\n  C\n" r1 "page"
  let pid2 := (((← st.proposals "p")[0]?).map (·.id)).getD 0
  let stale ← st.accept "p" pid2 "page"
  let rejected := isTrue (← st.reject "p" pid2 "page:ann")
  let left ← st.proposals "p"
  let (_, eRemove) := mcpText (← call "diagram_remove" [("name", "p"), ("baseRev", (r1 : Lean.Json))])
  let (_, eNew) := mcpText (← call "diagram_set" [("name", "q"), ("source", src), ("baseRev", 0)])
  let noQ := (← st.get? "q").isNone
  return group "Proposals" [
    it "an AI's edit is held, not saved" (!e1 && (t1.splitOn "proposed").length > 1 && unchanged && held.size == 1) t1,
    it "a wait on the proposals wakes when one comes" (woke == r0 && took < 1000) s!"{took} ms",
    it "accepted, it is saved from its revision, as made by the AI and accepted by the page"
      ((match accepted with | .accepted _ => true | _ => false) &&
        (now.map (·.source)) == some "flowchart TB\n  A[Alpha] --> B\n" &&
        (now.map (·.by_)) == some "mcp (accepted by page)" && afterAccept.isEmpty),
    it "made from a revision the diagram moved on from, it is not taken; it can be rejected"
      ((match stale with | .notSaved (.conflict _) => true | _ => false) && rejected && left.isEmpty),
    it "removing is left to a person" eRemove,
    it "a new diagram is proposed too, not made" (!eNew && noQ)
  ]

/-- What became of proposals is kept, with who decided; the stamp a
    wait goes by goes up on every change (a sum of ids came back to the
    same number when {1,2,3} became {3,4}); with a directory, all of it
    is there after a restart, and new ids go on from the old ones. -/
def deciding : IO LSpec := do
  let dir : System.FilePath := s!"/tmp/diagram-spec-props-{← IO.monoNanosNow}"
  let st ← Store.open (some dir)
  let src := "flowchart TB\n  A\n"
  let r0 := match ← st.save "d" src 0 "page" with | .saved r => r | _ => 0
  let prop (n : Nat) : IO Nat := do
    let cur := ((← st.get? "d").map (·.rev)).getD r0
    match ← st.propose "d" s!"flowchart TB\n  A{n}\n" cur "mcp:bot" with
    | .ok id => return id
    | .error _ => return 0
  let p1 ← prop 1
  let p2 ← prop 2
  let p3 ← prop 3
  let s123 ← st.proposalStamp "d"
  let rj1 := isTrue (← st.reject "d" p1 "page:ann")
  let rj2 := isTrue (← st.reject "d" p2 "page:ann")
  let p4 ← prop 4
  let s34 ← st.proposalStamp "d"
  let ids34 := (← st.proposals "d").map (·.id)
  /- A wait from the stamp before {3,4}: it returns at once. -/
  let t0 ← IO.monoMsNow
  let _ ← st.waitChange "d" r0 3000 (stamp := some s123)
  let took := (← IO.monoMsNow) - t0
  let acc ← st.accept "d" p3 "page:bob"
  let rev3 := match acc with | .accepted r => r | _ => 0
  let noSuch := isTrue (← st.reject "d" 999 "page:ann")
  let decided ← st.decisions "d"
  let outcome (id : Nat) := (decided.find? (·.id == id)).map fun d => (d.outcome, d.decidedBy, d.by_, d.rev)
  /- Past the limit, the oldest goes and is kept as dropped. -/
  let mut extra := #[]
  for i in [0:proposalLimit] do extra := extra.push (← prop (10 + i))
  let afterLimit ← st.proposals "d"
  let dropped := (← st.decisions "d").find? (·.id == p4)
  let sBefore ← st.proposalStamp "d"
  /- The file, and the store opened again. -/
  let file := dir / ".proposals" / "d.json"
  let onDisk ← file.pathExists
  let st2 ← Store.open (some dir)
  let pend2 := (← st2.proposals "d").map (·.id)
  let dec2 := (← st2.decisions "d").map (·.id)
  let s2 ← st2.proposalStamp "d"
  let r2 := ((← st2.get? "d").map (·.rev)).getD 0
  let pNext ← match ← st2.propose "d" "flowchart TB\n  N\n" r2 "mcp:bot" with
    | .ok id => pure id
    | .error _ => pure 0
  let s3 ← st2.proposalStamp "d"
  let maxOld := extra.foldl max p4
  /- Over MCP: diagram_get gives the waiting ones and the decisions, and
     diagram_proposals the waiting ones' text too. -/
  let call (tool : String) := McpTools.callTool st2 "mcp:bot" true tool (Lean.Json.mkObj [("name", "d")])
  let (got, e1) := mcpText (← call "diagram_get")
  let (props, e2) := mcpText (← call "diagram_proposals")
  let (list, e3) := mcpText (← McpTools.callTool st2 "mcp:bot" true "diagram_list" (Lean.Json.mkObj []))
  let has (t part : String) := ((t.replace " " "").replace "\n" "" |>.splitOn part).length > 1
  IO.FS.removeDirAll dir
  return group "Decisions on proposals" [
    it "the stamp goes up on every change, even when the ids sum the same"
      (rj1 && rj2 && ids34 == #[p3, p4] && s34 > s123) s!"{s123} {s34}",
    it "a wait from the stamp before returns at once" (took < 1000) s!"{took} ms",
    it "rejected and accepted ones are kept with who proposed and who decided"
      (outcome p1 == some ("rejected", "page:ann", "mcp:bot", 0) &&
       outcome p2 == some ("rejected", "page:ann", "mcp:bot", 0) &&
       outcome p3 == some ("accepted", "page:bob", "mcp:bot", rev3) && rev3 > 0 && !noSuch),
    it "past the limit, the oldest is dropped and kept as dropped"
      (afterLimit.size == proposalLimit && !(afterLimit.any (·.id == p4)) &&
        (dropped.map (·.outcome)) == some "dropped" && (dropped.map (·.decidedBy)) == some "limit"),
    it "kept on disk: opened again, the same proposals, decisions and stamp"
      (onDisk && pend2 == afterLimit.map (·.id) && dec2 == (← st.decisions "d").map (·.id) && s2 == sBefore),
    it "after a restart, new ids and stamps go on past the old ones" (pNext > maxOld && s3 > s2) s!"{pNext} {maxOld}",
    it "diagram_get gives the waiting ones and the decisions, without their text"
      (!e1 && has got "\"proposals\"" && has got "\"decided\"" && has got "\"outcome\":\"accepted\"" &&
        has got "\"decidedBy\":\"page:bob\"" && !has got "A11") got,
    it "diagram_proposals gives the waiting ones with their text, and the decisions"
      (!e2 && has props "A11" && has props "\"outcome\":\"rejected\"") props,
    it "diagram_list counts the waiting ones (the limit, after one more)" (!e3 && has list s!"\"proposals\":{proposalLimit}") list
  ]

/-- A new diagram an AI proposes is not saved, yet it is listed (at
    revision 0, with its proposal), a wait on every diagram's proposals
    wakes for it, and accepting it makes the diagram. -/
def elsewhere : IO LSpec := do
  let st ← Store.open none
  let r0 := match ← st.save "main" "flowchart TB\n  M\n" 0 "page" with | .saved r => r | _ => 0
  let all0 ← st.allProposalStamp
  /- A page on main waits on every diagram's proposals. -/
  let w ← IO.asTask (st.waitChange "main" r0 5000 (stamp := some (← st.proposalStamp "main")) (all := some all0))
  IO.sleep 100
  let t0 ← IO.monoMsNow
  let (out, e1) := mcpText (← McpTools.callTool st "mcp:bot" true "diagram_set"
    (Lean.Json.mkObj [("name", "newdiag"), ("source", "flowchart TB\n  N[New]\n"), ("baseRev", (0 : Nat))]))
  let woke ← IO.ofExcept w.get
  let took := (← IO.monoMsNow) - t0
  let all1 ← st.allProposalStamp
  let notMade := (← st.get? "newdiag").isNone
  let listed ← st.listAll
  let (list, _) := mcpText (← McpTools.callTool st "mcp:bot" true "diagram_list" (Lean.Json.mkObj []))
  let pid := (((← st.proposals "newdiag")[0]?).map (·.id)).getD 0
  let acc ← st.accept "newdiag" pid "page:ann"
  let made ← st.get? "newdiag"
  let all2 ← st.allProposalStamp
  let after ← st.listAll
  /- A second new name, rejected: only its decision is left. -/
  discard <| McpTools.callTool st "mcp:bot" true "diagram_set"
    (Lean.Json.mkObj [("name", "gone"), ("source", "flowchart TB\n  G\n"), ("baseRev", (0 : Nat))])
  let gid := (((← st.proposals "gone")[0]?).map (·.id)).getD 0
  let rej ← st.reject "gone" gid "page:ann"
  let names ← st.proposalNames
  let listedAll ← st.listAll
  let has (t part : String) := ((t.replace " " "").replace "\n" "" |>.splitOn part).length > 1
  return group "Proposals under a name not saved yet" [
    it "a new diagram is held, not made" (!e1 && notMade) out,
    it "a wait on every diagram's proposals, from another diagram, wakes for it"
      (woke == r0 && took < 1000 && all1 > all0) s!"{took} ms",
    it "listed at revision 0 with its proposal, beside the saved ones"
      (listed == #[("main", r0, 0), ("newdiag", 0, 1)]) s!"{listed.map fun (n, r, c) => s!"{n}:{r}:{c}"}",
    it "diagram_list lists it too" (has list "\"name\":\"newdiag\"" && has list "\"rev\":0") list,
    it "accepted, the diagram is made with the proposed text, and listed as saved"
      ((match acc with | .accepted _ => true | _ => false) && (made.map (·.source)) == some "flowchart TB\n  N[New]\n" &&
        all2 > all1 && (after.map (·.1)) == #["main", "newdiag"] && after.all (fun (_, r, c) => r > 0 && c == 0)),
    it "a rejected new name is not a diagram, but its decision is found among the proposal names"
      ((match rej with | .ok true => true | _ => false) && !(listedAll.any (·.1 == "gone")) &&
        (names.map fun (n, ps) => (n, ps.pending.size, ps.decided.size, ps.decidedTotal)) ==
          #[("gone", 0, 1, 1), ("newdiag", 0, 1, 1)])
      s!"{names.map fun (n, ps) => s!"{n}:{ps.pending.size}:{ps.decided.size}:{ps.stamp}"}"
  ]

/-- Proposals across a restart, which gives every diagram a new
    revision: one whose diagram still has the text it was made from can
    be accepted; one whose diagram changed (here or on disk) can only be
    rejected; one for a new diagram still can, while the name is free.
    A change to proposals that cannot be written is refused and leaves
    everything as it was; an accept whose decision cannot be written is
    saved, said so, and recorded as accepted when opened again. -/
def restarting : IO LSpec := do
  let dir : System.FilePath := s!"/tmp/diagram-spec-reopen-{← IO.monoNanosNow}"
  let st ← Store.open (some dir)
  let save (n src : String) (base : Nat) : IO Nat := do
    match ← st.save n src base "page" with | .saved r => return r | _ => return 0
  let ra ← save "a" "flowchart TB\n  A\n" 0
  let rb ← save "b" "flowchart TB\n  B\n" 0
  let rc ← save "c" "flowchart TB\n  C\n" 0
  let prop (n src : String) (base : Nat) : IO Nat := do
    match ← st.propose n src base "mcp:bot" with | .ok id => return id | .error _ => return 0
  let pa ← prop "a" "flowchart TB\n  A2\n" ra
  let pb ← prop "b" "flowchart TB\n  B2\n" rb
  let pc ← prop "c" "flowchart TB\n  C2\n" rc
  let pn ← prop "n" "flowchart TB\n  N\n" 0
  /- b is edited after the proposal; c's file is changed while stopped. -/
  discard <| save "b" "flowchart TB\n  B edited\n" rb
  let st2 ← Store.open (some dir)
  IO.FS.writeFile (dir / "c.mmd") "flowchart TB\n  C on disk\n"
  let st3 ← Store.open (some dir)
  discard <| pure st2
  let accA ← st3.accept "a" pa "page:ann"
  let accB ← st3.accept "b" pb "page:ann"
  let accC ← st3.accept "c" pc "page:ann"
  let accN ← st3.accept "n" pn "page:ann"
  let ok (r : AcceptResult) := match r with | .accepted _ => true | _ => false
  let conflict (r : AcceptResult) := match r with | .notSaved (.conflict _) => true | _ => false
  let aNow := ((← st3.get? "a").map (·.source)) == some "flowchart TB\n  A2\n"
  let nNow := ((← st3.get? "n").map (·.source)) == some "flowchart TB\n  N\n"
  /- The file cannot be written: its temporary path is a directory. -/
  let rd := match ← st3.save "d" "flowchart TB\n  D\n" 0 "page" with | .saved r => r | _ => 0
  let prop3 (src : String) : IO Nat := do
    match ← st3.propose "d" src rd "mcp:bot" with | .ok id => return id | .error _ => return 0
  let pd1 ← prop3 "flowchart TB\n  D1\n"
  let pd2 ← prop3 "flowchart TB\n  D2\n"
  let stamp0 ← st3.proposalStamp "d"
  let pend0 := (← st3.proposals "d").map (·.id)
  let blocker := dir / ".proposals" / "d.json.tmp"
  IO.FS.createDirAll (blocker / "x")
  let proposeFail ← match ← st3.propose "d" "flowchart TB\n  D3\n" rd "mcp:bot" with
    | .error (.refused why) => pure (decide ((why.splitOn "could not keep").length > 1))
    | _ => pure false
  let rejectFail := match ← st3.reject "d" pd1 "page:ann" with | .error _ => true | _ => false
  let afterFails := (← st3.proposals "d").map (·.id)
  let stampSame := (← st3.proposalStamp "d") == stamp0
  let (mcpOut, mcpErr) := mcpText (← McpTools.callTool st3 "mcp:bot" true "diagram_set"
    (Lean.Json.mkObj [("name", "d"), ("source", "flowchart TB\n  D4\n"), ("baseRev", (rd : Lean.Json))]))
  let acceptBlocked := match ← st3.accept "d" pd2 "page:ann" with | .notSaved (.refused _) => true | _ => false
  let dUntouched := ((← st3.get? "d").map (·.rev)) == some rd
  IO.FS.removeDirAll blocker
  /- The decision cannot be written after the save: the accept is
     begun, the diagram saved, then the file is blocked. -/
  st3.afterAcceptSave.set (IO.FS.createDirAll (blocker / "x"))
  let accD ← st3.accept "d" pd2 "page:ann"
  st3.afterAcceptSave.set (pure ())
  let savedRev := match accD with | .unrecorded r _ => r | _ => 0
  let dSaved := ((← st3.get? "d").map (·.source)) == some "flowchart TB\n  D2\n"
  let stillListed := (← st3.proposals "d").any (·.id == pd2)
  IO.FS.removeDirAll blocker
  /- Two proposals with the same text: one accepted, the other is not. -/
  let re := match ← st3.save "e" "flowchart TB\n  E\n" 0 "page" with | .saved r => r | _ => 0
  let pe1 := match ← st3.propose "e" "flowchart TB\n  Same\n" re "mcp:bot" with | .ok i => i | _ => 0
  let pe2 := match ← st3.propose "e" "flowchart TB\n  Same\n" re "mcp:bot" with | .ok i => i | _ => 0
  let accE := match ← st3.accept "e" pe1 "page:bob" with | .accepted _ => true | _ => false
  /- The same text saved by hand decides nothing. -/
  let rf := match ← st3.save "f" "flowchart TB\n  F\n" 0 "page" with | .saved r => r | _ => 0
  let pf := match ← st3.propose "f" "flowchart TB\n  F2\n" rf "mcp:bot" with | .ok i => i | _ => 0
  discard <| st3.save "f" "flowchart TB\n  F2\n" rf "page"
  /- An accept begun, then stopped before the save: written by hand. -/
  let rg := match ← st3.save "g" "flowchart TB\n  G\n" 0 "page" with | .saved r => r | _ => 0
  let pg := match ← st3.propose "g" "flowchart TB\n  G2\n" rg "mcp:bot" with | .ok i => i | _ => 0
  let gf := dir / ".proposals" / "g.json"
  IO.FS.writeFile gf ((← IO.FS.readFile gf).replace "\"pending\":[{" "\"pending\":[{\"accepting\":{\"at\":1,\"by\":\"page:zed\"},")
  let begunOnDisk := ((← IO.FS.readFile gf).splitOn "accepting").length > 1
  /- Opened again: the decision a page was told of is there (none was
     lost), the stamp has not gone back, and the accepted one is
     recorded as accepted with the revision saved, not offered again. -/
  let st4 ← Store.open (some dir)
  let pend4 := (← st4.proposals "d").map (·.id)
  let dec4 := (← st4.decisions "d").find? (·.id == pd2)
  let stamp4 ← st4.proposalStamp "d"
  let again ← st4.accept "d" pd2 "page:ann"
  let inHistory := (← st4.revisions "d").any (·.rev == savedRev)
  let pendE := (← st4.proposals "e").map (·.id)
  let decE := (← st4.decisions "e").map (·.id)
  let pendF := (← st4.proposals "f").map (·.id)
  let decF := (← st4.decisions "f").size
  let pendG := ← st4.proposals "g"
  let decG := (← st4.decisions "g").size
  IO.FS.removeDirAll dir
  return group "Proposals across a restart, and when they cannot be kept" [
    it "a proposal whose diagram is unchanged can be accepted after a restart" (ok accA && aNow),
    it "one whose diagram was edited after it cannot" (conflict accB),
    it "one whose diagram's file changed while stopped cannot" (conflict accC),
    it "one for a new diagram still can, the name being free" (ok accN && nNow),
    it "when the proposals cannot be written, a proposal and a reject are refused and nothing changes"
      (proposeFail && rejectFail && afterFails == pend0 && afterFails == #[pd1, pd2] && stampSame),
    it "over MCP, the refusal is an error" (mcpErr && (mcpOut.splitOn "could not keep").length > 1) mcpOut,
    it "an accept that cannot be begun is refused; the diagram is not saved" (acceptBlocked && dUntouched),
    it "an accept whose decision cannot be written after the save says so, with the revision; the proposal stays"
      (savedRev > rd && dSaved && stillListed),
    it "opened again, it is recorded as accepted by who accepted it, with the revision saved, which the history has"
      (pend4 == #[pd1] && (dec4.map (·.outcome)) == some "accepted" && (dec4.map (·.decidedBy)) == some "page:ann" &&
        (dec4.map (·.rev)) == some savedRev && inHistory &&
        stamp4 ≥ stamp0 && (match again with | .notSaved _ => true | _ => false))
      s!"{pend4} {stamp4} {stamp0} {(dec4.map (·.rev))} {savedRev}",
    it "of two proposals with the same text, accepting one leaves the other waiting across a restart"
      (accE && pendE == #[pe2] && decE == #[pe1]) s!"{pendE} {decE}",
    it "the same text saved by hand decides nothing: the proposal still waits" (pendF == #[pf] && decF == 0),
    it "an accept begun but never saved is no longer being accepted, and still waits"
      (begunOnDisk && (pendG.map (·.id)) == #[pg] && pendG.all (·.accepting.isNone) && decG == 0)
  ]

/-- With a token, only requests carrying it (and `/mcp`) reach the
    handler; the refusal says nothing of the token. -/
def guard : IO LSpec := do
  let reached ← IO.mkRef (0 : Nat)
  let h : LeanTea.Net.Http.Request → IO LeanTea.Net.Http.Response := fun _ => do
    reached.modify (· + 1); return LeanTea.Net.Http.Response.text .ok "ok"
  let req (path : String) (auth : Option String) : LeanTea.Net.Http.Request :=
    { method := .get, path, query := "", body := .empty,
      headers := match auth with | some a => #[("authorization", a)] | none => #[] }
  let g := requireToken "s3cret-token" h
  let st (r : LeanTea.Net.Http.Request) : IO (Nat × String) := do
    let resp ← g r
    return (resp.status.code, String.fromUTF8! resp.body)
  let page ← st (req "/" none)
  let script ← st (req "/diagram.js" none)
  let api ← st (req "/api/list" none)
  let wrong ← st (req "/api/list" (some "Bearer s3cret-tokex"))
  let short ← st (req "/api/wait" (some "Bearer s3cret"))
  let basic ← st (req "/api/list" (some "Basic s3cret-token"))
  let before ← reached.get
  let good ← st (req "/api/list" (some "Bearer s3cret-token"))
  let lower ← st (req "/" (some "bearer s3cret-token"))
  let mcp ← st (req "/mcp" none)
  let refusals := [page, script, api, wrong, short, basic]
  return group "A token for the page and its API" [
    it "without it, or with a wrong one, the page, its files and the API are 401"
      (refusals.all (·.1 == 401) && before == 0),
    it "the refusal names neither the token nor what was sent"
      (refusals.all fun (_, b) => (b.splitOn "s3cret").length == 1),
    it "with it (any case of Bearer) they are answered"
      (good.1 == 200 && lower.1 == 200),
    it "/mcp checks its own token" (mcp.1 == 200)
  ]

/-- Past the 50 decisions kept, the older ones go, but how many were
    ever made is still told, here and after a restart. -/
def forgetting : IO LSpec := do
  let dir : System.FilePath := s!"/tmp/diagram-spec-{← IO.monoNanosNow}"
  let st ← Store.open (some dir)
  for i in [0:52] do
    match ← st.propose "many" s!"flowchart TB\n  N{i}\n" 0 "mcp:bot" with
    | .ok id => discard <| st.reject "many" id "page:ann"
    | .error _ => pure ()
  let ps ← st.proposalsOf "many"
  let names ← st.proposalNames
  let again ← (← Store.open (some dir)).proposalsOf "many"
  /- Files as a server wrote them before decisions were counted: no
     `forgotten` or `totalExact`. One with 50 decisions (full: older ones
     may be gone), one with 3 (none can be). -/
  let strip (name : String) (keep : Nat) : IO Unit := do
    let f := dir / ".proposals" / (name ++ ".json")
    let j ← IO.ofExcept (Lean.Json.parse (← IO.FS.readFile f))
    let ds := match j.getObjVal? "decided" with | .ok (.arr xs) => xs | _ => #[]
    let old := Lean.Json.mkObj [("stamp", (j.getObjValD "stamp")), ("pending", Lean.Json.arr #[]),
      ("decided", Lean.Json.arr (ds.extract (ds.size - min ds.size keep) ds.size))]
    IO.FS.writeFile f old.compress
  for i in [0:3] do
    match ← st.propose "few" s!"flowchart TB\n  F{i}\n" 0 "mcp:bot" with
    | .ok id => discard <| st.reject "few" id "page:ann"
    | .error _ => pure ()
  strip "many" 50
  strip "few" 3
  let st2 ← Store.open (some dir)
  let oldMany ← st2.proposalsOf "many"
  let oldFew ← st2.proposalsOf "few"
  /- One more decision on each, then read again. -/
  for n in ["many", "few"] do
    match ← st2.propose n "flowchart TB\n  Z\n" 0 "mcp:bot" with
    | .ok id => discard <| st2.reject n id "page:ann"
    | .error _ => pure ()
  let st3 ← Store.open (some dir)
  let lateMany ← st3.proposalsOf "many"
  let lateFew ← st3.proposalsOf "few"
  return group "Decisions past those kept" [
    it "the latest 50 are kept, and all 52 are counted"
      (ps.decided.size == 50 && ps.decidedTotal == 52 && (ps.decided[0]?.map (·.id)) == some 3 && ps.totalExact)
      s!"{ps.decided.size} kept, {ps.decidedTotal} in all",
    it "the proposal names tell the count too"
      ((names.find? (·.1 == "many")).map (·.2.decidedTotal) == some 52) "",
    it "and so does the store read again"
      (again.decided.size == 50 && again.decidedTotal == 52 && again.totalExact) s!"{again.decidedTotal}",
    it "an older file with 50 decisions full gives the fewest there were, not exact"
      (oldMany.decidedTotal == 50 && !oldMany.totalExact) s!"{oldMany.decidedTotal} {oldMany.totalExact}",
    it "an older file with fewer than 50 is exact"
      (oldFew.decidedTotal == 3 && oldFew.totalExact) s!"{oldFew.decidedTotal} {oldFew.totalExact}",
    it "after one more decision and a restart, the count goes on and stays not exact"
      (lateMany.decidedTotal == 51 && lateMany.decided.size == 50 && !lateMany.totalExact)
      s!"{lateMany.decidedTotal} {lateMany.totalExact}",
    it "and the exact one stays exact"
      (lateFew.decidedTotal == 4 && lateFew.totalExact) s!"{lateFew.decidedTotal} {lateFew.totalExact}"
  ]

/-- Symbols added from the page: only plain shapes are kept, a pack the
    server has is not taken over, and with a directory they are there
    again when the server starts. -/
def addingIcons : IO LSpec := do
  let ok (b : String) := match Icons.check b with | .ok () => true | .error _ => false
  let why (b : String) := match Icons.check b with | .ok () => "" | .error e => e
  let dir : System.FilePath := s!"/tmp/diagram-spec-{← IO.monoNanosNow}"
  let a ← Icons.Added.open (some dir)
  let icon (b : String) : Lean.Json := Lean.Json.mkObj [("body", b)]
  let good := "<g fill=\"none\" stroke=\"currentColor\"><rect x=\"2\" y=\"2\" width=\"20\" height=\"20\" rx=\"2\"/><path d=\"M4 4l16 16\"/></g>"
  let ic := Icons.iconsOf (Lean.Json.mkObj [("box", Lean.Json.mkObj [("body", good), ("width", (48 : Nat)), ("height", (32 : Nat))])])
  let bad := Icons.iconsOf (Lean.Json.mkObj [("x", icon "<script>alert(1)</script>")])
  let r1 ← match ic with | .ok l => a.add ["infra", "cloud"] "mine" l | .error e => pure (.error e)
  let taken ← match ic with | .ok l => a.add ["infra", "cloud"] "cloud" l | .error e => pure (.error e)
  let r2 ← match Icons.iconsOf (Lean.Json.mkObj [("dot", icon "<circle cx=\"12\" cy=\"12\" r=\"3\"/>")]) with
    | .ok l => a.add [] "mine" l | .error e => pure (.error e)
  let again ← Icons.Added.open (some dir)
  let packs ← again.list
  let mine : Lean.Json := (packs.lookup "mine").getD Lean.Json.null
  let names : List String := match mine.getObjVal? "icons" with
    | .ok (.obj kvs) => kvs.toList.map fun (p : String × Lean.Json) => p.1
    | _ => []
  /- Sizes: a pack's shared size, an icon's own, a view not at 0,0; and
     a pack added to with another shared size keeps its icons as they were. -/
  let pk := Lean.Json.mkObj [("width", (48 : Nat)), ("height", (32 : Nat)), ("left", (2 : Nat)), ("top", (3 : Nat))]
  let sized := Icons.iconsOf (Lean.Json.mkObj [("a", icon "<path d=\"M0 0\"/>"),
    ("b", Lean.Json.mkObj [("body", "<path d=\"M0 0\"/>"), ("width", (10 : Nat)), ("height", (20 : Nat)), ("left", (0 : Nat)), ("top", (0 : Nat))])]) pk
  let sizeOf (j : Lean.Json) : String := s!"{(j.getObjValD "width").compress}x{(j.getObjValD "height").compress}"
  let bodyOf (j : Lean.Json) : String := match j.getObjVal? "body" with | .ok (.str b) => b | _ => ""
  let sz := match sized with
    | .ok l => l.toList.map fun (k, j) => (k, sizeOf j, bodyOf j)
    | .error e => [("error", e, "")]
  let r4 ← match sized with | .ok l => a.add [] "sized" l | .error e => pure (.error e)
  let st1 ← a.stamp.get
  let r5 ← match Icons.iconsOf (Lean.Json.mkObj [("c", icon "<path d=\"M0 0\"/>")]) (Lean.Json.mkObj [("width", (16 : Nat)), ("height", (16 : Nat))]) with
    | .ok l => a.add [] "sized" l | .error e => pure (.error e)
  let st2 ← a.stamp.get
  let reread ← Icons.Added.open (some dir)
  let iconsIn (pfx : String) : IO (List (String × String)) := do
    let p : Lean.Json := ((← reread.list).lookup pfx).getD Lean.Json.null
    return match p.getObjVal? "icons" with
      | .ok (.obj kvs) => kvs.toList.map fun (q : String × Lean.Json) => (q.1, sizeOf q.2)
      | _ => []
  let sizesAfter ← iconsIn "sized"
  let stAgain ← reread.stamp.get
  /- A wait for a change elsewhere wakes when a pack is added to. -/
  let st0 ← Store.open none
  let wakeA ← Icons.Added.open none (some st0.changed)
  let s0 ← wakeA.stamp.get
  let w ← IO.asTask (st0.waitChange "none" 0 5000 (elsewhere := do pure ((← wakeA.stamp.get) != s0)))
  IO.sleep 100
  let t0 ← IO.monoMsNow
  discard <| match Icons.iconsOf (Lean.Json.mkObj [("d", icon "<path d=\"M0 0\"/>")]) with
    | .ok l => wakeA.add [] "woke" l | .error e => pure (.error e)
  discard <| IO.ofExcept w.get
  let took := (← IO.monoMsNow) - t0
  let mem ← Icons.Added.open none
  let r3 ← match ic with | .ok l => mem.add [] "mem" l | .error e => pure (.error e)
  return group "Symbols added from the page" [
    it "plain shapes with their attributes are kept" (ok good && ok "<circle cx='1' cy='1' r='1'></circle>") (why good),
    it "a script, text, a link, an event, an image or a style is not"
      (!ok "<script>alert(1)</script>" && !ok "<text>hi</text>" && !ok "<a href=\"x\"><path d=\"M0 0\"/></a>" &&
       !ok "<path d=\"M0 0\" onclick=\"x()\"/>" && !ok "<image href=\"x.png\"/>" && !ok "<path style=\"fill:red\" d=\"M0 0\"/>" &&
       !ok "<path fill=\"url(#g)\" d=\"M0 0\"/>" && !ok "<path fill=\"javascript:x\" d=\"M0 0\"/>" &&
       !ok "<!-- c --><path d=\"M0 0\"/>" && !ok "<path d=\"M0 0\">" && !ok "<path d=M0/>" && !ok "<path d=\"&amp;\"/>") "",
    it "a pack with a bad icon is refused, saying which" (match bad with | .error e => (e.splitOn "x").length > 1 | .ok _ => false) "",
    it "an icon is added to a new pack, with its size" (match r1 with | .ok 1 => true | _ => false) "",
    it "a pack the server has already cannot be taken" (match taken with | .error _ => true | .ok _ => false) "",
    it "a second icon joins the pack" (match r2 with | .ok 2 => true | _ => false) "",
    it "with a directory, the pack is read again on start" (names.length == 2 && names.contains "box" && names.contains "dot")
      s!"{names}",
    it "without one, it is kept while the server runs" (match r3 with | .ok 1 => true | _ => false) "",
    it "file names become icon names" (Icons.iconName "My Icon (2).SVG" == "my-icon-2") (Icons.iconName "My Icon (2).SVG"),
    it "each icon keeps its size: the pack's shared one, or its own; a view not at 0,0 is moved"
      (sz == [("a", "48x32", "<g transform=\"translate(-2,-3)\"><path d=\"M0 0\"/></g>"), ("b", "10x20", "<path d=\"M0 0\"/>")]) s!"{sz}",
    it "added to with another shared size, the icons there keep theirs, also read again"
      ((match r4, r5 with | .ok 2, .ok 3 => true | _, _ => false) &&
        sizesAfter == [("a", "48x32"), ("b", "10x20"), ("c", "16x16")]) s!"{sizesAfter}",
    it "the stamp goes up on every addition and is the same read again" (st2 > st1 && st1 > 0 && stAgain == st2)
      s!"{st1} {st2} {stAgain}",
    it "a wait for changes elsewhere wakes when a pack is added to" (took < 1000) s!"{took} ms"
  ]

end DiagramSpec

def main : IO Unit := do
  let m ← DiagramSpec.mcp
  let k ← DiagramSpec.disk
  let rv ← DiagramSpec.restart
  let wt ← DiagramSpec.waiting
  let pr ← DiagramSpec.proposing
  let dc ← DiagramSpec.deciding
  let ew ← DiagramSpec.elsewhere
  let rs ← DiagramSpec.restarting
  let fg ← DiagramSpec.forgetting
  let ai ← DiagramSpec.addingIcons
  let t ← DiagramSpec.guard
  let code ← lspecIO (group "Diagram" [DiagramSpec.reading, DiagramSpec.editing, DiagramSpec.layout,
    DiagramSpec.architecture, m, k, rv, wt, pr, dc, ew, rs, fg, ai, t])
  if code != 0 then IO.Process.exit code.toUInt8
