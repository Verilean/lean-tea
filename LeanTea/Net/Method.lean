module

public section

/-! # HTTP request methods, as a type -/

namespace LeanTea.Net.Http

/-- An HTTP request method. Methods are case-sensitive (RFC 9110 §9.1):
    `get` is not `GET`. A route written with a constructor cannot be
    misspelled the way a string can (`"Get"` compiles and never matches).

    A method not listed here is `other` with its token as sent; make one
    with `Method.ofString`, which gives the listed ones their constructor,
    so a method has one value and `==` compares methods. -/
inductive Method where
  | get | head | post | put | delete | connect | options | trace | patch
  /-- WebDAV (RFC 4918). -/
  | propfind | proppatch | mkcol | copy | move | lock | unlock
  | other (token : String)
  deriving DecidableEq, Repr, Inhabited, Hashable

namespace Method

/-- The token on the request line. -/
protected def toString : Method → String
  | get => "GET" | head => "HEAD" | post => "POST" | put => "PUT"
  | delete => "DELETE" | connect => "CONNECT" | options => "OPTIONS"
  | trace => "TRACE" | patch => "PATCH"
  | propfind => "PROPFIND" | proppatch => "PROPPATCH" | mkcol => "MKCOL"
  | copy => "COPY" | move => "MOVE" | lock => "LOCK" | unlock => "UNLOCK"
  | other t => t

instance : ToString Method := ⟨Method.toString⟩

/-- The method a request-line token names, exactly as written: `"GET"` is
    `get`, `"get"` is `other "get"`. -/
def ofString : String → Method
  | "GET" => get | "HEAD" => head | "POST" => post | "PUT" => put
  | "DELETE" => delete | "CONNECT" => connect | "OPTIONS" => options
  | "TRACE" => trace | "PATCH" => patch
  | "PROPFIND" => propfind | "PROPPATCH" => proppatch | "MKCOL" => mkcol
  | "COPY" => copy | "MOVE" => move | "LOCK" => lock | "UNLOCK" => unlock
  | t => other t

/-- Safe: only reads (RFC 9110 §9.2.1; PROPFIND, RFC 4918 §9.1). A request
    with any other method changes something, so it needs protection from
    cross-site forgery. An `other` method is not taken to be safe. -/
def isSafe : Method → Bool
  | get | head | options | trace | propfind => true
  | _ => false

end Method

end LeanTea.Net.Http
