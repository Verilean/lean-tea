import LeanTea.GraphQL
import LeanTea.GraphQL.Browser
import Tests.GraphQLClientApi
import LeanTea.Net.Server
import LeanTea.WebSpec

/-! # The generated GraphQL client in a real browser

Serves a page with the client for `Tests.GraphQLClientApi` and calls it
through Chrome's DevTools protocol:

    google-chrome --headless=new --remote-debugging-port=9222 \
      --user-data-dir="$(mktemp -d)" about:blank &
    graphql_browser_spec

`CHROME_CDP_URL` (default `http://127.0.0.1:9222`) is where Chrome is. -/

open Lean (Json ToJson FromJson)
open LeanTea LeanTea.GraphQL LeanTea.WebSpec GraphQLClientSpec

namespace GraphQLBrowserSpec

def nosuchStream : Subscription NoArgs Nat := ⟨"nosuchStream"⟩

def ops : List (Except String BrowserOp) :=
  [items.browser, args.browser, find.browser, item.browser, add.browser, added.browser, ticks.browser,
   nosuch.browser, nosuchStream.browser]

def page (client : String) : String :=
  "<!doctype html><meta charset=utf-8><title>t</title><script>" ++ client ++ "</script><p id=ready>ready</p>"

/-- `e` is the body of an async function; its result comes back as JSON. -/
def run (e : String) : StepM Json := evaluate ("(async () => {" ++ e ++ "})()")

def expect (what : String) (ok : Bool) (got : Json) : StepM Unit :=
  unless ok do throw s!"{what}: got {got.compress}"

/-- The value that `e` gives, read as Lean reads it. -/
def value [FromJson α] (e : String) : StepM α := do
  let j ← run e
  match FromJson.fromJson? j with
  | .ok a => return a
  | .error why => throw s!"{why}: {j.compress}"

/-- What `e` throws. -/
def thrown (e : String) : StepM Json :=
  run ("try { await " ++ e ++ "; return 'nothing' } catch (e) { return { message: e.message, errors: e.errors, data: e.data } }")

def text (j : Json) : String := (j.getObjValAs? String "message").toOption.getD j.compress
def hasSub (s sub : String) : Bool := (s.splitOn sub).length > 1

def eventually (what : String) (p : IO Bool) : StepM Unit := do
  for _ in [0:500] do
    if ← (p : IO Bool) then return
    (IO.sleep 10 : IO Unit)
  throw s!"{what}: not within 5 s"

/-! ## What ends up in the script -/

structure «Bad</script><script>window.embedded = 1</script>» where
  a : Nat
  deriving ToJson, FromJson, Schema

structure BadArgs where
  filter : «Bad</script><script>window.embedded = 1</script>»
  deriving ToJson, FromJson, Schema

structure BadField where
  «a</script>» : Nat
  deriving ToJson, FromJson, Schema

structure BadFieldArgs where
  filter : BadField
  deriving ToJson, FromJson, Schema

/-- An operation written by hand, with markup wherever there is text. -/
def marked : BrowserOp :=
  let s := "</script><script>window.embedded = 1</script><!--<script>"
  { name := "marked", kind := .query, document := s, shape := Json.mkObj [(s, .str s)], stub := s }

def markedClient : Except String String :=
  browserClient [.ok marked] (url := "/x?</script><script>window.embedded = 1</script>") (name := "marked")

def refused (r : Except String α) : Bool := r matches .error _

def spec (topic : Topic Item) := group "GraphQL client in a browser" [
  it "every kind of value comes back as Lean writes it" do
    waitFor "#ready"
    let got : List Item ← value "return await api.items()"
    expect "items" (got == sample) (Lean.toJson got)
    let got : List Args ← value "return await api.args()"
    expect "args" (got == sampleArgs) (Lean.toJson got)
  ,
  it "arguments arrive as they were" do
    let j ← run "return await api.find({ range: { low: 1, high: null }, colors: ['red', 'green'], text: 'a\"b' })"
    expect "find" (j == .str s!"1-none {repr [Color.red, .green]} (some a\"b)") j
  ,
  it "a null result, and a mutation" do
    let j ← run "return await api.item({ id: 3 })"
    expect "item 3" j.isNull j
    let made : Item ← value "return await api.add({ id: 5 })"
    expect "add" (made == new 5) (Lean.toJson made)
  ,
  it "the server's errors are thrown, with their path" do
    let j ← thrown "api.item({ id: 13 })"
    expect "resolver" (text j == "GraphQL item: unlucky" && hasSub j.compress "\"path\":[\"item\"]") j
    let j ← thrown "api.nosuch()"
    expect "unknown field" (hasSub (text j) "Cannot query field") j
    let j ← thrown "api.item({ id: 'x' })"
    expect "wrong argument" (hasSub (text j) "GraphQL item: ") j
  ,
  it "an answer that is not GraphQL is an error with its status" do
    let j ← thrown "elsewhere.items()"
    expect "404" (hasSub (text j) "HTTP 404") j
  ,
  it "a subscription gives each value, then ends" do
    let j ← run "const got = []; return await new Promise(r => api.ticks({}, v => got.push(v), e => r([got, e])))"
    expect "ticks" (j.compress == "[[1,2,3],null]") j
  ,
  it "two subscriptions share a socket, and stop on their own" do
    discard <| run ("const W = WebSocket; window.sockets = []; window.WebSocket = class extends W {"
      ++ " constructor(...a) { super(...a); sockets.push(this) } }; window.a = []; window.b = [];"
      ++ " window.stopA = api.added({ id: 0 }, v => a.push(v)); window.stopB = api.added({ id: 0 }, v => b.push(v))")
    eventually "two subscribers" (return (← topic.size) == 2)
    discard <| run "await api.add({ id: 6 })"
    discard <| run "for (let i = 0; i < 100 && !(a.length && b.length); i++) await new Promise(r => setTimeout(r, 20))"
    let first : List Item ← value "return [...a, ...b]"
    expect "both" (first == [new 6, new 6]) (Lean.toJson first)
    discard <| run "stopA(); stopA()"
    eventually "one subscriber" (return (← topic.size) == 1)
    discard <| run "await api.add({ id: 7 }); for (let i = 0; i < 100 && b.length < 2; i++) await new Promise(r => setTimeout(r, 20))"
    let j ← run "return [a.length, b.length, sockets.length, sockets[0].readyState]"
    expect "after stopping one" (j.compress == "[1,2,1,1]") j
    discard <| run "stopB()"
    eventually "no subscriber" (return (← topic.size) == 0)
    let j ← run "return sockets[0].readyState >= 2"
    expect "the socket closes after the last" (j == .bool true) j
  ,
  it "one that is stopped before the socket is open never starts" do
    let j ← run ("const got = []; api.ticks({}, v => got.push(v), e => got.push('end'))();"
      ++ " await new Promise(r => setTimeout(r, 300)); return got")
    expect "stopped" (j.compress == "[]") j
  ,
  it "a refused subscription ends with the error" do
    let j ← run "return await new Promise(r => api.nosuchStream({}, v => r(['value', v]), e => r({ message: e.message })))"
    expect "refused" (hasSub (text j) "Cannot query field") j
  ,
  it "a broken connection ends the subscription with an error" do
    let j ← run ("return await new Promise(r => { api.added({ id: 0 }, () => {}, e => r({ message: e.message }));"
      ++ " setTimeout(() => sockets[sockets.length - 1].close(4999), 300) })")
    expect "broken" (hasSub (text j) "the connection closed (4999)") j
    eventually "no subscriber" (return (← topic.size) == 0)
  ,
  it "a case that the page does not know is an error" do
    let j ← run ("const f = window.fetch; window.fetch = async () => new Response(JSON.stringify("
      ++ "{ data: { item: { id: 1, best: { __typename: 'ShapeStar' } } } }));"
      ++ " try { return await api.item({ id: 1 }) } catch (e) { return e.message } finally { window.fetch = f }")
    expect "case" (hasSub j.compress "ShapeStar is not a case") j
  ,
  it "text in the script does not end it" do
    let j ← run ("let sent; const f = window.fetch; window.fetch = async (u, o) => { sent = JSON.parse(o.body).query; throw 1 };"
      ++ " try { await marked.marked() } catch (e) {} finally { window.fetch = f }; return [typeof window.embedded, sent]")
    expect "the document arrives, and nothing ran" (j == .arr #[.str "undefined", .str marked.document]) j
  ,
  it "a type or field whose name GraphQL cannot say is refused" do
    expect "input type" (refused (⟨"q"⟩ : Query BadArgs Nat).browser) .null
    expect "field of an input type" (refused (⟨"q"⟩ : Query BadFieldArgs Nat).browser) .null
  ,
  it "a client's name is one that a script can define" do
    -- every name that the browser itself does not let a script define again
    let own : List String ← value ("return Object.getOwnPropertyNames(window).filter(n => "
      ++ "!Object.getOwnPropertyDescriptor(window, n).configurable && /^[A-Za-z_]+$/.test(n))")
    expect "some" (own.contains "window") (Lean.toJson own)
    for n in own ++ ["class", "let", "await", "fetch", "a-b", "a b", ""] do
      expect s!"client {n}" (refused (browserClient [items.browser] (name := n))) (Lean.toJson own)
      expect s!"stubs {n}" (refused (browserStubs [items.browser] (name := n))) .null
    -- and what is accepted does parse
    let words : List String := ["api", "from", "of", "async", "get", "name", "self", "client_2"]
    for n in words do
      let script ← match browserClient [items.browser] (name := n) with
        | .ok s => pure s | .error e => throw e
      let j ← run ("try { new Function(" ++ (Json.str script).compress ++ "); return 'ok' } catch (e) { return e.message }")
      expect n (j == .str "ok") j
  ,
  -- of the test driver itself, and last because it takes the page away
  it "waitFor waits while the page has no body yet" do
    discard <| run ("document.body.remove(); setTimeout(() => { document.documentElement.append(document.createElement('body'));"
      ++ " document.body.innerHTML = '<p id=late>late</p>' }, 300)")
    waitFor "#late"
    let missing ← try waitFor "#never" (timeoutMs := 200); pure "found" catch e => pure e
    expect "never" (missing == "waitFor #never: timeout (200ms)") missing
]

end GraphQLBrowserSpec

open GraphQLBrowserSpec in
def main : IO Unit := do
  let topic ← Topic.new
  let client ← IO.ofExcept <| (browserClient ops).mapError IO.userError
  let elsewhere ← IO.ofExcept <| (browserClient [items.browser] (url := "/nowhere") (name := "elsewhere")).mapError IO.userError
  let marked ← IO.ofExcept <| markedClient.mapError IO.userError
  let index := Net.Http.Response.html .ok (page (client ++ elsewhere ++ marked))
  let next : Net.Http.Handler := fun req => pure <| if req.path == "/" then index else .notFound
  let server ← Std.Async.TCP.Socket.Server.mk
  server.bind (.v4 { addr := .ofParts 127 0 0 1, port := 0 })
  server.listen 64
  let _ ← IO.asTask (prio := .dedicated)
    (Net.Server.serveLoopConcurrent server (handler (api topic) (next := next)) (ws := router (api topic)))
  let port := (← server.getSockName).port
  let cdpBase := (← IO.getEnv "CHROME_CDP_URL").getD "http://127.0.0.1:9222"
  let d ← Driver.openFresh cdpBase s!"http://127.0.0.1:{port}"
  let code ← try runSpec d (GraphQLBrowserSpec.spec topic) finally d.close
  -- the server's threads are still running, so returning would not end the process
  IO.Process.exit code.toUInt8
