import Std.Data.HashMap
import Std.Data.HashSet

/-! # Diagram.Flowchart — Mermaid flowcharts, read and written back

A flowchart is kept as its Mermaid text. This module reads that text
into lines that remember how they were written (`Doc`), and into the
picture they describe (`Graph`: nodes, edges, groups). Edits
(`Diagram.Edit`) change only the lines they have to, so a
person's formatting, comments and styling survive a change made by
dragging a box.

What is read:

* the header `flowchart DIR` or `graph DIR` (`TB`, `TD`, `BT`, `LR`,
  `RL`; `TB` when missing);
* nodes `id`, `id[text]` and the other shapes (`Shape`), with text in
  double quotes when it holds brackets; a class suffix `id:::name`;
* chains of links `A --> B -.-> C`, `A & B --> C`, with the link kinds
  `---`, `-->`, `-.-`, `-.->`, `===`, `==>`, `--o`, `--x`, `<-->` and
  longer forms, and text as `-->|text|` or `-- text -->`;
* `subgraph id [title]` … `end`, nested; `direction DIR` inside;
* statements separated by `;` on one line.

Everything else (`classDef`, `class`, `style`, `linkStyle`, `click`,
lines that do not parse) is kept as it is and passed through.

Where a box sits is not part of Mermaid. It is written in comments,
which Mermaid ignores, so the text still draws anywhere else:

    %% @pos A 120 80          position of A's top-left corner
    %% @pos A 120 80 160 60   … and its width and height

A node belongs to a group (subgraph) the way Mermaid decides it: to the
first subgraph, in the order their `end`s come, that names it directly.
An inner subgraph therefore keeps its nodes from the outer one. -/

namespace Diagram

/-! ## Shapes -/

inductive Shape where
  | rect | round | stadium | subroutine | cylinder | circle | dblCircle
  | asym | rhombus | hexagon | lean | leanAlt | trap | trapAlt
  deriving BEq, Repr, Inhabited

namespace Shape

def all : List Shape :=
  [.rect, .round, .stadium, .subroutine, .cylinder, .circle, .dblCircle,
   .asym, .rhombus, .hexagon, .lean, .leanAlt, .trap, .trapAlt]

/-- Opening and closing brackets. -/
def delims : Shape → String × String
  | .rect => ("[", "]") | .round => ("(", ")") | .stadium => ("([", "])")
  | .subroutine => ("[[", "]]") | .cylinder => ("[(", ")]") | .circle => ("((", "))")
  | .dblCircle => ("(((", ")))") | .asym => (">", "]") | .rhombus => ("{", "}")
  | .hexagon => ("{{", "}}") | .lean => ("[/", "/]") | .leanAlt => ("[\\", "\\]")
  | .trap => ("[/", "\\]") | .trapAlt => ("[\\", "/]")

def name : Shape → String
  | .rect => "rect" | .round => "round" | .stadium => "stadium"
  | .subroutine => "subroutine" | .cylinder => "cylinder" | .circle => "circle"
  | .dblCircle => "double-circle" | .asym => "odd" | .rhombus => "decision"
  | .hexagon => "hexagon" | .lean => "lean-right" | .leanAlt => "lean-left"
  | .trap => "trapezoid" | .trapAlt => "trapezoid-alt"

def ofName? (s : String) : Option Shape := all.find? (·.name == s)

/-- The same shape by its Mermaid 11 name. -/
def v11 : Shape → String
  | .rect => "rect" | .round => "rounded" | .stadium => "stadium" | .subroutine => "subproc"
  | .cylinder => "cyl" | .circle => "circle" | .dblCircle => "dbl-circ" | .asym => "odd"
  | .rhombus => "diam" | .hexagon => "hex" | .lean => "lean-r" | .leanAlt => "lean-l"
  | .trap => "trap-b" | .trapAlt => "trap-t"

end Shape

/-! ## Syntax -/

/-- One mention of a node in a statement. `shape` is `none` when the
    mention gives no text (`A` rather than `A[Start]`). -/
structure NodeRef where
  id : String
  shape : Option Shape := none
  label : String := ""
  quoted : Bool := false
  cls : Option String := none
  /-- `id@{ shape: …, label: …, icon: …, img: … }` (Mermaid 11), in the
      order written. -/
  attrs : Array (String × String) := #[]
  deriving BEq, Repr, Inhabited

/-- A link between two node groups of a chain. `kind` is the arrow as
    written without its text (`-->`, `-.->`, `==>`, `---`, …). -/
structure Link where
  kind : String
  label : Option String := none
  deriving BEq, Repr, Inhabited

/-- `g₀ l₀ g₁ l₁ … gₙ`: each group is one or more nodes joined by `&`;
    every node of `gᵢ` is linked to every node of `gᵢ₊₁` by `lᵢ`. -/
structure Chain where
  groups : Array (Array NodeRef)
  links : Array Link
  deriving BEq, Repr, Inhabited

inductive Stmt where
  | chain (c : Chain)
  | subgraph (id : String) (title : Option String)
  | endSub
  | direction (dir : String)
  | other (text : String)
  deriving BEq, Repr, Inhabited

inductive LineKind where
  | blank
  | comment
  | header (dir : String)
  /-- `%% @pos id x y [w h]` -/
  | pos (id : String) (x y : Int) (size : Option (Nat × Nat))
  /-- `%% @route src dst style`: how links from `src` to `dst` are drawn
      (`*` `*` for every link without one of its own). -/
  | route (src dst style : String)
  /-- `%% @via src dst x,y x,y …`: points a link from `src` to `dst`
      passes through. -/
  | via (src dst : String) (pts : Array (Int × Int))
  /-- `%% @port src dst S S`: the side (`T`, `R`, `B`, `L`, `auto`) a
      link leaves `src` by and enters `dst` by. -/
  | port (src dst out in_ : String)
  /-- `%% @fold gid`: the group is shown folded, as one box. -/
  | fold (gid : String)
  /-- `%% @label src dst N`: where a link's text sits along it, in
      thousandths of its length from `src`. -/
  | labelAt (src dst : String) (at_ : Nat)
  /-- `%% @look id key:value …`: how a node is drawn beyond what Mermaid
      says (`turn`, `flip`, `z`, `shadow`). -/
  | look (id : String) (props : Array (String × String))
  /-- `%% @line id x,y x,y … key:value …`: a line drawn on its own, not
      joining nodes (a waveform, a mark); Mermaid does not draw it. -/
  | line (id : String) (pts : Array (Int × Int)) (props : Array (String × String))
  | stmts (ss : Array Stmt)
  deriving BEq, Repr, Inhabited

/-- A line of the text: as written (`raw`), its leading white space,
    and what it says. An edit that changes a line sets `raw` again. -/
structure Line where
  raw : String
  indent : String
  kind : LineKind
  deriving BEq, Repr, Inhabited

structure Doc where
  lines : Array Line
  /-- The first line is a flowchart header. Other Mermaid diagrams are
      kept as text and have no picture here. -/
  isFlowchart : Bool
  deriving Repr, Inhabited

/-! ## Reading -/

private def isWs (c : Char) : Bool := c == ' ' || c == '\t'

private def idChar (c : Char) : Bool := c.isAlphanum || c == '_' || c.toNat > 127

/-- A node id: letters, digits, `_`, any non-ASCII letter, and `-` when a
    letter or digit follows (so `a-b` is one id but `a-->b` is not). -/
private partial def takeId (cs : List Char) (acc : List Char := []) : List Char × List Char :=
  match cs with
  | c :: rest =>
    if idChar c then takeId rest (c :: acc)
    else if c == '-' && !acc.isEmpty then
      match rest with
      | d :: _ => if d.isAlphanum || d == '_' then takeId rest (c :: acc) else (acc.reverse, cs)
      | [] => (acc.reverse, cs)
    else (acc.reverse, cs)
  | [] => (acc.reverse, cs)

private def startsWith (cs : List Char) (p : String) : Bool := p.toList.isPrefixOf cs

/-- Text up to the first of `closers`: the text, which closer, and the rest. -/
private partial def untilAny (cs : List Char) (closers : List String) (acc : List Char := []) :
    Option (String × String × List Char) :=
  match closers.find? (startsWith cs ·) with
  | some c => some (String.ofList acc.reverse, c, cs.drop c.length)
  | none =>
    match cs with
    | x :: rest => untilAny rest closers (x :: acc)
    | [] => none

/-- Openers, longest first, with the closers each may end with. -/
private def openers : List (String × List (String × Shape)) :=
  [("(((", [(")))", .dblCircle)]), ("((", [("))", .circle)]), ("([", [("])", .stadium)]),
   ("[[", [("]]", .subroutine)]), ("[(", [(")]", .cylinder)]),
   ("[/", [("/]", .lean), ("\\]", .trap)]), ("[\\", [("\\]", .leanAlt), ("/]", .trapAlt)]),
   ("{{", [("}}", .hexagon)]), ("(", [(")", .round)]), ("[", [("]", .rect)]),
   ("{", [("}", .rhombus)]), (">", [("]", .asym)])]

/-- The body of `@{ … }` up to its closing brace (quotes respected). -/
private partial def metaBody (cs : List Char) (acc : List Char := []) (inQ : Bool := false) :
    Option (String × List Char) :=
  match cs with
  | [] => none
  | c :: rest =>
    if c == '"' then metaBody rest (c :: acc) (!inQ)
    else if c == '}' && !inQ then some (String.ofList acc.reverse, rest)
    else metaBody rest (c :: acc) inQ

/-- `key: value, key: "value"` (commas or newlines between). -/
def parseMeta (body : String) : Option (Array (String × String)) := do
  let mut parts : Array String := #[]
  let mut cur : List Char := []
  let mut inQ := false
  for c in body.toList do
    if c == '"' then inQ := !inQ; cur := c :: cur
    else if (c == ',' || c == '\n') && !inQ then parts := parts.push (String.ofList cur.reverse); cur := []
    else cur := c :: cur
  parts := parts.push (String.ofList cur.reverse)
  let mut out : Array (String × String) := #[]
  for p in parts do
    let t := p.trimAscii.toString
    if t.isEmpty then continue
    match t.splitOn ":" with
    | k :: v =>
      let k := k.trimAscii.toString
      if k.isEmpty then none
      let v := (":".intercalate v).trimAscii.toString
      let v := if v.length ≥ 2 && v.startsWith "\"" && v.endsWith "\"" then String.ofList ((v.toList.drop 1).dropLast) else v
      out := out.push (k, v)
    | [] => none
  return out

private def parseRef (cs : List Char) : Option (NodeRef × List Char) := do
  let (idCs, rest) := takeId cs
  if idCs.isEmpty then none
  let id := String.ofList idCs
  if startsWith rest "@{" then
    let (body, after) ← metaBody (rest.drop 2)
    let attrs ← parseMeta body
    return ({ id, attrs }, after)
  let (r, rest) ←
    match openers.find? (fun (o, _) => startsWith rest o) with
    | none => some ({ id } , rest)
    | some (o, closes) =>
      let body := rest.drop o.length
      let closers := closes.map (·.1)
      match body with
      | '"' :: q =>
        let (text, _, afterQ) ← untilAny q ["\""]
        let (_, c, after) ← untilAny afterQ closers
        let shape := (closes.find? (·.1 == c)).map (·.2) |>.getD .rect
        some ({ id, shape := some shape, label := text, quoted := true }, after)
      | _ =>
        let (text, c, after) ← untilAny body closers
        let shape := (closes.find? (·.1 == c)).map (·.2) |>.getD .rect
        some ({ id, shape := some shape, label := text }, after)
  if startsWith rest ":::" then
    let (cl, rest') := takeId (rest.drop 3)
    if cl.isEmpty then none
    some ({ r with cls := some (String.ofList cl) }, rest')
  else some (r, rest)

private def linkChar (c : Char) : Bool := c == '-' || c == '.' || c == '=' || c == '<' || c == '>'

private def isArrow (s : String) : Bool :=
  let cs := s.toList
  (cs.filter (· == '-')).length + (cs.filter (· == '=')).length ≥ 2 ||
    (cs.contains '.' && cs.contains '-')

/-- A run of arrow characters, with an `o` / `x` end when white space
    follows it. -/
private def takeArrow (cs : List Char) : String × List Char :=
  let run := cs.takeWhile linkChar
  let rest := cs.drop run.length
  match rest with
  | e :: after =>
    if (e == 'o' || e == 'x') && (run.getLast? == some '-' || run.getLast? == some '=') &&
        (after.head?.all isWs) then
      (String.ofList (run ++ [e]), after)
    else (String.ofList run, rest)
  | [] => (String.ofList run, rest)

/-- The arrow that ends `-- text -->`: the first run after white space
    that is an arrow. -/
private partial def findClose (cs : List Char) (acc : List Char := []) :
    Option (String × String × List Char) :=
  match cs with
  | c :: rest =>
    if isWs c && rest.head?.any (fun d => d == '-' || d == '=' || d == '.') then
      let (a, after) := takeArrow rest
      if isArrow a && (a.endsWith ">" || a.endsWith "-" || a.endsWith "=" || a.endsWith "o" || a.endsWith "x") then
        some (String.ofList acc.reverse, a, after)
      else findClose rest (c :: acc)
    else findClose rest (c :: acc)
  | [] => none

private def trimL (cs : List Char) : List Char := cs.dropWhile isWs

private def parseLink (cs : List Char) : Option (Link × List Char) := do
  let (a, rest) := takeArrow (trimL cs)
  if a.isEmpty || !isArrow a then none
  /- `-- text -->`, `-. text .->`, `== text ==>` -/
  if (a == "--" || a == "-." || a == "==") && rest.head?.any isWs then
    if let some (text, close, after) := findClose rest then
      let kind := if a == "-." && close.startsWith "." then "-" ++ close else close
      let t := text.trimAscii.toString
      if !t.isEmpty then
        return ({ kind, label := some t }, after)
  let rest' := trimL rest
  match rest' with
  | '|' :: more =>
    let (text, _, after) ← untilAny more ["|"]
    some ({ kind := a, label := some text.trimAscii.toString }, after)
  | _ => some ({ kind := a }, rest)

private partial def parseGroup (cs : List Char) (acc : Array NodeRef := #[]) :
    Option (Array NodeRef × List Char) := do
  let (r, rest) ← parseRef (trimL cs)
  let acc := acc.push r
  match trimL rest with
  | '&' :: more => parseGroup more acc
  | _ => some (acc, rest)

private partial def parseChain (cs : List Char) : Option Chain := do
  let (g, rest) ← parseGroup cs
  let rec go (rest : List Char) (gs : Array (Array NodeRef)) (ls : Array Link) : Option Chain :=
    if (trimL rest).isEmpty then some { groups := gs, links := ls }
    else do
      let (l, rest) ← parseLink rest
      let (g, rest) ← parseGroup rest
      go rest (gs.push g) (ls.push l)
  go rest #[g] #[]

private def dirOf? (w : String) : Option String :=
  match w with
  | "TB" | "TD" | "BT" | "LR" | "RL" => some (if w == "TD" then "TB" else w)
  | _ => none

/-- The text of a title: quotes taken off. -/
private def unquote (s : String) : String :=
  let t := s.trimAscii.toString
  if t.length ≥ 2 && t.startsWith "\"" && t.endsWith "\"" then
    String.ofList ((t.toList.drop 1).dropLast)
  else t

private def parseSubgraph (rest : String) : Stmt :=
  let cs := trimL rest.toList
  let (idCs, after) := takeId cs
  let after := trimL after
  match after with
  | '[' :: more =>
    match untilAny more ["]"] with
    | some (title, _, tail) =>
      if (trimL tail).isEmpty && !idCs.isEmpty then .subgraph (String.ofList idCs) (some (unquote title))
      else .subgraph rest.trimAscii.toString none
    | none => .subgraph rest.trimAscii.toString none
  | [] => if idCs.isEmpty then .subgraph (unquote rest) (some (unquote rest)) else .subgraph (String.ofList idCs) none
  | _ => .subgraph (unquote rest) (some (unquote rest))

private def keywords : List String :=
  ["classDef", "class", "style", "linkStyle", "click", "accTitle", "accDescr", "title"]

def parseStmt (s : String) : Stmt :=
  let t := s.trimAscii.toString
  let first := (t.splitOn " ").headD ""
  if t == "end" then .endSub
  else if first == "subgraph" then parseSubgraph (t.drop 8).toString
  else if first == "direction" then
    match dirOf? ((t.drop 9).toString.trimAscii.toString) with
    | some d => .direction d
    | none => .other t
  else if keywords.contains first || first.startsWith "accTitle" || first.startsWith "accDescr" then .other t
  else match parseChain t.toList with
    | some c => .chain c
    | none => .other t

/-- Split at `;` outside quotes and brackets. -/
private partial def splitStmts (cs : List Char) (depth : Nat := 0) (inQ : Bool := false)
    (cur : List Char := []) (out : Array String := #[]) : Array String :=
  match cs with
  | [] => if (String.ofList cur.reverse).trimAscii.toString.isEmpty then out else out.push (String.ofList cur.reverse)
  | c :: rest =>
    if c == '"' then splitStmts rest depth (!inQ) (c :: cur) out
    else if inQ then splitStmts rest depth inQ (c :: cur) out
    else if c == '[' || c == '(' || c == '{' then splitStmts rest (depth + 1) inQ (c :: cur) out
    else if (c == ']' || c == ')' || c == '}') && depth > 0 then splitStmts rest (depth - 1) inQ (c :: cur) out
    else if c == ';' && depth == 0 then
      let s := String.ofList cur.reverse
      splitStmts rest depth inQ [] (if s.trimAscii.toString.isEmpty then out else out.push s)
    else splitStmts rest depth inQ (c :: cur) out

private def parseInt? (s : String) : Option Int :=
  if s.startsWith "-" then (s.drop 1).toString.toNat?.map (fun n => -(n : Int)) else s.toNat?.map Int.ofNat

/-- How a link may be drawn. -/
def routeStyles : List String := ["elbow", "straight", "curved"]

/-- The sides a link may be glued to. -/
def sides : List String := ["T", "R", "B", "L", "auto"]

/-- A side, or a pin of an icon (`p0`, `p1`, …, numbered as its pack
    lists them). -/
def isEnd (s : String) : Bool :=
  sides.contains s || (s.startsWith "p" && ((s.drop 1).toString.toNat?.any (· < 100)) && s.length ≤ 3)

/-- `key:value`, split at the first `:` (a value such as `infra:server`
    keeps its own). -/
private def parseProp? (s : String) : Option (String × String) :=
  match s.splitOn ":" with
  | k :: v :: rest =>
    let v := ":".intercalate (v :: rest)
    if k.isEmpty || v.isEmpty then none else some (k, v)
  | _ => none

private def parsePoint? (s : String) : Option (Int × Int) :=
  match s.splitOn "," with
  | [x, y] => do
    let px ← (if x.startsWith "-" then (x.drop 1).toString.toNat?.map (fun n => -(n : Int)) else x.toNat?.map Int.ofNat)
    let py ← (if y.startsWith "-" then (y.drop 1).toString.toNat?.map (fun n => -(n : Int)) else y.toNat?.map Int.ofNat)
    return (px, py)
  | _ => none

private def parsePos? (body : String) : Option LineKind :=
  match (body.splitOn " ").filter (!·.isEmpty) with
  | ["@route", a, b, st] => if routeStyles.contains st then some (.route a b st) else none
  | ["@port", a, b, o, i] => if isEnd o && isEnd i then some (.port a b o i) else none
  | "@line" :: id :: rest => do
    let pts := rest.filterMap fun t => if t.contains ':' then none else parsePoint? t
    let ps := rest.filterMap fun t => if t.contains ':' then parseProp? t else none
    if pts.length < 2 || pts.length + ps.length != rest.length then none
    return .line id pts.toArray ps.toArray
  | "@look" :: id :: kvs => do
    let ps ← kvs.mapM parseProp?
    if ps.isEmpty then none
    return .look id ps.toArray
  | ["@fold", g] => some (.fold g)
  | ["@label", a, b, n] => do
    let k ← n.toNat?
    if k > 1000 then none
    return .labelAt a b k
  | "@via" :: a :: b :: pts => do
    let ps ← pts.mapM parsePoint?
    if ps.isEmpty then none
    return .via a b ps.toArray
  | ["@pos", id, x, y] => do
    return .pos id (← parseInt? x) (← parseInt? y) none
  | ["@pos", id, x, y, w, h] => do
    return .pos id (← parseInt? x) (← parseInt? y) (some (← w.toNat?, ← h.toNat?))
  | _ => none

def parseLine (raw : String) (headerSeen : Bool) : LineKind :=
  let t := raw.trimAscii.toString
  if t.isEmpty then .blank
  else if t.startsWith "%%" then
    (parsePos? (t.drop 2).toString.trimAscii.toString).getD .comment
  else if !headerSeen then
    let ws := (t.splitOn " ").filter (!·.isEmpty)
    match ws with
    | [k] => if k == "flowchart" || k == "graph" then .header "TB" else .stmts #[.other t]
    | k :: d :: _ =>
      if k == "flowchart" || k == "graph" then .header ((dirOf? d).getD "TB")
      else .stmts #[.other t]
    | [] => .blank
  else .stmts ((splitStmts t.toList).map parseStmt)

def parse (src : String) : Doc := Id.run do
  let raws := (src.splitOn "\n").map (fun l => if l.endsWith "\r" then (l.dropEnd 1).toString else l)
  /- A final newline does not make an extra empty line. -/
  let raws := if raws.getLast? == some "" && raws.length > 1 then raws.dropLast else raws
  let mut lines : Array Line := #[]
  let mut seen := false
  let mut flow := false
  for r in raws do
    let k := parseLine r seen
    match k with
    | .header _ => seen := true; flow := true
    | .stmts _ => seen := true
    | _ => pure ()
    let indent := String.ofList (r.toList.takeWhile isWs)
    lines := lines.push { raw := r, indent, kind := k }
  return { lines, isFlowchart := flow }

/-! ## Writing -/

private def needsQuotes (s : String) : Bool :=
  s.toList.any (fun c => "[](){}|\"<>/\\;&".toList.contains c) || s != s.trimAscii.toString || s.isEmpty

/-- Text as Mermaid reads it back: in quotes when it holds brackets,
    with `"` written as `#quot;`. -/
def quoteText (s : String) (forceQuotes := false) : String :=
  let s := s.replace "\n" "<br>"
  if forceQuotes || needsQuotes s then "\"" ++ s.replace "\"" "#quot;" ++ "\"" else s

/-- A value inside `@{ }`: in quotes unless it is a plain word. -/
def metaValue (v : String) : String :=
  if !v.isEmpty && v.all (fun c => c.isAlphanum || c == '-' || c == '_' || c == '.') then v
  else "\"" ++ (v.replace "\"" "#quot;").replace "\n" "<br>" ++ "\""

def NodeRef.print (r : NodeRef) : String :=
  if !r.attrs.isEmpty then
    r.id ++ "@{ " ++ ", ".intercalate (r.attrs.toList.map fun (k, v) => k ++ ": " ++ metaValue v) ++ " }"
  else
  let body := match r.shape with
    | none => ""
    | some sh => let (o, c) := sh.delims; o ++ quoteText r.label r.quoted ++ c
  r.id ++ body ++ (r.cls.map (":::" ++ ·) |>.getD "")

def Link.print (l : Link) : String :=
  match l.label with
  | some t => l.kind ++ "|" ++ quoteText t ++ "|"
  | none => l.kind

def Chain.print (c : Chain) : String := Id.run do
  let grp (g : Array NodeRef) := " & ".intercalate (g.map NodeRef.print).toList
  let mut out := grp (c.groups.getD 0 #[])
  for i in [0:c.links.size] do
    out := out ++ " " ++ c.links[i]!.print ++ " " ++ grp (c.groups.getD (i + 1) #[])
  return out

def Stmt.print : Stmt → String
  | .chain c => c.print
  | .subgraph id none => "subgraph " ++ id
  | .subgraph id (some t) => "subgraph " ++ id ++ " [" ++ quoteText t ++ "]"
  | .endSub => "end"
  | .direction d => "direction " ++ d
  | .other t => t

def LineKind.print (indent : String) : LineKind → String
  | .blank => ""
  | .comment => indent ++ "%%"
  | .header d => "flowchart " ++ d
  | .pos id x y none => s!"%% @pos {id} {x} {y}"
  | .pos id x y (some (w, h)) => s!"%% @pos {id} {x} {y} {w} {h}"
  | .route a b st => s!"%% @route {a} {b} {st}"
  | .via a b pts => s!"%% @via {a} {b} " ++ " ".intercalate (pts.toList.map fun (x, y) => s!"{x},{y}")
  | .port a b o i => s!"%% @port {a} {b} {o} {i}"
  | .fold g => s!"%% @fold {g}"
  | .labelAt a b k => s!"%% @label {a} {b} {k}"
  | .look id ps => s!"%% @look {id} " ++ " ".intercalate (ps.toList.map fun (k, v) => k ++ ":" ++ v)
  | .line id pts ps => s!"%% @line {id} " ++ " ".intercalate (pts.toList.map (fun (x, y) => s!"{x},{y}") ++
      ps.toList.map fun (k, v) => k ++ ":" ++ v)
  | .stmts ss => "\n".intercalate (ss.toList.map (indent ++ ·.print))

def mkLine (indent : String) (k : LineKind) : Line :=
  { raw := k.print indent, indent, kind := k }

def Doc.render (d : Doc) : String :=
  String.join (d.lines.toList.map (·.raw ++ "\n"))

/-! ## The picture -/

structure Node where
  id : String
  label : String
  shape : Shape := .rect
  /-- A Mermaid 11 shape name (`@{ shape: … }`), when given that way. -/
  shapeName : Option String := none
  /-- `@{ icon: "pack:name" }` and its `form`, or `@{ img: … }`. -/
  icon : Option String := none
  form : Option String := none
  img : Option String := none
  cls : Option String := none
  parent : Option String := none
  pos : Option (Int × Int) := none
  size : Option (Nat × Nat) := none
  /-- `%% @look`: turn, flip, z, shadow. -/
  look : Array (String × String) := #[]
  deriving Repr, Inhabited

/-- Where an edge was written: line, statement, link and the two places
    in the groups around the link. -/
structure Site where
  line : Nat
  stmt : Nat
  link : Nat
  a : Nat
  b : Nat
  deriving BEq, Repr, Inhabited

structure Edge where
  src : String
  dst : String
  kind : String
  label : Option String
  site : Site
  /-- `elbow`, `straight` or `curved` (`%% @route`). -/
  route : String := "elbow"
  via : Array (Int × Int) := #[]
  /-- Sides the link leaves and enters by. -/
  ports : String × String := ("auto", "auto")
  /-- Where its text sits, in thousandths of its length (`%% @label`). -/
  labelAt : Option Nat := none
  deriving Repr, Inhabited

/-- A line on its own (`%% @line`). -/
structure FreeLine where
  id : String
  pts : Array (Int × Int)
  props : Array (String × String) := #[]
  deriving Repr, Inhabited

structure Group where
  id : String
  title : String
  parent : Option String := none
  dir : Option String := none
  /-- Shown folded (`%% @fold`). -/
  folded : Bool := false
  /-- Lines of `subgraph` and its `end`. -/
  first : Nat
  last : Nat
  /-- A frame drawn at least this big (`%% @pos gid x y w h`); the box
      still grows to hold what is in it. -/
  pos : Option (Int × Int) := none
  size : Option (Nat × Nat) := none
  /-- `%% @look gid icon:pack:name`: an icon by the title. -/
  look : Array (String × String) := #[]
  deriving Repr, Inhabited

structure Graph where
  dir : String := "TB"
  nodes : Array Node := #[]
  edges : Array Edge := #[]
  groups : Array Group := #[]
  lines : Array FreeLine := #[]
  deriving Repr, Inhabited

/-- Mermaid's entities and `<br>` in a label, as text to show. -/
def displayText (s : String) : String :=
  let s := (((s.replace "#quot;" "\"").replace "#amp;" "&").replace "#lt;" "<").replace "#gt;" ">"
  ((s.replace "<br>" "\n").replace "<br/>" "\n").replace "<br />" "\n"

/-- One subgraph block as read: id, title, the line of its `subgraph`,
    its `end`, the subgraph it is written in, and the ids named in it
    directly (not inside a nested block). -/
private structure Block where
  id : String
  title : Option String
  first : Nat
  last : Nat := 0
  outer : Option Nat
  dir : Option String := none
  names : Array String := #[]

/-- The subgraph blocks, in the order their `end`s come. -/
private def blocks (d : Doc) : Array Block := Id.run do
  let mut open_ : Array Block := #[]
  let mut done : Array Block := #[]
  for i in [0:d.lines.size] do
    if let .stmts ss := d.lines[i]!.kind then
      for s in ss do
        match s with
        | .subgraph id t =>
          open_ := open_.push { id, title := t, first := i, outer := none }
        | .endSub =>
          if let some b := open_.back? then
            open_ := open_.pop
            let b := { b with last := i }
            done := done.push b
            if let some o := open_.back? then
              open_ := open_.pop.push { o with names := o.names.push b.id }
        | .direction dir =>
          if let some o := open_.back? then open_ := open_.pop.push { o with dir := some dir }
        | .chain c =>
          if let some o := open_.back? then
            let ids := c.groups.foldl (fun acc g => acc ++ g.map (·.id)) #[]
            open_ := open_.pop.push { o with names := o.names ++ ids }
        | .other _ => pure ()
  /- A block never closed still counts, ending at the last line. -/
  for b in open_.reverse do
    done := done.push { b with last := d.lines.size }
  return done

/-- Which group each id (node or group) belongs to: the first block,
    by its `end`, that names it. -/
private def membership (bs : Array Block) : Std.HashMap String String := Id.run do
  let mut m : Std.HashMap String String := {}
  for b in bs do
    for n in b.names do
      if !m.contains n && n != b.id then m := m.insert n b.id
  return m

def Doc.graph (d : Doc) : Graph := Id.run do
  let bs := blocks d
  let memb := membership bs
  let groupIds : Std.HashSet String := bs.foldl (fun s b => s.insert b.id) {}
  let mut dir := "TB"
  let mut order : Array String := #[]
  let mut info : Std.HashMap String Node := {}
  let mut edges : Array Edge := #[]
  let mut pos : Std.HashMap String ((Int × Int) × Option (Nat × Nat)) := {}
  let mut routes : Std.HashMap (String × String) String := {}
  let mut vias : Std.HashMap (String × String) (Array (Int × Int)) := {}
  let mut ports : Std.HashMap (String × String) (String × String) := {}
  let mut folds : Std.HashSet String := {}
  let mut labelAts : Std.HashMap (String × String) Nat := {}
  let mut looks : Std.HashMap String (Array (String × String)) := {}
  let mut free : Array FreeLine := #[]
  for i in [0:d.lines.size] do
    match d.lines[i]!.kind with
    | .header h => dir := h
    | .pos id x y sz => pos := pos.insert id ((x, y), sz)
    | .route a b st => routes := routes.insert (a, b) st
    | .via a b pts => vias := vias.insert (a, b) pts
    | .port a b o i => ports := ports.insert (a, b) (o, i)
    | .fold gid => folds := folds.insert gid
    | .labelAt a b k => labelAts := labelAts.insert (a, b) k
    | .look id ps => looks := looks.insert id ps
    | .line id pts ps => free := free.push { id, pts, props := ps }
    | .stmts ss =>
      for si in [0:ss.size] do
        if let .chain c := ss[si]! then
          for g in c.groups do
            for r in g do
              if !groupIds.contains r.id then
                if !info.contains r.id then
                  order := order.push r.id
                  info := info.insert r.id { id := r.id, label := r.id }
                if let some sh := r.shape then
                  let n := info.getD r.id { id := r.id, label := r.id }
                  info := info.insert r.id { n with shape := sh, label := displayText r.label }
                if let some cl := r.cls then
                  let n := info.getD r.id { id := r.id, label := r.id }
                  info := info.insert r.id { n with cls := some cl }
                if !r.attrs.isEmpty then
                  let n := info.getD r.id { id := r.id, label := r.id }
                  let m (k : String) := (r.attrs.find? (·.1 == k)).map (·.2)
                  info := info.insert r.id { n with
                    label := (m "label").map displayText |>.getD n.label,
                    shapeName := m "shape", icon := m "icon", form := m "form", img := m "img" }
          for li in [0:c.links.size] do
            let l := c.links[li]!
            let ga := c.groups.getD li #[]
            let gb := c.groups.getD (li + 1) #[]
            for a in [0:ga.size] do
              for b in [0:gb.size] do
                edges := edges.push
                  { src := ga[a]!.id, dst := gb[b]!.id, kind := l.kind,
                    label := l.label.map displayText,
                    site := { line := i, stmt := si, link := li, a, b } }
    | _ => pure ()
  let dflt := routes.getD ("*", "*") "elbow"
  edges := edges.map fun e =>
    { e with route := routes.getD (e.src, e.dst) dflt, via := vias.getD (e.src, e.dst) #[],
             ports := ports.getD (e.src, e.dst) ("auto", "auto"), labelAt := labelAts.get? (e.src, e.dst) }
  let nodes := order.map fun id =>
    let n := info.getD id { id, label := id }
    let p := pos.get? id
    { n with parent := memb.get? id, pos := p.map (·.1), size := p.bind (·.2), look := looks.getD id #[] }
  let groups := bs.map fun b =>
    { id := b.id, title := displayText (b.title.getD b.id), parent := memb.get? b.id,
      dir := b.dir, first := b.first, last := b.last, folded := folds.contains b.id,
      pos := (pos.get? b.id).map (·.1), size := (pos.get? b.id).bind (·.2), look := looks.getD b.id #[] : Group }
  /- Groups listed outermost first, so a picture draws them under their
     children. -/
  let depth (g : Group) : Nat := Id.run do
    let mut k := 0
    let mut p := g.parent
    for _ in [0:groups.size] do
      match p with
      | some q => k := k + 1; p := (groups.find? (·.id == q)).bind (·.parent)
      | none => break
    return k
  let groups := groups.qsort (fun a b => depth a < depth b)
  return { dir, nodes, edges, groups, lines := free }

def Graph.node? (g : Graph) (id : String) : Option Node := g.nodes.find? (·.id == id)
def Graph.group? (g : Graph) (id : String) : Option Group := g.groups.find? (·.id == id)

/-- Every node and group inside `gid`, at any depth. -/
partial def Graph.inside (g : Graph) (gid : String) : Array String :=
  let direct := (g.nodes.filter (·.parent == some gid)).map (·.id) ++
    (g.groups.filter (·.parent == some gid)).map (·.id)
  direct ++ (g.groups.filter (·.parent == some gid)).foldl (fun acc sg => acc ++ g.inside sg.id) #[]

end Diagram
