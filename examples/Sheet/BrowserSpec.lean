module

public import LeanTea
public import LeanTea.WebSpec

public section

/-! # sheet_browser_spec — the Sheet page in a real browser

Drives `sheet_serve` through Chrome's DevTools protocol with real key
and mouse events, so it covers `sheet.js` and the runtime as a user
meets them: typing, Enter / Tab, arrows, pointing at cells while
writing a formula, function suggestions, charts, paste, and — with the
page's `fetch` replies held back on purpose — that nothing typed or
clicked while a step is on its way is lost or undone, and that a click
inside an iframe takes the keys typed next.

    sheet_serve --port 8014 --host 127.0.0.1 &
    google-chrome --headless=new --remote-debugging-port=9222 \
      --user-data-dir="$(mktemp -d)" about:blank &
    sheet_browser_spec

`CHROME_CDP_URL` (default `http://127.0.0.1:9222`) and `APP_BASE_URL`
(default `http://127.0.0.1:8014`) override the endpoints. The server
must start with an empty sheet. -/

open LeanTea.WebSpec LeanTea.Cdp
open Lean (Json toJson)

namespace SheetBrowserSpec

private def cdp (method : String) (params : Json) : StepM Unit := do
  let d ← read
  try discard <| cdpCommand d.wsUrl method params
  catch e => throw s!"{method}: {e}"

def pause (ms : UInt32) : StepM Unit := liftM (m := IO) (IO.sleep ms)

private def keyCode : String → Nat
  | "Enter" => 13 | "Tab" => 9 | "Escape" => 27 | "Backspace" => 8 | "Delete" => 46
  | "ArrowUp" => 38 | "ArrowDown" => 40 | "ArrowLeft" => 37 | "ArrowRight" => 39
  | "F2" => 113 | _ => 0

/-- Press and release a named key (`Enter`, `ArrowDown`, …). -/
def key (k : String) (shift := false) : StepM Unit := do
  let base : List (String × Json) := [("key", k), ("code", k),
    ("windowsVirtualKeyCode", toJson (keyCode k)), ("modifiers", toJson (if shift then 8 else 0))]
  let down := if k == "Enter" then [("type", "keyDown"), ("text", "\r")] else [("type", "rawKeyDown")]
  cdp "Input.dispatchKeyEvent" (Json.mkObj (down.map (fun (a, b) => (a, Json.str b)) ++ base))
  cdp "Input.dispatchKeyEvent" (Json.mkObj ([("type", Json.str "keyUp")] ++ base))

/-- Type text one character at a time. -/
def typeText (s : String) : StepM Unit := do
  for c in s.toList do
    let ch := c.toString
    cdp "Input.dispatchKeyEvent" (Json.mkObj [("type", "keyDown"), ("key", ch), ("text", ch),
      ("unmodifiedText", ch)])
    cdp "Input.dispatchKeyEvent" (Json.mkObj [("type", "keyUp"), ("key", ch)])

private def center (selector : String) : StepM (Float × Float) := do
  let v ← evaluate ("(() => { const e = document.querySelector(" ++ jsLit selector ++
    "); if (!e) return null; e.scrollIntoView({ block: 'center', inline: 'center' });" ++
    " const r = e.getBoundingClientRect();" ++
    " return [r.left + r.width / 2, r.top + r.height / 2]; })()")
  match v with
  | .arr #[.num x, .num y] => return (x.toFloat, y.toFloat)
  | _ => throw s!"{selector}: no element"

private def mouse (type : String) (x y : Float) (buttons : Nat := 0) : StepM Unit :=
  cdp "Input.dispatchMouseEvent" (Json.mkObj [("type", Json.str type), ("x", toJson x),
    ("y", toJson y), ("button", "left"), ("buttons", toJson buttons), ("clickCount", toJson 1)])

/-- A real mouse click (mousedown, mouseup, click) on an element. -/
def press (selector : String) : StepM Unit := do
  let (x, y) ← center selector
  mouse "mouseMoved" x y
  mouse "mousePressed" x y 1
  mouse "mouseReleased" x y

/-- Press on one element, move to another, release. -/
def dragTo (a b : String) : StepM Unit := do
  let (x0, y0) ← center a
  let (x1, y1) ← center b
  mouse "mouseMoved" x0 y0
  mouse "mousePressed" x0 y0 1
  for i in [1:6] do
    let t := i.toFloat / 5
    mouse "mouseMoved" (x0 + (x1 - x0) * t) (y0 + (y1 - y0) * t) 1
  mouse "mouseReleased" x1 y1

def cellSel (ref : String) : String := s!"td[data-r=\"{ref}\"]"

def cell (ref : String) : StepM String := getText (cellSel ref)

def js (expr : String) : StepM String := do
  match ← evaluate expr with
  | .str s => return s
  | j => return j.compress

def expectEq [ToString α] [BEq α] (what : String) (got want : α) : StepM Unit :=
  unless got == want do throw s!"{what}: got {got}, want {want}"

def active : StepM String := js "document.querySelector('td.active').dataset.r"
def model : StepM String := js "document.getElementById('app').dataset.model"

/-- Wait until every message sent has its page in (up to 10 s). -/
def settled : StepM Unit := do
  pause 50
  let ok ← js ("(async () => { for (let i = 0; i < 200; i++) {" ++
    " if (window.sheetIdle()) return 'idle'; await new Promise(r => setTimeout(r, 50)); }" ++
    " return 'busy'; })()")
  unless ok == "idle" do throw "the page did not settle within 10 s"

/-- Hold every `fetch` reply back by `delay(msg)` milliseconds, after the
    reply arrived: a step that started from a stale model would show up
    as a lost update. Records each message with the model it was sent with. -/
def slowReplies (delay : String) : StepM Unit := do
  discard <| evaluate ("(() => {\n" ++
    "  window.__delay = " ++ delay ++ ";\n" ++
    "  if (window.__slow) return;\n" ++
    "  window.__slow = true; window.__sent = [];\n" ++
    "  const orig = window.fetch;\n" ++
    "  window.fetch = async (u, o) => {\n" ++
    "    const m = decodeURIComponent(String(u).split('msg=')[1] || '');\n" ++
    "    window.__sent.push([m, (o && o.headers && o.headers['X-Model']) || '']);\n" ++
    "    const r = await orig(u, o);\n" ++
    "    await new Promise(res => setTimeout(res, window.__delay(m)));\n" ++
    "    return r;\n" ++
    "  };\n" ++
    "})()")

def paste (tsv : String) : StepM Unit :=
  discard <| evaluate ("(() => { const dt = new DataTransfer(); dt.setData('text/plain', " ++
    jsLit tsv ++ "); document.dispatchEvent(new ClipboardEvent('paste'," ++
    " { clipboardData: dt, bubbles: true })) })()")

def spec : Spec := group "Sheet in a browser" [
  it "the page loads with its script, in the front tab" do
    discard <| evaluate "window.__errors = []; window.addEventListener('error', e => window.__errors.push(e.message))"
    navigate "/"
    waitFor (cellSel "A1")
    cdp "Page.bringToFront" (Json.mkObj [])
    let state ← js ("JSON.stringify({ sheet: typeof window.sheetIdle, step: typeof window.leanTeaStep," ++
      " focus: document.hasFocus(), visible: document.visibilityState, agent: navigator.userAgent," ++
      " scripts: Array.from(document.scripts).map(s => s.src) })")
    IO.println s!"    page: {state}"
    expectEq "sheet.js running" (← js "typeof window.sheetIdle") "function"
  ,
  it "typing and Enter fill a column; a formula points at a dragged range" do
    press (cellSel "A1"); settled
    typeText "Item"; key "Enter"
    for v in ["10", "20", "30"] do typeText v; key "Enter"
    settled
    expectEq "A1:A4" (← ["A1", "A2", "A3", "A4"].mapM cell) ["Item", "10", "20", "30"]
    expectEq "active" (← active) "A5"
    typeText "=SU"
    pause 100
    expectEq "suggestions" (← js "Array.from(document.querySelectorAll('#fn-menu .fn-item')).filter(a => a.style.display !== 'none').map(a => a.dataset.fn).join(',')") "SUM,SUMIF"
    key "Tab"
    dragTo (cellSel "A2") (cellSel "A4")
    expectEq "formula" (← js "document.querySelector('.cell-editor').value") "=SUM(A2:A4"
    typeText ")"; key "Enter"; settled
    expectEq "A5" (← cell "A5") "60"
  ,
  it "shift+arrows select a range; the status bar sums it; a chart draws it" do
    key "ArrowUp"; key "ArrowUp"; key "ArrowUp" (shift := true); key "ArrowUp" (shift := true); settled
    expectEq "range" (← getText "#name-box") "A2:A4"
    expectEq "status" (← getText ".status") "Sum: 60Average: 20Count: 3"
    press "a[data-msg=\"chart:line\"]"; settled
    expectEq "lines" (← js "String(document.querySelectorAll('.chart svg polyline').length)") "1"
  ,
  it "keys typed while replies are slow land in the right cells" do
    slowReplies "m => 300"
    press (cellSel "B1"); settled
    typeText "1"; key "Enter"; typeText "2"; key "Enter"; typeText "34"; key "Enter"
    settled
    expectEq "B1:B3" (← ["B1", "B2", "B3"].mapM cell) ["1", "2", "34"]
    expectEq "active" (← active) "B4"
    key "ArrowRight"; typeText "7"; key "Enter"; settled
    expectEq "after an arrow" (← cell "C4") "7"
    press (cellSel "D2"); typeText "9"; key "Tab"; settled
    expectEq "after a click" [← cell "D2", ← active] ["9", "E2"]
  ,
  it "a toolbar button sent during a move does not undo the move" do
    slowReplies "m => m.startsWith('chart') ? 500 : 100"
    press (cellSel "F1"); settled
    key "ArrowDown"; press "a[data-msg=\"chart:bar\"]"; settled
    let m ← model
    expectEq "active" (m.splitOn "/").head! "F2"
    expectEq "chart kept" (m.endsWith "bar:F2") true
    expectEq "the chart step started from the moved model"
      (← js "window.__sent[window.__sent.length - 1][1].split('/')[0]") "F2"
  ,
  it "an edit, Clear, a paste and a chart removal sent together apply in order" do
    slowReplies "m => 250"
    press (cellSel "G1"); settled
    typeText "5"; key "Enter"
    press "a[data-msg=\"clear\"]"
    paste "x\ty"
    press "a[data-msg=\"chart-del:1\"]"
    press "a[data-msg=\"chart-del:0\"]"
    settled
    expectEq "G1, G2, H2" (← ["G1", "G2", "H2"].mapM cell) ["5", "x", "y"]
    expectEq "charts" (← js "String(document.querySelectorAll('.chart').length)") "0"
    expectEq "no failed step" (← js "String(document.body.textContent.includes('HTTP '))") "false"
  ,
  it "a button held down while a page comes in still works" do
    slowReplies "m => 0"
    press (cellSel "P1"); settled
    typeText "9"; key "Enter"; settled
    press (cellSel "P1"); settled
    let (x, y) ← center "a[data-msg=\"clear\"]"
    mouse "mouseMoved" x y
    mouse "mousePressed" x y 1
    discard <| js "window.leanTeaStep('select:P1').then(() => 'in')"
    mouse "mouseReleased" x y
    settled
    expectEq "P1" (← cell "P1") ""
    -- released somewhere else, it is not a click
    typeText "9"; key "Enter"; settled
    press (cellSel "P1"); settled
    mouse "mouseMoved" x y
    mouse "mousePressed" x y 1
    discard <| js "window.leanTeaStep('select:P1').then(() => 'in')"
    let (x1, y1) ← center (cellSel "P5")
    mouse "mouseMoved" x1 y1 1
    mouse "mouseReleased" x1 y1
    settled
    expectEq "P1 kept" (← cell "P1") "9"
  ,
  it "a paste after keys still waiting goes after them" do
    slowReplies "m => 300"
    press (cellSel "K1"); settled
    typeText "5"; key "Enter"; typeText "6"; key "Enter"
    paste "x"
    settled
    expectEq "K1:K3" (← ["K1", "K2", "K3"].mapM cell) ["5", "6", "x"]
    expectEq "sent" (← js "window.__sent.slice(-3).map(s => s[0].split(':')[0]).join(',')") "set,set,paste"
  ,
  it "a chart button after keys still waiting charts the cell they lead to" do
    press (cellSel "L1"); settled
    typeText "3"; key "Enter"; typeText "4"; key "Enter"
    press "a[data-msg=\"chart:bar\"]"
    settled
    expectEq "L1:L2" (← ["L1", "L2"].mapM cell) ["3", "4"]
    let m ← model
    expectEq "chart on L3" (m.endsWith "bar:L3") true
    discard <| evaluate "window.leanTeaStep('chart-del:0')"
  ,
  it "Clear after keys still waiting clears the cell they lead to" do
    slowReplies "m => 0"
    press (cellSel "M3"); settled
    typeText "z"; key "Enter"; settled
    slowReplies "m => 300"
    press (cellSel "M1"); settled
    typeText "7"; key "Enter"; typeText "8"; key "Enter"
    press "a[data-msg=\"clear\"]"
    settled
    expectEq "M1:M3" (← ["M1", "M2", "M3"].mapM cell) ["7", "8", ""]
  ,
  it "function suggestions work the same for keys typed while a move is on its way" do
    slowReplies "m => 0"
    press (cellSel "Q1"); settled
    typeText "1"; key "Enter"; typeText "2"; key "Enter"; settled
    slowReplies "m => 300"
    press (cellSel "R1"); settled
    /- No waiting in between: everything after ArrowRight is held. -/
    key "ArrowRight"; typeText "=SU"; key "Tab"; typeText "Q1:Q2)"; key "Enter"
    typeText "=COU"; key "ArrowDown"; key "Enter"; typeText "Q1:Q2)"; key "Enter"
    typeText "=MA"; key "Escape"; typeText "X(Q1:Q2)"; key "Enter"
    settled
    let m ← model
    unless (m.splitOn "S1:%3DSUM%28Q1%3AQ2%29").length > 1 do throw s!"S1 formula: model {m}"
    expectEq "S1:S3" (← ["S1", "S2", "S3"].mapM cell) ["3", "2", "2"]
    expectEq "T1:T3 untouched" (← ["T1", "T2", "T3"].mapM cell) ["", "", ""]
    expectEq "active" (← active) "S4"
  ,
  it "inside an iframe, a click on a cell takes the keys typed next" do
    /- A page on the same origin that holds the sheet in a frame, with
       the focus left on the outer page: the click has to move it. -/
    navigate "/frame-host"
    discard <| evaluate ("(() => { document.body.innerHTML = '<input id=\"outer\">" ++
      "<iframe id=\"f\" src=\"/\" style=\"width:900px;height:500px;border:0\"></iframe>' })()")
    let ready ← js ("(async () => { for (let i = 0; i < 200; i++) {" ++
      " const w = document.getElementById('f').contentWindow;" ++
      " if (w && w.sheetIdle && w.document.querySelector('td[data-r=\"A1\"]')) return 'ready';" ++
      " await new Promise(r => setTimeout(r, 50)); } return 'missing'; })()")
    expectEq "frame" ready "ready"
    discard <| evaluate "document.getElementById('outer').focus()"
    let pos ← evaluate ("(() => { const f = document.getElementById('f'), o = f.getBoundingClientRect();" ++
      " const r = f.contentDocument.querySelector('td[data-r=\"A1\"]').getBoundingClientRect();" ++
      " return [o.left + r.left + r.width / 2, o.top + r.top + r.height / 2]; })()")
    let (x, y) ← match pos with
      | .arr #[.num x, .num y] => pure (x.toFloat, y.toFloat)
      | j => throw s!"A1 in the frame: {j.compress}"
    mouse "mouseMoved" x y
    mouse "mousePressed" x y 1
    mouse "mouseReleased" x y
    typeText "=6*7"; key "Enter"
    let fr := "document.getElementById('f').contentWindow"
    let idle ← js ("(async () => { const w = " ++ fr ++ "; for (let i = 0; i < 200; i++) {" ++
      " await new Promise(r => setTimeout(r, 50)); if (w.sheetIdle()) return 'idle'; }" ++
      " return 'busy'; })()")
    expectEq "frame settled" idle "idle"
    expectEq "A1 in the frame" (← js (fr ++ ".document.querySelector('td[data-r=\"A1\"]').textContent")) "42"
    expectEq "active in the frame" (← js (fr ++ ".document.querySelector('td.active').dataset.r")) "A2"
]

end SheetBrowserSpec

def main : IO Unit := do
  let cdpBase := (← IO.getEnv "CHROME_CDP_URL").getD "http://127.0.0.1:9222"
  let appBase := (← IO.getEnv "APP_BASE_URL").getD "http://127.0.0.1:8014"
  let d ← Driver.openFresh cdpBase appBase
  let code ← try runSpec d SheetBrowserSpec.spec finally d.close
  if code != 0 then IO.Process.exit code.toUInt8
