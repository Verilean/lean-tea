import LeanTea
import Diagram.Store
import Diagram.Mcp
import Diagram.Guard
import Diagram.Icons

/-! # diagram_serve — a diagram editor where the text and the picture are one

The page shows a diagram twice: as a picture to work on with the mouse,
on a grid boxes snap to, and as its Mermaid text beside it. A change on
either side shows on the other at once: typing redraws the picture, and
dragging, linking, renaming or grouping rewrites only the lines that
change (`Diagram.Edit`). Diagrams are kept by name with a
revision; a change is made from the revision its author read, so a
change made meanwhile elsewhere (another page, an AI over MCP) is never
written over: the page says so and lets the person choose.

    diagram_serve [--port N] [--host ADDR] [--data DIR] [--icons DIR] [--allow-host NAME]...

It listens on 127.0.0.1 unless `--host` says otherwise; there is no
sign-in, so put it behind `auth_proxy` before listening elsewhere. On a
loopback address it answers only requests for `localhost`, `127.0.0.1`
or `[::1]`, plus the names given with `--allow-host` (421 otherwise).
Requests that change something must be `application/json`, which a
page on another site cannot send without asking first.

With `LEANTEA_API_TOKEN` (or `LEANTEA_API_TOKEN_FILE`) set, every
request but `/mcp` (the page, its script, styles and icons, and the
API) must carry `Authorization: Bearer TOKEN`, or is answered 401
(`Diagram.Guard`). The page is never given the token: a host that
embeds the editor adds it to each request it forwards.

With `--data DIR` each diagram is the file `DIR/NAME.mmd`. With
`--icons DIR`, the icon packs there (Iconify JSON) join the built-in
ones (`infra`, `cloud`, `circuit`, `logic`); the page draws them with
only plain shape elements and attributes, so a pack cannot run script.
People add their own symbols from the page too (`Diagram.Icons`), kept
in `DIR/.icons` with `--data`. A cloud provider's official icon set is
not shipped: whoever wants it downloads it under its terms and adds it
from the page or with `--icons`.

## API (JSON)

* `GET  /api/list` → `{diagrams: [{name, rev}]}`
* `GET  /api/get?name=N` → `{name, source, rev, by, scene}` (rev 0: none yet)
* `GET  /api/wait?name=N&rev=R` → `{rev}` once N is at another revision (≤ 25 s)
* `GET  /api/history?name=N` → `{revisions: [{rev, by, at}]}`; with `&rev=R`, that revision's `source`
  (the last 100 are kept, in `DIR/.history/NAME.jsonl` with `--data`)
* `POST /api/save {name, source, baseRev}` → `{rev, scene}`, or 409
  `{error, rev, source, by}` with what is there now
* `POST /api/remove {name, baseRev}`
* `POST /api/scene {source}` → the picture of a text (`Diagram.scene`)
* `POST /api/op {source, op}` or `{source, ops}` → `{source, scene, id, made}`:
  one edit, or several made as one change (`Diagram.applyOps`)
* `POST /api/layout {source, fresh, ids?}` → `{source, scene}` (only `ids`, when given)
* `GET  /api/icons` → `{stamp, packs: [{prefix, url, added?}]}`; `GET /icons/PREFIX.json` is the pack.
  `stamp` goes up whenever a pack is added to and never comes back, across restarts with
  `--data`; `/api/wait` takes `&icons=STAMP` and returns when it moves on, with `icons`
* `POST /api/icons {prefix, icons: {NAME: {body, width?, height?}}}` or `{pack}` (Iconify
  JSON) → `{prefix, icons, url, stamp}`: symbols added to a pack of their own (not a built-in or
  `--icons` one; an icon of the same name is replaced). Each icon is kept with its own size
  (its own, else the pack's, else 24 by 24) and its view moved to 0,0, so adding never changes
  the icons already there; 400 when a body holds anything but plain shape elements and attributes

## Who made a change

Each revision keeps who made it: `page` or `mcp`. A host that signs
people (or an AI's principal) in itself names them with the header
`X-Diagram-Author: NAME` on the requests it forwards, and the revision
says `page:NAME` or `mcp:NAME` (1 to 64 printable characters; anything
else is left out). The header is taken as the host sends it, so a host
that names authors removes any such header coming from the browser.

## Proposals

With `LEANTEA_MCP_MODE=propose`, an AI's writes over MCP
(`diagram_set`, `diagram_edit`, `diagram_layout`) are held as proposals
instead of saved, and `diagram_remove` is refused. The page shows them;
a person looks at the picture, then accepts (a save from the revision
the proposal was made on, refused if the diagram moved meanwhile) or
rejects it. A diagram holds 20 proposals (an older one is dropped) and
keeps what became of the latest 50: who proposed each, its outcome
(`accepted`, `rejected`, or `dropped`), who decided (the page's
author, as for a save; `limit` for one dropped) and when. With
`--data`, both are kept in `DIR/.proposals/NAME.json` across restarts.

* `GET  /api/proposals?name=N` → `{props, proposals: [{id, baseRev, by,
  at, source, scene}], decided: [{id, baseRev, by, at, outcome,
  decidedBy, decidedAt, rev?}]}` (`rev`, the revision saved, for one
  accepted)
* `POST /api/proposal/accept {name, id}` → `{rev}`, or 409 as a save.
  In three steps, each written down before the next: the accept is
  begun on the proposal (who, when; refused with nothing changed when
  that cannot be written), the diagram is saved, the decision is
  written. When the last fails, 500 `{rev, error}`: the diagram is
  saved as `rev`; the next change to that diagram's proposals, or
  opening the store again, finds that save in the history (the
  proposal's text, saved after the accept began, as accepted by the one
  who began it) and records the decision with that revision. Only an
  accept begun is ever decided this way, never the same text saved
  otherwise; one begun whose save is not found (stopped in between)
  simply waits again.
* `POST /api/proposal/reject {name, id}`; 500 when the decision cannot
  be written (then nothing changed). A proposal is likewise refused
  when it cannot be written. With `--data`, a change to proposals is
  written to disk before it is made, so a decision a page was told of
  is never lost, and `props` never goes back, across a restart.
* After a restart (every diagram gets a new revision), a proposal whose
  diagram still has the text it was made from (by its SHA-256) is made
  from the new revision and can be accepted; one whose diagram changed
  meanwhile, here or on disk, can only be rejected.
* `GET  /api/wait?name=N&rev=R&props=P` also returns when the proposals
  move on from `P` (the `props` a previous answer gave). `props` goes up
  on every change to the proposals of `N` and never comes back, so a
  host that waits on it and then reads `decided` sees each decision.
  With `&all=A`, it also returns when the proposals of any name move on
  from `A` (the `allProps` an answer gave).
* `GET  /api/list` → `{allProps, diagrams: [{name, rev, pending}]}`:
  the diagrams, and names an AI proposed a new diagram under, which are
  not saved yet (`rev` 0), with how many proposals wait on each. The
  page lists them all, so a person finds a proposal made under a name
  nobody has open; accepting it there makes the diagram. It also gives
  `proposalNames: [{name, pending, decided, decidedTotal, props}]`:
  every name with proposals or decisions kept, saved or not, so a host
  that keeps an audit finds a decision on a name that was never saved
  (a new diagram proposed, then rejected), which `diagrams` does not
  list. A name not in it has no proposal waiting and no decision kept.
* `decidedTotal` (also in `/api/proposals`) counts the decisions made
  on a name; only the latest 50 are kept in `decided`, so a host that has
  recorded fewer than `decidedTotal - decided` older ones knows it missed
  some. It is every decision ever made when `decidedTotalExact` is true.
  It is false for a name whose proposals were saved, 50 decisions full,
  by a server that did not count them yet: older ones may have gone
  uncounted, so `decidedTotal` is then the fewest there were, and it
  stays false for that name.
* `props` (per name) and `allProps` never go back. With `--data` that
  holds across restarts too: the stamps on disk count toward where the
  clock starts, so a stamp read before a restart is below every stamp
  handed out after it. Without `--data` nothing is kept over a restart.

## MCP

`POST /mcp` serves the same diagrams to an AI (`Diagram.Mcp`):
`diagram_list`, `diagram_get`, `diagram_set`, `diagram_edit`,
`diagram_layout`, `diagram_remove`. Its changes show in open pages at
once. On loopback it needs no token unless `LEANTEA_MCP_TOKEN` (or
`LEANTEA_MCP_TOKEN_FILE`) sets one; listening elsewhere, MCP is only
served with a token. Requests with an `Origin` header are refused. -/

open LeanTea LeanTea.Net.Http LeanTea.Net.Server Diagram
open Lean (Json)

namespace DiagramServe

private def styles : String := include_str "diagram.css"
private def script : String := include_str "diagram.js"

/-- The icon packs that come with the editor (Iconify JSON), drawn for
    it: infrastructure (`infra:`), cloud services in no provider's style
    (`cloud:`: regions, networks, managed services), electrical symbols
    (`circuit:`) and
    digital logic (`logic:`: gates, flip-flops, latches, multiplexers).
    Mermaid draws `@{ icon: "infra:server" }` the same way once a page
    registers the pack. -/
private def builtinPacks : List (String × String) :=
  [("infra", include_str "icons/infra.json"), ("cloud", include_str "icons/cloud.json"),
   ("circuit", include_str "icons/circuit.json"), ("logic", include_str "icons/logic.json")]

/-- Icon packs a team adds with `--icons DIR`: every `*.json` there in
    Iconify's format, named by its `prefix`. -/
def loadPacks (dir : Option System.FilePath) : IO (List (String × String)) := do
  let some d := dir | return builtinPacks
  let mut out := builtinPacks
  for e in ← d.readDir do
    if e.fileName.endsWith ".json" then
      let text ← IO.FS.readFile e.path
      match Json.parse text with
      | .ok j =>
        match j.getObjVal? "prefix", j.getObjVal? "icons" with
        | .ok (.str pfx), .ok (.obj _) =>
          if validName pfx && !(out.any (·.1 == pfx)) then out := out ++ [(pfx, text)]
          else IO.eprintln s!"diagram_serve: {e.path}: prefix {pfx} is taken or not a plain name"
        | _, _ => IO.eprintln s!"diagram_serve: {e.path}: not an icon pack (no prefix or icons)"
      | .error err => IO.eprintln s!"diagram_serve: {e.path}: {err}"
  return out

private def indexHtml : String :=
  "<!DOCTYPE html>\n<html lang=\"en\">\n<head>\n<meta charset=\"UTF-8\">\n" ++
  "<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">\n" ++
  "<title>Diagram</title>\n<link rel=\"stylesheet\" href=\"diagram.css\">\n</head>\n" ++
  "<body>\n<div id=\"app\"></div>\n<script src=\"diagram.js\"></script>\n</body>\n</html>\n"

private def asset (contentType body : String) : Response :=
  { status := .ok, headers := #[("content-type", contentType), ("cache-control", "no-store")],
    body := body.toUTF8 }

private def jStr (j : Json) (k : String) : String :=
  match j.getObjVal? k with | .ok (.str s) => s | _ => ""

private def jNat (j : Json) (k : String) : Nat :=
  match j.getObjVal? k with
  | .ok (.num n) => if n.exponent == 0 && n.mantissa ≥ 0 then n.mantissa.toNat else 0
  | _ => 0

private def conflictJson (now : Option Entry) : Json :=
  match now with
  | some e => Json.mkObj [("error", "changed meanwhile"), ("rev", e.rev), ("source", e.source), ("by", e.by_)]
  | none => Json.mkObj [("error", "changed meanwhile"), ("rev", 0), ("source", Json.null), ("by", Json.null)]

/-- The answer to a save, for the page and for MCP. -/
def saveAnswer (r : SaveResult) (source : String) : Response :=
  match r with
  | .saved rev => Response.json .ok (Json.mkObj [("rev", rev), ("scene", scene source)])
  | .conflict now => Response.json .conflict (conflictJson now)
  | .refused why => Response.jsonError .badRequest why

def handler (store : Store) (packs : List (String × String)) (added : Diagram.Icons.Added)
    (mcp : Option (String → LeanTea.Mcp.HttpHandler)) (req : Request) : IO Response := do
  if req.path == "/mcp" then
    match mcp with
    | some h => return ← h (authorBy "mcp" (req.header? "x-diagram-author")) req
    | none => return Response.text .forbidden "mcp: not served on this address without a token\n"
  let isJson := (req.header? "content-type").any (·.startsWith "application/json")
  let body : Json :=
    if req.method == "POST" && isJson then
      ((String.fromUTF8? req.body).bind (Json.parse · |>.toOption)).getD Json.null
    else Json.null
  let param (k : String) := (LeanTea.Rpc.lookupParam req.query k).getD ""
  if req.method == "POST" && !isJson then
    return Response.jsonError .unsupportedMediaType "send application/json"
  match req.method, req.path with
  | "GET", "/" => return Response.html .ok indexHtml
  | "GET", "/diagram.js" => return asset "application/javascript" script
  | "GET", "/diagram.css" => return asset "text/css" styles
  | "GET", "/api/icons" =>
    let mine ← added.list
    return Response.json .ok (Json.mkObj [("stamp", ← added.stamp.get), ("packs", Json.arr (
      packs.toArray.map (fun (p, _) => Json.mkObj [("prefix", p), ("url", "icons/" ++ p ++ ".json")]) ++
      mine.toArray.map (fun (p, j) => Json.mkObj [("prefix", p),
        ("url", s!"icons/{p}.json?v={Diagram.Icons.packStamp j}"), ("added", true)])))])
  | "POST", "/api/icons" =>
    /- Symbols a person adds: `{prefix, icons: {name: {body, width?, height?}}}`,
       or a whole pack in Iconify's JSON as `{pack}`. -/
    let (pfx, icons, pack) := match body.getObjVal? "pack" with
      | .ok pk => (jStr pk "prefix", (pk.getObjVal? "icons").toOption.getD Json.null, pk)
      | .error _ => (jStr body "prefix", (body.getObjVal? "icons").toOption.getD Json.null, Json.null)
    match Diagram.Icons.iconsOf icons pack with
    | .error e => return Response.jsonError .badRequest e
    | .ok list =>
      match ← added.add (packs.map (·.1)) pfx list with
      | .error e => return Response.jsonError .badRequest e
      | .ok n => return Response.json .ok (Json.mkObj [("prefix", pfx), ("icons", n),
          ("url", s!"icons/{pfx}.json?v={← added.stamp.get}"), ("stamp", ← added.stamp.get)])
  | "GET", "/api/list" =>
    let ds ← store.listAll
    return Response.json .ok (Json.mkObj [("allProps", ← store.allProposalStamp),
      ("diagrams", Json.arr (ds.map fun (n, r, c) => Json.mkObj [("name", n), ("rev", r), ("pending", c)])),
      ("proposalNames", Json.arr ((← store.proposalNames).map fun (n, ps) =>
        Json.mkObj [("name", n), ("pending", ps.pending.size), ("decided", ps.decided.size),
          ("decidedTotal", ps.decidedTotal), ("decidedTotalExact", ps.totalExact), ("props", ps.stamp)]))])
  | "GET", "/api/get" =>
    let name := param "name"
    match ← store.get? name with
    | some e => return Response.json .ok (Json.mkObj [("name", name), ("source", e.source),
        ("rev", e.rev), ("by", e.by_), ("scene", scene e.source)])
    | none => return Response.json .ok (Json.mkObj [("name", name), ("source", ""), ("rev", 0),
        ("by", Json.null), ("scene", Json.null)])
  | "GET", "/api/history" =>
    let revs ← store.revisions (param "name")
    match (param "rev").toNat? with
    | some r =>
      match revs.find? (·.rev == r) with
      | some v => return Response.json .ok (Json.mkObj [("rev", v.rev), ("by", v.by_), ("at", v.at_), ("source", v.source)])
      | none => return Response.jsonError .notFound "no such revision"
    | none => return Response.json .ok (Json.mkObj [("revisions", Json.arr (revs.map fun v =>
        Json.mkObj [("rev", v.rev), ("by", v.by_), ("at", v.at_)]))])
  | "GET", "/api/wait" =>
    let name := param "name"
    let icons := (param "icons").toNat?
    let rev ← store.waitChange name ((param "rev").toNat?.getD 0) (stamp := (param "props").toNat?)
      (all := (param "all").toNat?)
      (elsewhere := match icons with
        | some st => do pure ((← added.stamp.get) != st)
        | none => pure false)
    return Response.json .ok (Json.mkObj [("rev", rev), ("props", ← store.proposalStamp name),
      ("allProps", ← store.allProposalStamp), ("icons", ← added.stamp.get)])
  | "GET", "/api/proposals" =>
    let name := param "name"
    let ps ← store.proposalsOf name
    return Response.json .ok (Json.mkObj [("props", ps.stamp),
      ("proposals", Json.arr (ps.pending.map fun p => Json.mkObj [("id", p.id), ("baseRev", p.baseRev), ("by", p.by_),
        ("at", p.at_), ("source", p.source), ("scene", scene p.source)])),
      ("decided", Json.arr (ps.decided.map decisionJson)), ("decidedTotal", ps.decidedTotal),
        ("decidedTotalExact", ps.totalExact)])
  | "POST", "/api/proposal/accept" =>
    match ← store.accept (jStr body "name") (jNat body "id") (authorBy "page" (req.header? "x-diagram-author")) with
    | .accepted rev => return Response.json .ok (Json.mkObj [("rev", rev)])
    | .notSaved (.conflict now) => return Response.json .conflict (conflictJson now)
    | .notSaved (.refused why) => return Response.jsonError .badRequest why
    | .notSaved (.saved rev) => return Response.json .ok (Json.mkObj [("rev", rev)])
    | .unrecorded rev why =>
      return Response.json .internalServerError (Json.mkObj [("rev", rev),
        ("error", s!"saved as revision {rev}, but the decision was not kept: {why}")])
  | "POST", "/api/proposal/reject" =>
    match ← store.reject (jStr body "name") (jNat body "id") (authorBy "page" (req.header? "x-diagram-author")) with
    | .ok true => return Response.json .ok (Json.mkObj [("rejected", true)])
    | .ok false => return Response.jsonError .notFound "no such proposal"
    | .error why => return Response.jsonError .internalServerError why
  | "POST", "/api/save" =>
    let source := jStr body "source"
    return saveAnswer (← store.save (jStr body "name") source (jNat body "baseRev")
      (authorBy "page" (req.header? "x-diagram-author"))) source
  | "POST", "/api/remove" =>
    match ← store.remove (jStr body "name") (jNat body "baseRev") with
    | .saved _ => return Response.json .ok (Json.mkObj [("removed", true)])
    | .conflict now => return Response.json .conflict (conflictJson now)
    | .refused why => return Response.jsonError .badRequest why
  | "POST", "/api/scene" => return Response.json .ok (scene (jStr body "source"))
  | "POST", "/api/op" =>
    let source := jStr body "source"
    let ops := match body.getObjVal? "ops" with
      | .ok (.arr xs) => xs
      | _ => #[body.getObjValD "op"]
    match applyOps source ops with
    | .ok (out, made) => return Response.json .ok (Json.mkObj [("source", out), ("scene", scene out),
        ("id", match made.back? with | some (_, i) => Json.str i | none => Json.null),
        ("made", Json.arr (made.map fun (k, i) => Json.mkObj [("op", k), ("id", i)]))])
    | .error e => return Response.jsonError .badRequest e
  | "POST", "/api/layout" =>
    let fresh := match body.getObjVal? "fresh" with | .ok (.bool b) => b | _ => false
    let ids := match body.getObjVal? "ids" with
      | .ok (.arr xs) => xs.filterMap fun x => match x with | .str s => some s | _ => none
      | _ => #[]
    match (if ids.isEmpty then layoutAll (jStr body "source") fresh else layoutSome (jStr body "source") ids) with
    | .ok out => return Response.json .ok (Json.mkObj [("source", out), ("scene", scene out)])
    | .error e => return Response.jsonError .badRequest e
  | "GET", path =>
    if path.startsWith "/icons/" && path.endsWith ".json" then
      let name := ((path.drop 7).dropEnd 5).toString
      match packs.find? (·.1 == name) with
      | some (_, body) => return asset "application/json" body
      | none =>
        match (← added.list).lookup name with
        | some j => return asset "application/json" j.compress
        | none => return Response.notFound
    else return Response.notFound
  | _, _ => return Response.notFound

private structure Args where
  icons : Option String := none
  port : UInt16 := 8016
  host : String := "127.0.0.1"
  data : Option String := none
  allowHosts : List String := []

private partial def parseArgs (xs : List String) (a : Args) : Args :=
  match xs with
  | "--port" :: v :: rest => parseArgs rest { a with port := (v.toNat?.getD 8016).toUInt16 }
  | "--host" :: v :: rest => parseArgs rest { a with host := v }
  | "--data" :: v :: rest => parseArgs rest { a with data := some v }
  | "--icons" :: v :: rest => parseArgs rest { a with icons := some v }
  | "--allow-host" :: v :: rest => parseArgs rest { a with allowHosts := a.allowHosts ++ [v] }
  | _ :: rest => parseArgs rest a
  | [] => a

def serveMain (args : List String) : IO Unit := do
  let a := parseArgs args {}
  let store ← Store.open (a.data.map System.FilePath.mk)
  if let some d := a.data then IO.println s!"diagram_serve: saving to {d}"
  IO.println s!"diagram_serve: http://{a.host}:{a.port}/"
  let loopback := a.host == "localhost" || a.host.startsWith "127."
  let token ← LeanTea.Mcp.tokenFromEnv
  /- With LEANTEA_MCP_MODE=propose, an AI's writes wait for a person. -/
  let propose := (← IO.getEnv "LEANTEA_MCP_MODE") == some "propose"
  if propose then IO.println "diagram_serve: MCP writes are held as proposals"
  let mcp : Option (String → LeanTea.Mcp.HttpHandler) :=
    if loopback || token.isSome then
      some fun by_ => LeanTea.Mcp.httpHandler (McpTools.handler store by_ propose)
        { token, loopbackOnly := loopback && a.allowHosts.isEmpty }
    else none
  if mcp.isNone then IO.eprintln "diagram_serve: MCP is off: listening beyond loopback needs LEANTEA_MCP_TOKEN"
  else IO.println s!"diagram_serve: MCP at http://{a.host}:{a.port}/mcp{if token.isSome then " (token required)" else ""}"
  let packs ← loadPacks (a.icons.map System.FilePath.mk)
  let apiToken ← apiTokenFromEnv
  let added ← Diagram.Icons.Added.open (a.data.map System.FilePath.mk) (some store.changed)
  let h := handler store packs added mcp
  let h := match apiToken with
    | some t => requireToken t h
    | none => h
  if apiToken.isSome then IO.println "diagram_serve: the page and its API need a token"
  let h := if loopback || !a.allowHosts.isEmpty then
      allowHosts ((if loopback then loopbackHosts else []) ++ a.allowHosts) h
    else h
  serveConcurrent a.port a.host h

end DiagramServe

def main (args : List String) : IO Unit := DiagramServe.serveMain args
