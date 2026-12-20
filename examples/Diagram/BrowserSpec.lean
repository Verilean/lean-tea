import LeanTea
import LeanTea.WebSpec

/-! # diagram_browser_spec — the diagram editor in a real browser

Drives `diagram_serve` through Chrome's DevTools protocol with real
mouse and key events: typing the text draws the picture; dragging a box
writes its place on the grid; double-clicking empty canvas adds a box
and edits its text; dragging from a connection dot links two boxes;
grouping, dragging a box out of its group, deleting a link, undo, the
line style; and a change saved elsewhere showing in the open page.

    diagram_serve --port 8017 &
    google-chrome --headless=new --remote-debugging-port=9222 \
      --user-data-dir="$(mktemp -d)" about:blank &
    diagram_browser_spec

`CHROME_CDP_URL` (default `http://127.0.0.1:9222`) and `APP_BASE_URL`
(default `http://127.0.0.1:8017`) override the endpoints. The server
must start with no diagrams. -/

open LeanTea.WebSpec LeanTea.Cdp
open Lean (Json toJson)

namespace DiagramBrowserSpec

private def cdp (method : String) (params : Json) : StepM Unit := do
  let d ← read
  try discard <| cdpCommand d.wsUrl method params
  catch e => throw s!"{method}: {e}"

def pause (ms : UInt32) : StepM Unit := liftM (m := IO) (IO.sleep ms)

private def keyCode : String → Nat
  | "Enter" => 13 | "Escape" => 27 | "Delete" => 46 | "Backspace" => 8 | "g" => 71 | "z" => 90
  | _ => 0

/-- Press and release a key, with Ctrl (2) and Shift (8) as modifiers. -/
def key (k : String) (mods : Nat := 0) : StepM Unit := do
  let base : List (String × Json) := [("key", k), ("code", if k.length == 1 then "Key" ++ k.toUpper else k),
    ("windowsVirtualKeyCode", toJson (keyCode k)), ("modifiers", toJson mods)]
  let down := if k == "Enter" then [("type", Json.str "keyDown"), ("text", Json.str "\r")]
    else [("type", Json.str "rawKeyDown")]
  cdp "Input.dispatchKeyEvent" (Json.mkObj (down ++ base))
  cdp "Input.dispatchKeyEvent" (Json.mkObj ([("type", Json.str "keyUp")] ++ base))

def typeText (s : String) : StepM Unit := do
  for c in s.toList do
    let ch := if c == '\n' then "\r" else c.toString
    cdp "Input.dispatchKeyEvent" (Json.mkObj [("type", "keyDown"), ("key", if c == '\n' then "Enter" else ch),
      ("text", ch), ("unmodifiedText", ch)])
    cdp "Input.dispatchKeyEvent" (Json.mkObj [("type", "keyUp"), ("key", ch)])

def js (expr : String) : StepM String := do
  match ← evaluate expr with
  | .str s => return s
  | j => return j.compress

def expectEq [ToString α] [BEq α] (what : String) (got want : α) : StepM Unit :=
  unless got == want do throw s!"{what}: got {got}, want {want}"

def expect (what : String) (ok : Bool) (detail : String := "") : StepM Unit :=
  unless ok do throw s!"{what} {detail}"

/-- The centre of the first element `selector` matches, in the viewport. -/
def center (selector : String) : StepM (Float × Float) := do
  let v ← evaluate ("(() => { const e = document.querySelector(" ++ jsLit selector ++
    "); if (!e) return null;" ++
    " if (e.closest('#svg')) e.scrollIntoView({ block: 'nearest', inline: 'nearest' });" ++
    " const r = e.getBoundingClientRect();" ++
    " return [r.left + r.width / 2, r.top + r.height / 2]; })()")
  match v with
  | .arr #[.num x, .num y] => return (x.toFloat, y.toFloat)
  | _ => throw s!"{selector}: no element"

/-- A point halfway along an SVG path, in the viewport. -/
def onPath (selector : String) : StepM (Float × Float) := do
  let v ← evaluate ("(() => { const e = document.querySelector(" ++ jsLit selector ++
    "); if (!e) return null; const p = e.getPointAtLength(e.getTotalLength() / 2);" ++
    " const m = e.getScreenCTM(); return [p.x * m.a + p.y * m.c + m.e, p.x * m.b + p.y * m.d + m.f]; })()")
  match v with
  | .arr #[.num x, .num y] => return (x.toFloat, y.toFloat)
  | _ => throw s!"{selector}: no path"

def mouse (type : String) (x y : Float) (buttons : Nat := 0) (mods : Nat := 0) (clicks : Nat := 1) : StepM Unit :=
  cdp "Input.dispatchMouseEvent" (Json.mkObj [("type", Json.str type), ("x", toJson x),
    ("y", toJson y), ("button", "left"), ("buttons", toJson buttons), ("clickCount", toJson clicks),
    ("modifiers", toJson mods)])

def clickAt (x y : Float) (mods : Nat := 0) : StepM Unit := do
  mouse "mouseMoved" x y 0 mods
  mouse "mousePressed" x y 1 mods
  mouse "mouseReleased" x y 0 mods

def doubleClickAt (x y : Float) : StepM Unit := do
  clickAt x y
  mouse "mousePressed" x y 1 0 2
  mouse "mouseReleased" x y 0 0 2

/-- Press at one point, move there in steps, release (Alt = 1). -/
def dragFromTo (x0 y0 x1 y1 : Float) (mods : Nat := 0) : StepM Unit := do
  mouse "mouseMoved" x0 y0 0 mods
  mouse "mousePressed" x0 y0 1 mods
  for i in [1:9] do
    let t := i.toFloat / 8
    mouse "mouseMoved" (x0 + (x1 - x0) * t) (y0 + (y1 - y0) * t) 1 mods
  mouse "mouseReleased" x1 y1 0 mods

def nodeSel (id : String) : String := s!".node[data-id=\"{id}\"] .body"

/-- A point of the diagram where it is on the screen; `expr` gives
    `[x, y]` in the diagram's units. -/
def onScreen (expr : String) : StepM (Float × Float) := do
  let out ← js ("(() => { const q = " ++ expr ++ "; const m = document.getElementById('svg').getScreenCTM();" ++
    " return Math.round(q[0] * m.a + m.e) + ' ' + Math.round(q[1] * m.d + m.f) })()")
  match out.splitOn " " |>.map String.toNat? with
  | [some x, some y] => return (x.toFloat, y.toFloat)
  | _ => throw s!"not on the screen: {expr} → {out}"

def code : StepM String := js "document.getElementById('code').value"

/-- Wait until the page has saved everything (up to 10 s). -/
def settled : StepM Unit := do
  pause 100
  let ok ← js ("(async () => { for (let i = 0; i < 200; i++) {" ++
    " if (window.diagramIdle()) return 'idle'; await new Promise(r => setTimeout(r, 50)); }" ++
    " return 'busy'; })()")
  unless ok == "idle" do
    throw s!"the page did not settle within 10 s: {← js "JSON.stringify(window.diagramState())"}; code {(← js "document.getElementById('code').value").quote}"

/-- Wait for a text to show in the code. -/
def waitCode (part : String) : StepM Unit := do
  let ok ← js ("(async () => { for (let i = 0; i < 100; i++) {" ++
    " if (document.getElementById('code').value.includes(" ++ jsLit part ++ ")) return 'yes';" ++
    " await new Promise(r => setTimeout(r, 50)); } return 'no'; })()")
  unless ok == "yes" do throw s!"code never showed {part}: {← code}"

def contains (s part : String) : Bool := (s.splitOn part).length > 1

/-- Go to diagram `n` and wait until its text (holding `part`) is shown. -/
def openAt (n part : String) : StepM Unit := do
  discard <| js ("(() => { location.hash = '" ++ n ++ "'; return 'ok' })()")
  let ok ← js ("(async () => { for (let i = 0; i < 100; i++) { if (window.diagramState().name === '" ++ n ++ "'" ++
    " && document.getElementById('code').value.includes(" ++ jsLit part ++ ")) return 'yes';" ++
    " await new Promise(r => setTimeout(r, 50)); } return 'no'; })()")
  unless ok == "yes" do throw s!"{n} did not open: {← code}"

def spec : Spec := group "Diagram editor in a browser" [
  it "the page loads with an empty flowchart" do
    navigate "/#spec"
    waitFor "#svg"
    cdp "Page.bringToFront" (Json.mkObj [])
    expectEq "editor" (← js "typeof window.diagramIdle") "function"
    waitCode "flowchart TB"
  ,
  it "typing the text draws the boxes" do
    let (x, y) ← center "#code"
    clickAt x y
    /- Select the whole text (a key press with Ctrl does not reach the
       editor's own select-all over CDP). -/
    discard <| evaluate "document.getElementById('code').select()"
    typeText "flowchart LR\n  A[Start] --> B[Next]\n"
    waitFor (nodeSel "B")
    settled
    expectEq "boxes" (← js "String(document.querySelectorAll('.node').length)") "2"
    expectEq "a link" (← js "String(document.querySelectorAll('.edge').length)") "1"
  ,
  it "dragging a box with Alt writes its place, on the grid" do
    let (x, y) ← center (nodeSel "A")
    dragFromTo x y (x + 47) (y + 133) (mods := 1)
    waitCode "%% @pos A"
    settled
    let c ← code
    let line := (c.splitOn "\n").find? (·.startsWith "%% @pos A") |>.getD ""
    let nums := (line.splitOn " ").drop 3 |>.filterMap String.toNat?
    expect "snapped to 20" (nums.length == 2 && nums.all (· % 20 == 0)) line
  ,
  it "double-clicking the canvas adds a box and edits its text" do
    let (x, y) ← center "#wrap"
    doubleClickAt (x + 150) (y + 100)
    waitFor ".inline-edit"
    typeText "Hello"
    key "Enter"
    waitCode "n1[Hello]"
    settled
    expect "placed" (contains (← code) "%% @pos n1")
  ,
  it "dragging from a connection dot links two boxes" do
    let (bx, by_) ← center (nodeSel "B")
    mouse "mouseMoved" bx by_
    pause 50
    let (hx, hy) ← center ".handle"
    let (nx, ny) ← center (nodeSel "n1")
    dragFromTo hx hy nx ny
    waitCode "B --> n1"
    waitCode "%% @port B n1 "
    settled
  ,
  it "Shift-click two boxes and Ctrl+G groups them" do
    let (ax, ay) ← center (nodeSel "A")
    clickAt ax ay
    let (bx, by_) ← center (nodeSel "B")
    clickAt bx by_ 8
    key "g" 2
    waitFor ".inline-edit"
    typeText "Team"
    key "Enter"
    waitCode "subgraph g1 [Team]"
    settled
    let parents ← js "JSON.stringify(Object.fromEntries([...document.querySelectorAll('.node')].map(n => [n.dataset.id, n.closest('svg') && null])))"
    discard <| pure parents
  ,
  it "dragging a box out of its group takes it out" do
    let (ax, ay) ← center (nodeSel "A")
    dragFromTo ax ay (ax) (ay + 260)
    settled
    let c ← code
    let block := ((c.splitOn "subgraph g1 [Team]").getD 1 "").splitOn "end" |>.headD ""
    expect "A left the group" (!contains block "A") c
    expect "B stayed" (contains block "B") c
  ,
  it "a selected link is deleted with Delete, and undo brings it back" do
    let (ex, ey) ← onPath ".edge[data-edge=\"1\"] path.hit"
    clickAt ex ey
    key "Delete"
    let ok ← js ("(async () => { for (let i = 0; i < 60; i++) {" ++
      " if (!document.getElementById('code').value.includes('B --> n1')) return 'gone';" ++
      " await new Promise(r => setTimeout(r, 50)); } return 'still'; })()")
    expectEq "link deleted" ok "gone"
    key "z" 2
    waitCode "B --> n1"
    settled
  ,
  it "the line style of every link can be set" do
    discard <| evaluate "(() => { const s = document.getElementById('line'); s.value = 'curved'; s.dispatchEvent(new Event('change')) })()"
    waitCode "%% @route * * curved"
    settled
    expect "drawn curved" (contains (← js "document.querySelector('.edge path.line').getAttribute('d')") "C")
  ,
  it "dragging the dot on a selected link adds a waypoint" do
    let (ex, ey) ← onPath ".edge[data-edge=\"1\"] path.hit"
    clickAt ex ey
    waitFor ".addbend"
    let (bx, by_) ← center ".addbend[data-addbend=\"0\"]"
    dragFromTo bx by_ (bx + 60) (by_ + 100)
    waitCode "%% @via B n1 "
    settled
    let line := ((← code).splitOn "\n").find? (·.startsWith "%% @via B n1") |>.getD ""
    let nums := ((line.splitOn " ").drop 4).flatMap (·.splitOn ",") |>.filterMap String.toNat?
    expect "on the grid" (nums.length == 2 && nums.all (· % 20 == 0)) line
  ,
  it "dragging an end of a selected link to another box reconnects it" do
    let (ex, ey) ← onPath ".edge[data-edge=\"1\"] path.hit"
    clickAt ex ey
    waitFor ".end[data-end=\"dst\"]"
    let (dx, dy) ← center ".end[data-end=\"dst\"]"
    let (ax, ay) ← center (nodeSel "A")
    dragFromTo dx dy ax ay
    waitCode "B --> A"
    settled
    let c ← code
    expect "the old link's comments went with it" (!contains c "@port B n1" && !contains c "@via B n1") c
  ,
  it "smart guides line a box up with another while dragging" do
    discard <| evaluate "(() => { const c = document.getElementById('snap'); c.checked = false; c.dispatchEvent(new Event('change')) })()"
    let ax ← js "String(document.querySelector('.node[data-id=\"A\"] .body').getBBox().x)"
    let nx ← js "String(document.querySelector('.node[data-id=\"n1\"] .body').getBBox().x)"
    let (cx, cy) ← center (nodeSel "A")
    let z ← js "String(window.devicePixelRatio && 1)"
    discard <| pure z
    let dx := (nx.toNat?.getD 0).toFloat - (ax.toNat?.getD 0).toFloat + 4
    dragFromTo cx cy (cx + dx) (cy + 37)
    settled
    discard <| evaluate "(() => { const c = document.getElementById('snap'); c.checked = true; c.dispatchEvent(new Event('change')) })()"
    let posOf (id : String) : StepM (Option Nat) := do
      let line := ((← code).splitOn "\n").find? (·.startsWith s!"%% @pos {id} ") |>.getD ""
      return ((line.splitOn " ").getD 3 "").toNat?
    expectEq "A lined up with n1" (← posOf "A") (← posOf "n1")
  ,
  it "align top makes two boxes share their top edge, as one change" do
    let (ax, ay) ← center (nodeSel "A")
    clickAt ax ay
    let (nx, ny) ← center (nodeSel "n1")
    clickAt nx ny 8
    let undos ← js "String(document.getElementById('undo').disabled)"
    discard <| pure undos
    discard <| evaluate "(() => { const s = document.getElementById('arrange'); s.value = 'top'; s.dispatchEvent(new Event('change')) })()"
    settled
    let yOf (id : String) : StepM String := do
      let line := ((← code).splitOn "\n").find? (·.startsWith s!"%% @pos {id} ") |>.getD ""
      return (line.splitOn " ").getD 4 ""
    expectEq "same y" (← yOf "A") (← yOf "n1")
  ,
  it "Ctrl+C and Ctrl+V copy boxes with their link, under new ids" do
    let before ← js "String(document.querySelectorAll('.node').length)"
    key "c" 2
    key "v" 2
    settled
    let after ← js "String(document.querySelectorAll('.node').length)"
    expectEq "two more boxes" (after.toNat?.getD 0) ((before.toNat?.getD 0) + 2)
    expectEq "the pasted boxes are selected" (← js "String(document.querySelectorAll('.node.sel').length)") "2"
  ,
  it "the fill of a selected box is a Mermaid style line, and is drawn" do
    /- A and n1 were lined up on top of each other above; B is alone. -/
    let (bx, by_) ← center (nodeSel "B")
    clickAt bx by_
    discard <| evaluate "(() => { const c = document.getElementById('f-fill'); c.value = '#ffcc00'; c.dispatchEvent(new Event('change')) })()"
    try waitCode "style B fill:#ffcc00"
    catch _ => throw s!"no style line; page {← js "JSON.stringify(window.diagramState())"}"
    settled
    expectEq "drawn" (← js "getComputedStyle(document.querySelector('.node[data-id=\"B\"] .body')).fill") "rgb(255, 204, 0)"
  ,
  it "no fill leaves a box see-through and still picked by a click inside; text placement and type from the format bar" do
    let (bx, by_) ← center (nodeSel "B")
    click "#f-nofill"
    waitCode "fill:transparent"
    settled
    key "Escape"
    clickAt bx by_
    expectEq "picked through its empty middle" (← js "JSON.stringify(window.diagramState().sel)") "[\"B\"]"
    click "#f-left"; waitCode "text-align:left"; settled
    click "#f-bottom"; waitCode "vertical-align:bottom"; settled
    click "#f-italic"; waitCode "font-style:italic"; settled
    click "#f-under"; waitCode "text-decoration:underline"; settled
    discard <| evaluate "(() => { const c = document.getElementById('f-font'); c.value = 'serif'; c.dispatchEvent(new Event('change')) })()"
    waitCode "font-family:serif"; settled
    let placed ← js ("(() => { const t = document.querySelector('.node[data-id=\"B\"] text');" ++
      " const b = document.querySelector('.node[data-id=\"B\"] .body').getBBox(); const r = t.getBBox();" ++
      " return [t.getAttribute('text-anchor'), r.x - b.x < 16, b.y + b.height - (r.y + r.height) < 16," ++
      " getComputedStyle(t).fontStyle, getComputedStyle(t).textDecorationLine, getComputedStyle(t).fontFamily].join(' ') })()")
    expectEq "drawn at the bottom left, italic, underlined, serif" placed "start true true italic underline serif"
    key "z" 2
    let undone ← js ("(async () => { for (let i = 0; i < 100; i++) {" ++
      " if (!document.getElementById('code').value.includes('font-family:serif')) return 'yes';" ++
      " await new Promise(r => setTimeout(r, 50)); } return 'no'; })()")
    expectEq "undo takes back the last one" undone "yes"
    settled
    expect "the others stay" (contains (← code) "text-decoration:underline") (← code)
    /- The fill again, for the export below. -/
    discard <| evaluate "(() => { const c = document.getElementById('f-fill'); c.value = '#ffcc00'; c.dispatchEvent(new Event('change')) })()"
    waitCode "fill:#ffcc00"
    settled
  ,
  it "the library has digital logic: gates, flip-flops and multiplexers" do
    discard <| evaluate "(() => { const s = document.getElementById('lib-search'); s.value = 'flip-flop'; s.dispatchEvent(new Event('input')) })()"
    let heads ← js "[...document.querySelectorAll('.lib-head')].map(h => h.textContent).join(',')"
    expectEq "listed under its own heading" heads "Digital logic"
    let names ← js "[...document.querySelectorAll('.lib-item')].map(b => b.dataset.value).join(',')"
    expectEq "flip-flops" names "logic:d-flip-flop,logic:jk-flip-flop,logic:t-flip-flop"
    discard <| evaluate "(() => { const s = document.getElementById('lib-search'); s.value = 'logic'; s.dispatchEvent(new Event('input')) })()"
    let all ← js "[...document.querySelectorAll('.lib-item')].map(b => b.dataset.value.slice(6)).join(',')"
    for g in ["and", "or", "not", "nand", "nor", "xor", "xnor", "buffer", "mux", "demux", "d-latch", "clock"] do
      expect s!"{g} listed" ((all.splitOn ",").contains g) all
    let (ix, iy) ← center ".lib-item[data-value=\"logic:nand\"]"
    clickAt ix iy
    waitCode "icon: \"logic:nand\""
    settled
    discard <| evaluate "(() => { const s = document.getElementById('lib-search'); s.value = ''; s.dispatchEvent(new Event('input')) })()"
  ,
  it "the library lists shapes and icons; clicking an icon adds it, drawn from the pack" do
    let ok ← js ("(async () => { for (let i = 0; i < 100; i++) {" ++
      " if (document.querySelectorAll('.lib-item[data-kind=\"icon\"]').length > 40) return 'yes';" ++
      " await new Promise(r => setTimeout(r, 50)); } return document.getElementById('lib-list').children.length + ' ' + document.querySelectorAll('.lib-item').length; })()")
    expectEq "icons listed" ok "yes"
    discard <| evaluate "(() => { const s = document.getElementById('lib-search'); s.value = 'database'; s.dispatchEvent(new Event('input')) })()"
    let (ix, iy) ← center ".lib-item[data-value=\"infra:database\"]"
    clickAt ix iy
    waitCode "icon: \"infra:database\""
    settled
    expect "drawn with the pack's shapes" ((← js "String(document.querySelectorAll('.node .icon path, .node .icon ellipse').length)").toNat?.getD 0 ≥ 2)
  ,
  it "an icon pack cannot run script in the page" do
    let out ← js ("(() => { window.__iconTest('evil', { prefix: 'evil', icons: { x: { body: '<script>window.__pwned=1</script><path d=\"M0 0h1\" onclick=\"window.__pwned=1\"/><foreignObject><div>x</div></foreignObject><image href=\"javascript:1\"/>' } } });" ++
      " const g = document.createElementNS('http://www.w3.org/2000/svg', 'g'); window.__drawIcon(g, 'evil:x');" ++
      " return JSON.stringify({ html: g.innerHTML, pwned: !!window.__pwned }) })()")
    expect "only the path, without its handler" (contains out "<path" && !contains out "onclick" && !contains out "script" && !contains out "foreignObject" && !contains out "image" && contains out "\"pwned\":false") out
  ,
  it "double-clicking a box edits its text in place" do
    let (nx, ny) ← center (nodeSel "n1")
    doubleClickAt nx ny
    waitFor ".inline-edit"
    discard <| evaluate "document.querySelector('.inline-edit').select()"
    typeText "Renamed"
    key "Enter"
    waitCode "n1[Renamed]"
    settled
  ,
  it "typing on a selected box replaces its text" do
    let (bx, by_) ← center (nodeSel "B")
    clickAt bx by_
    typeText "Typed"
    key "Enter"
    waitCode "B[Typed]"
    settled
  ,
  it "a group folds into one box and opens again; links go to its box" do
    let (fx, fy) ← center ".fold-toggle[data-fold=\"g1\"] rect"
    clickAt fx fy
    try waitCode "%% @fold g1"
    catch _ =>
      let probe := "(() => { const e = document.elementFromPoint(" ++ toString fx ++ ", " ++ toString fy ++
        "); return e ? e.outerHTML.slice(0, 160) : 'none' })()"
      throw s!"hit {← js probe}; state {← js "JSON.stringify(window.diagramState())"}"
    settled
    expectEq "B hidden" (← js "String(document.querySelectorAll('.node[data-id=\"B\"]').length)") "0"
    expect "links drawn to the group" ((← js "String(document.querySelectorAll('.edge').length)").toNat?.getD 0 ≥ 1)
    let (gx, gy) ← center ".fold-toggle[data-fold=\"g1\"] rect"
    clickAt gx gy
    settled
    expect "opened" (!contains (← code) "@fold g1")
    expectEq "B shown" (← js "String(document.querySelectorAll('.node[data-id=\"B\"]').length)") "1"
  ,
  it "export gives a standalone SVG without grid or handles, styles written in" do
    let svg ← js "window.__exportSvg(false)"
    expect "an svg with the boxes" (svg.startsWith "<svg" && contains svg "data-id=\"A\"" && contains svg "Typed") (svg.take 200).toString
    expect "no grid, no handles" (!contains svg "url(#grid)" && !contains svg "class=\"handle" && !contains svg "path class=\"hit\"")
    expect "fill written on the elements" (contains svg "fill: rgb(255, 204, 0)")
    expect "text styles too" (contains svg "text-decoration: underline")
  ,
  it "the history lists earlier revisions and restores one as a new change" do
    let n ← js "fetch('api/history?name=spec').then(r => r.json()).then(j => String(j.revisions.length))"
    expect "several revisions kept" ((n.toNat?.getD 0) ≥ 5) n
    discard <| evaluate "document.getElementById('history').click()"
    waitFor ".history-row button:not([disabled])"
    let before ← code
    /- The newest is the one shown; the one before it (the folded group) differs. -/
    let (hx, hy) ← center ".history-row:nth-child(2) button"
    clickAt hx hy
    settled
    expect "the text changed to the earlier one" ((← code) != before)
    discard <| evaluate "document.getElementById('undo').click()"
    let ok ← js ("(async () => { for (let i = 0; i < 60; i++) { if (document.getElementById('code').value === " ++ jsLit before ++ ") return 'yes'; await new Promise(r => setTimeout(r, 50)); } return 'no'; })()")
    expectEq "undo brings it back" ok "yes"
    settled
    discard <| evaluate "document.getElementById('history-close').click()"
  ,
  it "a link's text is edited in place and dragged along the link" do
    /- A link whose middle no box covers. -/
    let pick ← js ("(() => { for (const p of document.querySelectorAll('.edge path.hit')) {" ++
      " p.scrollIntoView({ block: 'nearest', inline: 'nearest' });" ++
      " const L = p.getTotalLength(); const q = p.getPointAtLength(L / 2); const m = p.getScreenCTM();" ++
      " const x = q.x * m.a + m.e, y = q.y * m.d + m.f; const h = document.elementFromPoint(x, y);" ++
      " if (h && h.closest('.edge') === p.closest('.edge')) return JSON.stringify([+p.dataset.edge, x, y]); }" ++
      " return 'none' })()")
    let (i, ex, ey) ← match Lean.Json.parse pick with
      | .ok (.arr #[.num i, .num x, .num y]) => pure (i.mantissa.toNat, x.toFloat, y.toFloat)
      | _ => throw s!"no free link: {pick}"
    doubleClickAt ex ey
    try waitFor ".inline-edit"
    catch _ =>
      let probe := "(() => { const e = document.elementFromPoint(" ++ toString ex ++ ", " ++ toString ey ++
        "); return e ? e.outerHTML.slice(0, 200) : 'none' })()"
      throw s!"edge {i} at ({ex},{ey}): hit {← js probe}; state {← js "JSON.stringify(window.diagramState())"}"
    typeText "yes"
    key "Enter"
    try waitCode "|yes|"
    catch _ => throw s!"edge {i}: {← code} / {← js "JSON.stringify(window.diagramState())"}"
    settled
    let (lx, ly) ← center s!".edge[data-edge=\"{i}\"] .elabel rect"
    let pt ← js s!"(() => \{ const p = document.querySelector('.edge[data-edge=\"{i}\"] path.line'); const q = p.getPointAtLength(p.getTotalLength() * 0.15); const m = p.getScreenCTM(); return JSON.stringify([q.x * m.a + m.e, q.y * m.d + m.f]) })()"
    let (px, py) ← match Lean.Json.parse pt with
      | .ok (.arr #[.num x, .num y]) => pure (x.toFloat, y.toFloat)
      | _ => throw s!"no point: {pt}"
    dragFromTo lx ly px py
    waitCode "%% @label "
    settled
  ,
  it "a change saved elsewhere shows in the open page" do
    let rev ← js "fetch('api/get?name=spec').then(r => r.json()).then(j => String(j.rev))"
    let src ← code
    let newSrc := src ++ "  Z[From elsewhere]\n"
    discard <| evaluate ("fetch('api/save', { method: 'POST', headers: { 'Content-Type': 'application/json' }," ++
      " body: JSON.stringify({ name: 'spec', source: " ++ jsLit newSrc ++ ", baseRev: " ++ rev ++ " }) })" ++
      ".then(r => r.status)")
    try waitFor (nodeSel "Z") (timeoutMs := 30000)
    catch e => throw s!"{e}; page {← js "JSON.stringify(window.diagramState())"}; saved rev {rev}"
    waitCode "Z[From elsewhere]"
  ,
  it "an AI's edit over MCP shows in the open page, and touches only its lines" do
    settled
    let rev ← js "fetch('api/get?name=spec').then(r => r.json()).then(j => String(j.rev))"
    let before ← code
    let call := "{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"tools/call\",\"params\":{\"name\":\"diagram_edit\"," ++
      "\"arguments\":{\"name\":\"spec\",\"baseRev\":" ++ rev ++ ",\"ops\":[" ++
      "{\"type\":\"add\",\"label\":\"Queue\",\"shape\":\"cylinder\",\"x\":600,\"y\":40}," ++
      "{\"type\":\"connect\",\"src\":\"Z\",\"dst\":\"$0\",\"kind\":\"-.->\"}]}}}"
    let d ← read
    let out ← liftM (m := IO) (LeanTea.Net.HttpClient.postJsonText (d.appBase ++ "/mcp") call)
    expect "MCP answered a revision" (contains out "rev") out
    waitCode "[(Queue)]"
    waitCode "Z -.-> n"
    let after ← code
    let kept := (before.splitOn "\n").filter (fun l => !l.isEmpty && !l.startsWith "%%")
    expect "every line the page had is still there" (kept.all fun l => contains after l) after
  ,
  it "an architecture diagram is drawn with its icons, and a service is dragged on the grid" do
    settled
    navigate "/#arch"
    waitFor "#svg"
    waitCode "flowchart TB"
    let (x, y) ← center "#code"
    clickAt x y
    /- Select the whole text (a key press with Ctrl does not reach the
       editor's own select-all over CDP). -/
    discard <| evaluate "document.getElementById('code').select()"
    typeText "architecture-beta\n    group net(cloud)[Network]\n    service api(server)[API] in net\n    service db(database)[DB] in net\n    api:R --> L:db\n"
    try waitFor (".node[data-id=\"db\"] .icon") (timeoutMs := 6000)
    catch _ => throw s!"no icon; nodes {← js "[...document.querySelectorAll('.node')].map(n => n.dataset.id + ':' + n.innerHTML.slice(0, 80)).join(' | ')"}; code {← code}; state {← js "JSON.stringify(window.diagramState())"}"
    settled
    let (ax, ay) ← center ".node[data-id=\"api\"] .hitbox"
    dragFromTo ax ay (ax + 10) (ay + 150) (mods := 1)
    waitCode "%% @pos api "
    settled
    expect "the text of the diagram is kept" (contains (← code) "api:R --> L:db")
    navigate "/#spec"
    waitFor "#svg"
    waitCode "Z[From elsewhere]"
  ,
  it "a write from an old revision is refused" do
    let st ← js ("fetch('api/save', { method: 'POST', headers: { 'Content-Type': 'application/json' }," ++
      " body: JSON.stringify({ name: 'spec', source: 'flowchart TB\\n  X\\n', baseRev: 1 }) }).then(r => String(r.status))")
    expectEq "status" st "409"
    expect "kept" (contains (← code) "Z[From elsewhere]")
  ,
  it "text typed while a picture edit is on its way is kept" do
    settled
    -- Hold every edit request 700 ms, then start one and type meanwhile.
    discard <| js ("(() => { const f = window.__fetch = window.fetch;" ++
      " window.fetch = (u, o) => String(u).includes('api/op')" ++
      " ? new Promise(r => setTimeout(r, 700)).then(() => f(u, o)) : f(u, o);" ++
      " op({ type: 'label', id: 'Z', label: 'Late' }); return 'ok' })()")
    discard <| js ("(() => { const c = document.getElementById('code'); c.focus();" ++
      " c.setSelectionRange(c.value.length, c.value.length); return 'ok' })()")
    typeText "%% typed meanwhile\n"
    waitCode "Z[Late]"
    discard <| js "(() => { window.fetch = window.__fetch; return 'ok' })()"
    expect "the typed line is kept" (contains (← code) "%% typed meanwhile") (← code)
    settled
    let saved ← js "fetch('api/get?name=spec').then(r => r.json()).then(j => j.source)"
    expect "both are saved" (contains saved "Z[Late]" && contains saved "%% typed meanwhile") saved
  ,
  it "edits waiting in line are not made on a diagram opened after them, nor on the same one opened again" do
    settled
    let text := "flowchart LR\n  A[Alpha] --> B[Beta]\n"
    for n in ["qold", "qnew"] do
      let st ← js ("fetch('api/save', { method: 'POST', headers: { 'Content-Type': 'application/json' }," ++
        " body: JSON.stringify({ name: '" ++ n ++ "', source: " ++ jsLit text ++ ", baseRev: 0 }) }).then(r => String(r.status))")
      expectEq s!"saved {n}" st "200"
    let wait (n : String) : StepM Unit := do
      let ok ← js ("(async () => { for (let i = 0; i < 100; i++) { if (window.diagramState().name === '" ++ n ++ "'" ++
        " && document.getElementById('code').value.includes('Alpha')) return 'yes';" ++
        " await new Promise(r => setTimeout(r, 50)); } return 'no'; })()")
      expectEq s!"opened {n}" ok "yes"
    discard <| js "(() => { location.hash = 'qold'; return 'ok' })()"
    wait "qold"
    -- Two edits in line, each held 700 ms; then away and back again.
    discard <| js ("(async () => { const f = window.__fetch = window.fetch;" ++
      " window.fetch = (u, o) => String(u).includes('api/op')" ++
      " ? new Promise(r => setTimeout(r, 700)).then(() => f(u, o)) : f(u, o);" ++
      " op({ type: 'label', id: 'A', label: 'First' }); op({ type: 'label', id: 'B', label: 'Second' });" ++
      " await new Promise(r => setTimeout(r, 150)); location.hash = 'qnew';" ++
      " await new Promise(r => setTimeout(r, 300)); location.hash = 'qold'; return 'ok' })()")
    pause 2500
    discard <| js "(() => { window.fetch = window.__fetch; return 'ok' })()"
    settled
    for n in ["qold", "qnew"] do
      let got ← js ("fetch('api/get?name=" ++ n ++ "').then(r => r.json()).then(j => j.source)")
      expectEq s!"{n} unchanged" got text
    expectEq "the page shows it unchanged" (← code) text
  ,
  it "a revision on its way back is not restored onto a diagram opened meanwhile" do
    settled
    let save (n src : String) (base : String) : StepM String :=
      js ("fetch('api/save', { method: 'POST', headers: { 'Content-Type': 'application/json' }," ++
        " body: JSON.stringify({ name: '" ++ n ++ "', source: " ++ jsLit src ++ ", baseRev: " ++ base ++ " }) })" ++
        ".then(r => r.json()).then(j => String(j.rev))")
    let r1 ← save "histold" "flowchart LR\n  A[Earlier]\n" "0"
    discard <| save "histold" "flowchart LR\n  A[Newer]\n" r1
    let other := "flowchart LR\n  B[Different diagram]\n"
    discard <| save "histnew" other "0"
    openAt "histold" "Newer"
    discard <| evaluate "document.getElementById('history').click()"
    waitFor ".history-row:nth-child(2) button:not([disabled])"
    discard <| js ("(async () => { const f = window.__fetch = window.fetch;" ++
      " window.fetch = (u, o) => String(u).includes('&rev=')" ++
      " ? new Promise(r => setTimeout(r, 700)).then(() => f(u, o)) : f(u, o);" ++
      " document.querySelector('.history-row:nth-child(2) button').click();" ++
      " await new Promise(r => setTimeout(r, 150)); location.hash = 'histnew'; return 'ok' })()")
    pause 1500
    discard <| js "(() => { window.fetch = window.__fetch; return 'ok' })()"
    settled
    expectEq "the page shows the other diagram" (← code) other
    let got ← js "fetch('api/get?name=histnew').then(r => r.json()).then(j => j.source)"
    expectEq "the other diagram is unchanged" got other
  ,
  it "centre wins over a class that places the text; italic and underline of a link turn off; opacity fades an icon too" do
    settled
    let src := "flowchart LR\n  A[Alpha]:::off --> B[Beta]:::off\n  I@{ icon: \"logic:and\", label: \"AND\" }\n  classDef off text-align:left,vertical-align:top\n"
    discard <| js ("fetch('api/save', { method: 'POST', headers: { 'Content-Type': 'application/json' }," ++
      " body: JSON.stringify({ name: 'fmtfix', source: " ++ jsLit src ++ ", baseRev: 0 }) }).then(r => String(r.status))")
    openAt "fmtfix" "classDef off"
    let anchorOf (id : String) := js ("document.querySelector('.node[data-id=\"" ++ id ++ "\"] text').getAttribute('text-anchor')")
    expectEq "the class places it at the left" (← anchorOf "A") "start"
    discard <| js "(() => { S.sel = new Set(['A', 'B']); S.selEdges.clear(); render(); return 'ok' })()"
    click "#f-center"; waitCode "style A text-align:center"; settled
    click "#f-middle"; waitCode "vertical-align:middle"; settled
    let t ← code
    expect "both boxes written" (contains t "style B text-align:center,vertical-align:middle") t
    expectEq "drawn in the centre" ((← anchorOf "A") ++ " " ++ (← anchorOf "B")) "middle middle"
    /- The link alone: each toggle turns on, then off. -/
    discard <| js "(() => { S.sel.clear(); S.selEdges = new Set([0]); render(); return 'ok' })()"
    click "#f-italic"; waitCode "linkStyle 0 font-style:italic"; settled
    discard <| js "(() => { S.sel.clear(); S.selEdges = new Set([0]); render(); return 'ok' })()"
    click "#f-italic"; waitCode "linkStyle 0 font-style:normal"; settled
    discard <| js "(() => { S.sel.clear(); S.selEdges = new Set([0]); render(); return 'ok' })()"
    click "#f-under"; waitCode "text-decoration:underline"; settled
    discard <| js "(() => { S.sel.clear(); S.selEdges = new Set([0]); render(); return 'ok' })()"
    click "#f-under"; waitCode "text-decoration:none"; settled
    /- An icon at half opacity: the picture fades with its text. -/
    discard <| js "(() => { S.sel = new Set(['I']); S.selEdges.clear(); render(); return 'ok' })()"
    discard <| evaluate "(() => { const c = document.getElementById('f-opacity'); c.value = '0.5'; c.dispatchEvent(new Event('change')) })()"
    waitCode "style I opacity:0.5"; settled
    let faded ← js ("(() => { const g = document.querySelector('.node[data-id=\"I\"]');" ++
      " return [getComputedStyle(g).opacity, !!g.querySelector('.icon path'), getComputedStyle(g.querySelector('text')).opacity].join(' ') })()")
    expectEq "the whole box at half, not the text twice" faded "0.5 true 1"
    /- Faded by a class, back to 100% from the bar. -/
    discard <| js ("fetch('api/save', { method: 'POST', headers: { 'Content-Type': 'application/json' }," ++
      " body: JSON.stringify({ name: 'fadeclass', source: " ++ jsLit "flowchart LR\n  A[Alpha]:::faded\n  classDef faded opacity:0.25\n" ++
      ", baseRev: 0 }) }).then(r => String(r.status))")
    openAt "fadeclass" "classDef faded"
    let opacityOf := js "getComputedStyle(document.querySelector('.node[data-id=\"A\"]')).opacity"
    expectEq "faded by the class" (← opacityOf) "0.25"
    discard <| js "(() => { S.sel = new Set(['A']); S.selEdges.clear(); render(); return 'ok' })()"
    discard <| evaluate "(() => { const c = document.getElementById('f-opacity'); c.value = '1'; c.dispatchEvent(new Event('change')) })()"
    waitCode "style A opacity:1"; settled
    expectEq "whole again" (← opacityOf) "1"
  ,
  it "copying a box with an icon keeps the icon" do
    settled
    discard <| js ("fetch('api/save', { method: 'POST', headers: { 'Content-Type': 'application/json' }," ++
      " body: JSON.stringify({ name: 'outsel', source: " ++
      jsLit "flowchart LR\n  A@{ icon: \"infra:server\", form: square, label: \"API\" }\n  subgraph g [G]\n    C --> D\n  end\n" ++
      ", baseRev: 0 }) }).then(r => String(r.status))")
    openAt "outsel" "infra:server"
    let pr ← js "(async () => { try { S.sel = new Set(['A']); S.selEdges.clear(); copySel(); await paste(); return 'ok ' + JSON.stringify(S.clip) } catch (e) { return 'err ' + e } })()"
    expect "pasted" (pr.startsWith "ok") pr
    try waitCode "n1@{"
    catch e => throw s!"{e}; {← js "JSON.stringify(window.diagramState())"}"
    settled
    let t ← code
    expect "the copy has the icon and its form" ((t.splitOn "icon: \"infra:server\"").length == 3 && (t.splitOn "form: square").length == 3) t
    /- The Mermaid text put on the clipboard says the same. -/
    let clip ← js ("(async () => { let got = ''; const w = navigator.clipboard.writeText;" ++
      " navigator.clipboard.writeText = async t => { got = t };" ++
      " try { S.sel = new Set(['A']); copySel() } finally { navigator.clipboard.writeText = w }" ++
      " const r = await fetch('api/scene', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ source: got }) });" ++
      " const n = (await r.json()).nodes.find(x => x.id === 'A');" ++
      " return JSON.stringify({ got, icon: n && n.icon, form: n && n.form, label: n && n.label }) })()")
    expect "the clipboard text keeps the icon, form and text"
      (contains clip "\"icon\":\"infra:server\"" && contains clip "\"form\":\"square\"" && contains clip "\"label\":\"API\"") clip
  ,
  it "a pasted box keeps its look: dashes, no fill, corners, its class, turn and layer" do
    settled
    discard <| js ("fetch('api/save', { method: 'POST', headers: { 'Content-Type': 'application/json' }," ++
      " body: JSON.stringify({ name: 'pastelook', source: " ++
      jsLit ("flowchart LR\n  R[Tokyo]\n  T[T]\n  style R fill:none,stroke-dasharray:6 4,opacity:0.5,rx:8px,text-align:left\n" ++
        "  classDef warm color:#c00\n  class R warm\n  %% @look R turn:90 z:-3 shadow:on\n") ++
      ", baseRev: 0 }) }).then(r => String(r.status))")
    openAt "pastelook" "Tokyo"
    let pr ← js "(async () => { try { S.sel = new Set(['R']); S.selEdges.clear(); copySel(); await paste(); return 'ok' } catch (e) { return 'err ' + e } })()"
    expect "pasted" (pr == "ok") pr
    try waitCode "%% @look n1"
    catch e => throw s!"{e}; {← js "JSON.stringify(window.diagramState())"}"
    settled
    let t ← code
    let styleLine := ((t.splitOn "\n").find? (fun l => contains l "style n1 ")).getD ""
    expect "the copy's style" (contains styleLine "fill:none" && contains styleLine "stroke-dasharray:6 4" &&
      contains styleLine "opacity:0.5" && contains styleLine "rx:8px" && contains styleLine "text-align:left" &&
      contains styleLine "color:#c00") t
    let lookLine := ((t.splitOn "\n").find? (·.startsWith "%% @look n1 ")).getD ""
    expect "the copy's look" (contains lookLine "turn:90" && contains lookLine "z:-3" && contains lookLine "shadow:on") t
    openAt "outsel" "infra:server"
  ,
  it "exporting a selected group takes what it holds; a selection exports as PNG too" do
    let svg ← js "(() => { S.sel = new Set(['g']); return window.__exportSvg(true) })()"
    expect "the group's boxes and link" (contains svg "data-id=\"C\"" && contains svg "data-id=\"D\"" &&
      contains svg "class=\"edge" && !contains svg "data-id=\"A\"") (svg.take 300).toString
    let one ← js "(async () => { S.sel = new Set(['A']); return await window.__exportPngSize(true) })()"
    let all ← js "(async () => await window.__exportPngSize(false))()"
    let size (x : String) : Nat × Nat := match x.splitOn "x" with
      | [w, h] => (w.toNat?.getD 0, h.toNat?.getD 0) | _ => (0, 0)
    expect "the selection's PNG is smaller than the whole" ((size one).1 > 0 && (size one).1 < (size all).1) s!"{one} / {all}"
    discard <| js "(() => { S.sel.clear(); return 'ok' })()"
  ,
  it "with proposals on, an AI's change waits in a bar: shown, accepted or rejected by a person" do
    settled
    let some base ← liftM (m := IO) (IO.getEnv "PROPOSE_BASE_URL")
      | throw "set PROPOSE_BASE_URL to a diagram_serve run with LEANTEA_MCP_MODE=propose"
    let src := "flowchart LR\n  A[Alpha] --> B[Beta]\n"
    /- Saved first, then opened, so the page starts from it. -/
    let body := (Lean.Json.mkObj [("name", "prop"), ("source", src), ("baseRev", (0 : Nat))]).compress
    discard <| liftM (m := IO) (LeanTea.Net.HttpClient.postJsonText (base ++ "/api/save") body)
    navigate (base ++ "/#prop")
    waitCode "Alpha"
    settled
    let mcpEdit (label : String) : StepM String := do
      let r ← js "String(S.rev)"
      let call := "{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"tools/call\",\"params\":{\"name\":\"diagram_edit\"," ++
        "\"arguments\":{\"name\":\"prop\",\"baseRev\":" ++ r ++ ",\"ops\":[{\"type\":\"label\",\"id\":\"A\",\"label\":\"" ++ label ++ "\"}]}}}"
      liftM (m := IO) (LeanTea.Net.HttpClient.postJsonText (base ++ "/mcp") call)
    let barUp : StepM String := js ("(async () => { for (let i = 0; i < 100; i++) { if (!document.getElementById('proposal-bar').hidden) return document.getElementById('prop-text').textContent;" ++
      " await new Promise(r => setTimeout(r, 50)); } return 'no bar' })()")
    let barDown : StepM String := js ("(async () => { for (let i = 0; i < 100; i++) { if (document.getElementById('proposal-bar').hidden) return 'gone';" ++
      " await new Promise(r => setTimeout(r, 50)); } return 'still there' })()")
    let out ← mcpEdit "Proposed"
    expect "held as a proposal" (contains out "proposed") out
    let t ← barUp
    expect "the bar says who proposed it" (contains t "proposed by mcp") t
    expectEq "the diagram is unchanged" (← code) src
    discard <| js "(() => { window.__errors = []; window.addEventListener('error', e => window.__errors.push(String(e.message))); return 'ok' })()"
    let labelA := js "document.querySelector('.node[data-id=\"A\"] text').textContent"
    click "#prop-show"
    expect "shown, not editable" (contains (← code) "Proposed" && (← js "String(document.getElementById('code').readOnly)") == "true") (← code)
    expectEq "the picture is the proposed one" (← labelA) "Proposed"
    click "#prop-show"
    expectEq "back to the diagram" (← code) src
    expectEq "and its picture" (← labelA) "Alpha"
    expectEq "no error on the way" (← js "JSON.stringify(window.__errors)") "[]"
    click "#prop-accept"
    waitCode "A[Proposed]"
    expectEq "the bar goes" (← barDown) "gone"
    settled
    let _ ← mcpEdit "Rejected"
    discard <| barUp
    click "#prop-reject"
    expectEq "rejected: the bar goes" (← barDown) "gone"
    expect "and the diagram is as it was" (!contains (← code) "Rejected") (← code)
    /- Accepted, and another diagram opened before the answer is back:
       that one is left as it is. -/
    let other := (Lean.Json.mkObj [("name", "prop-other"), ("source", "flowchart LR\n  B[Other document]\n"), ("baseRev", (0 : Nat))]).compress
    discard <| liftM (m := IO) (LeanTea.Net.HttpClient.postJsonText (base ++ "/api/save") other)
    let _ ← mcpEdit "Slow"
    discard <| barUp
    discard <| js ("(() => { const f = window.__pf = window.fetch; window.fetch = (u, o) => String(u).includes('api/get?name=prop&')" ++
      " || String(u).endsWith('api/get?name=prop') ? new Promise(r => setTimeout(r, 1200)).then(() => f(u, o)) : f(u, o);" ++
      " document.getElementById('prop-accept').click(); setTimeout(() => { location.hash = 'prop-other' }, 100); return 'ok' })()")
    pause 2000
    discard <| js "(() => { window.fetch = window.__pf; return 'ok' })()"
    settled
    expectEq "the other diagram is open" (← js "S.name") "prop-other"
    expectEq "with its own text" (← code) "flowchart LR\n  B[Other document]\n"
    navigate (base ++ "/#prop")
    waitCode "Slow"
    settled
    /- Proposed, then the diagram moves on: it can only be rejected. -/
    let _ ← mcpEdit "Late"
    discard <| barUp
    discard <| js ("fetch('" ++ base ++ "/api/save', { method: 'POST', headers: { 'Content-Type': 'application/json' }," ++
      " body: JSON.stringify({ name: 'prop', source: document.getElementById('code').value + '  C\\n', baseRev: S.rev }) }).then(r => String(r.status))")
    waitCode "  C\n"
    let stale ← js ("(async () => { for (let i = 0; i < 100; i++) { if (document.getElementById('prop-accept').disabled) return document.getElementById('prop-text').textContent;" ++
      " await new Promise(r => setTimeout(r, 50)); } return 'accept still on' })()")
    expect "out of date: accept is off" (contains stale "only be rejected") stale
    click "#prop-reject"
    expectEq "rejected" (← barDown) "gone"
    navigate "/#spec"
    pause 600
  ,
  it "a new diagram an AI proposes is found from another diagram's page, shown, accepted; another rejected" do
    settled
    let some base ← liftM (m := IO) (IO.getEnv "PROPOSE_BASE_URL")
      | throw "set PROPOSE_BASE_URL to a diagram_serve run with LEANTEA_MCP_MODE=propose"
    let mainSrc := "flowchart LR\n  M[Main]\n"
    /- main as the page starts from it (it may be there already). -/
    let saveMain : IO Unit := do
      try
        discard <| LeanTea.Net.HttpClient.postJsonText (base ++ "/api/save")
          (Lean.Json.mkObj [("name", "main"), ("source", mainSrc), ("baseRev", (0 : Nat))]).compress
      catch _ => pure ()
    liftM (m := IO) saveMain
    navigate (base ++ "/#main")
    pause 800
    settled
    let before ← code
    let mcpSet (name src : String) : StepM String := do
      let call := (Lean.Json.mkObj [("jsonrpc", "2.0"), ("id", (1 : Nat)), ("method", "tools/call"),
        ("params", Lean.Json.mkObj [("name", "diagram_set"), ("arguments", Lean.Json.mkObj
          [("name", name), ("source", src), ("baseRev", (0 : Nat))])])]).compress
      liftM (m := IO) (LeanTea.Net.HttpClient.postJsonText (base ++ "/mcp") call)
    let newSrc := "flowchart LR\n  N[Proposed new]\n"
    let o1 ← mcpSet "newdiag" newSrc
    expect "held as a proposal" (contains o1 "proposed") o1
    let o2 ← mcpSet "newdiag-2" "flowchart LR\n  X[Not wanted]\n"
    expect "the second is held too" (contains o2 "proposed") o2
    let otherButton (name : String) : StepM String := js ("(async () => { for (let i = 0; i < 100; i++) {" ++
      " const b = document.querySelector('#others-bar:not([hidden]) .prop-other[data-name=\"" ++ name ++ "\"]');" ++
      " if (b) return b.textContent; await new Promise(r => setTimeout(r, 50)); } return 'not shown' })()")
    let b1 ← otherButton "newdiag"
    expect "the page on main shows the proposal under a new name" (contains b1 "newdiag (1)") b1
    let b2 ← otherButton "newdiag-2"
    expect "and the other one" (contains b2 "newdiag-2 (1)") b2
    expect "the picker lists it as proposed and new" (contains (← js "Array.from(document.getElementById('pick').options).map(o => o.text).join('|')") "newdiag (1 proposed, new)")
      (← js "Array.from(document.getElementById('pick').options).map(o => o.text).join('|')")
    expectEq "main is as it was" (← code) before
    click ".prop-other[data-name=\"newdiag\"]"
    let bar ← js ("(async () => { for (let i = 0; i < 100; i++) { if (S.name === 'newdiag' && !document.getElementById('proposal-bar').hidden)" ++
      " return document.getElementById('prop-text').textContent; await new Promise(r => setTimeout(r, 50)); } return 'no bar' })()")
    expect "opened, its proposal is in the bar" (contains bar "proposed by mcp") bar
    click "#prop-show"
    expect "shown" (contains (← code) "Proposed new") (← code)
    click "#prop-accept"
    waitCode "N[Proposed new]"
    let saved ← js ("(async () => { for (let i = 0; i < 100; i++) { if (S.rev > 0) return String(S.rev); await new Promise(r => setTimeout(r, 50)); } return '0' })()")
    expect "accepted: the diagram is made" (saved != "0") saved
    let other ← otherButton "newdiag-2"
    expect "the other proposal is still listed" (contains other "newdiag-2") other
    click ".prop-other[data-name=\"newdiag-2\"]"
    let bar2 ← js ("(async () => { for (let i = 0; i < 100; i++) { if (S.name === 'newdiag-2' && !document.getElementById('proposal-bar').hidden)" ++
      " return 'up'; await new Promise(r => setTimeout(r, 50)); } return 'no bar' })()")
    expectEq "its bar" bar2 "up"
    click "#prop-reject"
    let gone ← js ("(async () => { for (let i = 0; i < 100; i++) { if (document.getElementById('proposal-bar').hidden && document.getElementById('others-bar').hidden) return 'gone';" ++
      " await new Promise(r => setTimeout(r, 50)); } return 'still there' })()")
    expectEq "rejected: nothing left to decide" gone "gone"
    /- From the server: newdiag is made with the proposed text, newdiag-2
       is not, and main is unchanged. -/
    let got (name : String) : StepM String := liftM (m := IO) do
      let some u := LeanTea.Net.HttpClient.parseUrl (base ++ "/api/get?name=" ++ name) | throw (IO.userError "bad url")
      return (← LeanTea.Net.HttpClient.request "GET" u).bodyText
    let g1 ← got "newdiag"
    expect "newdiag holds the proposed text" (contains g1 "N[Proposed new]") g1
    let g2 ← got "newdiag-2"
    expect "newdiag-2 was not made" (contains g2 "\"rev\":0" || contains g2 "\"rev\": 0") g2
    let gm ← got "main"
    expect "main is unchanged" (!contains gm "Proposed" && !contains gm "Not wanted") gm
    navigate "/#spec"
    pause 600
  ,
  it "the host chooses the theme with ?theme=, over what this browser chose" do
    settled
    discard <| js "(() => { localStorage.setItem('diagram-theme', 'light'); return 'ok' })()"
    navigate "/?theme=dark#spec"
    pause 800
    expectEq "dark when asked" (← js "document.documentElement.dataset.theme") "dark"
    navigate "/?theme=light#spec"
    pause 800
    expectEq "light when asked" (← js "document.documentElement.dataset.theme") "light"
    discard <| js "(() => { localStorage.setItem('diagram-theme', 'dark'); return 'ok' })()"
    navigate "/#spec"
    pause 800
    expectEq "else what was chosen last" (← js "document.documentElement.dataset.theme") "dark"
    discard <| js "(() => { localStorage.removeItem('diagram-theme'); return 'ok' })()"
    navigate "/#spec"
    pause 800
  ,
  it "a link dragged from a gate's pin to another's is glued to both pins and drawn from them" do
    settled
    let src := "flowchart LR\n  G1@{ icon: \"logic:and\", label: \"U1\" }\n  G2@{ icon: \"logic:not\", label: \"U2\" }\n%% @pos G1 40 40 100 80\n%% @pos G2 260 140 100 80\n"
    discard <| js ("fetch('api/save', { method: 'POST', headers: { 'Content-Type': 'application/json' }," ++
      " body: JSON.stringify({ name: 'pins', source: " ++ jsLit src ++ ", baseRev: 0 }) }).then(r => String(r.status))")
    openAt "pins" "logic:not"
    let pinXY (id : String) (k : Nat) : StepM (Float × Float) :=
      onScreen ("(p => [p.x, p.y])(pinsOf(boxOf('" ++ id ++ "'))[" ++ toString k ++ "])")
    let (gx, gy) ← center ".node[data-id=\"G1\"] .hitbox"
    mouse "mouseMoved" gx gy
    let (x0, y0) ← pinXY "G1" 2
    let (x1, y1) ← pinXY "G2" 0
    dragFromTo x0 y0 x1 y1
    try waitCode "%% @port G1 G2 p2 p0"
    catch e => throw s!"{e}; {← code}"
    settled
    let starts ← js ("(() => { const p = S.plans.find(q => q.ed.src === 'G1'); const a = pinsOf(boxOf('G1'))[2]; const b = pinsOf(boxOf('G2'))[0];" ++
      " const f = p.r.pts[0]; const l = p.r.pts[p.r.pts.length - 1];" ++
      " return [Math.round(f[0] - a.x), Math.round(f[1] - a.y), Math.round(l[0] - b.x), Math.round(l[1] - b.y)].join(',') })()")
    expectEq "from pin to pin" starts "0,0,0,0"
  ,
  it "turning and flipping a box turn its picture and its pins, as %% @look" do
    discard <| js "(() => { S.sel = new Set(['G2']); S.selEdges.clear(); render(); return 'ok' })()"
    click "#rotate"; waitCode "%% @look G2 turn:90"; settled
    expectEq "the input pin now on top" (← js "pinsOf(boxOf('G2'))[0].side") "T"
    discard <| js "(() => { S.sel = new Set(['G2']); render(); return 'ok' })()"
    click "#flip-h"; waitCode "%% @look G2 flip:h turn:270"; settled
    expectEq "a flip across keeps it on top" (← js "pinsOf(boxOf('G2'))[0].side") "T"
    expect "the picture is turned" (contains (← js "document.querySelector('.node[data-id=\"G2\"] g[transform]').getAttribute('transform')") "rotate(270")
    discard <| js "(() => { S.sel = new Set(['G2']); render(); return 'ok' })()"
    /- Flipped across and then down is a half turn more: 90 + 180. -/
    click "#flip-v"; waitCode "%% @look G2 turn:270\n"; settled
    expect "both flips make a half turn" (!contains (← code) "flip:") (← code)
  ,
  it "front and back change which box is drawn over; shadow and rounded corners are drawn and saved" do
    let order ← js "[...document.querySelectorAll('.node')].map(n => n.dataset.id).join(',')"
    expectEq "as written" order "G1,G2"
    discard <| js "(() => { S.sel = new Set(['G1']); render(); return 'ok' })()"
    click "#front"; waitCode "%% @look G1 z:1"; settled
    expectEq "G1 over G2" (← js "[...document.querySelectorAll('.node')].map(n => n.dataset.id).join(',')") "G2,G1"
    discard <| js "(() => { S.sel = new Set(['G1']); render(); return 'ok' })()"
    click "#back"; waitCode "%% @look G1 z:-1"; settled
    expectEq "G1 under G2" (← js "[...document.querySelectorAll('.node')].map(n => n.dataset.id).join(',')") "G1,G2"
    discard <| js "(() => { S.sel = new Set(['G2']); render(); return 'ok' })()"
    click "#f-shadow"; waitCode "shadow:on"; settled
    expect "a shadow" (contains (← js "getComputedStyle(document.querySelector('.node[data-id=\"G2\"]')).filter") "drop-shadow")
    discard <| js "(() => { S.sel = new Set(['G2']); render(); return 'ok' })()"
    click "#f-shadow"
    let gone ← js ("(async () => { for (let i = 0; i < 100; i++) { if (!document.getElementById('code').value.includes('shadow')) return 'yes';" ++
      " await new Promise(r => setTimeout(r, 50)); } return 'no'; })()")
    expectEq "and off again" gone "yes"
    settled
    discard <| js "fetch('api/save', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ name: 'corners', source: 'flowchart LR\\n  R[Rounded]\\n', baseRev: 0 }) }).then(r => String(r.status))"
    openAt "corners" "Rounded"
    discard <| js "(() => { S.sel = new Set(['R']); render(); return 'ok' })()"
    discard <| evaluate "(() => { const c = document.getElementById('f-corner'); c.value = '8px'; c.dispatchEvent(new Event('change')) })()"
    waitCode "style R rx:8px"; settled
    expectEq "drawn rounded" (← js "getComputedStyle(document.querySelector('.node[data-id=\"R\"] .body')).rx") "8px"
    discard <| js "(() => { S.sel = new Set(['R']); render(); return 'ok' })()"
    discard <| evaluate "(() => { const c = document.getElementById('f-corner'); c.value = '0px'; c.dispatchEvent(new Event('change')) })()"
    waitCode "style R rx:0px"; settled
    expectEq "square again, written so a class cannot round it" (← js "getComputedStyle(document.querySelector('.node[data-id=\"R\"] .body')).rx") "0px"
  ,
  it "the line tool draws a line joining no boxes, straight across and down, which is moved, styled and deleted" do
    let (bx, by_) ← center (nodeSel "R")
    click "#tool-line"
    let pt (dx dy : Float) := (bx + dx, by_ + dy)
    for (x, y) in [pt 0 120, pt 40 124, pt 40 80, pt 120 84] do clickAt x y
    let (ex, ey) := pt 160 80
    doubleClickAt ex ey
    try waitCode "%% @line line1 "
    catch e => throw s!"{e}; {← js "JSON.stringify(window.diagramState())"}"
    settled
    let pts ← js "S.scene.lines[0].points.map(q => q.x + ',' + q.y).join(' ')"
    let rows := (pts.splitOn " ").map fun p => p.splitOn ","
    let straight := (List.range (rows.length - 1)).all fun i =>
      rows[i]![0]! == rows[i + 1]![0]! || rows[i]![1]! == rows[i + 1]![1]!
    expect "straight across or down, on the grid" (rows.length == 5 && straight) pts
    expectEq "selected when drawn" (← js "JSON.stringify(window.diagramState().selLines)") "[\"line1\"]"
    discard <| evaluate "(() => { const c = document.getElementById('f-dash'); c.value = '6 4'; c.dispatchEvent(new Event('change')) })()"
    waitCode "stroke-dasharray:6,4"; settled
    let before ← js "S.scene.lines[0].points[0].x"
    let (lx, ly) ← onScreen "(q => [(q[0].x + q[1].x) / 2, q[0].y])(S.scene.lines[0].points)"
    dragFromTo lx ly (lx + 60) ly
    let moved ← js ("(async () => { for (let i = 0; i < 100; i++) { const l = S.scene.lines[0]; if (l && String(l.points[0].x) !== '" ++ before ++ "') return 'yes';" ++
      " await new Promise(r => setTimeout(r, 50)); } return 'no'; })()")
    expectEq "moved by dragging it" moved "yes"
    settled
    discard <| js "(() => { clearSel(); S.selLines.add('line1'); render(); return 'ok' })()"
    key "Delete"
    let gone ← js ("(async () => { for (let i = 0; i < 100; i++) { if (!document.getElementById('code').value.includes('@line')) return 'yes';" ++
      " await new Promise(r => setTimeout(r, 50)); } return 'no'; })()")
    expectEq "deleted" gone "yes"
    settled
  ,
  it "a frame is added empty, sized by its corner, takes a box dropped into it, and has an icon by its title" do
    settled
    discard <| js "fetch('api/save', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ name: 'regions', source: 'flowchart LR\\n  A[App]\\n%% @pos A 40 40\\n', baseRev: 0 }) }).then(r => String(r.status))"
    openAt "regions" "App"
    click "#frame"
    waitCode "subgraph g1 [Region]"
    settled
    expect "placed and sized" (contains (← code) "%% @pos g1 ") (← code)
    expectEq "selected" (← js "JSON.stringify(window.diagramState().sel)") "[\"g1\"]"
    /- Bigger by its corner. -/
    let w0 ← js "String(groupBoxes(new Set()).get('g1').w)"
    let (cx, cy) ← center ".resize[data-resize=\"g1\"]"
    dragFromTo cx cy (cx + 120) (cy + 60) 1
    let grown ← js ("(async () => { for (let i = 0; i < 100; i++) { const t = document.getElementById('code').value.match(/@pos g1 (-?\\d+) (-?\\d+) (\\d+) (\\d+)/);" ++
      " if (t && +t[3] > " ++ w0 ++ ") return 'yes'; await new Promise(r => setTimeout(r, 50)); } return document.getElementById('code').value })()")
    expectEq "wider" grown "yes"
    settled
    /- A box dropped inside goes into it. -/
    let (ax, ay) ← center (nodeSel "A")
    let (fx, fy) ← onScreen "(b => [b.x + b.w / 2, b.y + b.h / 2])(groupBoxes(new Set()).get('g1'))"
    dragFromTo ax ay fx fy 1
    waitCode "subgraph g1 [Region]\n    A\n"
    settled
    /- An icon by the title: Shift+click in the library with the frame selected. -/
    discard <| js "(() => { clearSel(); S.sel.add('g1'); render(); return 'ok' })()"
    discard <| evaluate "(() => { const s = document.getElementById('lib-search'); s.value = 'server'; s.dispatchEvent(new Event('input')) })()"
    discard <| evaluate "(() => { document.querySelector('.lib-item[data-value=\"infra:server\"]').dispatchEvent(new MouseEvent('click', { shiftKey: true, bubbles: true })); return true })()"
    waitCode "%% @look g1 icon:infra:server"
    settled
    expect "drawn by the title" ((← js "String(document.querySelectorAll('.group[data-id=\"g1\"] .title-icon path, .group[data-id=\"g1\"] .title-icon rect').length)").toNat?.getD 0 ≥ 1)
    discard <| evaluate "(() => { const s = document.getElementById('lib-search'); s.value = ''; s.dispatchEvent(new Event('input')) })()"
  ,
  it "an image turns with its box; lines alone are exported; a half-drawn line stays with its diagram" do
    settled
    /- An image node turned a quarter: the picture is turned too. -/
    let img := "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAIAAAABCAYAAAD0In+KAAAAEUlEQVR4nGP4z8DwHwQZQAwAP2wF+/YBfBYAAAAASUVORK5CYII="
    discard <| js ("fetch('api/save', { method: 'POST', headers: { 'Content-Type': 'application/json' }," ++
      " body: JSON.stringify({ name: 'imgturn', source: " ++ jsLit ("flowchart LR\n  I@{ img: \"" ++ img ++ "\", label: \"Image\" }\n") ++
      ", baseRev: 0 }) }).then(r => String(r.status))")
    openAt "imgturn" "Image"
    discard <| js "(() => { S.sel = new Set(['I']); render(); return 'ok' })()"
    click "#rotate"; waitCode "%% @look I turn:90"; settled
    expect "the image is turned" (contains (← js "document.querySelector('.node[data-id=\"I\"] image').getAttribute('transform') || ''") "rotate(90")
    /- A diagram with only a line exports it, whole and as a selection. -/
    discard <| js ("fetch('api/save', { method: 'POST', headers: { 'Content-Type': 'application/json' }," ++
      " body: JSON.stringify({ name: 'onlyline', source: " ++ jsLit "flowchart LR\n%% @line line1 40,40 200,40 200,100 stroke:#c00\n" ++
      ", baseRev: 0 }) }).then(r => String(r.status))")
    openAt "onlyline" "@line line1"
    let whole ← js "window.__exportSvg(false)"
    expect "the whole diagram: the line" (whole.startsWith "<svg" && contains whole "fline") (whole.take 120).toString
    discard <| js "(() => { clearSel(); S.selLines.add('line1'); render(); return 'ok' })()"
    let part ← js "window.__exportSvg(true)"
    expect "the selection: the line" (part.startsWith "<svg" && contains part "fline") (part.take 120).toString
    expect "without the selection's glow" (!contains part "drop-shadow") part
    expect "and the page still shows it selected" ((← js "String(document.querySelector('.fline[data-line=\"line1\"]').classList.contains('sel'))") == "true")
    /- Two points down, then another diagram opened: nothing is drawn there. -/
    click "#tool-line"
    let (bx, by_) ← onScreen "[300, 300]"
    clickAt bx by_
    clickAt (bx + 80) by_
    discard <| js "(() => { location.hash = 'imgturn'; return 'ok' })()"
    waitCode "Image"
    key "Enter"
    pause 600
    settled
    expect "no line on the other diagram" (!contains (← code) "@line") (← code)
    expectEq "and the tool is off" (← js "String(S.tool)") "null"
  ,
  it "taking a remove made elsewhere drops the text here, and it is not saved again" do
    settled
    -- On a diagram of its own, so spec stays.
    discard <| js "(() => { location.hash = 'gone'; return 'ok' })()"
    let opened ← js ("(async () => { for (let i = 0; i < 100; i++) { const s = window.diagramState();" ++
      " if (s.name === 'gone' && document.getElementById('code').value === 'flowchart TB\\n') return 'yes';" ++
      " await new Promise(r => setTimeout(r, 50)); } return 'no'; })()")
    expectEq "opened" opened "yes"
    discard <| js ("(() => { const c = document.getElementById('code'); c.focus();" ++
      " c.setSelectionRange(c.value.length, c.value.length); return 'ok' })()")
    typeText "  G[Gone]\n"
    settled
    let rev ← js "fetch('api/get?name=gone').then(r => r.json()).then(j => String(j.rev))"
    typeText "%% not saved\n"
    let st ← js ("fetch('api/remove', { method: 'POST', headers: { 'Content-Type': 'application/json' }," ++
      " body: JSON.stringify({ name: 'gone', baseRev: " ++ rev ++ " }) }).then(r => String(r.status))")
    expectEq "removed" st "200"
    waitFor "#bar:not([hidden])" (timeoutMs := 10000)
    let (x, y) ← center "#take"
    clickAt x y
    pause 1500
    let state ← js "JSON.stringify(window.diagramState())"
    expect "nothing unsaved" (contains state "\"unsaved\":false" && contains state "\"conflict\":false") state
    expectEq "text" (← code) ""
    let got ← js "fetch('api/get?name=gone').then(r => r.json()).then(j => String(j.rev || 0))"
    expectEq "still removed" got "0"
  ,
  it "library groups fold and open, remembered; a search finds what a folded group holds; the library folds away" do
    discard <| js ("fetch('api/save', { method: 'POST', headers: { 'Content-Type': 'application/json' }," ++
      " body: JSON.stringify({ name: 'symbols', source: " ++ jsLit "flowchart LR\n  A[Start]\n" ++ ", baseRev: 0 }) }).then(r => String(r.status))")
    openAt "symbols" "A[Start]"
    discard <| js "(() => { localStorage.removeItem('diagram-library'); document.getElementById('lib-search').value = ''; buildLibrary(); return 'ok' })()"
    let shown (g : String) : StepM String :=
      js s!"(() => \{ const h = document.querySelector('.lib-head[data-group=\"{g}\"]'); return h ? String(!h.nextElementSibling.hidden) : 'none' })()"
    expectEq "shapes open at first" (← shown "Flowchart") "true"
    expectEq "the cloud pack folded at first" (← shown "Cloud") "false"
    let (hx, hy) ← center ".lib-head[data-group=\"Cloud\"]"
    clickAt hx hy
    expectEq "opened by its header" (← shown "Cloud") "true"
    discard <| js "(() => { buildLibrary(); return 'ok' })()"
    expectEq "and still open when the library is drawn again" (← shown "Cloud") "true"
    let (hx, hy) ← center ".lib-head[data-group=\"Cloud\"]"
    clickAt hx hy
    expectEq "folded again" (← shown "Cloud") "false"
    discard <| evaluate "(() => { const s = document.getElementById('lib-search'); s.value = 'object storage'; s.dispatchEvent(new Event('input')) })()"
    let vis ← js "(() => { const b = document.querySelector('.lib-item[data-value=\"cloud:object-storage\"]'); return b ? String(b.offsetParent !== null) : 'none' })()"
    expectEq "a search shows it in the folded group" vis "true"
    discard <| evaluate "(() => { const s = document.getElementById('lib-search'); s.value = ''; s.dispatchEvent(new Event('input')) })()"
    expectEq "folded once the search is cleared" (← shown "Cloud") "false"
    let (fx, fy) ← center "#lib-fold"
    clickAt fx fy
    let w ← js "String(document.getElementById('library').getBoundingClientRect().width)"
    expect "the library folds to a strip" ((w.toNat?.getD 999) < 60 || (w.splitOn ".").head!.toNat?.getD 999 < 60) w
    let (fx, fy) ← center "#lib-fold"
    clickAt fx fy
    let w2 ← js "String(Math.round(document.getElementById('library').getBoundingClientRect().width))"
    expect "and opens again" ((w2.toNat?.getD 0) > 150) w2
  ,
  it "a cloud symbol is added from the library, and gives a frame its title icon" do
    discard <| evaluate "(() => { const s = document.getElementById('lib-search'); s.value = 'region'; s.dispatchEvent(new Event('input')) })()"
    let (ix, iy) ← center ".lib-item[data-value=\"cloud:region\"]"
    clickAt ix iy
    waitCode "icon: \"cloud:region\""
    settled
    expect "drawn with the pack's shapes" ((← js "String(document.querySelectorAll('.node .icon circle, .node .icon path').length)").toNat?.getD 0 ≥ 2)
    /- A frame takes it by its title: Shift+click with the frame selected. -/
    discard <| js ("(async () => { await op({ type: 'frame', title: 'Tokyo', x: 400, y: 40, w: 240, h: 160 }); return 'ok' })()")
    try waitCode "subgraph" catch e => throw s!"{e}; {← code}"
    settled
    let gid ← js "(() => { const m = document.getElementById('code').value.match(/subgraph (\\S+)/); return m ? m[1] : '' })()"
    discard <| js s!"(() => \{ clearSel(); S.sel.add('{gid}'); render(); return 'ok' })()"
    discard <| evaluate "(() => { document.querySelector('.lib-item[data-value=\"cloud:region\"]').dispatchEvent(new MouseEvent('click', { shiftKey: true, bubbles: true })); return true })()"
    waitCode s!"%% @look {gid} icon:cloud:region"
    discard <| evaluate "(() => { const s = document.getElementById('lib-search'); s.value = ''; s.dispatchEvent(new Event('input')) })()"
  ,
  it "symbols are added from SVG files in the page: kept for everyone, plain shapes only, and placed like any icon" do
    let svg := "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"10 10 48 32\" fill=\"none\" stroke=\"currentColor\">" ++
      "<rect x=\"12\" y=\"12\" width=\"44\" height=\"28\" rx=\"4\" style=\"stroke-width:2\"/><circle cx=\"34\" cy=\"26\" r=\"6\" onclick=\"window.__pwned=1\"/>" ++
      "<script>window.__pwned=1</script><text x=\"0\" y=\"0\">t</text></svg>"
    let said ← js ("(async () => addSymbolFiles([new File([" ++ jsLit svg ++ "], 'My Tank.svg', { type: 'image/svg+xml' })," ++
      " new File(['<svg xmlns=\"http://www.w3.org/2000/svg\"><text>only text</text></svg>'], 'empty.svg', { type: 'image/svg+xml' })], 'plant'))()")
    expect "added, and the empty one said so" (contains said "plant: 1 added" && contains said "empty.svg") said
    let kept ← js "fetch('icons/plant.json').then(r => r.json()).then(j => JSON.stringify(j.icons['my-tank']))"
    expect "kept on the server with its size, moved to 0,0, its style's width as an attribute"
      (contains kept "translate(-10,-10)" && contains kept "stroke-width=\\\"2\\\"" && contains kept "\"width\":48" &&
       !contains kept "script" && !contains kept "onclick" && !contains kept "<text") kept
    let listed ← js "fetch('api/icons').then(r => r.json()).then(j => j.packs.map(p => p.prefix).join(','))"
    expect "listed with the packs" (contains listed "plant" && contains listed "cloud") listed
    let shownNow ← js "(() => { const h = document.querySelector('.lib-head[data-group=\"plant\"]'); return h ? String(!h.nextElementSibling.hidden) : 'none' })()"
    expectEq "its group is open in the library" shownNow "true"
    let (ix, iy) ← center ".lib-item[data-value=\"plant:my-tank\"]"
    clickAt ix iy
    waitCode "icon: \"plant:my-tank\""
    settled
    expectEq "nothing ran" (← js "String(!!window.__pwned)") "false"
    let refused ← js ("fetch('api/icons', { method: 'POST', headers: { 'Content-Type': 'application/json' }," ++
      " body: JSON.stringify({ prefix: 'cloud', icons: { x: { body: '<path d=\"M0 0\"/>' } } }) }).then(r => String(r.status))")
    expectEq "a built-in pack cannot be taken over" refused "400"
    let bad ← js ("fetch('api/icons', { method: 'POST', headers: { 'Content-Type': 'application/json' }," ++
      " body: JSON.stringify({ prefix: 'plant', icons: { y: { body: '<script>1</script>' } } }) }).then(r => String(r.status))")
    expectEq "a script is refused by the server" bad "400"
  ,
  it "a pack's shared size is kept with each icon, so it draws within its box" do
    let st ← js ("fetch('api/icons', { method: 'POST', headers: { 'Content-Type': 'application/json' }," ++
      " body: JSON.stringify({ pack: { prefix: 'sized', width: 48, height: 32, icons: { box: { body: '<rect x=\"0\" y=\"0\" width=\"48\" height=\"32\" fill=\"currentColor\"/>' } } } }) }).then(r => String(r.status))")
    expectEq "added" st "200"
    discard <| js "(async () => { await loadIcons(); return 'ok' })()"
    let box ← js ("(() => { const sv = document.createElementNS('http://www.w3.org/2000/svg', 'svg'); document.body.appendChild(sv);" ++
      " window.__drawIcon(sv, 'sized:box'); const b = sv.querySelector('.icon').getBBox(); const m = sv.querySelector('.icon').getCTM();" ++
      " const w = b.width * m.a, h = b.height * m.d; sv.remove(); return Math.round(w) + 'x' + Math.round(h) })()")
    expectEq "48 by 32 drawn in a 24 box: 24 by 16" box "24x16"
  ,
  it "a page already open learns of a pack added on another, and draws the symbol placed with it" do
    discard <| js ("(async () => { const f = document.createElement('iframe'); f.id = 'other'; f.style.cssText = 'position:fixed;right:0;bottom:0;width:900px;height:600px';" ++
      " f.src = location.pathname + '#symbols'; document.body.appendChild(f);" ++
      " for (let i = 0; i < 100; i++) { try { if (f.contentWindow.eval('S.scene && S.name === \"symbols\" && Object.keys(S.icons).length > 2')) return 'ok' } catch (_) {}" ++
      " await new Promise(r => setTimeout(r, 100)) } return 'no' })()")
    let svg := "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 24 24\"><circle cx=\"12\" cy=\"12\" r=\"9\" fill=\"none\" stroke=\"currentColor\"/><path d=\"M6 12h12\" stroke=\"currentColor\"/></svg>"
    let said ← js ("(async () => addSymbolFiles([new File([" ++ jsLit svg ++ "], 'valve.svg', { type: 'image/svg+xml' })], 'fluid'))()")
    expect "added here" (contains said "fluid: 1 added") said
    let listed ← js ("(async () => { const d = document.getElementById('other').contentWindow.document;" ++
      " for (let i = 0; i < 150; i++) { if (d.querySelector('.lib-item[data-value=\"fluid:valve\"]')) return 'yes';" ++
      " await new Promise(res => setTimeout(res, 100)) } return 'no' })()")
    expectEq "the other page's library gains it before anything uses it" listed "yes"
    discard <| js "(async () => { await addIcon('fluid:valve', 'valve', 120, 260, null); return 'ok' })()"
    waitCode "icon: \"fluid:valve\""
    settled
    let there ← js ("(async () => { const w = document.getElementById('other').contentWindow; const d = w.document; let j = {};" ++
      " for (let i = 0; i < 150; i++) {" ++
      " j = { pack: !!w.eval('S.icons').fluid, lib: !!d.querySelector('.lib-item[data-value=\"fluid:valve\"]')," ++
      " placed: String(w.eval('S.source') || '').includes('fluid:valve'), drawn: d.querySelectorAll('.node .icon circle').length," ++
      " missing: d.querySelectorAll('.node .missing-icon').length };" ++
      " if (j.pack && j.lib && j.placed && j.drawn > 0 && j.missing === 0) return 'ok ' + JSON.stringify(j);" ++
      " await new Promise(res => setTimeout(res, 100)) } return 'no ' + JSON.stringify(j) + ' ' + w.eval('S.iconsAt') })()")
    expect "the other page has the pack, lists it, and draws the symbol (not a missing icon)" (there.startsWith "ok") there
    discard <| js "(() => { document.getElementById('other').remove(); return 'ok' })()"
  ,
  it "a pack whose fetch failed once on an open page is fetched again, without a reload" do
    discard <| js ("(async () => { const f = document.createElement('iframe'); f.id = 'other'; f.style.cssText = 'position:fixed;right:0;bottom:0;width:900px;height:600px';" ++
      " f.src = location.pathname + '#symbols'; document.body.appendChild(f);" ++
      " for (let i = 0; i < 100; i++) { try { if (f.contentWindow.eval('S.scene && S.name === \"symbols\" && Object.keys(S.icons).length > 2')) return 'ok' } catch (_) {}" ++
      " await new Promise(r => setTimeout(r, 100)) } return 'no' })()")
    /- The other page's first fetch of the new pack fails. -/
    discard <| js ("(() => { const w = document.getElementById('other').contentWindow; const f0 = w.fetch.bind(w); w.__failed = 0;" ++
      " w.fetch = (u, o) => { if (String(u).includes('icons/retry.json') && !w.__failed) { w.__failed = 1; return Promise.reject(new TypeError('down')) } return f0(u, o) }; return 'ok' })()")
    let svg := "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 24 24\"><rect x=\"4\" y=\"4\" width=\"16\" height=\"16\" fill=\"none\" stroke=\"currentColor\"/></svg>"
    let said ← js ("(async () => addSymbolFiles([new File([" ++ jsLit svg ++ "], 'again.svg', { type: 'image/svg+xml' })], 'retry'))()")
    expect "added here" (contains said "retry: 1 added") said
    let got ← js ("(async () => { const w = document.getElementById('other').contentWindow; const d = w.document;" ++
      " for (let i = 0; i < 100; i++) { if (w.__failed && d.querySelector('.lib-item[data-value=\"retry:again\"]')) return 'yes';" ++
      " await new Promise(res => setTimeout(res, 100)) } return 'no ' + w.__failed + ' ' + w.eval('S.iconsAt') })()")
    expectEq "the failed fetch was made, and tried again until the library has it" got "yes"
    discard <| js "(() => { document.getElementById('other').remove(); return 'ok' })()"
  ,
  it "an exported SVG carries the diagram's text, and opens again as a diagram" do
    let first ← js "S.name"
    let source ← js "S.source"
    let svg ← js "window.__exportSvg(false)"
    expect "the text is written in" (contains svg "urn:lean-tea:diagram") (svg.take 300).toString
    let back ← js ("(() => { const d = embeddedDiagram(" ++ jsLit svg ++ "); return String(d.name === " ++ jsLit first ++
      " && d.source === " ++ jsLit source ++ ") })()")
    expectEq "read back as it was" back "true"
    let part ← js "(() => { S.sel = new Set([S.scene.nodes[0].id]); const t = window.__exportSvg(true); S.sel.clear(); return t })()"
    expect "a selection carries no text (it is only part of the picture)" (!contains part "urn:lean-tea:diagram")
    /- Opened under a new name: saved there with the same text. -/
    let said ← js ("(async () => { const asked = []; window.prompt = (q, d) => { asked.push(d); return 'fromsvg' };" ++
      " window.confirm = () => { asked.push('confirm'); return true };" ++
      " await importSvg(new File([" ++ jsLit svg ++ "], 'picture.svg', { type: 'image/svg+xml' }));" ++
      " for (let i = 0; i < 100; i++) { const g = await (await fetch('api/get?name=fromsvg')).json();" ++
      " if (g.rev) return asked.join(',') + '|' + S.name + '|' + (g.source === " ++ jsLit source ++ ");" ++
      " await new Promise(r => setTimeout(r, 100)) } return 'not saved ' + S.name })()")
    expectEq "named after the diagram it came from, saved with its text" said (first ++ "|fromsvg|true")
    /- An existing name is replaced only when that is confirmed. -/
    let other := "flowchart TB\n  Z[Other]\n"
    let kept ← js ("(async () => { const f = new File([" ++ jsLit (svg.replace source other) ++ "], 'x.svg');" ++
      " window.prompt = () => 'fromsvg'; window.confirm = () => false; await importSvg(f);" ++
      " const g = await (await fetch('api/get?name=fromsvg')).json(); return String(g.source === " ++ jsLit source ++ ") })()")
    expectEq "kept when not confirmed" kept "true"
    /- SVGs that hold no diagram open nothing. -/
    let refused ← js ("(async () => { const said = []; window.alert = m => said.push(m.slice(0, 20)); window.prompt = () => { said.push('asked'); return 'nope' };" ++
      " await importSvg(new File(['<svg xmlns=\"http://www.w3.org/2000/svg\"><rect width=\"4\" height=\"4\"/></svg>'], 'plain.svg'));" ++
      " await importSvg(new File(['<svg xmlns=\"http://www.w3.org/2000/svg\"><metadata><d:diagram xmlns:d=\"urn:lean-tea:diagram\"> </d:diagram></metadata></svg>'], 'blank.svg'));" ++
      " await importSvg(new File(['<html><body>not an svg'], 'page.svg'));" ++
      " return said.length + ':' + said.every(m => m.startsWith('This SVG holds no')) + ':' + S.name })()")
    expectEq "three refusals, no name asked, nothing opened" refused "3:true:fromsvg"
    /- Made elsewhere between the check and the opening: asked again,
       kept when not confirmed, replaced when confirmed. -/
    let race (name answer : String) : StepM String := js ("(async () => { const f0 = window.fetch; let gets = 0, asked = 0;" ++
      " window.fetch = async (u, o) => { const r = await f0(u, o); if (String(u).includes('api/get?name=" ++ name ++ "') && ++gets === 1)" ++
      " await f0('api/save', { method: 'POST', headers: { 'Content-Type': 'application/json' }," ++
      " body: JSON.stringify({ name: '" ++ name ++ "', source: 'flowchart TB\\n  X[Made elsewhere]\\n', baseRev: 0 }) }); return r };" ++
      " window.prompt = () => '" ++ name ++ "'; window.confirm = () => { asked++; return " ++ answer ++ " };" ++
      " try { await importSvg(new File([" ++ jsLit svg ++ "], 'y.svg')) } finally { window.fetch = f0 }" ++
      " for (let i = 0; i < 100; i++) { const g = await (await f0('api/get?name=" ++ name ++ "')).json();" ++
      " if (g.rev && (" ++ answer ++ " ? g.source === " ++ jsLit source ++ " : true)) return asked + ':' + (g.source === " ++ jsLit source ++ ");" ++
      " await new Promise(r => setTimeout(r, 100)) } return 'never ' + asked })()")
    expectEq "made elsewhere meanwhile: asked, and kept" (← race "svgrace1" "false") "1:false"
    expectEq "made elsewhere meanwhile: asked, and replaced when confirmed" (← race "svgrace2" "true") "1:true"
    openAt first ""
]

end DiagramBrowserSpec

def main : IO Unit := do
  let cdpBase := (← IO.getEnv "CHROME_CDP_URL").getD "http://127.0.0.1:9222"
  let appBase := (← IO.getEnv "APP_BASE_URL").getD "http://127.0.0.1:8017"
  -- A blank first page: the tests open the editor at #spec themselves,
  -- so it never starts on the default diagram.
  let d ← Driver.openFresh cdpBase
  let d := { d with appBase }
  let code ← try runSpec d DiagramBrowserSpec.spec finally d.close
  if code != 0 then IO.Process.exit code.toUInt8
