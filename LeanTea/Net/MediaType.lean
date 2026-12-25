module

public section

/-! # Media types — what a `Content-Type` says -/

namespace LeanTea.Net.Http

/-- A media type (RFC 9110 §8.3.1): `text/html; charset=utf-8`. The names
    are in lower case, as `parse?` gives them, since case means nothing in
    them. Two values are equal when their parameters are too; `is` compares
    only `type/subtype`. -/
structure MediaType where
  type    : String
  subtype : String
  params  : List (String × String) := []
  deriving BEq, DecidableEq, Repr, Inhabited, Hashable

namespace MediaType

/-- A character of a token (RFC 9110 §5.6.2). -/
private def isTokenChar (c : Char) : Bool :=
  c.isAlphanum || "!#$%&'*+-.^_`|~".toList.contains c

private def isToken (s : String) : Bool := !s.isEmpty && s.toList.all isTokenChar

/-- A character that may stand in quotes, with a backslash or without
    (§5.6.4): a tab, or anything that is not a control character. -/
private def isQuotable (c : Char) : Bool := c == '\t' || (c.toNat ≥ 0x20 && c.toNat != 0x7F)

private def isBlank (c : Char) : Bool := c == ' ' || c == '\t'

/-- A parameter value that is not a token is written in quotes. -/
private def value (s : String) : String :=
  if isToken s then s
  else
    let escaped := (s.replace "\\" "\\\\").replace "\"" "\\\""
    s!"\"{escaped}\""

/-- As it stands in a header. -/
protected def toString (m : MediaType) : String :=
  s!"{m.type}/{m.subtype}" ++ String.join (m.params.map fun (k, v) => s!"; {k}={value v}")

instance : ToString MediaType := ⟨MediaType.toString⟩

/-- `;` and a parameter, over and over. -/
private partial def parseParams (cs : List Char) (acc : List (String × String)) :
    Option (List (String × String)) :=
  match cs.dropWhile isBlank with
  | [] => some acc.reverse
  | ';' :: cs =>
    let cs := cs.dropWhile isBlank
    let name := String.ofList (cs.takeWhile isTokenChar)
    match cs.dropWhile isTokenChar with
    | '=' :: '"' :: rest => do
      guard !name.isEmpty
      let (v, rest) ← quoted rest []
      parseParams rest ((name.toLower, v) :: acc)
    | '=' :: rest => do
      let v := String.ofList (rest.takeWhile isTokenChar)
      guard (!name.isEmpty && !v.isEmpty)
      parseParams (rest.dropWhile isTokenChar) ((name.toLower, v) :: acc)
    -- a `;` with nothing after it is allowed
    | rest => if name.isEmpty then parseParams rest acc else none
  | _ => none
where
  quoted : List Char → List Char → Option (String × List Char)
    | '"' :: cs, buf => some (String.ofList buf.reverse, cs)
    | '\\' :: c :: cs, buf => if isQuotable c then quoted cs (c :: buf) else none
    | c :: cs, buf => if isQuotable c then quoted cs (c :: buf) else none
    | [], _ => none

/-- The media type a header value says, if it is one. -/
def parse? (s : String) : Option MediaType := do
  let cs := s.toList.dropWhile isBlank
  let type := String.ofList (cs.takeWhile isTokenChar)
  let '/' :: cs := cs.dropWhile isTokenChar | none
  let subtype := String.ofList (cs.takeWhile isTokenChar)
  guard (!type.isEmpty && !subtype.isEmpty)
  return { type := type.toLower, subtype := subtype.toLower, params := ← parseParams (cs.dropWhile isTokenChar) [] }

/-- The same `type/subtype`, whatever the parameters. -/
def is (a b : MediaType) : Bool := a.type == b.type && a.subtype == b.subtype

/-- Without parameters. -/
def bare (m : MediaType) : MediaType := { m with params := [] }

/-- The header that says it: `headers := #[MediaType.json.header]`. -/
def header (m : MediaType) : String × String := ("content-type", toString m)

private def utf8 (type subtype : String) : MediaType := ⟨type, subtype, [("charset", "utf-8")]⟩

def text : MediaType := utf8 "text" "plain"
def html : MediaType := utf8 "text" "html"
def css : MediaType := utf8 "text" "css"
def markdown : MediaType := utf8 "text" "markdown"
def javascript : MediaType := utf8 "application" "javascript"
def json : MediaType := utf8 "application" "json"
def xml : MediaType := utf8 "application" "xml"
/-- An HTML form as a browser posts it. -/
def form : MediaType := ⟨"application", "x-www-form-urlencoded", []⟩
/-- Bytes of no known type. -/
def bytes : MediaType := ⟨"application", "octet-stream", []⟩
def pdf : MediaType := ⟨"application", "pdf", []⟩
def wasm : MediaType := ⟨"application", "wasm", []⟩
def svg : MediaType := ⟨"image", "svg+xml", []⟩
def png : MediaType := ⟨"image", "png", []⟩
def jpeg : MediaType := ⟨"image", "jpeg", []⟩
def gif : MediaType := ⟨"image", "gif", []⟩
def webp : MediaType := ⟨"image", "webp", []⟩
def icon : MediaType := ⟨"image", "x-icon", []⟩
def woff : MediaType := ⟨"font", "woff", []⟩
def woff2 : MediaType := ⟨"font", "woff2", []⟩

/-- File name endings and what they stand for. -/
def byExtension : List (String × MediaType) := [
  (".html", html), (".css", css), (".js", javascript), (".mjs", javascript), (".json", json),
  (".xml", xml), (".txt", text), (".md", markdown), (".svg", svg), (".png", png), (".jpg", jpeg),
  (".jpeg", jpeg), (".gif", gif), (".webp", webp), (".ico", icon), (".wasm", wasm),
  (".woff2", woff2), (".woff", woff), (".pdf", pdf)]

/-- The type of a file, by the end of its name; `bytes` if that says
    nothing. -/
def ofPath (path : String) : MediaType :=
  let path := path.toLower
  ((byExtension.find? fun (ext, _) => path.endsWith ext).map (·.2)).getD bytes

end MediaType

end LeanTea.Net.Http
