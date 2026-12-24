import LeanTea

/-! # Diagram.Guard — a token for the page and its API

A host that serves the editor to people it has signed in itself (a
desktop that embeds it through its own relay, say) gives
`diagram_serve` a token, and adds it to every request it forwards. The
page itself never sees the token: it is not written into the HTML, the
script or a cookie. Without the token, nothing but `/mcp` (which checks
its own) is answered, so another program or person on the same machine
cannot read or change the diagrams through the loopback port. -/

namespace Diagram

open LeanTea.Net.Http

/-- The token from `LEANTEA_API_TOKEN`, or from the file named by
    `LEANTEA_API_TOKEN_FILE` (trailing white space dropped). -/
def apiTokenFromEnv : IO (Option String) := do
  if let some t := (← IO.getEnv "LEANTEA_API_TOKEN").map (·.trimAscii.toString) |>.filter (!·.isEmpty) then
    return some t
  match (← IO.getEnv "LEANTEA_API_TOKEN_FILE").filter (!·.isEmpty) with
  | some path =>
    let t := (← IO.FS.readFile path).trimAscii.toString
    if t.isEmpty then throw <| IO.userError s!"diagram_serve: {path} is empty"
    return some t
  | none => return none

/-- Does `req` carry `Authorization: Bearer token`? Compared in constant
    time for tokens of the same length. -/
def hasToken (token : String) (req : Request) : Bool :=
  let auth := (req.header? "authorization").getD ""
  -- The scheme is case-insensitive.
  let (scheme, cred) := match auth.splitOn " " with
    | s :: rest => (s.toLower, (" ".intercalate rest).trimAscii.toString)
    | [] => ("", "")
  let want := token.toUTF8
  let got := cred.toUTF8
  !token.isEmpty && scheme == "bearer" && want.size == got.size &&
    LeanTea.Crypto.Password.constantTimeEq want got

/-- `h`, answering 401 to every request without the token except those
    for `/mcp`. The answer says neither the token nor what was sent. -/
def requireToken (token : String) (h : Request → IO Response) (req : Request) : IO Response :=
  if req.path == "/mcp" || hasToken token req then h req
  else
    return { status := .unauthorized, headers := #[("content-type", "text/plain; charset=utf-8"),
      ("www-authenticate", "Bearer")], body := "unauthorized\n".toUTF8 }

end Diagram
