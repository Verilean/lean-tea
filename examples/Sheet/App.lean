module

public import LeanTea
public import Sheet.Formula
public import Sheet.Chart

public section

/-! # Sheet — a spreadsheet written in Lean.

A grid of `Sheet.Formula.cols` × `Sheet.Formula.rows` cells. A cell
holds a literal or a formula (`=SUM(A1:A5) * 2`); `Sheet.Formula`
parses and evaluates them, memoised, once per render. A selection is an
active cell plus the opposite corner of a range; a range can be summed
(`Σ`), cleared, or charted (`Sheet.Chart`), and the status bar shows its
sum, average and count.

The server renders every step (the TEA runtime swaps `#app` and the
`X-Model` header); `sheet.js` adds what a spreadsheet needs on top of
clicks and forms: arrow keys, typing into a cell, Enter / Tab to
commit and move, dragging a range, pointing at cells while writing a
formula, copy and paste. -/

namespace Sheet

open LeanTea Sheet.Formula

/-! ## Model -/

abbrev CellRef := String

/-- A cell as a database row (`LeanTea.Persist`), for stores that keep
    cells in a table rather than in one file. -/
structure Row where
  ref     : CellRef
  formula : String
  deriving Inhabited, Repr

open LeanTea.Persist in
instance : Entity Row where
  table   := "cells"
  ddl     :=
    "CREATE TABLE IF NOT EXISTS cells(" ++
    "ref TEXT PRIMARY KEY," ++
    "formula TEXT NOT NULL)"
  columns := ["ref", "formula"]
  toRow r := #[r.ref, r.formula]
  fromRow row := match row.toList with
    | [r, f] => .ok { ref := r, formula := f }
    | _      => .error s!"Sheet.Row: expected 2 cols, got {row.size}"

structure ChartSpec where
  kind  : Chart.Kind
  range : String
  deriving BEq, Inhabited, Repr

structure Model where
  cells    : List (CellRef × String) := []
  /-- The active cell: the one the formula bar edits. -/
  selected : CellRef := "A1"
  /-- The other corner of the selected range; empty when only the
      active cell is selected. -/
  extent   : CellRef := ""
  charts   : List ChartSpec := []
  deriving Inhabited

inductive Dir where
  | up | down | left | right
  deriving BEq, Inhabited, Repr

def Dir.parse : String → Option Dir
  | "up" => some .up | "down" => some .down
  | "left" => some .left | "right" => some .right
  | _ => none

inductive Msg where
  /-- Select one cell. -/
  | select  (ref : CellRef)
  /-- Select the range from `a` (the active cell) to `b`. -/
  | range   (a b : CellRef)
  /-- Move the active cell; with `grow`, move the range's far corner instead. -/
  | move    (d : Dir) (grow : Bool)
  /-- Write a cell, then optionally move the active cell. -/
  | setCell (ref : CellRef) (formula : String) (next : Option Dir := none)
  /-- Empty one cell. -/
  | clear   (ref : CellRef)
  /-- Empty every cell of the selection. -/
  | clearSelection
  /-- Rows of tab-separated values, written from the active cell on. -/
  | paste   (tsv : String)
  /-- `=SUM(…)` of the numbers above the active cell, or under each
      column of the selected range. -/
  | autoSum
  | addChart (kind : Chart.Kind)
  | chartKind (i : Nat) (kind : Chart.Kind)
  | removeChart (i : Nat)

/-! ## Positions -/

def posOf (ref : CellRef) : Pos := (parseRef ref).getD ⟨0, 0⟩

def step (p : Pos) : Dir → Pos
  | .up    => ⟨p.col, p.row - 1⟩
  | .down  => ⟨p.col, min (rows - 1) (p.row + 1)⟩
  | .left  => ⟨p.col - 1, p.row⟩
  | .right => ⟨min (cols - 1) (p.col + 1), p.row⟩

/-- The selected rectangle as its two corners. -/
def Model.corners (m : Model) : Pos × Pos :=
  let a := posOf m.selected
  let b := if m.extent.isEmpty then a else posOf m.extent
  (⟨min a.col b.col, min a.row b.row⟩, ⟨max a.col b.col, max a.row b.row⟩)

/-- `A1` for one cell, `A1:C4` for a range. -/
def Model.rangeName (m : Model) : String :=
  let (lo, hi) := m.corners
  if lo == hi then lo.toRef else s!"{lo.toRef}:{hi.toRef}"

def Model.inRange (m : Model) (p : Pos) : Bool :=
  let (lo, hi) := m.corners
  lo.col <= p.col && p.col <= hi.col && lo.row <= p.row && p.row <= hi.row

def Model.formulaOf (m : Model) (ref : CellRef) : String :=
  (m.cells.find? (·.1 == ref)).map (·.2) |>.getD ""

/-- A valid reference, or `A1`. -/
def normRef (r : String) : CellRef := (posOf r).toRef

def put (cells : List (CellRef × String)) (r : CellRef) (f : String) : List (CellRef × String) :=
  let cleaned := cells.filter (·.1 != r)
  if f.isEmpty then cleaned else cleaned ++ [(r, f)]

/-! ## Update -/

def selectRange (m : Model) (a b : CellRef) : Model :=
  let a := normRef a
  let b := normRef b
  { m with selected := a, extent := if a == b then "" else b }

/-- The `=SUM(…)` cells `autoSum` writes. -/
def autoSumCells (m : Model) : List (CellRef × String) :=
  let (lo, hi) := m.corners
  if lo == hi then
    /- The run of numbers straight above the active cell. -/
    let src : Sources := Std.HashMap.ofList m.cells
    let vals := evalAll src
    let isNum (p : Pos) : Bool := match vals[p.toRef]? with
      | some (.num _) => true
      | _ => false
    let above := (List.range lo.row).reverse.map (fun r => (⟨lo.col, r⟩ : Pos))
    let run := above.takeWhile isNum
    match run.getLast? with
    | some top => [(lo.toRef, s!"=SUM({top.toRef}:{(⟨lo.col, lo.row - 1⟩ : Pos).toRef})")]
    | none => []
  else if hi.row + 1 >= rows then []
  else
    (List.range (hi.col - lo.col + 1)).map fun i =>
      let c := lo.col + i
      ((⟨c, hi.row + 1⟩ : Pos).toRef,
       s!"=SUM({(⟨c, lo.row⟩ : Pos).toRef}:{(⟨c, hi.row⟩ : Pos).toRef})")

def update : Msg → Model → Model
  | .select r, m => selectRange m r r
  | .range a b, m => selectRange m a b
  | .move d false, m => let p := step (posOf m.selected) d; selectRange m p.toRef p.toRef
  | .move d true, m =>
    let far := if m.extent.isEmpty then m.selected else m.extent
    selectRange m m.selected (step (posOf far) d).toRef
  | .setCell r f next, m =>
    let r := normRef r
    let m := { m with cells := put m.cells r f }
    match next with
    | some d => let p := step (posOf r) d; selectRange m p.toRef p.toRef
    | none => m
  | .clear r, m => { m with cells := m.cells.filter (·.1 != r) }
  | .clearSelection, m => { m with cells := m.cells.filter fun (r, _) => !m.inRange (posOf r) }
  | .paste tsv, m =>
    let origin := posOf m.selected
    let lines := (tsv.splitOn "\n").map (fun l => (l.dropEndWhile (· == '\r')).toString)
    let lines := if lines.getLast? == some "" then lines.dropLast else lines
    let writes := (lines.zip (List.range lines.length)).flatMap fun (line, dr) =>
      let fields := line.splitOn "\t"
      (fields.zip (List.range fields.length)).filterMap fun (f, dc) =>
        let p : Pos := ⟨origin.col + dc, origin.row + dr⟩
        if p.col < cols && p.row < rows then some (p.toRef, f) else none
    let cells := writes.foldl (fun cs (r, f) => put cs r f) m.cells
    let far := writes.getLast?.map (·.1) |>.getD m.selected
    selectRange { m with cells } m.selected far
  | .autoSum, m =>
    let writes := autoSumCells m
    { m with cells := writes.foldl (fun cs (r, f) => put cs r f) m.cells }
  | .addChart k, m => { m with charts := m.charts ++ [{ kind := k, range := m.rangeName }] }
  | .chartKind i k, m =>
    { m with charts := m.charts.zipIdx.map fun (c, j) => if i == j then { c with kind := k } else c }
  | .removeChart i, m => { m with charts := m.charts.zipIdx.filterMap fun (c, j) => if i == j then none else some c }

/-! ## Rendering -/

private def td_  (attrs : Attrs) (children : List Html) : Html := elem "td" attrs children
private def tr_  (attrs : Attrs) (children : List Html) : Html := elem "tr" attrs children
private def th_  (attrs : Attrs) (children : List Html) : Html := elem "th" attrs children

/-- CSS class and text of a value in a cell. -/
def cellLook : Value → String × String
  | .empty  => ("", "")
  | .num x  => let s := fmtNum x; (if s.startsWith "#" then "err" else "num", s)
  | .text s => ("txt", s)
  | .bool b => ("bool", if b then "TRUE" else "FALSE")
  | .err c  => ("err", c)

/-- The value grid of a range such as `A1:C4`. -/
def rangeValues (vals : Std.HashMap String Value) (range : String) : List (List Value) :=
  let (a, b) := match range.splitOn ":" with
    | [x, y] => (posOf x, posOf y)
    | _ => (posOf range, posOf range)
  let (c0, c1, r0, r1) := (min a.col b.col, max a.col b.col, min a.row b.row, max a.row b.row)
  (List.range (r1 - r0 + 1)).map fun dr =>
    (List.range (c1 - c0 + 1)).map fun dc =>
      (vals[(⟨c0 + dc, r0 + dr⟩ : Pos).toRef]?).getD .empty

private def btn (label title msg : String) (icon : List Html := []) : Html :=
  a_ [("class", "tb"), ("href", "#"), ("title", title), ("data-msg", msg)] (icon ++ [text label])

private def icon (shapes : List Html) : List Html :=
  [svg_ [("viewBox", "0 0 16 16"), ("class", "ico"), ("aria-hidden", "true")] shapes]

private def barIcon : List Html := icon [
  rectSvg [("x", "1.5"), ("y", "8"), ("width", "3.5"), ("height", "7")],
  rectSvg [("x", "6.25"), ("y", "3"), ("width", "3.5"), ("height", "12")],
  rectSvg [("x", "11"), ("y", "6"), ("width", "3.5"), ("height", "9")]]

private def lineIcon : List Html := icon [
  polylineSvg [("points", "1,13 5.5,7.5 9.5,10 15,3"), ("fill", "none"),
               ("stroke", "currentColor"), ("stroke-width", "2")]]

private def pieIcon : List Html := icon [
  circleSvg [("cx", "8"), ("cy", "8"), ("r", "6"), ("fill", "none"),
             ("stroke", "currentColor"), ("stroke-width", "2")],
  pathSvg [("d", "M8,8 L8,2 A6,6 0 0 1 14,8 Z")]]

def toolbar (m : Model) : Html :=
  div_ [("class", "toolbar")] [
    btn "Σ" "Sum the numbers above, or under each column of the selection" "autosum",
    a_ [("class", "tb"), ("href", "#"), ("data-fn-menu", "1"),
        ("title", "Insert a function")] [text "fx"],
    span_ [("class", "sep")] [],
    span_ [("class", "tb-label")] [text "Chart"],
    btn "Bar" s!"Bar chart of {m.rangeName}" "chart:bar" barIcon,
    btn "Line" s!"Line chart of {m.rangeName}" "chart:line" lineIcon,
    btn "Pie" s!"Pie chart of {m.rangeName}" "chart:pie" pieIcon,
    span_ [("class", "sep")] [],
    btn "Clear" s!"Empty {m.rangeName}" "clear"
  ]

def formulaBar (m : Model) : Html :=
  form_ [("data-msg", "set"), ("class", "formula-bar"), ("autocomplete", "off")] [
    span_ [("class", "name-box"), ("id", "name-box")] [text m.rangeName],
    span_ [("class", "fx")] [text "fx"],
    input_ [("type", "hidden"), ("name", "ref"), ("value", m.selected)],
    input_ [("type", "text"), ("name", "formula"), ("id", "fx-input"),
            ("class", "fx-input"), ("spellcheck", "false"),
            ("value", m.formulaOf m.selected)]
  ]

/-- The function list `sheet.js` shows from the `fx` button and while
    typing a name after `=`. -/
def fnMenu : Html :=
  div_ [("class", "fn-menu"), ("id", "fn-menu"), ("hidden", "hidden")]
    (catalogue.map fun (name, sig, doc) =>
      a_ [("class", "fn-item"), ("href", "#"), ("data-fn", name)] [
        span_ [("class", "fn-sig")] [text sig],
        span_ [("class", "fn-doc")] [text doc]
      ])

def grid (m : Model) (vals : Std.HashMap String Value) : Html :=
  let active := posOf m.selected
  let (lo, hi) := m.corners
  let header := tr_ [] (
    th_ [("class", "corner")] [] ::
    (List.range cols).map fun c =>
      th_ ([("class", if lo.col <= c && c <= hi.col then "colh on" else "colh"),
            ("data-range", s!"{colName c}1:{colName c}{rows}")]) [text (colName c)])
  let body := (List.range rows).map fun r =>
    tr_ [] (
      th_ [("class", if lo.row <= r && r <= hi.row then "rowh on" else "rowh"),
           ("data-range", s!"A{r + 1}:{colName (cols - 1)}{r + 1}")] [text (toString (r + 1))] ::
      (List.range cols).map fun c =>
        let p : Pos := ⟨c, r⟩
        let ref := p.toRef
        let (kind, shown) := cellLook ((vals[ref]?).getD .empty)
        let cls := kind ++
          (if p == active then " active" else "") ++
          (if lo != hi && m.inRange p then " sel" else "")
        td_ ([("data-r", ref)] ++ (if cls.isEmpty then [] else [("class", cls.trimAscii.toString)]))
          [text shown])
  div_ [("class", "grid-wrap"), ("id", "grid-wrap")] [
    elem "table" [("class", "grid")] [elem "thead" [] [header], elem "tbody" [] body]
  ]

def chartsPanel (m : Model) (vals : Std.HashMap String Value) : Html :=
  if m.charts.isEmpty then text "" else
  div_ [("class", "charts")] (m.charts.zipIdx.map fun (c, i) =>
    div_ [("class", "chart")] [
      div_ [("class", "chart-head")] (
        [span_ [("class", "chart-title")] [text c.range]] ++
        ([Chart.Kind.bar, .line, .pie].map fun k =>
          a_ [("class", if k == c.kind then "ck on" else "ck"), ("href", "#"),
              ("data-msg", s!"chart-kind:{i}:{k.name}")] [text k.label]) ++
        [a_ [("class", "ck del"), ("href", "#"), ("title", "Remove the chart"),
             ("data-msg", s!"chart-del:{i}")] [text "×"]]),
      Chart.render c.kind (Chart.dataOf (rangeValues vals c.range))
    ])

/-- Sum, average and count of the numbers in a selected range. -/
def statusBar (m : Model) (vals : Std.HashMap String Value) : Html :=
  let (lo, hi) := m.corners
  let items :=
    if lo == hi then [] else
    let vs := (rangeValues vals m.rangeName).flatten
    let nums := vs.filterMap fun | .num x => some x | _ => none
    let filled := (vs.filter fun | .empty => false | _ => true).length
    let total := nums.foldl (· + ·) 0
    (if nums.isEmpty then [] else
      [s!"Sum: {fmtNum total}", s!"Average: {fmtNum (total / nums.length.toFloat)}"]) ++
    [s!"Count: {filled}"]
  div_ [("class", "status")] (items.map fun s => span_ [] [text s])

def view (m : Model) : Html :=
  let vals := evalAll (Std.HashMap.ofList m.cells)
  div_ [("class", "sheet-app")] [
    toolbar m,
    formulaBar m,
    fnMenu,
    div_ [("class", "main")] [grid m vals, chartsPanel m vals],
    statusBar m vals
  ]

/-- The displayed text of a cell. -/
def evalCell (m : Model) (ref : CellRef) : String :=
  (cellLook (valueOf m.cells ref)).2

/-! ## Codec — the model as one header-safe line.

The model travels in the `X-Model` header and back. Browsers drop
whitespace at either end of a header value, so the line must not end in
one: an empty sheet used to encode as `B2<tab>` and come back as `B2`,
which did not decode (the page then fell back to the initial model).
Each part is percent-encoded (`LeanTea.Auth.urlEncode`, which leaves
only letters, digits, `-_.~` and `%xx`), so values may hold spaces,
tabs or the separators.

`selected/cells`, or `selected/cells/extent/charts` when a range is
selected or there are charts: `,` between cells and charts, `:` inside
one (`ref:formula`, `kind:range`). A sheet without a range or charts
keeps the two-part form, so saved sheets from before ranges load. -/

def encodeModel (m : Model) : String :=
  let enc := LeanTea.Auth.urlEncode
  let cellsEnc := m.cells.map (fun (k, v) => s!"{enc k}:{enc v}") |> String.intercalate ","
  let base := s!"{enc m.selected}/{cellsEnc}"
  if m.extent.isEmpty && m.charts.isEmpty then base else
  let chartsEnc := m.charts.map (fun c => s!"{c.kind.name}:{enc c.range}") |> String.intercalate ","
  s!"{base}/{enc m.extent}/{chartsEnc}"

def decodeModel (s : String) : Option Model :=
  let dec := LeanTea.Auth.OAuth2.formDecode
  let pairs (str : String) : List (String × String) :=
    if str.isEmpty then [] else
    str.splitOn "," |>.filterMap fun p =>
      match p.splitOn ":" with
      | [k, v] => some (dec k, dec v)
      | _      => none
  let charts (str : String) : List ChartSpec :=
    (pairs str).filterMap fun (k, r) => (Chart.Kind.parse k).map fun kind => { kind, range := r }
  match s.splitOn "/" with
  | [sel, cellsStr] => some { selected := dec sel, cells := pairs cellsStr }
  | [sel, cellsStr, ext, chartsStr] =>
    some { selected := dec sel, cells := pairs cellsStr, extent := dec ext, charts := charts chartsStr }
  | _ => none

/-- `key=value&…` form fields, percent-decoded. -/
def formField (body key : String) : Option String :=
  (body.splitOn "&").findSome? fun p =>
    let pre := key ++ "="
    if p.startsWith pre then some (LeanTea.Rpc.percentDecode (p.drop pre.length).toString) else none

def decodeMsg (s : String) : Option Msg :=
  let after (pre : String) : Option String :=
    if s.startsWith pre then some (s.drop pre.length).toString else none
  if let some r := after "select:" then some (.select r)
  else if let some body := after "range:" then
    match body.splitOn ":" with
    | [a, b] => some (.range a b)
    | _ => none
  else if let some d := after "move:" then (Dir.parse d).map (.move · false)
  else if let some d := after "grow:" then (Dir.parse d).map (.move · true)
  else if let some r := after "clear:" then some (.clear r)
  else if s == "clear" then some .clearSelection
  else if s == "autosum" then some .autoSum
  else if let some t := after "paste:" then some (.paste (LeanTea.Rpc.percentDecode t))
  else if let some k := after "chart:" then (Chart.Kind.parse k).map .addChart
  else if let some body := after "chart-kind:" then
    match body.splitOn ":" with
    | [i, k] => match i.toNat?, Chart.Kind.parse k with
      | some i, some k => some (.chartKind i k)
      | _, _ => none
    | _ => none
  else if let some i := after "chart-del:" then i.toNat?.map .removeChart
  else if let some body := after "set:" then
    match formField body "ref", formField body "formula" with
    | some r, some f => some (.setCell r f ((formField body "move").bind Dir.parse))
    | _, _ => none
  else none

def app : WebApp Model Msg :=
  { init := { selected := "A1", cells := [] }
    title := "Sheet"
    update, view, encodeModel, decodeModel, decodeMsg }

end Sheet
