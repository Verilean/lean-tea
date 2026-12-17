module

public import LeanTea
public import LeanTea.Auth.Proxy

public section

/-! # auth_proxy — sign in with an OAuth 2.0 provider, then forward to a local service

```
auth_proxy --listen 0.0.0.0:2343 --upstream 127.0.0.1:9107 \
  --provider github --client-id ID --allowed-users octo,someone \
  --redirect-url https://host.example:2343/oauth2/callback
```

Routes: `/oauth2/start` (login; `?next=/path`), the path of
`--redirect-url` (the callback) and `/oauth2/sign_out`. Everything else
needs a session and is forwarded to `--upstream` with the signed-in
login in `X-Forwarded-User` (see `LeanTea.Auth.Proxy` for exactly which
headers pass). Without a session, paths under `--api-prefix` (default
`/api/`) get 401 and pages redirect to the login route.

Responses are relayed as they arrive and WebSocket upgrades become a
tunnel to the upstream. `--upstream` is `HOST:PORT` or
`unix:/path/to.sock`.

**Routes per user and per path**: `--user-map FILE` instead of
`--upstream`. One route per line,
`LOGIN PATH-PREFIX UPSTREAM [strip] [anyorigin]`:

* LOGIN: a signed-in login (with Google, the verified e-mail address),
  several separated by commas, `*` for every signed-in user, or `-` for
  everyone with no sign-in at all (a guest area, static files; a
  session, if there is one, still sets `X-Forwarded-User`);
* UPSTREAM: `unix:/path`, `HOST:PORT` or `deny`;
* `strip`: pass the path on without the prefix (`/manager/x` → `/x`),
  with the prefix in `X-Forwarded-Prefix`, and put the prefix back on a
  `Location: /…` the upstream answers with. Without it the path is
  passed on unchanged;
* `anyorigin` (only on a `-` line): a WebSocket upgrade or
  POST/PUT/PATCH/DELETE from another origin (including `Origin: null`,
  which a sandboxed iframe sends) is passed on instead of refused, but
  as nobody's: no `X-Forwarded-User` (or `-Email`,
  `-Preferred-Username`) and no `Cookie` at all, even when the browser
  sent a valid session. Requests from the proxy's own origin are handled
  as on any `-` line. The upstream must authorise these requests by
  something other than the proxy's identity, such as a secret key in
  the URL; anything it would do for a request without
  `X-Forwarded-User`, any page on the web can now ask a visitor's
  browser to do.

The longest prefix wins (segment-wise; `deny` wins a tie). A signed-in
login or a path the map does not route gets 403; without a session,
any route but a `-` one asks to sign in first. One sign-in (one cookie,
`Path=/`) covers every route.

```
alice@example.com      /         unix:/run/app/alice/daemon.sock
alice@example.com      /stream   unix:/run/app/alice/stream.sock
alice,bob              /manager  127.0.0.1:8080  strip
*                      /grafana  127.0.0.1:3000
-                      /tavern   127.0.0.1:2346  strip
-                      /apps     unix:/run/app/apps.sock  anyorigin
*                      /mcp      deny
```

Without `--allowed-users`, the logins the map lets somewhere may sign in;
a login named only on `deny` lines is not among them (the line keeps that
person out, it does not invite them), so name such a login in
`--allowed-users` if it should still reach the `*` routes.
WebSocket upgrades and POST/PUT/PATCH/DELETE must come from the proxy's
own origin (`Host`, and `https://` with Secure cookies) or one given
with `--allow-origin https://host[:port]` (repeatable); on an
`anyorigin` line others pass too, without identity or cookies.

**Secrets are read from files, never from arguments** (arguments are
visible to every local user in `/proc/PID/cmdline`):

* `--client-secret-file` (default `$CREDENTIALS_DIRECTORY/client-secret`)
* `--cookie-secret-file` (default `$CREDENTIALS_DIRECTORY/cookie-secret`;
  32 bytes or more, e.g. `openssl rand -hex 32`). It signs the session
  cookies; changing it ends every session.

With systemd, run it as its own user and hand the files over with
`LoadCredential`, so the user running other jobs cannot read them:

```ini
[Service]
DynamicUser=yes
LoadCredential=client-secret:/etc/auth-proxy/client-secret
LoadCredential=cookie-secret:/etc/auth-proxy/cookie-secret
ExecStart=/path/to/auth_proxy --listen 0.0.0.0:2343 --upstream 127.0.0.1:9107 ...
```

HTTPS to the provider needs the OpenSSL client: build with
`LEANTEA_TLS=1 lake build -R auth_proxy` (see `tlsLinkArgs` in the
lakefile). Without it, sign-in fails with "TLS not enabled".

Other flags: `--cookie-secure true|false` (default true; `false` only
for plain-HTTP setups), `--cookie-name`, `--session-ttl SECONDS`
(default 86400), `--public PATH` and `--public-prefix PREFIX` (reach the
upstream without a session; a prefix covers whole segments, so `/static`
is not `/static-admin`), `--api-prefix PREFIX`, `--max-body BYTES`
(default 1 MiB), `--scope`, and `--auth-url` / `--token-url` /
`--userinfo-url` to point at another provider (the tests use a local
one). -/

open LeanTea.Auth.OAuth2

structure Opts where
  listen          : String := "127.0.0.1:4180"
  upstream        : String := ""
  provider        : String := "github"
  clientId        : String := ""
  clientSecretFile : Option String := none
  cookieSecretFile : Option String := none
  allowed         : List String := []
  redirectUrl     : String := ""
  cookieSecure    : Bool := true
  cookieName      : String := "session"
  sessionTtl      : Nat := 86400
  publicPaths     : List String := []
  publicPrefixes  : List String := []
  apiPrefixes     : List String := []
  maxBody         : Nat := 1024 * 1024
  scope           : Option String := none
  authUrl         : Option String := none
  tokenUrl        : Option String := none
  userInfoUrl     : Option String := none
  userMap         : Option String := none
  origins         : List String := []

private def usage : String :=
  "usage: auth_proxy (--upstream HOST:PORT|unix:PATH | --user-map FILE) --client-id ID " ++
  "--redirect-url URL [--allowed-users a,b] [--listen HOST:PORT] " ++
  "[--provider github|google|microsoft] [--allow-origin URL] " ++
  "[--client-secret-file F] [--cookie-secret-file F] [--cookie-secure true|false] ..."

private def bool? : String → Option Bool
  | "true" | "1" | "yes" => some true
  | "false" | "0" | "no" => some false
  | _ => none

partial def parse (o : Opts) : List String → Except String Opts
  | [] => .ok o
  | flag :: rest =>
    match flag, rest with
    | "--client-secret", _ | "--cookie-secret", _ =>
      .error s!"{flag} is not accepted: pass the secret in a file ({flag}-file)"
    | "--listen", v :: r => parse { o with listen := v } r
    | "--upstream", v :: r => parse { o with upstream := v } r
    | "--user-map", v :: r => parse { o with userMap := some v } r
    | "--allow-origin", v :: r => parse { o with origins := o.origins ++ [v] } r
    | "--provider", v :: r => parse { o with provider := v } r
    | "--client-id", v :: r => parse { o with clientId := v } r
    | "--client-secret-file", v :: r => parse { o with clientSecretFile := some v } r
    | "--cookie-secret-file", v :: r => parse { o with cookieSecretFile := some v } r
    | "--allowed-users", v :: r =>
      parse { o with allowed := o.allowed ++ ((v.splitOn ",").map (·.trimAscii.toString)
                                               |>.filter (!·.isEmpty)) } r
    | "--redirect-url", v :: r => parse { o with redirectUrl := v } r
    | "--cookie-secure", v :: r =>
      match bool? v with
      | some b => parse { o with cookieSecure := b } r
      | none => .error s!"--cookie-secure: expected true or false, got {v}"
    | "--cookie-name", v :: r => parse { o with cookieName := v } r
    | "--session-ttl", v :: r =>
      match v.toNat? with
      | some n => parse { o with sessionTtl := n } r
      | none => .error s!"--session-ttl: expected seconds, got {v}"
    | "--public", v :: r => parse { o with publicPaths := o.publicPaths ++ [v] } r
    | "--public-prefix", v :: r => parse { o with publicPrefixes := o.publicPrefixes ++ [v] } r
    | "--api-prefix", v :: r => parse { o with apiPrefixes := o.apiPrefixes ++ [v] } r
    | "--max-body", v :: r =>
      match v.toNat? with
      | some n => parse { o with maxBody := n } r
      | none => .error s!"--max-body: expected bytes, got {v}"
    | "--scope", v :: r => parse { o with scope := some v } r
    | "--auth-url", v :: r => parse { o with authUrl := some v } r
    | "--token-url", v :: r => parse { o with tokenUrl := some v } r
    | "--userinfo-url", v :: r => parse { o with userInfoUrl := some v } r
    | _, _ => .error s!"unknown or incomplete flag: {flag}"

/-- `HOST:PORT` → host and port. -/
private def hostPort (what s : String) : Except String (String × UInt16) :=
  match s.splitOn ":" with
  | [h, p] =>
    match p.toNat? with
    | some n => if n > 0 && n < 65536 then .ok (if h.isEmpty then "127.0.0.1" else h, n.toUInt16)
                else .error s!"{what}: bad port in {s}"
    | none => .error s!"{what}: bad port in {s}"
  | _ => .error s!"{what}: expected HOST:PORT, got {s}"

/-- A secret file's content without trailing whitespace. The content is
    never printed. -/
private def readSecret (what : String) (path? : Option String) (name : String) : IO String := do
  let path ← match path? with
    | some p => pure p
    | none =>
      match ← IO.getEnv "CREDENTIALS_DIRECTORY" with
      | some d => pure s!"{d}/{name}"
      | none =>
        let hint := s!"pass --{name}-file, or run under systemd with LoadCredential={name}:…"
        throw (IO.userError s!"{what}: {hint}")
  let text ← try IO.FS.readFile path catch _ =>
    throw <| IO.userError s!"{what}: cannot read {path}"
  let v := text.trimAsciiEnd.toString
  if v.isEmpty then throw <| IO.userError s!"{what}: {path} is empty"
  return v

private def provider (o : Opts) : Except String Provider := do
  let base ← match o.provider with
    | "github" => pure providers.github
    | "google" => pure providers.google
    | "microsoft" => pure providers.microsoft
    | other => .error s!"--provider: unknown provider {other} (github, google, microsoft)"
  return { base with
    authEndpoint := o.authUrl.getD base.authEndpoint
    tokenEndpoint := o.tokenUrl.getD base.tokenEndpoint
    userInfoEndpoint := o.userInfoUrl.getD base.userInfoEndpoint }

def run (args : List String) : IO Unit := do
  let o ← IO.ofExcept (parse {} args)
  if o.clientId.isEmpty || o.redirectUrl.isEmpty then
    throw <| IO.userError s!"--client-id and --redirect-url are required\n{usage}"
  let routes ← match o.userMap, o.upstream with
    | some _, u =>
      if !u.isEmpty then throw <| IO.userError "give --upstream or --user-map, not both"
      let path := o.userMap.getD ""
      let text ← try IO.FS.readFile path catch _ =>
        throw <| IO.userError s!"--user-map: cannot read {path}"
      IO.ofExcept ((LeanTea.Auth.Proxy.parseRoutes text).mapError (s!"--user-map {path}: " ++ ·))
    | none, "" => throw <| IO.userError s!"--upstream or --user-map is required\n{usage}"
    | none, u =>
      match LeanTea.Auth.Proxy.Target.parse? u with
      | some t@(.tcp ..) | some t@(.unix _) => pure [{ login := "*", pathPrefix := "/", target := t }]
      | _ => throw <| IO.userError s!"--upstream: expected HOST:PORT or unix:/path, got {u}"
  let allowed := if !o.allowed.isEmpty then o.allowed
    else LeanTea.Auth.Proxy.namedLogins routes
  if allowed.isEmpty then
    throw <| IO.userError "--allowed-users (or logins in --user-map) is required (nobody could sign in otherwise)"
  let (lHost, lPort) ← IO.ofExcept (hostPort "--listen" o.listen)
  let p ← IO.ofExcept (provider o)
  let clientSecret ← readSecret "client secret" o.clientSecretFile "client-secret"
  let cookieSecret ← readSecret "cookie secret" o.cookieSecretFile "cookie-secret"
  if cookieSecret.utf8ByteSize < 32 then
    throw <| IO.userError "cookie secret: use 32 bytes or more (e.g. openssl rand -hex 32)"
  let g : GateConfig := {
    client := p.withClient o.clientId clientSecret o.redirectUrl o.scope
    loginPath := "/oauth2/start", logoutPath := "/oauth2/sign_out"
    cookieName := o.cookieName, cookieSecure := o.cookieSecure, sessionTtl := o.sessionTtl
    allowedLogins := allowed
    publicPaths := o.publicPaths, publicPrefixes := o.publicPrefixes
    apiPrefixes := if o.apiPrefixes.isEmpty then ["/api/"] else o.apiPrefixes }
  let sessions ← signedSessions cookieSecret.toUTF8
  let cfg : LeanTea.Auth.Proxy.Config := { routes, maxBody := o.maxBody, origins := o.origins }
  IO.eprintln s!"auth_proxy: {o.provider} sign-in for {allowed}, {routes.length} route(s)"
  -- Every request is answered by the proxy's takeover; the handler is
  -- never reached.
  -- A body over `--max-body` is refused from its Content-Length, before
  -- the server reads it (the head may take up to 64 KiB more).
  LeanTea.Net.Server.serveThreads lPort lHost (fun _ => pure LeanTea.Net.Http.Response.notFound)
    (takeover := LeanTea.Auth.Proxy.takeover cfg g sessions)
    (limits := { maxRequestBytes := o.maxBody + 64 * 1024 })

def main (args : List String) : IO UInt32 := do
  try
    run args
    return 0
  catch e =>
    IO.eprintln s!"auth_proxy: {e}"
    return 2
