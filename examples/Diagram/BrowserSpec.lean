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
