module

public import LeanTea
public import Sheet.App
public import Sheet.Store

public section

/-! # sheet_serve — HTTP server for the spreadsheet.

Same shape as `counter_web`: serves a static HTML shell at `/`,
swaps in the runtime + initial model on first paint, then handles
`/api/step` for each `Msg`. The model rides in `X-Model`.

    sheet_serve [--port N] [--host ADDR] [--data DIR] [--allow-host NAME]...

It listens on 127.0.0.1 unless `--host` says otherwise; there is no
sign-in, so put it behind `auth_proxy` before listening elsewhere. On a
loopback address it answers only requests for `localhost`, `127.0.0.1`
or `[::1]`, plus the names given with `--allow-host`; any other `Host`
gets 421 (against DNS rebinding).

With `--data DIR` every step is saved to `DIR/sheet.model`
(`Sheet.Store`) and read back at startup, so the sheet survives closing
the page and restarting the server. Without it the sheet lives in
memory only. -/

open LeanTea LeanTea.Net.Http LeanTea.Net.Server

namespace SheetServe

/-- The page's look and its spreadsheet behaviour (keys, drag, editing
    in the cell); see `sheet.js`. -/
private def styles : String := include_str "sheet.css"
private def script : String := include_str "sheet.js"

/-- The page shell. The TEA runtime swaps `#app`'s `innerHTML` and the
    `X-Model` header on every step. -/
private def indexHtml (initialBody initialModel : String) : String :=
  "<!DOCTYPE html>\n" ++
  "<html lang=\"en\">\n<head>\n" ++
  "<meta charset=\"UTF-8\">\n" ++
  "<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">\n" ++
  "<title>Sheet</title>\n" ++
  "<link rel=\"stylesheet\" href=\"/sheet.css\">\n" ++
  "</head>\n<body>\n" ++
  s!"<div id=\"app\" data-model=\"{initialModel}\">{initialBody}</div>\n" ++
  "<script src=\"/runtime.js\"></script>\n" ++
  "<script src=\"/sheet.js\"></script>\n" ++
  "</body>\n</html>\n"

private def asset (contentType body : String) : Response :=
  { status := .ok,
    headers := #[("content-type", contentType), ("cache-control", "no-store")],
    body := body.toUTF8 }

/-! ## Handler. -/

/-- The sheet a fresh page starts from, and where it is saved. -/
structure Store where
  model : Std.Mutex Sheet.Model
  dir   : Option System.FilePath := none

/-- Keep `m` as the current sheet and save it. One step at a time, so
    an older sheet cannot be written after a newer one. A failed save is
    logged; the page keeps working from its own copy. -/
def Store.remember (s : Store) (m : Sheet.Model) : IO Unit :=
  s.model.atomically do
    set m
    if let some dir := s.dir then
      try Sheet.Store.save dir m
      catch e => IO.eprintln s!"sheet_serve: could not save to {dir}: {e}"

def handler (store : Store) (req : Request) : IO Response := do
  match req.path with
  | "/" =>
    let m ← store.model.atomically get
    let (encoded, body) := WebApp.step Sheet.app (some (Sheet.app.encodeModel m)) none
    return Response.html .ok (indexHtml body encoded)
  | "/runtime.js" => return asset "application/javascript" WebApp.runtimeJs
  | "/sheet.js" => return asset "application/javascript" script
  | "/sheet.css" => return asset "text/css" styles
  | "/api/step" =>
    /- Only a step that carries the page's model may change the saved
       sheet. Without one, `WebApp.step` starts from an empty sheet, and a
       cross-site `<img src=…/api/step>` (which cannot set this header)
       would otherwise save that over the user's sheet. -/
    let oldEnc? := req.header? "x-model" |>.filter (Sheet.app.decodeModel · |>.isSome)
    let oldEnc := oldEnc?.getD ""
    let msgRaw := LeanTea.Rpc.lookupParam req.query "msg" |>.getD ""
    /- POST body for form submits comes through as `ref=…&formula=…`. -/
    let msg :=
      if msgRaw == "set" then
        let body := match String.fromUTF8? req.body with | some s => s | none => ""
        "set:" ++ body
      else if msgRaw.isEmpty then ""
      else msgRaw
    let (encoded, html) := WebApp.step Sheet.app (some oldEnc) (some msg)
    if oldEnc?.isSome then
      match Sheet.app.decodeModel encoded with
      | some m => store.remember m
      | none   => pure ()
    return {
      status := .ok,
      headers := #[("content-type", "text/html"),
                   ("cache-control", "no-store"),
                   ("x-model", encoded)],
      body := html.toUTF8
    }
  | _ => return Response.notFound

private structure Args where
  port : UInt16 := 8003
  host : String := "127.0.0.1"
  data : Option String := none
  allowHosts : List String := []

private partial def parseArgs (xs : List String) (a : Args) : Args :=
  match xs with
  | "--port" :: v :: rest =>
    parseArgs rest { a with port := (v.toNat?.getD 8003).toUInt16 }
  | "--host" :: v :: rest => parseArgs rest { a with host := v }
  | "--data" :: v :: rest => parseArgs rest { a with data := some v }
  | "--allow-host" :: v :: rest => parseArgs rest { a with allowHosts := a.allowHosts ++ [v] }
  | _ :: rest => parseArgs rest a
  | []        => a

def serveMain (args : List String) : IO Unit := do
  let a := parseArgs args {}
  let dir := a.data.map System.FilePath.mk
  let mut init := Sheet.app.init
  if let some d := dir then
    let (saved, warning) ← Sheet.Store.load d
    if let some w := warning then IO.eprintln s!"sheet_serve: {w}"
    init := saved.getD init
    IO.println s!"sheet_serve: saving to {Sheet.Store.path d}"
  let store : Store := { model := ← Std.Mutex.new init, dir }
  IO.println s!"sheet_serve: http://{a.host}:{a.port}/"
  /- On loopback, only loopback names (and `--allow-host` ones): a page
     whose own name resolves to 127.0.0.1 (DNS rebinding) is refused. -/
  let loopback := a.host == "localhost" || a.host.startsWith "127."
  let h := handler store
  let h := if loopback || !a.allowHosts.isEmpty then
      allowHosts ((if loopback then loopbackHosts else []) ++ a.allowHosts) h
    else h
  serveConcurrent a.port a.host h

end SheetServe

def main (args : List String) : IO Unit := SheetServe.serveMain args
