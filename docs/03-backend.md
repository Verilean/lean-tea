# 3 · Backend — Elm-style in Lean

The server is also a pure function of (state, request) → (state, response).
The novelty: in LeanTEA, the *frontend's* state and the *backend's*
state are the same Lean type. The browser doesn't keep its own copy —
it forwards the encoded `Model` on every action.

```
┌────────┐       request + X-Model: <encoded model>      ┌─────────┐
│Browser ├────────────────────────────────────────────►│ Server  │
│        │                                              │         │
│ stores │       HTML body + X-Model: <new model>       │ stateless│
│ model  │◄────────────────────────────────────────────┤  loop   │
└────────┘                                              └────┬────┘
                                                            │
                                              SQLite (Persist)
```

## The stateless API loop

A request handler is `Request → IO Response`. `LeanTea.Net.Server.serve`
just runs that handler on every incoming connection.

For an Elm-style app, the typical handler shape is:

```lean
def handleMsg (store : Store) (req : Request) : IO Response := do
  let oldModel := req.header? "x-model" |>.getD ""
  let msg      := lookupParam req.query "msg"
  /- Side-effect writes to SQLite BEFORE the pure update. -/
  match msg with
  | some "add-shape" => store.setCell …
  | _                => pure ()
  /- The pure update. -/
  let (newModel, html) := WebApp.step app (some oldModel) msg
  return {
    status  := 200,
    headers := #[("content-type", "text/html"),
                 ("x-model", newModel)],
    body    := html.toUTF8
  }
```

The browser receives the new `X-Model` header, stashes it in
`dataset.model`, and sends it back next time. The server never has to
remember anything about a particular browser. *Restartable, scalable,
debuggable.*

## A real worked example — Sheet

`examples/Sheet/Serve.lean` ties everything together: a SQLite-backed
shape store, multi-page tabs, MCP endpoint at `/mcp`, dev-mode auto-reload.
The router is the typed `LeanTea.Rpc` chain (Chapter 5) ending in:

```lean
def handler (pageProv : Template.Provider) (store : Store) (devMode : Bool)
    (startedAt : Nat) : Handler :=
  LeanTea.Rpc.chainWith (SheetRpc.routes store) fun req => do
    match req.path, req.method with
    | "/", .get              => homePage pageProv store devMode req
    | "/_dev/ping", .get     => handleDevPing startedAt req
    | "/api/version", .get   => handleVersion store req
    | "/cells", .get         => respondSvg store req
    | "/mcp", .post          => handleMcp store req
    | "/mcp", .get           => return Response.html 200 "<h1>MCP endpoint</h1>"
    | "/favicon.ico", _      => return { status := 204, headers := #[], body := .empty }
    | _, _                   => return Response.notFound
```

Every clause is one function from a `Request` to a `Response` — no
middleware stack, no implicit context.

`req.mediaType?` is the `Content-Type` as a `MediaType`; compare it with
`req.mediaType?.any (·.is .json)`, which passes over a `charset`. A response
says its own with `headers := #[MediaType.png.header]`, and
`MediaType.ofPath` picks one from a file name.

`req.method` is a `LeanTea.Net.Http.Method` (`.get`, `.post`, … and the
WebDAV methods), not a string: a route for `"Get"` or `"post"` would
compile and never match, while `.gett` does not compile. A method the type
does not list arrives as `.other "TOKEN"`, exactly as sent (methods are
case-sensitive). `Method.isSafe` says whether a method only reads; the
CSRF gate checks every request whose method is not safe.
`Method.isIdempotent` says whether a request may be sent again after a lost
response (the safe methods, `.put`, `.delete` and the WebDAV writes except
`.lock`); it is about retrying, so the CSRF gate never uses it. Client calls
take one too: `HttpClient.request .get url`. The MCP endpoint shares the
same port as the SPA (Chapter 8 explains the `LeanTea.Mcp.Handler`).

## Where Net.Server fits

```lean
open LeanTea LeanTea.Net.Server

def serveMain (args : List String) : IO Unit := do
  let store ← Store.open ".leantea-state/myapp.sqlite"
  let handler : Handler := myAppHandler store
  serve 8001 "0.0.0.0" handler
```

`serve` is a thin wrapper over `Std.Internal.Async.TCP` accepts. No big
TLS story, no HTTP/2 — sit it behind a reverse proxy if you need that.
For local dev and small production it just works.

All four server loops (`serve`, `serveConcurrent`, `FastServer.serve`,
`ReactorServer.serve`) frame requests the same strict way: a body is
read only by a single, plain-digit `Content-Length` header line. A
request with a `Transfer-Encoding` gets 501, and one with a repeated or
malformed `Content-Length`, or a malformed header line, gets 400. Either
way the connection is then closed, so a front proxy and the server
cannot disagree about where the next request starts. Headers are capped
at 64 KB (431) and requests at 8 MB (413).

Each loop also takes `requestTimeoutMs` (default 30 s). Under it, a
client that has not sent a whole request in that time, or sits idle on
a keep-alive connection, is closed. Trickling bytes does not extend it.
The sequential `serve` handles one connection at a time, so a slow
client still holds the others for up to that long. Prefer
`serveConcurrent` (or the FFI backends) for anything reachable from
untrusted clients. `http_framing_spec` checks all four.

`serveUnix path mode handler (ws := router)` is `serveConcurrent` on a
Unix domain socket: the same handler and WebSocket router, one thread
per connection. It creates the socket with `mode` (default `0o660`)
before it starts listening, and replaces a stale socket at `path` but
never another kind of file. Who may connect is then up to the file's
owner, group and mode and the directory it is in, so a service behind
a proxy needs no token and no free TCP port. `HttpClient.requestUnix`
is the matching client.

`serveThreads port host handler` is the same on TCP: plain descriptors
and a thread per connection instead of libuv. Closing such a connection
also ends a send waiting for a client that stopped reading, which a
libuv socket cannot do; relays (the proxy below) need it.

The matching client is `LeanTea.Net.HttpClient` — pure Lean HTTP/1.1
with `Content-Length` honouring (no curl shell-out, no node bridge).
Used by every MCP server and the LLM streaming client.

## Sessions, auth, security

For anything that needs to outlive the X-Model round-trip there's
`LeanTea.Auth`:

- `LeanTea.Auth` — session cookies, CSRF tokens
- `LeanTea.Auth.OAuth2` — Google / GitHub / Microsoft OAuth flows, and
  `gate` (sign-in in front of a handler)
- `LeanTea.Auth.Proxy` — that gate as a forwarding proxy (`auth_proxy`)
- `LeanTea.Auth.Saml` — SAML SP, signed-assertion verification
- `LeanTea.Auth.Passkey` — WebAuthn / FIDO2 registration & assertion
- `LeanTea.Auth.Security` — constant-time compare, CSP / HSTS headers

All of these compose into the same `Request → IO Response` handler —
they're values, not framework magic.

### Session storage

`AuthStore.attach` materialises the session + state-token tables on
an existing SQLite connection (so your app shares one DB):

```lean
import LeanTea.Auth
import LeanTea.Persist.Sqlite

open LeanTea.Auth

def boot : IO AuthStore := do
  let db ← Sqlite.open' ".leantea-state/myapp.sqlite"
  AuthStore.attach db                       -- creates sessions / oauth_state
```

Issuing a session after login is one call:

```lean
def login (auth : AuthStore) (subject : String) : IO String := do
  let token ← randomToken                   -- 64-hex from /dev/urandom
  let now   ← nowSec
  auth.addSession {
    token, subject,
    issuedAt := now,
    expiresAt := now + 3600 * 24 * 7        -- 1 week
  }
  return token
```

Lookups verify expiry server-side; nothing happens unless the cookie
matches a row that hasn't aged out:

```lean
def whoami (auth : AuthStore) (req : Request) : IO (Option String) := do
  let token := (req.header? "cookie").bind extractSession |>.getD ""
  let now ← nowSec
  match ← auth.findSession token now with
  | some s => return some s.subject
  | none   => return none
```

### OAuth2 (Google example)

The shipped `providers.google` / `.github` / `.microsoft` records
fill in the well-known endpoints; you supply client id, secret,
redirect URI:

```lean
import LeanTea.Auth.OAuth2

open LeanTea.Auth.OAuth2

def googleCfg : Config :=
  providers.google.withClient
    "GOOGLE_CLIENT_ID"
    "GOOGLE_CLIENT_SECRET"
    "https://your.app/auth/callback"

def loginStart (auth : AuthStore) : IO Response := do
  let st  ← beginAuth googleCfg               -- PKCE verifier + state
  auth.addState st.state (← nowSec)
  return Response.redirect (authorizeUrl googleCfg st)

def loginCallback (auth : AuthStore) (req : Request) : IO Response := do
  let code  := lookupParam req.query "code"  |>.getD ""
  let state := lookupParam req.query "state" |>.getD ""
  if !(← auth.takeState state) then
    return Response.text 400 "bad state"
  let st : AuthState := { state, codeVerifier := /-…recovered…-/ "" }
  match ← exchangeCode googleCfg code st with
  | .ok tok =>
    let user ← fetchUserInfo googleCfg tok.accessToken
    let session ← login auth user.subject
    return (Response.redirect "/").setCookie "sid" session
  | .error e => return Response.text 400 s!"oauth: {e}"
```

`beginAuth` returns a random `state` and PKCE `codeVerifier`; the
challenge `S256(codeVerifier)` ends up on the authorize URL.
`exchangeCode` verifies the returned code, swaps for an access token,
and `fetchUserInfo` reads the user's `{subject, email, name, …}` from
the provider's userinfo endpoint.

### Sign-in gate and proxy

`OAuth2.gate` does the whole flow above for you, for any provider:

```lean
let sessions := (← GateStore.attach db).sessions   -- or: ← signedSessions secret
let g : GateConfig := {
  client := providers.github.withClient id secret "https://your.app/auth/callback"
  allowedLogins := ["octo"], cookieSecure := true }
serve 8080 "0.0.0.0" (gate g sessions fun user => app user)
```

- Routes: `/auth/login?next=/path`, the path of the redirect URI
  (callback) and `/auth/logout`.
- State + PKCE (S256). The state must also match a short cookie set at
  login, and the login must finish within `stateTtl` (600 s).
- Session cookie: `HttpOnly; SameSite=Lax; Max-Age=sessionTtl`, plus
  `Secure` when `cookieSecure`.
- `allowedLogins` matches `UserInfo.login`, ignoring case: GitHub's
  `login`, OIDC's `preferred_username`, else the email. It is checked on
  every request.
- Without a session: `apiPrefixes` (`/api/`) get 401, `publicPaths`
  reach `inner` with `none`, and other pages redirect to login.
- `inner` gets an `OAuth2.User` (`provider`, `login`, `sub`, `email`,
  `name`, `picture`).
- Sessions are kept by a `Sessions` value:
  - `GateStore.sessions`: SQLite rows, logout final across restarts.
  - `signedSessions secret`: HMAC-signed cookies, no storage.

`auth_proxy` (`examples/AuthProxy/Main.lean`) is the same gate as a
separate process in front of a local HTTP service:

```sh
LEANTEA_TLS=1 lake build -R auth_proxy
auth_proxy --listen 0.0.0.0:2343 --upstream 127.0.0.1:9107 --provider github \
  --client-id ID --allowed-users octo --redirect-url https://host:2343/oauth2/callback
```

- Secrets come from files, by default `$CREDENTIALS_DIRECTORY/client-secret`
  and `cookie-secret` (systemd `LoadCredential`), never from arguments.
- It forwards method, path, query, body (≤ 1 MiB) and headers, and
  relays the response as it arrives. A WebSocket upgrade becomes a
  tunnel to the upstream.
- Every client `X-Forwarded-*` is dropped first (the `_` spellings
  too); then the login is set as `X-Forwarded-User`.
- `--upstream` is `HOST:PORT` or `unix:/path`.
- WebSocket upgrades and POST/PUT/PATCH/DELETE from another origin get
  403 (`--allow-origin` names the public origin behind a tunnel).

With `--user-map FILE` instead of `--upstream`, each user gets their
own upstream, for example one service per Unix account:

```
# login            path prefix  upstream
alice@example.com  /            unix:/run/app/alice/daemon.sock
alice@example.com  /stream      unix:/run/app/alice/stream.sock
bob@example.com    /            unix:/run/app/bob/daemon.sock
*                  /admin       deny
```

The longest prefix wins, segment by segment (`deny` wins a tie). LOGIN
is a login, several separated by commas, `*` for every signed-in user,
or `-` for everyone without signing in (a guest area). A trailing
`strip` passes the path on without the prefix and adds
`X-Forwarded-Prefix`, for an app that cannot live below a path; a
`Location: /…` it answers with gets the prefix back.

A trailing `anyorigin`, allowed only on a `-` line, is for an upstream
that serves pages without an origin of their own, such as apps in a
sandboxed iframe (their requests carry `Origin: null` and no cookies):

```
-                  /apps        unix:/run/app/apps.sock  anyorigin
```

On such a line a WebSocket upgrade or POST/PUT/PATCH/DELETE that fails
the origin check is passed on instead of refused, with no
`X-Forwarded-User` (nor `-Email`, `-Preferred-Username`) and no
`Cookie` header, even when the browser sent a valid session: another
page is making the request through the visitor's browser, so it must
not act as the visitor. A request from the proxy's own origin is
handled as on any `-` line. Client `X-Forwarded-*` headers are dropped
as everywhere. `--allow-origin null` would do the same for every route
and keep the identity, so it is not the way. The upstream must
authorise these requests by something other than the proxy's identity,
for example a secret key in the URL: whatever it does for a request
without `X-Forwarded-User`, any web page can make a visitor's browser
ask for. The parser refuses `anyorigin` on any other line.

One sign-in covers
every route, so several apps can share one host name and one OAuth app. A login or a path the map does not route gets
403. Paths are matched after `canonicalPath?`, so `/x/../admin` is 400,
not a way around `deny`, and they are passed on unchanged. With Google,
the login is the e-mail address, used only when the provider marks it
`email_verified`.

In Lean the same proxy is `Proxy.takeover cfg g sessions`, a
`Server.Takeover`: a hook that the server asks before the WebSocket
router and the handler, and that answers on the connection itself.
Serve it with `serveThreads` or `serveUnix`. Data either side leaves
unread for `sendTimeoutMs` (default 60 s) ends the relay, and the end
of either direction of a tunnel closes both connections.

Provider calls use `TlsClient` for `https://`, with a 10 s timeout, and
the plain `HttpClient` for `http://`, which only a local test IdP
should use.

For SAML SP flows the same shape applies (`LeanTea.Auth.Saml`); for
Passkey (WebAuthn) registration & assertion see
`LeanTea.Auth.Passkey` — `verifyRegistration` and
`verifyAuthentication` are the entry points.

> **Don't forget to call the auth check?** The framework can make that
> a compile error. See **[Chapter 11 · Secure by Construction](11-secure-by-construction.md)**
> for `Auth.Proof` — a typed proof argument every authorised handler
> demands in its signature. Dropping the argument stops the route
> from compiling. The implementation lives in
> `LeanTea/Auth/Proof.lean`; the worked demo is
> `examples/Smoke/AuthProof.lean`.

WebSocket upgrades do not pass through `gate`: the server asks the
WebSocket router before the HTTP handler. Wrap the router as well:
`OAuth2.gateRouter g sessions (fun user => router)` requires a session
and refuses upgrades from another origin (browsers attach cookies to a
socket that any site opens, so without the origin check a page
elsewhere could use the user's session). For sockets without sign-in,
`WebSocketServer.Router.sameOrigin` or `.allowOrigins` gives the origin
check alone.

## Side-channel state

Beyond the Elm-style model, two side-channels are common:

- **Persist** (Chapter 4) — anything that needs to survive a server
  restart: shapes, preferences, audit logs.
- **Static assets** — CSS, JS, images. Either bake them into the binary
  via `include_str` (the framework's `runtime.js` is served this way)
  or serve from disk via a small whitelist of paths. Lake does not see
  what `include_str` reads, so declare each embedded file as an
  `input_file` and list it in the target's `needs` (see `lakefile.lean`
  for `LeanTea`, `sheet_serve` and `diagram_serve`); otherwise an edit
  to the file leaves the old copy in the binary.

Both are *intentionally explicit*. No automatic asset pipeline, no
opaque middleware stack. If a request needs a special header, the
handler that writes it is one function from the route to the response.

## WebSockets, RPC, MCP

When you need a long-lived bidirectional channel (CDP, real-time data),
`LeanTea.Net.WebSocket` is a pure-Lean RFC 6455 client (handshake +
masking + frame encoder). The Chrome-CDP MCP server (Chapter 8) is
built on it. `connect url headers` adds headers (auth, `Origin`) to the
upgrade request.

The server side is `LeanTea.Net.WebSocketServer`. Pass a router to
`serveConcurrent`; it sees each upgrade request and either declines
(`none`, the request goes to your HTTP handler), refuses
(`some (.error resp)`, e.g. 401/403 after checking cookies or `Origin`),
or accepts with a session that owns the connection:

```lean
open LeanTea.Net.WebSocketServer in
def ws : Router := fun req => pure <|
  if req.path == "/echo" then some (.ok fun conn => do
    repeat
      match ← conn.recv with
      | some m => conn.send m      -- .text s / .binary b
      | none => break)              -- peer closed (or protocol error)
  else none

serveConcurrent 8080 "127.0.0.1" handler (ws := ws)
```

`recv` reassembles fragments, answers pings, validates UTF-8 and
performs the close handshake; `send*` is safe from several tasks (a
reader loop plus a pusher). The frame codec (`LeanTea.Net.WebSocketFrame`)
is pure and usable on its own. Use `serveConcurrent`: sessions are
long-lived. Only the default (libuv) server upgrades; the `fast`/`reactor`
backends don't. `examples/Smoke/WsEcho.lean` + `websocket_spec` are the
reference.

For typed RPC between Lean server and Lean (or `.leanjs`) client see
Chapter 5.

## Concurrency story

Each request runs the pure update independently. The only shared state
is the SQLite store (thread-safe via SQLite's own locking). Two browser
tabs from the same user simply forward whichever `X-Model` each had
last seen; the writes serialise at the DB layer.

If your business logic *needs* coordination across browsers (multi-user
chat, collaborative editing), you'll have to layer that on top: write
to a topic, subscribe via SSE, etc. The stateless loop doesn't preclude
it; it just doesn't bake it in.

## When to *not* use this pattern

- **High-frequency interactive** (every keystroke → server) — round-trip
  costs add up; consider a `.leanjs` widget that maintains local state
  and only syncs on submit.
- **Long-running operations** — handlers are synchronous Lean IO; an
  LLM call that streams for 20 s blocks one connection. Open a
  WebSocket path (`LeanTea.Net.WebSocketServer`) for streaming.
- **Binary protocols** — the X-Model header is a text-encoded blob.
  Useful for small models; not so great if your model is a serialised
  image.

The next chapter introduces the table half of state.
