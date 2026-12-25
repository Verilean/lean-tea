module

public section

/-! # HTTP status codes, as a type -/

namespace LeanTea.Net.Http

/-- An HTTP response status (RFC 9110 §15). Write the named ones
    (`.ok`, `.notFound`, …): `Response.text .notFound "…"` says what it
    means, and a typo does not compile. A code with no name here is
    `⟨code⟩`.

    A numeric literal still works (`Response.text 404 "…"`), so code
    written before this type compiles unchanged.

    The status is the number, not a constructor per code, so one code has
    one value: `⟨404⟩ == .notFound`. -/
structure Status where
  code : Nat
  deriving DecidableEq, Repr, Inhabited, Hashable, Ord

instance : OfNat Status n := ⟨⟨n⟩⟩

namespace Status

def switchingProtocols : Status := ⟨101⟩
def ok : Status := ⟨200⟩
def created : Status := ⟨201⟩
def accepted : Status := ⟨202⟩
def noContent : Status := ⟨204⟩
def partialContent : Status := ⟨206⟩
/-- WebDAV (RFC 4918). -/
def multiStatus : Status := ⟨207⟩
def movedPermanently : Status := ⟨301⟩
def found : Status := ⟨302⟩
def seeOther : Status := ⟨303⟩
def notModified : Status := ⟨304⟩
def temporaryRedirect : Status := ⟨307⟩
def permanentRedirect : Status := ⟨308⟩
def badRequest : Status := ⟨400⟩
def unauthorized : Status := ⟨401⟩
def forbidden : Status := ⟨403⟩
def notFound : Status := ⟨404⟩
def methodNotAllowed : Status := ⟨405⟩
def notAcceptable : Status := ⟨406⟩
def requestTimeout : Status := ⟨408⟩
def conflict : Status := ⟨409⟩
def gone : Status := ⟨410⟩
def lengthRequired : Status := ⟨411⟩
def preconditionFailed : Status := ⟨412⟩
def contentTooLarge : Status := ⟨413⟩
def uriTooLong : Status := ⟨414⟩
def unsupportedMediaType : Status := ⟨415⟩
def rangeNotSatisfiable : Status := ⟨416⟩
def misdirectedRequest : Status := ⟨421⟩
def unprocessableContent : Status := ⟨422⟩
/-- WebDAV (RFC 4918). -/
def locked : Status := ⟨423⟩
def tooManyRequests : Status := ⟨429⟩
def requestHeaderFieldsTooLarge : Status := ⟨431⟩
def internalServerError : Status := ⟨500⟩
def notImplemented : Status := ⟨501⟩
def badGateway : Status := ⟨502⟩
def serviceUnavailable : Status := ⟨503⟩
def gatewayTimeout : Status := ⟨504⟩
/-- WebDAV (RFC 4918). -/
def insufficientStorage : Status := ⟨507⟩

/-- The reason phrase for the status line. A code without one gets the
    phrase of its class (`"Client Error"` for an unnamed 4xx), never a
    phrase that says something else. -/
def reason (s : Status) : String :=
  match s.code with
  | 101 => "Switching Protocols"
  | 200 => "OK" | 201 => "Created" | 202 => "Accepted" | 204 => "No Content"
  | 206 => "Partial Content" | 207 => "Multi-Status"
  | 301 => "Moved Permanently" | 302 => "Found" | 303 => "See Other"
  | 304 => "Not Modified" | 307 => "Temporary Redirect" | 308 => "Permanent Redirect"
  | 400 => "Bad Request" | 401 => "Unauthorized" | 403 => "Forbidden"
  | 404 => "Not Found" | 405 => "Method Not Allowed" | 406 => "Not Acceptable"
  | 408 => "Request Timeout" | 409 => "Conflict" | 410 => "Gone"
  | 411 => "Length Required" | 412 => "Precondition Failed"
  | 413 => "Content Too Large" | 414 => "URI Too Long"
  | 415 => "Unsupported Media Type" | 416 => "Range Not Satisfiable"
  | 421 => "Misdirected Request" | 422 => "Unprocessable Content" | 423 => "Locked"
  | 429 => "Too Many Requests" | 431 => "Request Header Fields Too Large"
  | 500 => "Internal Server Error" | 501 => "Not Implemented" | 502 => "Bad Gateway"
  | 503 => "Service Unavailable" | 504 => "Gateway Timeout"
  | 507 => "Insufficient Storage"
  | c => if c < 200 then "Informational" else if c < 300 then "Success"
    else if c < 400 then "Redirection" else if c < 500 then "Client Error"
    else "Server Error"

/-- 2xx. -/
def isSuccess (s : Status) : Bool := 200 ≤ s.code && s.code < 300
/-- 3xx. -/
def isRedirect (s : Status) : Bool := 300 ≤ s.code && s.code < 400
/-- 4xx. -/
def isClientError (s : Status) : Bool := 400 ≤ s.code && s.code < 500
/-- 5xx. -/
def isServerError (s : Status) : Bool := 500 ≤ s.code && s.code < 600

/-- 4xx, 5xx and anything above. -/
def isError (s : Status) : Bool := 400 ≤ s.code
/-- 1xx: another response follows (after `101`, another protocol does). -/
def isInformational (s : Status) : Bool := 100 ≤ s.code && s.code < 200

/-- `204`, `304` and every 1xx carry no body (RFC 9110 §6.4.1). -/
def forbidsBody (s : Status) : Bool := s.code < 200 || s.code == 204 || s.code == 304

instance : LT Status := ⟨fun a b => a.code < b.code⟩
instance : LE Status := ⟨fun a b => a.code ≤ b.code⟩
instance (a b : Status) : Decidable (a < b) := inferInstanceAs (Decidable (a.code < b.code))
instance (a b : Status) : Decidable (a ≤ b) := inferInstanceAs (Decidable (a.code ≤ b.code))

instance : ToString Status := ⟨fun s => toString s.code⟩

end Status

end LeanTea.Net.Http
