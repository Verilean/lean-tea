# 5 · RPC — one typed declaration drives the wire

When you have endpoints whose request and response shapes have to agree
between the Lean server and the browser client, you reach for
`LeanTea.Rpc.Typed`. The request and response **types** live in the
endpoint, and both sides are checked against them — a wrong field is a
compile error, not a runtime surprise.

**One `Endpoint α β` per route** drives three artefacts:

1. the **server handler** — typed `α → IO β`, no manual decoding
2. the **browser JS client** (`apiSetCell`, …), generated from the endpoint
3. the **client type-check** — a `.leanjs` client is elaborated against
   the same `α` / `β`

Add or change an endpoint in one place; a mismatch surfaces at compile
time on whichever side is out of date.

## Smallest example

Define the wire types once (real Lean structures with derived JSON
codecs), then the endpoint:

```lean
import LeanTea.Rpc.Typed
open LeanTea.Rpc.Typed

structure SetCellReq  where ref : String; formula : String
  deriving Lean.ToJson, Lean.FromJson
structure SetCellResp where ok : Bool;   value : String
  deriving Lean.ToJson, Lean.FromJson

def setCell : Endpoint SetCellReq SetCellResp :=
  { name := "apiSetCell", path := "/api/set",
    reqType := "SetCellReq", respType := "SetCellResp" }
```

Server — the handler works entirely in typed Lean:

```lean
def handleSetCell (r : SetCellReq) : IO SetCellResp :=
  return { ok := true, value := s!"{r.ref}={r.formula}" }

def app : Handler := dispatch [ serve setCell handleSetCell ]
```

`serve` decodes the request body to `SetCellReq` via the derived codec
(a malformed or wrong-shape body → `400`, since the wire carries
untrusted bytes) and encodes the `SetCellResp` result. The handler only
ever sees a valid, typed request.

Client JS, generated from the same endpoint:

```lean
let rpcClient := LeanTea.Js.renderBlock [setCell.clientFn]
-- async function apiSetCell(req){ … JSON.stringify(req) … r.json() }
-- splice into page.html via {{{rpcClient}}} (raw: it is JavaScript)
```

## Both sides, one type — enforced

`LeanJs.TypeCheck` type-checks the browser client against the same
types. LeanJs has no type system of its own, so instead of building
one, it emits the client to real Lean and lets Lean's elaborator do the
check (`async`→`do`, `await`→`←`); the shared types are `import`ed, not
re-declared, so there is a single definition.

```text
let req  := SetCellReq { ref: r, formula: f };
let resp := await apiSetCell(req);
resp.value      -- ✓ SetCellResp has `value`
resp.valueX     -- ✗ compile error: SetCellResp.valueX doesn't exist
```

`examples/Tests/TypedRpcSpec.lean` is the end-to-end proof: one
endpoint, a server round-trip (200 / 400 / 404), a client that
type-checks, and a client with a mistyped field that is rejected.

## Workflow: adding a typed endpoint

The whole loop, in the order you write it. `TypedRpcApi.lean` +
`TypedRpcSpec.lean` under `examples/Tests/` are a copy-pasteable
skeleton.

**1. Define the wire types once, in their own module** (so both the
server and the client type-check can `import` the same definition):

```lean
-- App/Api.lean
import Lean.Data.Json
import Lean.Data.Json.FromToJson

structure SetCellReq  where ref : String; formula : String
  deriving Lean.ToJson, Lean.FromJson
structure SetCellResp where ok : Bool;   value : String
  deriving Lean.ToJson, Lean.FromJson
```

**2. Declare the endpoint.** `reqType` / `respType` are the type names
as text — the client artifacts are generated *source*, so they need the
names:

```lean
def setCell : Endpoint SetCellReq SetCellResp :=
  { name := "apiSetCell", path := "/api/set",
    reqType := "SetCellReq", respType := "SetCellResp" }
```

**3. Server: write the typed handler and mount it.**

```lean
def handleSetCell (r : SetCellReq) : IO SetCellResp := …
def app : Handler :=
  chainWith [ serve setCell handleSetCell ] staticFileHandler
```

**4. Client JS: splice the generated function into the page shell.**

```lean
let rpcClient := LeanTea.Js.renderBlock [setCell.clientFn]
-- page.renderFlat [("rpcClient", rpcClient), …]
```

**5. Gate the build on the client type-check.** Parse your `.leanjs`
client, build a prelude that `import`s the types module + lists the
endpoint stubs, and elaborate:

```lean
open LeanJs
def prelude := TypeCheck.mkPrelude ["App.Api"] [setCell.stubDecl]

def checkClient (src : String) : IO Unit := do
  let prog ← IO.ofExcept (Parser.parseProgramString src)
  match ← TypeCheck.check prelude prog with
  | .ok _    => pure ()
  | .error e => throw (IO.userError s!"client type error:\n{e}")
```

Run `checkClient` in the `compileGame`-style step your server already
uses to turn `.leanjs` into JS (see `examples/Reversi/Serve.lean` for
that shape) — a client that reads a field the response type doesn't
have now fails the build instead of failing in the browser.

## Legacy stringly RPC

The older `LeanTea.Rpc` (`Endpoint` with `params : List String`,
`Handler := List String → IO String`) still ships for back-compat. It
generates a client the same way but performs no type-checking — prefer
`LeanTea.Rpc.Typed` for new code.

## Scope

This is intentionally narrow. `LeanTea.Rpc.Typed` is the "one typed
declaration drives the wire" pattern for the common REST-shaped case.

## gRPC

`LeanTea.Grpc` serves the same kind of function to gRPC clients. The
messages are Lean types, and the service gives the `.proto` file that
clients in other languages are generated from:

```lean
structure HelloRequest where name : String deriving Schema, Protobuf
structure HelloReply where message : String deriving Schema, Protobuf

def greeter : Grpc.Service where
  package := "demo"
  name := "Greeter"
  methods := [
    .unary "SayHello" fun (r : HelloRequest) => do
      if r.name.isEmpty then throw <| Grpc.fail .invalidArgument "who?"
      return ({ message := s!"Hello, {r.name}" } : HelloReply) ]

-- greeter.proto : Except String String
-- greeter.handler next : Handler, serving POST /demo.Greeter/SayHello
```

It speaks gRPC-Web, which works over HTTP/1.1 and from a browser. Plain
gRPC needs HTTP/2, so a client that speaks only that needs a proxy in
front. Streaming and compressed messages are not supported.

## GraphQL

Declare an operation once, as a name and two types, and use it on both
sides:

```lean
structure User where id : Nat; name : String  deriving ToJson, FromJson, Schema
structure UserArgs where id : Nat             deriving ToJson, FromJson, Schema

def user : GraphQL.Query UserArgs User := ⟨"user"⟩
def users : GraphQL.Query GraphQL.NoArgs (List User) := ⟨"users"⟩

-- the server; `api.sdl` is its schema
def api : GraphQL.Api where
  query := [user.serve fun a => findUser a.id, users.serve fun _ => listUsers]

-- the client
let client : GraphQL.Client := { url := "http://127.0.0.1:8080/graphql" }
let u ← client.call user { id := 1 }   -- a `User`
```

The client writes the GraphQL text itself, here `query user($id: Int!) {
user(id: $id) { id name } }`: every field of the result type, unions
included. For a server written in another language, declare structures with
the fields you want of it. A field of type `ID` that is an argument is not
expressible yet, since Lean has no type for it.

`call` throws on any error; `send` gives the value and the server's errors.
`GraphQL.Mutation` works the same way, and `client.subscribe` runs a
`GraphQL.Subscription` over a WebSocket (`ws://` only; the server side is
`GraphQL.router`).

The browser's client comes from the same declarations. An app writes no
GraphQL and no code for the protocol:

```lean
def client : Except String String :=
  GraphQL.browserClient [user.browser, users.browser, messages.browser]
-- a script that defines `api`; splice it into the page as it is
```

```js
const u = await api.user({ id: 1 })                      // or it throws
const stop = api.messages({}, m => show(m), error => …)  // until stop()
```

`GraphQL.browserStubs` gives the declarations for `LeanJs.TypeCheck`, so
the queries and mutations of a `.leanjs` page are checked against the Lean
types as those of an `Endpoint` are.

## JSON-RPC sibling

`LeanTea.JsonRpc` is the JSON-RPC 2.0 envelope shared by every MCP
server (Chapter 8). It's structurally similar — one tool declaration
per logical method, one dispatch table — but the wire format is the
JSON-RPC `{jsonrpc:"2.0", method, params, id}` shape rather than a
REST surface. `LeanTea.Mcp` builds the stdio + HTTP transports on top
of it.

## MCP integration

Sheet exposes a curated subset of its `Rpc` endpoints as MCP tools at
`POST /mcp` via `LeanTea.Mcp.Handler` (Chapter 8). The tool list is
hand-written because tool descriptions matter for LLMs — they're not
just type signatures, they're the model's *only* documentation.

## When to *not* use this

- **Endpoint count is < 5** and stable — the boilerplate of `Endpoint`
  outweighs the savings. Hand-write the routes in `handler`.
- **You need streaming responses** — RPC is request/response. For SSE
  (LLM streaming, live updates), add a separate handler outside the
  Rpc surface.
- **You're calling a third-party API** — `Rpc` is for *your* endpoints.
  For OpenAI / LM Studio / a Postgres REST shim, write a normal Lean
  client (see `LeanTea.Llm.Openai` for the streaming-OpenAI pattern).

The remaining chapters cover the pieces beyond the Elm-style + RPC
core: the LeanJs subset, the `.html` template engine, and the MCP
servers.
