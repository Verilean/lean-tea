module

public import Std.Async.TCP
public import Std.Async.DNS
public import Std.Net
public import LeanTea.Net.Transport
public import LeanTea.Net.Method
public import LeanTea.Net.Status

public section

/-! # LeanTea.Net.HttpClient — minimal pure-Lean HTTP/1.1 client

Built on `Std.Internal.Async.TCP` so we don't have to shell out to
`curl` for the framework's own bread-and-butter traffic (LM Studio at
127.0.0.1, the browser-MCP HTTP transport, smoke tests). curl was a
fine prototype dep but isn't guaranteed to exist in every dev /
CI environment, and a 6-line process spawn is heavier than a TCP
socket for a 1-line GET / POST.

Scope on purpose:
* HTTP **only**. No TLS — adding OpenSSL FFI is a separate project.
  Anything HTTPS (Auth, public OpenAI, …) keeps using curl for now.
* HTTP/1.0-style `Connection: close`. Drains the socket to EOF, or
  to `Content-Length` when the response has one. No keep-alive, no
  compression.
* Host names other than IPv4 literals and `localhost` are looked up
  with `Std.Async.DNS` (the system resolver); each address is tried in
  turn, IPv4 first.
* Bodies up to a few MB (the typical vision payload). For multi-GB
  uploads write a streaming variant; for the framework's use this
  is plenty.

If you need HTTPS, the runtime still has `IO.Process.output { cmd :=
"curl", ... }` — wire callers explicitly to one or the other based
on the target URL's scheme. -/

namespace LeanTea.Net.HttpClient

export LeanTea.Net.Http (Method Status)

open Std.Async
open Std.Net
open Std.Async.TCP

/-! ## Types -/

structure Response where
  /-- 0 if the status line could not be read. -/
  status  : Status
  /-- Header names are normalised to lowercase. -/
  headers : Array (String × String) := #[]
  body    : ByteArray := .empty
  deriving Inhabited

def Response.bodyText (r : Response) : String :=
  match String.fromUTF8? r.body with
  | some s => s
  | none   => ""

def Response.header? (r : Response) (name : String) : Option String :=
  r.headers.findSome? fun (k, v) =>
    if k == name.toLower then some v else none

/-! ## URL parsing — bare-bones, `http://` only. -/

structure Url where
  host : String
  port : UInt16
  path : String
  deriving Inhabited

/-- Parse an absolute HTTP URL: `http://host[:port]/path?query`.
    Returns `none` for anything else (HTTPS, opaque, etc.) so the
    caller can fall back to a TLS-capable transport. -/
def parseUrl (raw : String) : Option Url := do
  let rest ← if raw.startsWith "http://" then some (raw.drop 7) else none
  let rest := rest.toString
  let (hostPort, path) :=
    match rest.splitOn "/" with
    | h :: rest => (h, "/" ++ String.intercalate "/" rest)
    | []        => (rest, "/")
  let (host, port) :=
    match hostPort.splitOn ":" with
    | [h]    => (h, (80 : UInt16))
    | [h, p] => (h, (p.toNat?.getD 80).toUInt16)
    | _      => (hostPort, (80 : UInt16))
  return { host, port, path }

/-! ## Address — IPv4 literals and `localhost` as they are, other names via DNS. -/

/-- Look `host` up with the system resolver (`getaddrinfo`, through
    `Std.Async.DNS`): `/etc/hosts`, then DNS. IPv4 addresses come
    first, in the resolver's order, then IPv6. -/
def lookupHost (host : String) (port : UInt16) : IO (Array SocketAddress) := do
  let ips ← (DNS.getAddrInfo host (toString port)).block
  let v4 := ips.filterMap fun | .v4 a => some (SocketAddress.v4 { addr := a, port }) | _ => none
  let v6 := ips.filterMap fun | .v6 a => some (SocketAddress.v6 { addr := a, port }) | _ => none
  return v4 ++ v6

/-- The addresses to try for `host`: an IPv4 literal as it is,
    `localhost` as 127.0.0.1 (no lookup), anything else through
    `lookupHost`. Fails when the name does not resolve. -/
def resolveHost (host : String) (port : UInt16) : IO (Array SocketAddress) := do
  if host == "localhost" then
    return #[.v4 { addr := IPv4Addr.ofParts 127 0 0 1, port }]
  if let some a := IPv4Addr.ofString host then
    return #[.v4 { addr := a, port }]
  let addrs ← lookupHost host port
  if addrs.isEmpty then
    throw <| IO.userError s!"HttpClient: {host} did not resolve"
  return addrs

/-! ## Wire I/O -/

/-- Connect to the first address of `url.host` that accepts. -/
private def connect (url : Url) : IO Socket.Client := do
  let addrs ← resolveHost url.host url.port
  let mut lastErr : IO.Error := IO.userError s!"HttpClient: cannot connect to {url.host}"
  for addr in addrs do
    -- a fresh socket per attempt: a failed connect leaves it unusable
    let socket ← Socket.Client.mk
    try
      (socket.connect addr).block
      return socket
    catch e =>
      lastErr := e
  throw lastErr

private def send (s : Socket.Client) (bs : ByteArray) : IO Unit :=
  (s.send bs).block

/-- Position of the first `\r\n\r\n` at or after `start`, if any.
    Compares bytes in place; nothing is allocated. -/
def findHeaderEnd (raw : ByteArray) (start : Nat := 0) : Option Nat := Id.run do
  let mut i := start
  while i + 4 ≤ raw.size do
    if raw[i]! == 13 && raw[i + 1]! == 10 && raw[i + 2]! == 13 && raw[i + 3]! == 10 then
      return some i
    i := i + 1
  return none

/-- Where the next `findHeaderEnd` should start once `prevSize` bytes
    were searched without a match: a match may begin in the last three. -/
@[inline] private def resumeAt (prevSize : Nat) : Nat := prevSize - 3

/-- Look up `content-length` (case-insensitive) in the head bytes. -/
private def contentLengthOfHead (head : ByteArray) : Option Nat := Id.run do
  let s := match String.fromUTF8? head with | some s => s | none => ""
  let lines := s.splitOn "\r\n"
  for line in lines do
    match line.splitOn ":" with
    | k :: rest =>
      if k.trimAscii.toString.toLower == "content-length" then
        return (String.intercalate ":" rest).trimAscii.toString.toNat?
    | _ => continue
  return none

/-! ## Response parsing -/

/-- Split a `\r\n\r\n`-terminated head off the wire-format response. -/
private def splitHeadBody (raw : ByteArray) : ByteArray × ByteArray :=
  match findHeaderEnd raw with
  | none     => (raw, .empty)
  | some cut => (raw.extract 0 cut, raw.extract (cut + 4) raw.size)

private def parseHead (head : String) : Status × Array (String × String) :=
  let lines := head.splitOn "\r\n"
  let status :=
    match lines with
    | s :: _ =>
      /- `HTTP/1.1 200 OK` → `200` -/
      match s.splitOn " " with
      | _ :: code :: _ => ⟨code.toNat?.getD 0⟩
      | _              => 0
    | []     => 0
  let headers := lines.tail.filterMap fun line =>
    match line.splitOn ":" with
    | k :: rest =>
      let v := String.intercalate ":" rest
      some (k.trimAscii.toString.toLower, v.trimAscii.toString)
    | _         => none
  (status, headers.toArray)

/-! ## Transport-agnostic helpers (shared with the TLS client)

`request` below drives these over `Std.Async.TCP`; `LeanTea.Net.TlsClient`
drives the exact same build/parse over an OpenSSL socket. -/

/-- Percent-encode everything but RFC 3986 unreserved characters, for a
    value placed in a query or path segment. -/
def queryEncode (s : String) : String := Id.run do
  let hex := "0123456789ABCDEF".toList.toArray
  let mut out := ""
  for b in s.toUTF8 do
    let c := Char.ofNat b.toNat
    if b < 128 && (c.isAlphanum || c == '-' || c == '_' || c == '.' || c == '~') then
      out := out.push c
    else
      out := out.push '%' |>.push hex[b.toNat / 16]! |>.push hex[b.toNat % 16]!
  return out

/-- Why the request head cannot be sent as given, if it cannot: a method
    or path with a space, control character or DEL, a host with one of
    those or `/ ? # @`, or a header name or value with CR, LF or NUL.
    Each of these would let a value taken from elsewhere (a file name, a
    login) split the request line or add headers or a second request. -/
def requestHeadError? (method : Method) (host path : String) (headers : Array (String × String)) : Option String :=
  let method := method.toString
  let bad (c : Char) := c.toNat ≤ 0x20 || c.toNat == 0x7F
  let breaks (s : String) := s.contains '\r' || s.contains '\n' || s.contains '\u0000'
  if method.isEmpty || method.any bad then some s!"bad request method {repr method}"
  else if path.isEmpty || path.any bad then some s!"bad request path {repr path}"
  else if host.any (fun c => bad c || "/?#@".contains c) then some s!"bad host {repr host}"
  else (headers.find? fun (k, v) => breaks k || breaks v || k.isEmpty || k.any bad).map
    fun (k, _) => s!"bad header {repr k}"

/-- `requestHeadError?` as an exception. -/
def checkRequestHead (method : Method) (host path : String) (headers : Array (String × String)) : IO Unit :=
  match requestHeadError? method host path headers with
  | some e => throw <| IO.userError s!"http client: {e}"
  | none => pure ()

/-- Build the raw HTTP/1.1 request bytes: request line + `Host` +
    `Connection: close` + `Content-Length` (when a body is present) +
    the caller's headers. `host` is used verbatim as the `Host:` value. -/
def buildRequest (method : Method) (host path : String)
    (body : ByteArray := .empty) (headers : Array (String × String) := #[]) : ByteArray := Id.run do
  let mut head : String :=
    s!"{method} {path} HTTP/1.1\r\n" ++
    s!"Host: {host}\r\n" ++
    "Connection: close\r\n"
  if body.size > 0 then
    head := head ++ s!"Content-Length: {body.size}\r\n"
  for (k, v) in headers do
    head := head ++ s!"{k}: {v}\r\n"
  head := head ++ "\r\n"
  return head.toUTF8 ++ body

/-- Parse a leading hex run into a Nat, stopping at the first non-hex
    char (so `22f`, ` 22f `, and `22f;ext` all yield 559). -/
def hexPrefix (s : String) : Nat := Id.run do
  let mut acc := 0
  for c in s.toList do
    if c.isDigit then acc := acc * 16 + (c.toNat - '0'.toNat)
    else if c ≥ 'a' ∧ c ≤ 'f' then acc := acc * 16 + (c.toNat - 'a'.toNat + 10)
    else if c ≥ 'A' ∧ c ≤ 'F' then acc := acc * 16 + (c.toNat - 'A'.toNat + 10)
    else return acc
  return acc

/-- Decode a `Transfer-Encoding: chunked` body: a sequence of
    `<hex-size>[;ext]\r\n<data>\r\n` chunks terminated by a `0\r\n`. -/
def dechunk (body : ByteArray) : ByteArray := Id.run do
  let n := body.size
  let mut out : ByteArray := .empty
  let mut i := 0
  let mut guard := 0
  while i < n ∧ guard < n do
    guard := guard + 1
    -- size line: up to CRLF
    let mut j := i
    while j + 1 < n ∧ ¬ (body[j]! == 13 ∧ body[j+1]! == 10) do
      j := j + 1
    let hexStr := (String.fromUTF8? (body.extract i j)).getD ""
    let size := hexPrefix hexStr
    if size == 0 then break
    let dataStart := j + 2
    let dataEnd := dataStart + size
    if dataEnd > n then break
    out := out ++ body.extract dataStart dataEnd
    i := dataEnd + 2      -- skip the chunk's trailing CRLF
  return out

/-- Parse a complete raw response (head + body) into a `Response`,
    decoding a chunked body when the header says so. -/
def parseResponse (raw : ByteArray) : Response :=
  let (headBs, bodyBs) := splitHeadBody raw
  let headStr := match String.fromUTF8? headBs with | some s => s | none => ""
  let (status, hdrs) := parseHead headStr
  let chunked := hdrs.any fun (k, v) =>
    k == "transfer-encoding" ∧ (v.toLower.splitOn "chunked").length > 1
  let body := if chunked then dechunk bodyBs else bodyBs
  { status, headers := hdrs, body }

/-- Read to EOF via a `recv` that yields `none` when the peer closes. -/
partial def drainToEof (recv : IO (Option ByteArray)) (acc : ByteArray) : IO ByteArray := do
  match ← recv with
  | none   => return acc
  | some c => drainToEof recv (acc ++ c)

/-- Read until the buffer reaches `needed` bytes (or EOF). -/
partial def drainToLen (recv : IO (Option ByteArray)) (needed : Nat) (acc : ByteArray) : IO ByteArray := do
  if acc.size >= needed then return acc
  match ← recv with
  | none   => return acc
  | some c => drainToLen recv needed (acc ++ c)

/-- Drain a full HTTP response from any transport's `recv`. Honours
    `Content-Length` (so keep-alive servers and ones that ignore
    `Connection: close`, like Chrome's CDP `/json`, don't hang) and
    otherwise reads to EOF (we always send `Connection: close`).
    `scanFrom` is where the search for the end of the head resumes:
    each chunk is searched once, plus the three bytes before it. -/
partial def drainResponse (recv : IO (Option ByteArray)) (acc : ByteArray := .empty)
    (scanFrom : Nat := 0) : IO ByteArray := do
  match findHeaderEnd acc scanFrom with
  | none =>
    match ← recv with
    | none   => return acc
    | some c =>
      let searched := acc.size  -- read before `++`, so `acc` stays unshared
      drainResponse recv (acc ++ c) (resumeAt searched)
  | some hdrEnd =>
    match contentLengthOfHead (acc.extract 0 hdrEnd) with
    | none      => drainToEof recv acc
    | some clen => drainToLen recv (hdrEnd + 4 + clen) acc

/-! ## High-level request -/

/-- Send one request and return the parsed response. Closes the
    connection. Headers default to `Connection: close` + a
    `Host:` header derived from the URL; callers can add more. -/
def request (method : Method) (url : Url)
    (body : ByteArray := .empty)
    (headers : Array (String × String) := #[]) : IO Response := do
  checkRequestHead method url.host url.path headers
  let s ← connect url
  /- Compose request bytes. We pre-set `Host:` and `Connection:` plus
     `Content-Length:` when there's a body; the caller's headers are
     appended afterwards so they can override anything. -/
  let mut head : String :=
    s!"{method} {url.path} HTTP/1.1\r\n" ++
    s!"Host: {url.host}:{url.port}\r\n" ++
    "Connection: close\r\n"
  if body.size > 0 then
    head := head ++ s!"Content-Length: {body.size}\r\n"
  for (k, v) in headers do
    head := head ++ s!"{k}: {v}\r\n"
  head := head ++ "\r\n"
  let reqBytes := head.toUTF8 ++ body
  send s reqBytes
  let raw ← drainResponse (s.recv? 65536).block
  (s.shutdown).block
  let (headBs, bodyBs) := splitHeadBody raw
  let headStr := match String.fromUTF8? headBs with | some s => s | none => ""
  let (status, hdrs) := parseHead headStr
  return { status, headers := hdrs, body := bodyBs }

/-- `request` to an HTTP server listening on the Unix socket at
    `socketPath` (for example one started with
    `LeanTea.Net.Server.serveUnix`). `Host:` is `localhost`; a chunked
    body is decoded. -/
def requestUnix (socketPath : String) (method : Method) (path : String)
    (body : ByteArray := .empty)
    (headers : Array (String × String) := #[]) : IO Response := do
  checkRequestHead method "localhost" path headers
  let t ← LeanTea.Net.Transport.connectUnix socketPath
  try
    t.send (buildRequest method "localhost" path body headers)
    return parseResponse (← drainResponse (t.recv 0))
  finally
    t.close

/-- POST JSON convenience: serialise → request → response. The body
    is sent as `application/json` with `Content-Length` filled in
    automatically. -/
def postJson (url : Url) (body : ByteArray)
    (extraHeaders : Array (String × String) := #[]) : IO Response := do
  let headers := #[("Content-Type", "application/json")] ++ extraHeaders
  request .post url body headers

/-- Same but takes the URL as a raw string for the common case. -/
def postJsonUrl (rawUrl : String) (body : ByteArray)
    (extraHeaders : Array (String × String) := #[]) : IO Response := do
  match parseUrl rawUrl with
  | none     => throw <| IO.userError s!"HttpClient: not an http:// URL: {rawUrl}"
  | some url => postJson url body extraHeaders

/-- Drop-in `IO.Process.output { cmd := "curl", … }` replacement for
    JSON-in / JSON-out endpoints. Returns the body as text. -/
def postJsonText (rawUrl : String) (jsonBody : String)
    (extraHeaders : Array (String × String) := #[]) : IO String := do
  let resp ← postJsonUrl rawUrl jsonBody.toUTF8 extraHeaders
  if resp.status.isError then
    throw <| IO.userError s!"HttpClient: {rawUrl} returned {resp.status}\n{resp.bodyText}"
  return resp.bodyText

end LeanTea.Net.HttpClient
