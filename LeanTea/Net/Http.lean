module

public import Std.Async.TCP
public import Std.Net
public import Lean.Data.Json
public import Lean.Data.Json.FromToJson
public import LeanTea.Net.Method

public section

open Lean (Json ToJson toJson)

/-! # Minimal HTTP/1.1 server using `Std.Internal.Async.TCP`

This is intentionally tiny: enough to serve our static `dist/`
directory and the `/api/step` endpoint that the english app uses.
Not a general-purpose web server.

Limitations:
* no chunked encoding, no compression
* request size capped (64 KB headers, 8 MB total) — enforced in each
  server backend's read loop (`Server`, `FastServer`, `ReactorServer`),
  not here, so oversize requests are dropped before a `Request` is
  built. Bump the caps there if you proxy large uploads. -/

namespace LeanTea.Net.Http

open Std.Async Std.Net

/-! ## Types -/

structure Request where
  method  : Method
  path    : String        -- URL path, no query
  query   : String        -- raw query string, no `?`
  headers : Array (String × String)   -- header names are lowercased
  body    : ByteArray
  /-- HTTP version as given on the request line, e.g. `"HTTP/1.1"`.
      `parseRequest` sets it; older callers using `Request.mk` get
      the empty string, treated as HTTP/1.0 by the keep-alive code. -/
  version : String := ""
  deriving Inhabited

structure Response where
  status  : Nat
  headers : Array (String × String) := #[]
  body    : ByteArray := .empty
  deriving Inhabited

/-! ## Helpers -/

def Response.text (status : Nat) (body : String) : Response := {
  status,
  headers := #[("content-type", "text/plain; charset=utf-8")],
  body := body.toUTF8
}

def Response.html (status : Nat) (body : String) (extra : Array (String × String) := #[])
  : Response := {
  status,
  headers := #[("content-type", "text/html; charset=utf-8")] ++ extra,
  body := body.toUTF8
}

def Response.notFound : Response := .text 404 "not found\n"
def Response.badRequest : Response := .text 400 "bad request\n"
def Response.serverError (msg : String) : Response := .text 500 (msg ++ "\n")

/-- Ship a `Lean.Json` value as `application/json`. Prefer this over
    hand-building JSON strings so escaping, brace balancing, and
    control-character handling stay the codec's problem, not the
    handler author's. -/
def Response.json (status : Nat) (body : Json) : Response := {
  status,
  headers := #[("content-type", "application/json; charset=utf-8")],
  body := body.compress.toUTF8
}

/-- Same as `Response.json` but takes any `ToJson α` value. Handlers
    that already have a Lean structure for the reply shape (typical
    when using `deriving ToJson`) can skip the `toJson` call and let
    the compiler pick it up:

    ```lean
    structure Ok where ok : Bool deriving Lean.ToJson
    return Response.jsonObj 200 { ok := true : Ok }
    ``` -/
def Response.jsonObj [ToJson α] (status : Nat) (v : α) : Response :=
  Response.json status (toJson v)

/-- Convenience for `{"error": "…"}` responses — the single most common
    JSON shape hand-written across handlers today. -/
def Response.jsonError (status : Nat) (msg : String) : Response :=
  Response.json status (Json.mkObj [("error", Json.str msg)])

/-! ## Header injection guard

We refuse to put CR (`\r`), LF (`\n`), or NUL (`\0`) into a header
*name* or *value*. Sneaking those characters through is the classic
HTTP-response / mail-header injection trick: a user-controlled
`?next=…` ends up in a `Location:` header containing
`\r\nSet-Cookie: …`, and the browser sees a second header line.

`Response.setHeader` returns `Except String Response` so callers
forward bad input as a 400. `setHeader!` is the panic variant for
literal headers in trusted code. Other helpers in this file
(`redirect`, `withCookie`, `clearCookie`) now route through the
same guard. -/

private def hasHeaderInjection (s : String) : Bool :=
  s.contains '\r' || s.contains '\n' || s.contains '\u0000'

/-- Append a header. Refuses CR / LF / NUL in either the name or
    the value — those characters split the header line and let
    attackers inject extra headers (or an entire body). -/
def Response.setHeader (r : Response) (name value : String)
  : Except String Response :=
  if hasHeaderInjection name then
    .error s!"Response.setHeader: CR/LF/NUL in header name ({repr name})"
  else if hasHeaderInjection value then
    .error s!"Response.setHeader: CR/LF/NUL in header value (name={name})"
  else
    .ok { r with headers := r.headers.push (name, value) }

/-- Panic variant for literal headers in trusted code. -/
def Response.setHeader! (r : Response) (name value : String) : Response :=
  match r.setHeader name value with
  | .ok r    => r
  | .error e => panic! s!"Response.setHeader!: {e}"

/-- Recommended baseline security headers. Add them once to every
    HTML / API response and most clickjacking + MIME-sniff +
    referer-leak issues become structurally impossible:

      * `X-Frame-Options: DENY`           — IPA クリックジャッキング §3.10
      * `X-Content-Type-Options: nosniff` — MIME sniffing
      * `Referrer-Policy: no-referrer`    — referer-leak
      * `Permissions-Policy: ...`         — opt-out of geolocation,
                                            camera, microphone

    Apps that need iframing should pass `frameOptions := none` and
    set a CSP `frame-ancestors` instead. -/
def Response.defaultSecurityHeaders (r : Response)
    (frameOptions : Option String := some "DENY") : Response :=
  let r1 := match frameOptions with
            | some v => r.setHeader! "x-frame-options" v
            | none   => r
  let r2 := r1.setHeader! "x-content-type-options" "nosniff"
  let r3 := r2.setHeader! "referrer-policy" "no-referrer"
  r3.setHeader! "permissions-policy" "geolocation=(), camera=(), microphone=()"

/-- 302 Found redirect. CR/LF in `location` are stripped because they
    would inject extra response headers — see
    `Response.setHeader` doc for the threat model. For an *audited*
    open-redirect guard (allow-list of trusted origins), use
    `LeanTea.Net.SafeRedirect` instead. -/
def Response.redirect (location : String) : Response :=
  let safe := location.replace "\r" "" |>.replace "\n" "" |>.replace "\u0000" ""
  {
    status := 302,
    headers := #[("location", safe), ("content-type", "text/plain; charset=utf-8")],
    body := "redirecting...\n".toUTF8
  }

/-- Attach a Set-Cookie header to a response. Default flags are
    `Path=/; HttpOnly; SameSite=Lax`. Pass `secure := true` for HTTPS
    deployments. CR/LF/NUL in `name` or `value` panic — cookies are
    headers, so a CRLF here is the same injection vector as
    `setHeader`. Validate `value` upstream when it carries user input. -/
def Response.withCookie (r : Response) (name value : String)
    (maxAgeSec : Nat := 86400 * 7) (secure := false) : Response :=
  let secureFlag := if secure then "; Secure" else ""
  let v := s!"{name}={value}; Path=/; HttpOnly; SameSite=Lax; Max-Age={maxAgeSec}{secureFlag}"
  r.setHeader! "set-cookie" v

/-- Set an expired cookie to delete it on the client. -/
def Response.clearCookie (r : Response) (name : String) (secure := false) : Response :=
  let secureFlag := if secure then "; Secure" else ""
  let v := s!"{name}=; Path=/; HttpOnly; SameSite=Lax; Max-Age=0{secureFlag}"
  r.setHeader! "set-cookie" v

private def statusText : Nat → String
  | 200 => "OK"        | 201 => "Created"
  | 204 => "No Content" | 301 => "Moved Permanently"
  | 302 => "Found"     | 304 => "Not Modified"
  | 400 => "Bad Request" | 401 => "Unauthorized"
  | 403 => "Forbidden" | 404 => "Not Found"
  | 405 => "Method Not Allowed" | 409 => "Conflict"
  | 413 => "Content Too Large" | 415 => "Unsupported Media Type"
  | 421 => "Misdirected Request"
  | 431 => "Request Header Fields Too Large"
  | 500 => "Internal Server Error" | 501 => "Not Implemented"
  | 502 => "Bad Gateway" | 503 => "Service Unavailable"
  | _   => "OK"

def Request.header? (r : Request) (name : String) : Option String :=
  r.headers.findSome? (fun (k, v) => if k == name.toLower then some v else none)

/-- Look up a cookie by name from the `Cookie` request header. -/
def Request.cookie? (r : Request) (name : String) : Option String := do
  let hdr ← r.header? "cookie"
  let pairs := hdr.splitOn ";"
  let pref := name ++ "="
  pairs.findSome? fun p =>
    let trimmed := (p.trimAscii).toString
    if trimmed.startsWith pref then some (trimmed.drop pref.length).toString
    else none

/-! ## Header lookup -/

def Request.contentLength (r : Request) : Nat :=
  (r.header? "content-length").bind (·.toNat?) |>.getD 0

/-! ## ByteArray utilities -/

def baFindSeq (ba : ByteArray) (needle : Array UInt8) (from_ : Nat := 0) : Option Nat := Id.run do
  let n := ba.size
  let m := needle.size
  if m == 0 then return some from_
  let mut i := from_
  while i + m ≤ n do
    let mut ok := true
    for j in [0:m] do
      if ba[(i + j)]! != needle[j]! then ok := false; break
    if ok then return some i
    i := i + 1
  return none

private def baSlice (ba : ByteArray) (start length : Nat) : ByteArray :=
  ba.extract start (start + length)

private def baToString (ba : ByteArray) : String :=
  match String.fromUTF8? ba with
  | some s => s
  | none   => ""

/-! ## Request parsing

We accumulate bytes from the socket until we see "\r\n\r\n" (end of
headers), then read `Content-Length` more bytes for the body. -/

def CRLFCRLF : Array UInt8 := #[13, 10, 13, 10]
def CRLF : Array UInt8 := #[13, 10]

/-- Split request bytes into the header section and the body that
    already arrived past the header terminator. -/
def splitHeaders (raw : ByteArray) : Option (String × ByteArray) := do
  let h ← baFindSeq raw CRLFCRLF
  let headersStr := baToString (baSlice raw 0 h)
  let rest := baSlice raw (h + 4) (raw.size - (h + 4))
  return (headersStr, rest)

private def parseRequestLine (line : String) : Option (String × String × String × String) := do
  let parts := line.splitOn " "
  match parts with
  | [m, target, v] =>
    -- split path and query
    match target.splitOn "?" with
    | [p]    => some (m, p, "", v)
    | [p, q] => some (m, p, q, v)
    | p :: rest => some (m, p, String.intercalate "?" rest, v)
    | _ => none
  | _ => none

private def isTokenChar (c : Char) : Bool :=
  c.toNat < 128 && (c.isAlphanum || "!#$%&'*+-.^_`|~".contains c)

private def parseHeaderLine (line : String) : Option (String × String) :=
  match line.splitOn ":" with
  | [] | [_] => none
  | k :: rest =>
    let v := String.intercalate ":" rest
    if k.isEmpty || !k.toList.all isTokenChar ||
        v.toList.any (fun c => (c.toNat < 32 && c != '\t') || c.toNat == 127) then none
    else some (k.toLower, v.trimAscii.toString)

/-- The body length of a request, from its head (the bytes before
    `\r\n\r\n`), or the status to answer with before closing the
    connection when the request cannot be framed safely (RFC 9112 §6.3):

    * 501 for any `Transfer-Encoding` (request bodies are only read by
      `Content-Length`);
    * 400 for a malformed request line or header line, more than one
      `Content-Length`, or one that is not plain digits.

    Only whole header lines count: a header *value* that contains
    `content-length:` frames nothing. The servers check this before
    reading the body, so a request they cannot frame is never passed on
    and the bytes after it are never read as another request.
    `c/leantea_reactor.c` (`parse_content_length`) applies the same rules. -/
def requestBodyLength (head : String) : Except Nat Nat :=
  let lines := head.splitOn "\r\n"
  let validLine : Bool :=
    match lines.head?.bind parseRequestLine with
    | some (method, path, query, version) =>
      !method.isEmpty && method.toList.all isTokenChar &&
      (version == "HTTP/1.1" || version == "HTTP/1.0") &&
      !(path ++ query).toList.any (fun c => c.toNat ≤ 32 || c.toNat == 127)
    | none => false
  let headers? : Option (List (String × String)) := lines.tail.mapM (m := Option) parseHeaderLine
  match validLine, headers? with
  | true, some headers =>
    if headers.any (fun kv => kv.1 == "transfer-encoding") then .error 501
    else match headers.filter (fun kv => kv.1 == "content-length") with
      | [] => .ok 0
      | [(_, v)] =>
        match v.toNat? with
        | some n => if v.toList.all (fun c => '0' ≤ c && c ≤ '9') then .ok n else .error 400
        | none => .error 400
      | _ => .error 400
  | _, _ => .error 400

/-- The answer to a request that `requestBodyLength` refused. -/
def Response.framingError (status : Nat) : Response :=
  if status == 501 then .text 501 "transfer-encoding not supported\n"
  else if status == 413 then .text 413 "request too large\n"
  else if status == 431 then .text 431 "request headers too large\n"
  else .badRequest

/-- Parse the complete request given the raw bytes that include both
    headers and (the entirety of) the body. Returns `none` if the
    request is malformed. -/
def parseRequest (raw : ByteArray) (body : ByteArray) : Option Request := do
  let (headersStr, _earlyBody) ← splitHeaders raw
  let .ok length := requestBodyLength headersStr | none
  guard (body.size == length)
  let lines := headersStr.splitOn "\r\n"
  match lines with
  | [] => none
  | reqLine :: rest =>
    let (method, path, query, version) ← parseRequestLine reqLine
    let headers ← rest.mapM (m := Option) parseHeaderLine
    some {
      method := Method.ofString method,
      path := path,
      query := query,
      version := version,
      headers := headers.toArray,
      body := body
    }

/-! ## Response serialization -/

/-- Serialize the response.

    Historical bug worth calling out: this used to append a hardcoded
    `connection: close` header at the terminator, so responses always
    carried two `connection:` headers (the annotated `keep-alive` plus
    the hardcoded `close`). Lenient clients like `ab` happened to still
    reuse the socket, which is why the keep-alive benchmark improved,
    but strict clients would drop the connection. Now the terminator
    is just the empty line — the caller sets connection state via
    `annotateConnection` in the server loop. -/
def Response.toBytes (r : Response) : ByteArray := Id.run do
  -- Build the head as one growing string, one final toUTF8, one ByteArray concat.
  let mut head : String := ""
  head := head ++ "HTTP/1.1 "
  head := head ++ toString r.status
  head := head ++ " "
  head := head ++ statusText r.status
  head := head ++ "\r\n"
  /- The framing is the server's: one `content-length`, no
     `transfer-encoding`. A handler's own `content-length` (a number) is
     kept only for an empty body (a HEAD answer naming the GET's length);
     a header with CR, LF or NUL, which would split the response, is
     dropped. -/
  let own := r.headers.findSome? fun (k, v) =>
    if k.toLower == "content-length" && !hasHeaderInjection v then v.trimAscii.toString.toNat? else none
  let length := if r.body.isEmpty then own.getD 0 else r.body.size
  for (k, v) in r.headers do
    let n := k.toLower
    if n == "transfer-encoding" || n == "content-length" ||
       hasHeaderInjection k || hasHeaderInjection v then continue
    head := head ++ k
    head := head ++ ": "
    head := head ++ v
    head := head ++ "\r\n"
  head := head ++ "content-length: "
  head := head ++ toString length
  head := head ++ "\r\n"
  head := head ++ "\r\n"
  return head.toUTF8 ++ r.body

/-! ## Handler type -/

abbrev Handler := Request → IO Response

/-- The names a server listening on loopback is reached under. -/
def loopbackHosts : List String := ["localhost", "127.0.0.1", "[::1]"]

/-- The host of a `Host` header, lower-cased and without its port:
    `Example.com:80` is `example.com`, `[::1]:8080` is `[::1]`. -/
def hostName (h : String) : String :=
  let h := h.trimAscii.toString.toLower
  if h.startsWith "[" then
    match h.splitOn "]" with
    | v :: _ => v ++ "]"
    | [] => h
  else (h.splitOn ":").headD h

/-- `handler`, for requests whose `Host` names one of `hosts` (compared
    as `hostName`); anything else gets `421 Misdirected Request`.

    Against DNS rebinding: a server with no sign-in that relies on
    listening on loopback is still reachable from a web page whose own
    name is made to resolve to 127.0.0.1, and that page's requests carry
    its name in `Host`. -/
def allowHosts (hosts : List String) (handler : Handler) : Handler := fun req =>
  let allowed := hosts.map hostName
  match req.header? "host" with
  | some h =>
    if allowed.contains (hostName h) then handler req
    else pure { status := 421, body := s!"unknown host {hostName h}\n".toUTF8 }
  | none => pure { status := 421, body := "no Host header\n".toUTF8 }

end LeanTea.Net.Http
