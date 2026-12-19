module

public import LeanTea
public import Sheet.Formula

public section

/-! # Sheet.Chart — bar, line and pie charts as inline SVG.

A chart is a kind and a range. The range is read the way spreadsheet
users lay data out: when the first column holds text it gives the
category labels, and when the first row holds text it gives the series
names; every other column is a series of numbers (cells that are not
numbers count as 0). A pie uses the first series. -/

namespace Sheet.Chart

open LeanTea Sheet.Formula

inductive Kind where
  | bar | line | pie
  deriving BEq, Inhabited, Repr

def Kind.name : Kind → String
  | .bar => "bar" | .line => "line" | .pie => "pie"

def Kind.label : Kind → String
  | .bar => "Bar" | .line => "Line" | .pie => "Pie"

def Kind.parse : String → Option Kind
  | "bar" => some .bar | "line" => some .line | "pie" => some .pie | _ => none

/-- What a chart draws. -/
structure Data where
  labels : List String
  series : List (String × List Float)
  deriving Inhabited, Repr

private def isText : Value → Bool
  | .text _ => true
  | _ => false

private def isNum : Value → Bool
  | .num _ => true
  | _ => false

private def numOr0 : Value → Float
  | .num x => x
  | _ => 0

/-- Read the values of a range, given row by row. -/
def dataOf (grid : List (List Value)) : Data :=
  let nCols := (grid.head?.map List.length).getD 0
  let column (i : Nat) (rs : List (List Value)) : List Value := rs.map fun r => r.getD i .empty
  /- A label column: more than one column, and below the first row the
     first column holds text and no numbers. -/
  let body0 := grid.drop 1
  let labelCol := nCols >= 2 &&
    let c := column 0 (if body0.isEmpty then grid else body0)
    c.any isText && !c.any isNum
  let firstData := if labelCol then 1 else 0
  /- A header row: more than one row, and its data cells hold text and no numbers. -/
  let headerRow := grid.length >= 2 &&
    let h := (grid.head?.getD []).drop firstData
    h.any isText && !h.any isNum
  let body := if headerRow then grid.drop 1 else grid
  let labels := if labelCol then (column 0 body).map Value.toText
    else (List.range body.length).map fun i => toString (i + 1)
  let header := grid.head?.getD []
  let series := (List.range (nCols - firstData)).map fun j =>
    let i := j + firstData
    let name := if headerRow then (header.getD i .empty).toText else s!"Series {j + 1}"
    (name, (column i body).map numOr0)
  { labels, series }

/-! ## Drawing -/

def palette : List String :=
  ["#4285f4", "#ea4335", "#fbbc04", "#34a853", "#ff6d01", "#46bdc6", "#7b61ff", "#f06292"]

def color (i : Nat) : String := palette.getD (i % palette.length) "#4285f4"

/-- A coordinate with one decimal. -/
def fmt (x : Float) : String :=
  let r := (x * 10).round / 10
  let s := fmtNum r
  if s.startsWith "#" then "0" else s

private def W : Float := 480
private def H : Float := 280
private def padL : Float := 48
private def padR : Float := 16
private def padT : Float := 16
private def padB : Float := 56

/-- Round steps (1, 2, 5 × 10ⁿ) covering `lo..hi` with about five ticks. -/
def ticks (lo hi : Float) : List Float :=
  let span := if hi - lo <= 0 then 1 else hi - lo
  let raw := span / 5
  let mag := Float.pow 10 raw.log10.floor
  let step := if raw / mag <= 1 then mag else if raw / mag <= 2 then 2 * mag
    else if raw / mag <= 5 then 5 * mag else 10 * mag
  let start := (lo / step).floor * step
  let n := ((hi - start) / step).ceil.toUInt64.toNat
  (List.range (n + 1)).map fun i => start + i.toFloat * step

private def svgText (x y : Float) (anchor : String) (s : String) (cls := "ax") : Html :=
  textSvg [("x", fmt x), ("y", fmt y), ("text-anchor", anchor), ("class", cls)] [text s]

private def legend (names : List String) (y : Float) : List Html :=
  let w := W / (max 1 names.length).toFloat
  (names.zip (List.range names.length)).map fun (n, i) =>
    let x := padL + i.toFloat * w
    g_ [] [
      rectSvg [("x", fmt x), ("y", fmt (y - 9)), ("width", "10"), ("height", "10"),
               ("fill", color i)],
      svgText (x + 14) y "start" n "lg"
    ]

/-- Axes, gridlines and the plotting function for a value scale. -/
private def frame (d : Data) (draw : (Float → Float) → Float → Float → List Html) : Html :=
  let all := d.series.flatMap (·.2)
  let lo := min 0 (all.foldl min 0)
  let hi := max 0 (all.foldl max 0)
  let ts := ticks lo hi
  let lo := ts.head?.getD lo
  let hi := ts.getLast?.getD hi
  let hi := if hi == lo then lo + 1 else hi
  let plotW := W - padL - padR
  let plotH := H - padT - padB
  let y (v : Float) : Float := padT + plotH * (1 - (v - lo) / (hi - lo))
  let grid := ts.map fun t =>
    g_ [] [
      lineSvg [("x1", fmt padL), ("x2", fmt (W - padR)), ("y1", fmt (y t)), ("y2", fmt (y t)),
               ("class", if t == 0 then "zero" else "gl")],
      svgText (padL - 6) (y t + 4) "end" (fmtNum t)
    ]
  let n := d.labels.length
  let slot := plotW / (max 1 n).toFloat
  let labels := (d.labels.zip (List.range n)).map fun (l, i) =>
    svgText (padL + slot * (i.toFloat + 0.5)) (H - padB + 16) "middle"
      (if l.length > 10 then (l.take 9).toString ++ "…" else l)
  g_ [] (grid ++ draw y slot plotW ++ labels ++
    (if d.series.length > 1 then legend (d.series.map (·.1)) (H - 10) else []))

private def bars (d : Data) : Html :=
  frame d fun y slot _ =>
    let k := max 1 d.series.length
    let bw := slot * 0.8 / k.toFloat
    (d.series.zip (List.range k)).flatMap fun ((_, vs), s) =>
      (vs.zip (List.range vs.length)).map fun (v, i) =>
        let x := padL + slot * i.toFloat + slot * 0.1 + bw * s.toFloat
        let top := min (y v) (y 0)
        let h := (y v - y 0).abs
        rectSvg [("x", fmt x), ("y", fmt top), ("width", fmt (bw * 0.92)),
                 ("height", fmt h), ("fill", color s)]

private def lines (d : Data) : Html :=
  frame d fun y slot _ =>
    (d.series.zip (List.range d.series.length)).flatMap fun ((_, vs), s) =>
      let pts := (vs.zip (List.range vs.length)).map fun (v, i) =>
        (padL + slot * (i.toFloat + 0.5), y v)
      polylineSvg [("points", " ".intercalate (pts.map fun (a, b) => s!"{fmt a},{fmt b}")),
                   ("fill", "none"), ("stroke", color s), ("stroke-width", "2.5")] ::
      pts.map fun (a, b) =>
        circleSvg [("cx", fmt a), ("cy", fmt b), ("r", "3.5"), ("fill", color s)]

private def pie (d : Data) : Html :=
  let vs := (d.series.head?.map (·.2)).getD []
  let items := (d.labels.zip vs).zip (List.range vs.length) |>.filter (·.1.2 > 0)
  let total := items.foldl (fun t ((_, v), _) => t + v) 0
  if total <= 0 then svgText (W / 2) (H / 2) "middle" "No positive values to draw" "lg" else
  let cx := 150.0
  let cy := H / 2 - 4
  let r := 110.0
  let pi := 3.141592653589793
  let (_, wedges) := items.foldl (fun (a, acc) ((_, v), i) =>
    let a1 := a + 2 * pi * v / total
    let p (t : Float) : String := s!"{fmt (cx + r * t.sin)},{fmt (cy - r * t.cos)}"
    let large := if a1 - a > pi then "1" else "0"
    let shape :=
      if items.length == 1 then
        circleSvg [("cx", fmt cx), ("cy", fmt cy), ("r", fmt r), ("fill", color i)]
      else
        pathSvg [("d", s!"M{fmt cx},{fmt cy} L{p a} A{fmt r},{fmt r} 0 {large} 1 {p a1} Z"),
                 ("fill", color i), ("stroke", "#fff"), ("stroke-width", "1.5")]
    (a1, acc ++ [shape])) (0.0, [])
  let keys := items.zip (List.range items.length) |>.map fun (((l, v), i), row) =>
    let y := 30 + row.toFloat * 20
    g_ [] [
      rectSvg [("x", "290"), ("y", fmt (y - 10)), ("width", "12"), ("height", "12"),
               ("fill", color i)],
      svgText 308 y "start" s!"{l} · {fmtNum (roundTo (100 * v / total) 1)}%" "lg"
    ]
  g_ [] (wedges ++ keys)

/-- The SVG of a chart. -/
def render (kind : Kind) (d : Data) : Html :=
  let body := match kind with
    | .bar => bars d
    | .line => lines d
    | .pie => pie d
  svg_ [("viewBox", s!"0 0 {fmt W} {fmt H}"), ("class", "chart-svg"), ("role", "img")] [body]

end Sheet.Chart
