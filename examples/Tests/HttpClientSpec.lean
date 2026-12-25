module

public import LeanTea

public section

/-! # http_client_spec

`LeanTea.Net.HttpClient` without the network: finding the end of the
head when a response arrives in pieces (down to one byte per read),
large header blocks, and name resolution (`localhost` through the
system resolver, so `/etc/hosts` and nothing else). One live round-trip
goes to a server in this process on 127.0.0.1 that writes its response
one byte at a time and keeps the connection open, so the client must
stop at `Content-Length`. -/

open LeanTea.LSpec
open LeanTea.Net.HttpClient
open Std.Async
open Std.Async.TCP
open Std.Net

namespace HttpClientSpec

/-- A `recv` that hands out `bytes` in pieces of `size` bytes, then EOF.
    The ref counts the reads. -/
def chunked (bytes : ByteArray) (size : Nat) : IO (IO (Option ByteArray) × IO.Ref Nat) := do
  let pos ← IO.mkRef 0
  let reads ← IO.mkRef 0
  let recv : IO (Option ByteArray) := do
    reads.modify (· + 1)
    let p ← pos.get
    if p ≥ bytes.size then return none
    let q := min bytes.size (p + size)
    pos.set q
    return some (bytes.extract p q)
  return (recv, reads)

def headWith (n : Nat) (valueLen : Nat) : String := Id.run do
  let mut s := "HTTP/1.1 200 OK\r\n"
  for i in [0:n] do
    s := s ++ s!"X-H{i}: {String.ofList (List.replicate valueLen 'v')}\r\n"
  return s

def response (head body : String) : ByteArray :=
  (head ++ s!"Content-Length: {body.utf8ByteSize}\r\n\r\n" ++ body).toUTF8

/-- Drain `raw` from a `recv` of `size`-byte pieces with `trailer`
    after it (bytes the server sends after the response, which must not
    be read). Returns the drained bytes, the read count and the time. -/
def drainIn (raw : ByteArray) (size : Nat) (trailer : ByteArray := .empty)
    : IO (ByteArray × Nat × Nat) := do
  let (recv, reads) ← chunked (raw ++ trailer) size
  let t0 ← IO.monoMsNow
  let got ← drainResponse recv
  let ms := (← IO.monoMsNow) - t0
  return (got, ← reads.get, ms)

def pureSpecs : IO LSpec := do
  let r := "HTTP/1.1 200 OK\r\nA: b\r\n\r\nbody".toUTF8
  -- a response split into one-byte reads, with bytes after it
  let small := response "HTTP/1.1 200 OK\r\nX-A: 1\r\n" "hello"
  let (got1, reads1, _) ← drainIn small 1 "EXTRA".toUTF8
  let p1 := parseResponse got1
  -- a CRLF CRLF split across two reads at every offset
  let mut splitOk := true
  for cut in [1:small.size] do
    let (recv, _) ← chunked small cut
    if (← drainResponse recv) != small then splitOk := false
  -- a 64 KiB header block in one-byte reads, a 4 MiB one in 1 KiB reads
  let mid := response (headWith 1024 56) "ok"
  let (got2, _, ms2) ← drainIn mid 1
  let big := response (headWith 4096 1000) "big"
  let (got3, _, ms3) ← drainIn big 1024
  let p3 := parseResponse got3
  IO.println s!"  (64 KiB head in 1-byte reads: {ms2} ms; 4 MiB head in 1 KiB reads: {ms3} ms)"
  -- no Content-Length: read to EOF
  let noLen := "HTTP/1.1 200 OK\r\nX: y\r\n\r\nto the end".toUTF8
  let (got4, _, _) ← drainIn noLen 1
  return group "HttpClient — head scan" [
    it "findHeaderEnd finds the first CRLF CRLF"     (findHeaderEnd r == some 21),
    it "findHeaderEnd from an offset past it: none"  (findHeaderEnd r 22 == none),
    it "findHeaderEnd: no match in a lone CRLF"      (findHeaderEnd "a\r\nb\r\n".toUTF8 == none),
    it "findHeaderEnd: CR CR LF CR LF matches at 1"  (findHeaderEnd "\r\r\n\r\nx".toUTF8 == some 1),
    it "findHeaderEnd: shorter than 4 bytes"         (findHeaderEnd "\r\n\r".toUTF8 == none),
    it "1-byte reads: exactly the response, no more" (got1 == small),
    it "1-byte reads: stops at Content-Length"       (reads1 == small.size),
    it "1-byte reads: parses status, header, body"
      (p1.status == 200 && p1.header? "x-a" == some "1" && p1.bodyText == "hello"),
    it "head end split at every offset"              splitOk,
    it "64 KiB header block in 1-byte reads"         (got2 == mid),
    it "4 MiB header block in 1 KiB reads"
      (got3 == big && p3.headers.size == 4097 && p3.bodyText == "big"),
    it "without Content-Length, reads to EOF"        (got4 == noLen),
    it "a status compares with names and with numbers"
      (let st (line : String) := (parseResponse (line ++ "\r\n\r\n").toUTF8).status
       st "HTTP/1.1 404 Not Found" == .notFound && st "HTTP/1.1 404 Not Found" ≥ 400 && st "HTTP/1.1 299 x" < 300
         && (st "HTTP/1.1 599 x").isError && !(st "HTTP/1.1 399 x").isError
         && (st "HTTP/1.1 103 x").isInformational && !(st "HTTP/1.1 200 OK").isInformational),
    it "a status line that cannot be read is 0, which is neither success nor error"
      (let st := (parseResponse "nonsense\r\n\r\n".toUTF8).status
       st == 0 && !st.isSuccess && !st.isError && !st.isInformational)
  ]

/-- One connection on `server`: read the request head, write `reply`
    one byte per send, then hold the connection until the client closes. -/
partial def serveOnce (server : Socket.Server) (reply : ByteArray) : IO Unit := do
  let c ← server.accept.block
  let rec readHead (acc : ByteArray) : IO Unit := do
    if (findHeaderEnd acc).isSome then return
    match ← (c.recv? 65536).block with
    | none => return
    | some b => readHead (acc ++ b)
  readHead .empty
  for i in [0:reply.size] do
    (c.send (reply.extract i (i + 1))).block
  -- wait for the client's close; never close first
  let rec waitEof : IO Unit := do
    match ← (c.recv? 65536).block with
    | none => pure ()
    | some _ => waitEof
  try waitEof catch _ => pure ()

def liveSpecs : IO LSpec := do
  let server ← Socket.Server.mk
  server.bind (.v4 { addr := IPv4Addr.ofParts 127 0 0 1, port := 0 })
  server.listen 8
  let port := (← server.getSockName).port
  let reply := response "HTTP/1.1 200 OK\r\nX-Live: yes\r\n" "live body"
  let task ← IO.asTask (prio := .dedicated) (serveOnce server reply)
  let url : Url := { host := "127.0.0.1", port, path := "/" }
  let resp ← try request .get url catch e => pure { status := 0, body := (toString e).toUTF8 }
  let served := match ← IO.wait task with | .ok _ => true | .error _ => false
  let chunks := "HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n5\r\nhello\r\n6;x=y\r\n world\r\n0\r\n\r\n".toUTF8
  let task ← IO.asTask (prio := .dedicated) do
    let c ← server.accept.block
    discard (c.recv? 65536).block
    (c.send chunks).block
    c.shutdown.block  -- without a Content-Length the client reads until here
  let chunked ← try request .get url catch e => pure { status := 0, body := (toString e).toUTF8 }
  discard <| IO.wait task
  let literal ← resolveHost "127.0.0.1" 80
  let short ← resolveHost "localhost" 80
  let viaDns ← lookupHost "localhost" 80
  let loopback := viaDns.any fun
    | .v4 a => a.addr == IPv4Addr.ofParts 127 0 0 1
    | .v6 a => a.addr == IPv6Addr.ofParts 0 0 0 0 0 0 0 1
  let bogus ← try
      let _ ← resolveHost "no-such-host.invalid" 80
      pure false
    catch _ => pure true
  return group "HttpClient — live and DNS" [
    it "request over TCP, response in 1-byte sends"
      (resp.status == 200 && resp.header? "x-live" == some "yes" && resp.bodyText == "live body"),
    it "a chunked body is put together" (chunked.bodyText == "hello world") chunked.bodyText,
    it "the server saw the client close"            served,
    it "an IPv4 literal is used as it is"
      (literal.size == 1 && literal[0]! == .v4 { addr := IPv4Addr.ofParts 127 0 0 1, port := 80 }),
    it "localhost is 127.0.0.1 without a lookup"
      (short.size == 1 && short[0]! == .v4 { addr := IPv4Addr.ofParts 127 0 0 1, port := 80 }),
    it "localhost through Std.Async.DNS is a loopback address" loopback,
    it "lookups keep the port"                      (viaDns.all (·.port == 80)),
    it "a name that does not resolve is an error"   bogus
  ]

end HttpClientSpec

def main : IO Unit := do
  let p ← HttpClientSpec.pureSpecs
  let l ← HttpClientSpec.liveSpecs
  let code ← lspecIO (group "LeanTea.Net.HttpClient" [p, l])
  if code != 0 then IO.Process.exit code.toUInt8
