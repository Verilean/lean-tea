module

public import LeanTea
public import LeanTea.Html.Safe
public import LeanTea.Net.SafePath
public import LeanTea.Net.SafeRedirect
public import LeanTea.Net.Csp
public import LeanTea.Os.SafeCmd
public import LeanTea.Form.Csrf
public import LeanTea.StateMachine
public import StateMachine.Order

public section

/-! # examples/Tests/SecuritySpec.lean — one binary for the
    construction-time security guarantees.

Consolidates the per-primitive smoke binaries (SafeHtml, SafePath,
SafeCmd, SafeHeader, SafeRedirect) into a single LSpec runner so CI
runs **one step** instead of five. The richer integration smokes
(`auth_proof_smoke`, `safequery_smoke`) keep their own binaries
because they spin up SQLite + sessions.

Each `group` mirrors one primitive's `SECURITY.md` section. Adding
a new allow-list entry to a primitive? Add an `it` here and the
build fails until the new case is green. -/

open LeanTea LeanTea.Html LeanTea.LSpec
open LeanTea.Net.Http (Response)
open LeanTea.Net (SafePath SafeRedirect Csp CspSrc)
open LeanTea.Net.Http (Response.csp)
open LeanTea.Os (SafeCmd)
open LeanTea.Form.Csrf (Config hiddenInput)

/-! ## helpers -/

private def isOk    [Inhabited α] : Except String α → Bool | .ok _ => true | .error _ => false
private def isError [Inhabited α] : Except String α → Bool | .ok _ => false | .error _ => true

private def hasSubstr (haystack needle : String) : Bool :=
  (haystack.splitOn needle).length > 1

/-! ## 1 · SafeHtml — XSS via attribute names and URL schemes -/

def safeHtmlSpec : LSpec := group "SafeHtml (Primitive 4)" [
  group "rejected attribute names" [
    it "onclick rejected"                  (isError (SafeAttr.text "onclick" "x")),
    it "onerror rejected"                  (isError (SafeAttr.text "onerror" "x")),
    it "style (not on allow-list)"         (isError (SafeAttr.text "style"   "x"))
  ],
  group "rejected URL schemes" [
    it "javascript: rejected"              (isError (SafeAttr.url  "href" "javascript:alert(1)")),
    it "data:text/html rejected"           (isError (SafeAttr.url  "href" "data:text/html,1")),
    it "case-insensitive javascript:"      (isError (SafeAttr.url  "href" "JaVaScRiPt:1")),
    it "vbscript: rejected"                (isError (SafeAttr.url  "href" "vbscript:msgbox()")),
    it "tab / newline inside the scheme rejected"
      (isError (SafeAttr.url "href" "java\tscript:alert(1)") &&
        isError (SafeAttr.url "href" "java\nscript:alert(1)")),
    it "leading control characters and spaces rejected"
      (isError (SafeAttr.url "href" "\x01javascript:alert(1)") &&
        isError (SafeAttr.url "href" "  javascript:alert(1)")),
    it "schemes outside http/https/mailto/tel rejected"
      (isError (SafeAttr.url "href" "data:image/svg+xml,<svg/>") &&
        isError (SafeAttr.url "src" "file:///etc/passwd")),
    it "http(s), mailto, tel and relative URLs accepted"
      (isOk (SafeAttr.url "href" "https://example.com/a?b=c:d") &&
        isOk (SafeAttr.url "href" "mailto:a@example.com") &&
        isOk (SafeAttr.url "href" "tel:+81-3") && isOk (SafeAttr.url "href" "/x?y=a:b") &&
        isOk (SafeAttr.url "href" "#top") && isOk (SafeAttr.url "href" "page.html")),
    it "data-msg is a message, not a URL (colons allowed via text)"
      (isOk (SafeAttr.text "data-msg" "select:A1") && isError (SafeAttr.url "data-msg" "x")),
    it "srcset checks every candidate"
      (isOk (SafeAttr.url "srcset" "a.png 1x, https://cdn.example/b.png 2x") &&
        isError (SafeAttr.url "srcset" "a.png 1x, javascript:alert(1) 2x")),
    it "URL attributes refused as plain text"
      (isError (SafeAttr.text "href" "javascript:alert(1)") &&
        isError (SafeAttr.text "src" "x") && isError (SafeAttr.text "formaction" "x") &&
        isError (SafeAttr.text "poster" "x") && isError (SafeAttr.text "srcset" "x"))
  ],
  group "accepted (allow-list)" [
    it "class accepted"                    (isOk    (SafeAttr.text "class" "btn")),
    it "data-* accepted"                   (isOk    (SafeAttr.text "data-test" "x")),
    it "aria-* accepted"                   (isOk    (SafeAttr.text "aria-label" "x")),
    it "relative URL accepted"             (isOk    (SafeAttr.url  "href" "/login")),
    it "https URL accepted"                (isOk    (SafeAttr.url  "href" "https://x.com")),
    it "mailto URL accepted"               (isOk    (SafeAttr.url  "href" "mailto:hi@x.com"))
  ]
]

/-! ## 2 · SafePath — Path Traversal -/

def safePathSpec : LSpec :=
  let ws := "/srv/uploads"
  let okAndEq (s : Except String SafePath) (expected : String) : Bool :=
    match s with | .ok p => p.value == expected | .error _ => false
  group "SafePath (Primitive 5)" [
    group "relative workspaces" [
      it "a relative workspace is refused (it would cover the whole filesystem)"
        ((match SafePath.under "." "etc/passwd" with | .ok _ => false | .error _ => true) &&
         (match SafePath.under "data" "x" with | .ok _ => false | .error _ => true))
    ],
    group "accepted" [
      it "relative joined"
        (okAndEq (SafePath.under ws "a.txt") "/srv/uploads/a.txt"),
      it "nested relative"
        (okAndEq (SafePath.under ws "sub/dir/b.txt") "/srv/uploads/sub/dir/b.txt"),
      it "absolute under ws"
        (okAndEq (SafePath.under ws "/srv/uploads/sub/x") "/srv/uploads/sub/x"),
      it "`.`/`..` normalised"
        (okAndEq (SafePath.under ws "a/./b/../c.txt") "/srv/uploads/a/c.txt"),
      it "trailing-slash workspace"
        (okAndEq (SafePath.under "/srv/uploads/" "ok.txt") "/srv/uploads/ok.txt")
    ],
    group "rejected" [
      it "`..` escapes"                      (isError (SafePath.under ws "../etc/passwd")),
      it "deep `..` escapes"                 (isError (SafePath.under ws "a/../../etc/passwd")),
      it "absolute outside ws"               (isError (SafePath.under ws "/etc/passwd")),
      it "sibling-prefix attack"             (isError (SafePath.under ws "/srv/uploads-attacker/x")),
      it "NUL byte"                          (isError (SafePath.under ws "a.txt\u0000.png"))
    ]
  ]

/-! ## 3 · SafeCmd — OS Command Injection -/

def safeCmdSpec : LSpec := group "SafeCmd (Primitive 6)" [
  group "accepted argv-style" [
    it "echo"            (isOk    (SafeCmd.exec "echo" ["hi"])),
    it "/usr/bin/env"    (isOk    (SafeCmd.exec "/usr/bin/env" ["printf", "x"])),
    it "ls"              (isOk    (SafeCmd.exec "ls" ["-la"]))
  ],
  group "rejected shells by basename" [
    it "sh"              (isError (SafeCmd.exec "sh" ["-c", "evil"])),
    it "bash"            (isError (SafeCmd.exec "bash" ["-c", "evil"])),
    it "/usr/bin/bash"   (isError (SafeCmd.exec "/usr/bin/bash" ["-c", "evil"])),
    it "/bin/zsh"        (isError (SafeCmd.exec "/bin/zsh" ["-c", "evil"]))
  ],
  group "rejected NUL bytes" [
    it "NUL in cmd"      (isError (SafeCmd.exec "echo\u0000sh" ["hi"])),
    it "NUL in args"     (isError (SafeCmd.exec "echo" ["hi\u0000; rm"]))
  ]
]

/-! ## 4 · SafeHeader — HTTP header injection + clickjacking baseline -/

def safeHeaderSpec : LSpec :=
  let r0 : Response := .text .ok "ok"
  let serialised (r : Response) : String := String.fromUTF8! r.toBytes
  let defaultHas (needle : String) : Bool :=
    hasSubstr (serialised r0.defaultSecurityHeaders) needle
  let optedOut := r0.defaultSecurityHeaders (frameOptions := none)
  let optedOutS := serialised optedOut
  let traceBytes := match r0.setHeader "x-trace-id" "abc-123" with
                    | .ok r    => serialised r
                    | .error _ => ""
  let redirSerialised := serialised (Response.redirect "/dash\r\nset-cookie: pwned=1")
  group "Response.setHeader + defaultSecurityHeaders (Primitive 7)" [
    group "CRLF/NUL rejected" [
      it "CRLF in name"        (isError (r0.setHeader "x-evil\r\nset-cookie" "x")),
      it "CRLF in value"       (isError (r0.setHeader "x-test" "evil\r\nset-cookie: a=b")),
      it "LF-only in value"    (isError (r0.setHeader "x-test" "evil\nset-cookie: a=b")),
      it "NUL in value"        (isError (r0.setHeader "x-test" "ok\u0000x"))
    ],
    group "safe header lives through serialisation" [
      it "x-trace-id appears in toBytes" (hasSubstr traceBytes "x-trace-id: abc-123")
    ],
    group "defaultSecurityHeaders" [
      it "X-Frame-Options: DENY"           (defaultHas "x-frame-options: DENY"),
      it "X-Content-Type-Options: nosniff" (defaultHas "x-content-type-options: nosniff"),
      it "Referrer-Policy: no-referrer"    (defaultHas "referrer-policy: no-referrer"),
      it "Permissions-Policy: …"           (defaultHas "permissions-policy: geolocation=()")
    ],
    group "frameOptions := none opts out" [
      it "X-Frame-Options absent" (!hasSubstr optedOutS "x-frame-options"),
      it "but nosniff still present" (hasSubstr optedOutS "x-content-type-options: nosniff")
    ],
    group "Response.redirect strips CR/LF (defence in depth)" [
      it "no injected `\\r\\nset-cookie:`"  (!hasSubstr redirSerialised "\r\nset-cookie: pwned"),
      it "location header still emitted"   (hasSubstr redirSerialised "location: /dash")
    ]
  ]

/-! ## 5 · SafeRedirect — Open Redirect -/

def safeRedirectSpec : LSpec :=
  let trusted := ["https://app.example", "https://api.example.com"]
  let okAndEq (s : Except String SafeRedirect) (expected : String) : Bool :=
    match s with | .ok r => r.location == expected | .error _ => false
  group "SafeRedirect (Primitive 8)" [
    group "accepted relative paths" [
      it "/dashboard"     (okAndEq (SafeRedirect.to trusted "/dashboard") "/dashboard"),
      it "path+query"     (okAndEq (SafeRedirect.to trusted "/users/me?x=1") "/users/me?x=1")
    ],
    group "accepted trusted origins" [
      it "exact origin"        (okAndEq (SafeRedirect.to trusted "https://app.example") "https://app.example"),
      it "path under origin"   (isOk    (SafeRedirect.to trusted "https://app.example/foo/bar"))
    ],
    group "rejected protocol-relative" [
      it "//evil.example"      (isError (SafeRedirect.to trusted "//evil.example/x")),
      it "/\\\\evil.example"   (isError (SafeRedirect.to trusted "/\\evil.example/x")),
      it "tab that browsers drop (/\\t/evil.example)" (isError (SafeRedirect.to trusted "/\t/evil.example")),
      it "other control characters and backslashes anywhere"
        (isError (SafeRedirect.to trusted "/\x0b/evil.example") &&
          isError (SafeRedirect.to trusted "/a\\..\\..\\evil.example") &&
          isError (SafeRedirect.to trusted "/x\x7f"))
    ],
    group "rejected dangerous schemes" [
      it "javascript:"             (isError (SafeRedirect.to trusted "javascript:alert(1)")),
      it "javascript: case-insens" (isError (SafeRedirect.to trusted "JaVaScRiPt:1")),
      it "data:"                   (isError (SafeRedirect.to trusted "data:text/html,1")),
      it "vbscript:"               (isError (SafeRedirect.to trusted "vbscript:1")),
      it "file:"                   (isError (SafeRedirect.to trusted "file:///etc/passwd"))
    ],
    group "rejected: not on allow-list" [
      it "evil origin"             (isError (SafeRedirect.to trusted "https://evil.example/x")),
      it "sibling-prefix origin"   (isError (SafeRedirect.to trusted "https://app.example.evil.com/x"))
    ],
    group "rejected: CR/LF/NUL (defence in depth)" [
      it "CRLF"                    (isError (SafeRedirect.to trusted "/foo\r\nset-cookie: pwned")),
      it "NUL"                     (isError (SafeRedirect.to trusted "/foo\u0000bar"))
    ]
  ]

/-! ## 6 · CSP typed builder -/

def cspSpec : LSpec :=
  let strict := Csp.strict.render
  let custom : Csp :=
    { Csp.strict with
      scriptSrc := [.self, .host "https://cdn.example.com", .nonce "abc123"],
      reportTo  := some "csp-endpoint" }
  let customRendered := custom.render
  let reportOnly : Csp := { Csp.strict with reportOnly := true }
  group "Net.Csp (Primitive 9)" [
    group "render emits the directive name and source keywords" [
      it "strict has default-src 'none'"      (hasSubstr strict "default-src 'none'"),
      it "strict has script-src 'self'"       (hasSubstr strict "script-src 'self'"),
      it "strict has frame-ancestors 'none'"  (hasSubstr strict "frame-ancestors 'none'"),
      it "directive separator is `; `"        (hasSubstr strict "; ")
    ],
    group "custom directives are typed values, not strings" [
      it "host source rendered verbatim"
        (hasSubstr customRendered "https://cdn.example.com"),
      it "nonce wrapped in single quotes"
        (hasSubstr customRendered "'nonce-abc123'"),
      it "report-to directive present"
        (hasSubstr customRendered "report-to csp-endpoint")
    ],
    group "reportOnly flips the header *name*" [
      it "Csp.strict → enforce header"
        (Csp.strict.headerName == "content-security-policy"),
      it "reportOnly → report-only header"
        (reportOnly.headerName == "content-security-policy-report-only")
    ],
    group "Response.csp attaches via setHeader! (CR/LF still refused)" [
      it "header lands in toBytes" (
        let resp : Response := (Response.text .ok "ok").csp Csp.strict
        let s := String.fromUTF8! resp.toBytes
        hasSubstr s "content-security-policy: default-src 'none'")
    ]
  ]

/-! ## 7 · CSRF double-submit token -/

def csrfSpec : LSpec :=
  let cfg : LeanTea.Form.Csrf.Config := { secure := false }
  let mkReq (cookie body : String) : LeanTea.Net.Http.Request := {
    method  := .post, path := "/save", query := "",
    headers := if cookie.isEmpty then #[] else #[("cookie", cookie)],
    body    := body.toUTF8 }
  let goodReq     := mkReq "csrf=abc123" "_csrf=abc123&other=field"
  let mismatchReq := mkReq "csrf=abc123" "_csrf=DIFFERENT&other=field"
  let noCookieReq := mkReq ""            "_csrf=abc123"
  let noFieldReq  := mkReq "csrf=abc123" "other=field"
  let html := (LeanTea.Form.Csrf.hiddenInput cfg "abc123").render
  let okOf (e : Except String Unit) : Bool :=
    match e with | .ok ()    => true  | .error _ => false
  let errOf (e : Except String Unit) : Bool :=
    match e with | .ok ()    => false | .error _ => true
  group "Form.Csrf (Primitive 10)" [
    group "verify accepts matching cookie + field" [
      it "double-submit matches"  (okOf  (cfg.verify goodReq))
    ],
    group "verify refuses tampering" [
      it "mismatched values"      (errOf (cfg.verify mismatchReq)),
      it "missing cookie"         (errOf (cfg.verify noCookieReq)),
      it "missing field"          (errOf (cfg.verify noFieldReq))
    ],
    group "hidden input renders as expected" [
      it "name attribute"   (hasSubstr html "name=\"_csrf\""),
      it "value attribute"  (hasSubstr html "value=\"abc123\""),
      it "type=hidden"      (hasSubstr html "type=\"hidden\"")
    ]
  ]

/-! ## 8 · State-machine GADT (Order example) -/

def stateMachineSpec : LSpec :=
  /- Build the legal lifecycle. Each `apply` is a separate compile
     step — the types stitch through `draft → submitted → paid →
     shipped` exactly because the constructors line up. -/
  let order0  : OrderSM.Order .draft     := OrderSM.fresh 1 1000
  let order1  : OrderSM.Order .submitted := order0.apply .submit
  let order2  : OrderSM.Order .paid      := order1.apply .pay
  let order3  : OrderSM.Order .shipped   := order2.apply .ship
  let order2c : OrderSM.Order .cancelled := order2.apply .cancel
  group "StateMachine (Primitive 11) — Order lifecycle" [
    group "legal transitions compile and update the payload" [
      it "draft.submit preserves total"
        (order1.id == 1 && order1.total == 1000),
      it "submitted.pay fills paidAmt"
        (order2.paidAmt == 1000),
      it "paid.ship sets shippedAt"
        (order3.shippedAt == 1_700_000_000),
      it "any.cancel zeroes payload"
        (order2c.total == 0 && order2c.paidAmt == 0)
    ],
    group "illegal transitions are documented in source as compile errors" [
      /-
        Try uncommenting:

          let bad := order0.apply OrderSM.Transition.pay
          -- error: application type mismatch
          --   expected OrderTransition .draft ?
          --   got      OrderTransition .submitted .paid

        and the build refuses to proceed. There is **no value-level
        path** from a `.draft` order to `.paid` — Lean's dependent
        types make the bug class unrepresentable.
      -/
      it "(see source comment block — the compile error is the test)" true
    ]
  ]

/-! ## HTTP methods are a type -/

open LeanTea.Net.Http in
def methodSpec : IO LSpec := do
  let listed : List Method := [.get, .head, .post, .put, .delete, .connect, .options, .trace,
    .patch, .propfind, .proppatch, .mkcol, .copy, .move, .lock, .unlock]
  let parsed (line : String) : Option Method :=
    (parseRequest (line ++ "\r\nHost: x\r\n\r\n").toUTF8 .empty).map (·.method)
  let cfg : LeanTea.Form.Csrf.Config := { secure := false }
  let gated := LeanTea.Form.Csrf.gate cfg fun _ => pure (Response.text .ok "ran\n")
  let status (m : Method) : IO Nat := do
    return (← gated { method := m, path := "/x", query := "", headers := #[], body := .empty }).status.code
  return group "Http.Method" [
    it "every listed method reads back from its token"
      (listed.all fun m => Method.ofString m.toString == m),
    it "a token is taken exactly: get is not GET"
      (Method.ofString "get" == .other "get" && Method.ofString "GET" == .get),
    it "a request line gives its method, unlisted ones kept as sent"
      (parsed "GET / HTTP/1.1" == some .get && parsed "get / HTTP/1.1" == some (.other "get")
        && parsed "PURGE / HTTP/1.1" == some (.other "PURGE")),
    it "only reading methods are safe"
      ([Method.get, .head, .options, .trace, .propfind].all (·.isSafe) &&
       [Method.post, .put, .patch, .delete, .mkcol, .move, .other "PURGE"].all (!·.isSafe)),
    it "idempotent methods are the safe ones, put, delete and the WebDAV writes but lock"
      ([Method.get, .head, .options, .trace, .propfind, .put, .delete, .proppatch, .mkcol,
          .copy, .move, .unlock].all (·.isIdempotent) &&
       [Method.post, .patch, .connect, .lock, .other "PURGE", .other "get"].all (!·.isIdempotent)),
    it "every safe method is idempotent" (listed.all fun m => !m.isSafe || m.isIdempotent),
    it "the CSRF gate lets a safe method through without a token" ((← status .get) == 200),
    it "and checks every other one, unlisted ones too"
      ((← status .post) == 403 && (← status .mkcol) == 403 && (← status (.other "PURGE")) == 403),
    it "an idempotent method that writes still needs a token"
      ((← status .put) == 403 && (← status .delete) == 403 && (← status .move) == 403)
  ]

open LeanTea.Net.Http in
def statusSpec : LSpec :=
  let line (s : Status) : String :=
    ((String.fromUTF8? (Response.text s "").toBytes).getD "").splitOn "\r\n" |>.headD ""
  group "Http.Status" [
    it "a literal and a name are the same status" ((404 : Status) == .notFound && (⟨200⟩ : Status) == .ok),
    it "the status line has the code and its own phrase"
      (line .notFound == "HTTP/1.1 404 Not Found" && line .tooManyRequests == "HTTP/1.1 429 Too Many Requests"
        && line .multiStatus == "HTTP/1.1 207 Multi-Status") (line .tooManyRequests),
    it "a code without a phrase is not called OK"
      (line 418 == "HTTP/1.1 418 Client Error" && line 599 == "HTTP/1.1 599 Server Error") (line 418)
  ]

open LeanTea.Net.Http in
def mediaTypeSpec : LSpec :=
  let p (s : String) := MediaType.parse? s
  let shown (s : String) := (p s).map toString
  let req (ct : String) : Request :=
    { method := .post, path := "/", query := "", headers := #[("content-type", ct)], body := .empty }
  let json (ct : String) := (req ct).mediaType?.any (·.is .json)
  group "Http.MediaType" [
    it "case and blanks do not matter" (p " Text/HTML ;  Charset=utf-8 " == some .html),
    it "a type is what it says, not what it starts with"
      (json "application/json" && json "Application/JSON; charset=UTF-8" && json "application/json;" &&
        ["application/jsonx", "application/json-patch+json", "text/plain; a=application/json",
         "text/plain, application/json", "application/json, text/plain", "application / json", ""].all (!json ·)),
    it "a quoted parameter may hold ; and escapes, and is written back in quotes"
      (p "multipart/form-data; boundary=\"a;b \\\"c\"" == some ⟨"multipart", "form-data", [("boundary", "a;b \"c")]⟩
        && shown "multipart/form-data; boundary=\"a;b \\\"c\"" == some "multipart/form-data; boundary=\"a;b \\\"c\""),
    it "a tab, an empty value and characters past ASCII may stand in quotes"
      ([("a\tb", "a\tb"), ("", ""), ("é😀", "é😀"), ("a\\b", "ab"), ("\\\\", "\\")].all fun (written, v) =>
        (p s!"text/plain; x=\"{written}\"") == some ⟨"text", "plain", [("x", v)]⟩ &&
          (p s!"text/plain; x=\"{written}\"").bind (p <| toString ·) == some ⟨"text", "plain", [("x", v)]⟩),
    it "a control character is refused, in quotes, escaped or around the value"
      (((List.range 32).filter (· != 9) ++ [127]).all fun n =>
        let c := Char.ofNat n
        [s!"text/plain; x=\"a{c}b\"", s!"text/plain; x=\"a\\{c}b\"", s!"text/plain{c}", s!"{c}text/plain",
          s!"text/plain; x=a{c}"].all fun s => (p s).isNone),
    it "what is not a media type is none"
      (["json", "/json", "text/", "text/plain; charset", "text/plain; =x", "text/plain; a=\"b", "text/plain x"].all
        fun s => (p s).isNone),
    it "every named type reads back as itself"
      (MediaType.byExtension.all fun (_, m) => p (toString m) == some m),
    it "a file's type comes from the end of its name"
      (MediaType.ofPath "/a/B.HTML" == .html && MediaType.ofPath "x.woff2" == .woff2 && MediaType.ofPath "Makefile" == .bytes),
    it "a response says the type it is given"
      (((Response.html .ok "").headers.toList.lookup "content-type") == some "text/html; charset=utf-8")
  ]

/-! ## MCP HTTP transport access -/

def mcpReq (headers : List (String × String)) (method : LeanTea.Net.Http.Method := .post) : LeanTea.Net.Http.Request :=
  { method, path := "/mcp", query := "", headers := headers.toArray,
    body := "{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"tools/list\"}".toUTF8 }

def mcpAccessSpec : IO LSpec := do
  let called ← IO.mkRef 0
  let h : LeanTea.Mcp.Handler := {
    initializeResult := Lean.Json.null, toolsList := Lean.Json.arr #[]
    callTool := fun _ _ => do called.modify (· + 1); pure Lean.Json.null }
  let open_ := LeanTea.Mcp.httpHandler h
  let tok := LeanTea.Mcp.httpHandler h { token := some "s3cret-token" }
  let json := ("content-type", "application/json")
  let local_ := ("host", "127.0.0.1:8000")
  let status (r : LeanTea.Net.Http.Response) := r.status
  let ok ← open_ (mcpReq [json, local_])
  let localhost ← open_ (mcpReq [json, ("host", "localhost:8000")])
  let plain ← open_ (mcpReq [("content-type", "text/plain"), local_])
  let noType ← open_ (mcpReq [local_])
  let page ← open_ (mcpReq [json, local_, ("origin", "https://evil.example")])
  let rebind ← open_ (mcpReq [json, ("host", "evil.example:8000")])
  let noHost ← open_ (mcpReq [json])
  let allowed ← LeanTea.Mcp.httpHandler h { allowedOrigins := ["https://ui.example"] }
    (mcpReq [json, local_, ("origin", "https://ui.example")])
  let noTok ← tok (mcpReq [json, local_])
  let badTok ← tok (mcpReq [json, local_, ("authorization", "Bearer s3cret-tokeN")])
  let goodTok ← tok (mcpReq [json, local_, ("authorization", "Bearer s3cret-token")])
  let originTok ← LeanTea.Mcp.httpHandler h
      { token := some "s3cret-token", allowedOrigins := ["https://ui.example"], loopbackOnly := false }
      (mcpReq [json, ("origin", "https://ui.example")])
  let lowerBearer ← tok (mcpReq [json, local_, ("authorization", "bearer s3cret-token")])
  let plan := fun (host : String) (token : Option String) =>
    LeanTea.Mcp.listenPlan host {} token
  let planAddr := fun (r : Except String (String × LeanTea.Mcp.Access)) =>
    match r with | .ok (a, acc) => s!"{a} loopbackOnly={acc.loopbackOnly}" | .error _ => "refused"
  return group "MCP HTTP transport access" [
    it "a JSON POST to a loopback Host is served" (status ok == 200 && status localhost == 200),
    it "a non-JSON POST (a page's simple request) is refused with 415"
      (status plain == 415 && status noType == 415),
    it "a request with a foreign Origin is refused" (status page == 403),
    it "an allow-listed Origin is served" (status allowed == 200),
    it "a non-loopback Host (DNS rebinding) is refused" (status rebind == 403 && status noHost == 403),
    it "with a token, a missing or wrong bearer token is 401"
      (status noTok == 401 && status badTok == 401),
    it "with a token, the right bearer token is served" (status goodTok == 200),
    it "listening on 0.0.0.0 without a token is refused" (planAddr (plan "0.0.0.0" none) == "refused"),
    it "localhost listens on 127.0.0.1 (not every interface)"
      (planAddr (plan "localhost" none) == "127.0.0.1 loopbackOnly=true"),
    it "a host that is not an IPv4 address is refused (no fallback to 0.0.0.0)"
      (planAddr (plan "::1" none) == "refused" && planAddr (plan "256.0.0.1" none) == "refused" &&
        planAddr (plan "my-host" (some "t")) == "refused"),
    it "an empty token is refused" (planAddr (plan "0.0.0.0" (some "")) == "refused"),
    it "0.0.0.0 with a token listens without the loopback Host rule"
      (planAddr (plan "0.0.0.0" (some "t")) == "0.0.0.0 loopbackOnly=false"),
    it "an allowed Origin still needs the token" (status originTok == 401),
    it "the Bearer scheme is case-insensitive" (status lowerBearer == 200),
    it "serve refuses a host that is not an IPv4 address"
      (LeanTea.Net.Server.parseIPv4? "localhost" == some ⟨#v[127, 0, 0, 1]⟩ &&
        LeanTea.Net.Server.parseIPv4? "1.2.3" == none && LeanTea.Net.Server.parseIPv4? "1.2.3.300" == none &&
        LeanTea.Net.Server.parseIPv4? "example.com" == none)
  ]

/-! ## MCP stdio bridge (against an in-process HTTP MCP server) -/

def bridgePort : UInt16 := 18790
/-- Nothing listens here. -/
def deadPort : UInt16 := 18791
/-- A server that answers every POST with a JSON body. -/
def chattyPort : UInt16 := 18792
/-- A server that answers every POST with 204 No Content. -/
def silentPort : UInt16 := 18793

/-- The `(id, error code, error message)` of a reply line. -/
def replyParts (line : Option String) : Option (Lean.Json × Int × String) := do
  let j ← (Lean.Json.parse (← line)).toOption
  let id ← (j.getObjVal? "id").toOption
  let err := (j.getObjVal? "error").toOption.getD Lean.Json.null
  let code := (err.getObjValAs? Int "code").toOption.getD 0
  let msg := (err.getObjValAs? String "message").toOption.getD ""
  return (id, code, msg)

def hasSub (s sub : String) : Bool := (s.splitOn sub).length > 1

/-- Run `stdioBridge` with stdin fed from `input`; return what it wrote. -/
def runBridge (url : String) (token : Option String) (input : String) : IO String := do
  let inRef ← IO.mkRef ({ data := input.toUTF8 } : IO.FS.Stream.Buffer)
  let outRef ← IO.mkRef ({} : IO.FS.Stream.Buffer)
  let oldIn ← IO.setStdin (IO.FS.Stream.ofBuffer inRef)
  let oldOut ← IO.setStdout (IO.FS.Stream.ofBuffer outRef)
  try LeanTea.Mcp.stdioBridge url token
  finally
    let _ ← IO.setStdin oldIn
    let _ ← IO.setStdout oldOut
  return String.fromUTF8! (← outRef.get).data

def mcpBridgeSpec : IO LSpec := do
  let h : LeanTea.Mcp.Handler := {
    initializeResult := LeanTea.Mcp.defaultInitializeResult "bridge-test",
    toolsList := Lean.Json.mkObj [("tools", Lean.Json.arr #[])]
    callTool := fun name args => pure (LeanTea.Mcp.textContent s!"{name} {args.compress}") }
  let _ ← IO.asTask (prio := .dedicated)
    (LeanTea.Net.Server.serve bridgePort "127.0.0.1" (LeanTea.Mcp.httpHandler h { token := some "bridge-token" }))
  IO.sleep 200
  let url := s!"http://127.0.0.1:{bridgePort}/mcp"
  let dead := s!"http://127.0.0.1:{deadPort}/mcp"
  let call := "{\"jsonrpc\":\"2.0\",\"id\":7,\"method\":\"tools/call\",\"params\":{\"name\":\"echo\",\"arguments\":{\"a\":1}}}"
  let note := "{\"jsonrpc\":\"2.0\",\"method\":\"notifications/initialized\"}"
  let strId := "{\"jsonrpc\":\"2.0\",\"id\":\"abc\",\"method\":\"tools/list\"}"
  let good ← LeanTea.Mcp.bridgeOnce url (some "bridge-token") call
  let goodNote ← LeanTea.Mcp.bridgeOnce url (some "bridge-token") note
  let noTok ← LeanTea.Mcp.bridgeOnce url none call
  let badTokNote ← LeanTea.Mcp.bridgeOnce url (some "wrong") note
  let down ← LeanTea.Mcp.bridgeOnce dead none strId
  let downNote ← LeanTea.Mcp.bridgeOnce dead none note
  let out ← runBridge url (some "bridge-token")
    ("{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"initialize\"}\n\n" ++ note ++ "\n" ++
     "{\"jsonrpc\":\"2.0\",\"id\":2,\"method\":\"tools/list\"}\n")
  let outLines := (out.splitOn "\n").filter (!·.isEmpty)
  let outIds := outLines.filterMap fun l => (replyParts (some l)).map (·.1)
  let downOut ← runBridge dead none (strId ++ "\n" ++ note ++ "\n")
  let refused ← try let _ ← runBridge "https://127.0.0.1/mcp" none ""; pure false catch _ => pure true
  /- Stubs that answer the wrong way for the message: output follows the
     message (request or notification), not the server's answer. -/
  let _ ← IO.asTask (prio := .dedicated) (LeanTea.Net.Server.serve chattyPort "127.0.0.1"
    (fun _ => pure { status := .ok, headers := #[("content-type", "application/json")],
                     body := "{\"jsonrpc\":\"2.0\",\"id\":null,\"result\":{}}".toUTF8 }))
  let _ ← IO.asTask (prio := .dedicated) (LeanTea.Net.Server.serve silentPort "127.0.0.1"
    (fun _ => pure { status := .noContent }))
  IO.sleep 200
  let chatty := s!"http://127.0.0.1:{chattyPort}/mcp"
  let silent := s!"http://127.0.0.1:{silentPort}/mcp"
  let noteAnswered ← LeanTea.Mcp.bridgeOnce chatty none note
  let callUnanswered ← LeanTea.Mcp.bridgeOnce silent none call
  let noteSilent ← LeanTea.Mcp.bridgeOnce silent none note
  let stubOut ← runBridge silent none (note ++ "\n" ++ strId ++ "\n")
  return group "MCP stdio bridge" [
    it "a request is answered with the server's reply and its id"
      (match replyParts good, good with
       | some (id, 0, _), some l => id == Lean.Json.num 7 && hasSub l "echo {\\\"a\\\":1}"
       | _, _ => false) s!"{good}",
    it "a notification gets no output" (goodNote.isNone && badTokNote.isNone && downNote.isNone),
    it "a refused request (no token) gets a JSON-RPC error with its id"
      (match replyParts noTok with
       | some (id, code, msg) => id == Lean.Json.num 7 && code == -32000 && hasSub msg "401"
       | none => false) s!"{noTok}",
    it "an unreachable server gives an error carrying a string id"
      (match replyParts down with
       | some (id, code, _) => id == Lean.Json.str "abc" && code == -32000
       | none => false) s!"{down}",
    it "stdioBridge writes one line per request, in order, and none for blanks or notifications"
      (outIds == [Lean.Json.num 1, Lean.Json.num 2] && outLines.length == 2) out,
    it "stdioBridge reports a dead server per request and stays up"
      (((downOut.splitOn "\n").filter (!·.isEmpty)).length == 1 && hasSub downOut "\"abc\"") downOut,
    it "stdioBridge refuses a URL that is not http://" refused,
    it "a notification the server answers with JSON still gets no output"
      noteAnswered.isNone s!"{noteAnswered}",
    it "a request answered with 204 gets a JSON-RPC error with its id"
      (match replyParts callUnanswered with
       | some (id, code, msg) => id == Lean.Json.num 7 && code == -32000 && hasSub msg "204"
       | none => false) s!"{callUnanswered}",
    it "a notification answered with 204 gets no output" noteSilent.isNone,
    it "stdioBridge against a 204 server: one error line, for the request only"
      (((stubOut.splitOn "\n").filter (!·.isEmpty)).length == 1 && hasSub stubOut "\"abc\"") stubOut
  ]

/-! ## WebSocket origin checks -/

def wsOriginSpec : IO LSpec := do
  let inner : LeanTea.Net.WebSocketServer.Router := fun _ =>
    pure (some (.error (LeanTea.Net.Http.Response.text .ok "inner")))
  let req := fun (hs : List (String × String)) =>
    ({ method := .get, path := "/ws", query := "", body := .empty, headers := hs.toArray } : LeanTea.Net.Http.Request)
  let status := fun (r : Option (Except LeanTea.Net.Http.Response LeanTea.Net.WebSocketServer.Session)) =>
    match r with | some (.error resp) => resp.status.code | _ => 0
  let same := LeanTea.Net.WebSocketServer.Router.sameOrigin inner
  let listed := LeanTea.Net.WebSocketServer.Router.allowOrigins ["https://ui.example"] inner
  let s1 ← same (req [("host", "app.example:8443"), ("origin", "https://app.example:8443")])
  let s2 ← same (req [("host", "app.example"), ("origin", "https://evil.example")])
  let s3 ← same (req [("host", "app.example")])
  let s4 ← same (req [("host", "app.example"), ("origin", "null")])
  let l1 ← listed (req [("origin", "https://ui.example")])
  let l2 ← listed (req [("origin", "https://evil.example")])
  let csrfOn : LeanTea.Form.Csrf.Config := { secure := true }
  let csrfOff : LeanTea.Form.Csrf.Config := {}
  return group "WebSocket origin + CSRF cookie" [
    it "sameOrigin passes the page's own origin" (status s1 == 200),
    it "sameOrigin refuses another origin" (status s2 == 403),
    it "sameOrigin passes a client without Origin (not a browser)" (status s3 == 200),
    it "sameOrigin refuses an opaque origin (null)" (status s4 == 403),
    it "allowOrigins passes a listed origin and refuses others" (status l1 == 200 && status l2 == 403),
    it "a secure CSRF config uses the __Host- cookie" (csrfOn.cookie == "__Host-csrf" && csrfOff.cookie == "csrf")
  ]

/-! ## Private files (0600 from the start) -/

/-- `ls -ld`'s mode column, e.g. `-rw-------`. -/
def modeOf (p : System.FilePath) : IO String := do
  let out ← IO.Process.output { cmd := "ls", args := #["-ld", p.toString] }
  return (out.stdout.splitOn " ").headD ""

/-- Whether `act` throws. -/
def throws (act : IO Unit) : IO Bool := do
  try act; return false catch _ => return true

def privateFileSpec : IO LSpec := do
  let dir ← IO.FS.createTempDir
  let sh (cmd : String) (args : Array String) : IO Unit := do
    let _ ← IO.Process.output { cmd, args }
  let read (p : System.FilePath) : IO String := IO.FS.readFile p
  -- a new file
  let tok := dir / "token"
  LeanTea.Os.createPrivateFile tok "secret".toUTF8
  let tokMode ← modeOf tok
  let tokText ← read tok
  let createAgain ← throws (LeanTea.Os.createPrivateFile tok "other".toUTF8)
  let tokKept ← read tok
  -- replacing a file of ours that was world-readable
  let loose := dir / "loose"
  IO.FS.writeFile loose "old contents, longer"
  IO.setAccessRights loose { user := { read := true, write := true }, group := { read := true }, other := { read := true } }
  let looseBefore ← modeOf loose
  LeanTea.Os.writePrivateFile loose "new".toUTF8
  let looseMode ← modeOf loose
  let looseText ← read loose
  -- appending, and creating by appending
  let log := dir / "log"
  LeanTea.Os.appendPrivateFile log "a\n".toUTF8
  LeanTea.Os.appendPrivateFile log "b\n".toUTF8
  let logMode ← modeOf log
  let logText ← read log
  -- a symlink at the path: refused, its target untouched
  let target := dir / "target"
  IO.FS.writeFile target "target"
  let link := dir / "link"
  sh "ln" #["-s", target.toString, link.toString]
  let linkW ← throws (LeanTea.Os.writePrivateFile link "x".toUTF8)
  let linkA ← throws (LeanTea.Os.appendPrivateFile link "x".toUTF8)
  let linkC ← throws (LeanTea.Os.createPrivateFile link "x".toUTF8)
  let targetText ← read target
  -- a dangling symlink: not followed to create its target
  let dangling := dir / "dangling"
  sh "ln" #["-s", (dir / "nowhere").toString, dangling.toString]
  let danglingW ← throws (LeanTea.Os.writePrivateFile dangling "x".toUTF8)
  let nowhere ← (dir / "nowhere").pathExists
  -- a second hard link to one of our files: refused, the file untouched
  let hard := dir / "hard"
  sh "ln" #[tok.toString, hard.toString]
  let hardW ← throws (LeanTea.Os.writePrivateFile hard "x".toUTF8)
  let tokAfterHard ← read tok
  -- a FIFO: refused, and the open does not block
  let fifo := dir / "fifo"
  sh "mkfifo" #[fifo.toString]
  let fifoW ← throws (LeanTea.Os.writePrivateFile fifo "x".toUTF8)
  -- a directory
  let dirW ← throws (LeanTea.Os.writePrivateFile dir "x".toUTF8)
  IO.FS.removeDirAll dir
  return group "Os.PrivateFile (0600 from the start)" [
    it "a new file is 0600 and holds the bytes" (tokMode == "-rw-------" && tokText == "secret") tokMode,
    it "createPrivateFile refuses a path that exists, leaving it as it was" (createAgain && tokKept == "secret"),
    it "writePrivateFile replaces a file of ours and makes it 0600"
      (looseBefore == "-rw-r--r--" && looseMode == "-rw-------" && looseText == "new") s!"{looseBefore} {looseMode}",
    it "appendPrivateFile creates the file (0600) and appends" (logMode == "-rw-------" && logText == "a\nb\n") logMode,
    it "a symlink at the path is refused by all three, its target untouched"
      (linkW && linkA && linkC && targetText == "target"),
    it "a dangling symlink is not followed to create its target" (danglingW && !nowhere),
    it "a file with a second hard link is refused, its contents untouched" (hardW && tokAfterHard == "secret"),
    it "a FIFO is refused without blocking" fifoW,
    it "a directory is refused" dirW
  ]

/-! ## Aggregate tree + entry point -/

/-! ## Findings of the 2026-12-14 audit -/

open LeanTea.Auth.Proxy in
def audit20261214Spec : IO LSpec := do
  let routes := match parseRoutes "* / unix:/run/app.sock\n* /mcp deny\nmallory / deny\nalice,mallory /x deny\nbob /b unix:/run/b.sock" with
    | .ok rs => rs
    | .error _ => []
  let head (r : LeanTea.Net.Http.Response) : String :=
    (String.fromUTF8? r.toBytes).getD "" |>.splitOn "\r\n\r\n" |>.headD ""
  let count (s sub : String) : Nat := (s.splitOn sub).length - 1
  let withBody : LeanTea.Net.Http.Response :=
    { status := .ok, headers := #[("content-length", "999"), ("transfer-encoding", "chunked"),
                                   ("x-bad", "a\r\nSet-Cookie: s=1")], body := "hello".toUTF8 }
  let headLike : LeanTea.Net.Http.Response :=
    { status := .ok, headers := #[("content-length", "10"), ("Content-Length", "11")] }
  let badOwn : LeanTea.Net.Http.Response :=
    { status := .ok, headers := #[("content-length", "1\r\nX: y"), ("content-length", "abc")] }
  let hErr := LeanTea.Net.HttpClient.requestHeadError?
  /- An `Image` whose buffer is shorter than its size says: crop and
     resize read nothing past it and see transparent black. -/
  let lying : LeanTea.Vision.Image := { width := 64, height := 64, rgba := ByteArray.mk #[255, 255, 255, 255] }
  let cropped := lying.crop 0 0 64 64
  let resized := lying.resize 32 32
  let zeros (b : ByteArray) := b.toList.all (· == 0)
  return group "Audit 2026-12-14" [
    group "auth_proxy" [
      it "a raw # in the path is not a canonical path (400)" (LeanTea.Auth.OAuth2.canonicalPath? "/mcp#x" == none),
      it "an encoded %23 is still fine" (LeanTea.Auth.OAuth2.canonicalPath? "/a%23b" == some "/a#b"),
      it "a deny line covers the path in any letter case"
        ((pick routes (some "alice") "/MCP") == some .deny && (pick routes (some "alice") "/Mcp/x") == some .deny),
      it "other routes still match case-sensitively"
        ((pick routes (some "bob") "/B") == some (.unix "/run/app.sock")),
      it "a login named only on deny lines may not sign in"
        (namedLogins routes == ["bob"]) s!"{namedLogins routes}",
      it "public prefixes match by segment"
        (LeanTea.Auth.OAuth2.prefixCoversPath "/static" "/static/x" &&
          LeanTea.Auth.OAuth2.prefixCoversPath "/static/" "/static" &&
          !LeanTea.Auth.OAuth2.prefixCoversPath "/static" "/static-admin" &&
          !LeanTea.Auth.OAuth2.prefixCoversPath "//" "/admin" &&
          !LeanTea.Auth.OAuth2.prefixCoversPath "static" "/static/x")
    ],
    group "HTTP client request heads" [
      it "CR/LF in a header value is refused" ((hErr .get "h" "/" #[("X-User", "a\r\nX-Admin: 1")]).isSome),
      it "a space or newline in the path is refused"
        ((hErr .get "h" "/a b" #[]).isSome && (hErr .get "h" "/a\r\nX: y" #[]).isSome),
      it "a host with / or @ is refused" ((hErr .get "h/x" "/" #[]).isSome && (hErr .get "a@b" "/" #[]).isSome),
      it "a method with a space is refused" ((hErr (.other "GET /x") "h" "/" #[]).isSome),
      it "an ordinary request passes" ((hErr .post "127.0.0.1" "/a?b=c%20d" #[("Content-Type", "x")]).isNone),
      it "queryEncode keeps a name one value"
        (LeanTea.Net.HttpClient.queryEncode "a b&c=d/é" == "a%20b%26c%3Dd%2F%C3%A9")
    ],
    group "Response framing" [
      it "one content-length, the body's, when there is a body"
        (count (head withBody).toLower "content-length:" == 1 && (head withBody).contains "content-length: 5")
        (head withBody),
      it "no transfer-encoding, no header that would split the response"
        (!(head withBody).toLower.contains "transfer-encoding" && !(head withBody).contains "Set-Cookie")
        (head withBody),
      it "an empty body keeps the handler's one content-length (HEAD)"
        (count (head headLike).toLower "content-length:" == 1 && (head headLike).contains "content-length: 10")
        (head headLike),
      it "a handler's content-length that is not a number gives way to 0"
        (count (head badOwn).toLower "content-length:" == 1 && (head badOwn).contains "content-length: 0")
        (head badOwn)
    ],
    group "Image buffers" [
      it "crop of an image whose buffer is too short reads no pixel"
        (cropped.rgba.size == 64 * 64 * 4 && zeros cropped.rgba),
      it "resize of it reads no pixel either" (resized.rgba.size == 32 * 32 * 4 && zeros resized.rgba),
      it "a huge resize gives an empty buffer instead of aborting"
        ((({ width := 1, height := 1, rgba := ByteArray.mk #[1, 2, 3, 4] } : LeanTea.Vision.Image).resize 100000 100000).rgba.size == 0)
    ]
  ]

/-! ## Limits, Host names and checked e-mail (audit 2026-12-14, D1–D3, M11) -/

open LeanTea.Net LeanTea.Net.Http in
def auditBSpec : IO LSpec := do
  /- D1: one connection at a time, 400 ms to take a send in, 2000 bytes
     a request. -/
  let port : UInt16 := 18796
  let big := ByteArray.mk (Array.replicate (32 * 1024 * 1024) 120)
  let handler : Handler := fun req =>
    pure (if req.path == "/big" then { status := .ok, body := big } else Response.text .ok "ok")
  let _ ← IO.asTask (prio := .dedicated) (Server.serveThreads port "127.0.0.1" handler
    (limits := { maxConnections := 1, sendTimeoutMs := 400, maxRequestBytes := 2000 }))
  IO.sleep 300
  let ask (raw : String) : IO String := do
    let t ← Transport.connectTcp "127.0.0.1" port
    t.send raw.toUTF8
    let r ← t.recv ((← IO.monoMsNow) + 3000)
    t.close
    pure ((String.fromUTF8? (r.getD .empty)).getD "")
  let status (head : String) : String := ((head.splitOn " ").getD 1 "")
  let ask' (p : UInt16) : IO String := do
    let t ← Transport.connectTcp "127.0.0.1" p
    t.send "GET / HTTP/1.1\r\nHost: a\r\nConnection: close\r\n\r\n".toUTF8
    let r ← t.recv ((← IO.monoMsNow) + 3000); t.close
    pure ((String.fromUTF8? (r.getD .empty)).getD "")
  let tooBig ← ask "POST /x HTTP/1.1\r\nHost: a\r\nContent-Length: 5000\r\n\r\n"
  IO.sleep 100
  -- `a` takes the only place and reads none of its 32 MiB answer.
  let a ← Transport.connectTcp "127.0.0.1" port
  a.send "GET /big HTTP/1.1\r\nHost: a\r\n\r\n".toUTF8
  IO.sleep 200
  let busy ← ask "GET / HTTP/1.1\r\nHost: a\r\nConnection: close\r\n\r\n"
  IO.sleep 1500
  let freed ← ask "GET / HTTP/1.1\r\nHost: a\r\nConnection: close\r\n\r\n"
  a.close
  /- A libuv server with a 300 ms send limit, and a client that reads
     32 MiB slowly but steadily (a receive every 5 ms, a few seconds;
     more than the socket buffers hold): the limit is on time without
     progress, so the whole body arrives and the connection is still
     served afterwards (keep-alive: a second request on it is answered). -/
  let slowPort : UInt16 := 18798
  let body4 := ByteArray.mk (Array.replicate (32 * 1024 * 1024) 121)
  let _ ← IO.asTask (prio := .dedicated) (Server.serveConcurrent slowPort "127.0.0.1"
    (fun req => pure (if req.path == "/again" then Response.text .ok "again"
                      else { status := .ok, body := body4 }))
    (limits := { sendTimeoutMs := 300 }))
  IO.sleep 300
  let slow ← Transport.connectTcp "127.0.0.1" slowPort
  slow.send "GET / HTTP/1.1\r\nHost: a\r\n\r\n".toUTF8
  let mut got := 0
  -- head and body: known once the first chunk shows where the head ends
  let mut want := body4.size + 1
  let start ← IO.monoMsNow
  while got < want do
    match ← slow.recv ((← IO.monoMsNow) + 5000) with
    | some b =>
      if got == 0 then
        if let some i := baFindSeq b CRLFCRLF then want := i + 4 + body4.size
      got := got + b.size; IO.sleep 5
    | none => break
  let slowMs := (← IO.monoMsNow) - start
  slow.send "GET /again HTTP/1.1\r\nHost: a\r\nConnection: close\r\n\r\n".toUTF8
  let mut tail := ""
  repeat
    match ← slow.recv ((← IO.monoMsNow) + 3000) with
    | some b => tail := tail ++ (String.fromUTF8? b).getD ""
    | none => break
  slow.close
  /- The same server and a client that reads nothing at all: after the
     send limit its connection is given up, so its place is free again
     and the server still answers. -/
  let stallPort : UInt16 := 18799
  let _ ← IO.asTask (prio := .dedicated) (Server.serveConcurrent stallPort "127.0.0.1"
    (fun req => pure (if req.path == "/big" then { status := .ok, body := body4 }
                      else Response.text .ok "ok"))
    (limits := { sendTimeoutMs := 1000, maxConnections := 1 }))
  IO.sleep 300
  let staller ← Transport.connectTcp "127.0.0.1" stallPort
  staller.send "GET /big HTTP/1.1\r\nHost: a\r\n\r\n".toUTF8
  IO.sleep 200
  let stallBusy ← do
    let t ← Transport.connectTcp "127.0.0.1" stallPort
    t.send "GET / HTTP/1.1\r\nHost: a\r\nConnection: close\r\n\r\n".toUTF8
    let r ← t.recv ((← IO.monoMsNow) + 3000); t.close
    pure ((String.fromUTF8? (r.getD .empty)).getD "")
  IO.sleep 2500
  let stallFreed ← do
    let t ← Transport.connectTcp "127.0.0.1" stallPort
    t.send "GET / HTTP/1.1\r\nHost: a\r\nConnection: close\r\n\r\n".toUTF8
    let r ← t.recv ((← IO.monoMsNow) + 3000); t.close
    pure ((String.fromUTF8? (r.getD .empty)).getD "")
  staller.close
  /- M11: FastServer with one place and a 1 s send limit. A client that
     asks for 32 MiB and reads none of it holds the place (the next one
     gets 503), then loses it, and the server answers again. -/
  let fastPort : UInt16 := 18801
  let _ ← IO.asTask (prio := .dedicated) (FastServer.serve fastPort 1
    (fun req => pure (if req.path == "/big" then { status := .ok, body := body4 }
                      else Response.text .ok "ok"))
    (maxConnections := 1) (sendTimeoutMs := 1000))
  IO.sleep 300
  let fastStaller ← Transport.connectTcp "127.0.0.1" fastPort
  fastStaller.send "GET /big HTTP/1.1\r\nHost: a\r\n\r\n".toUTF8
  IO.sleep 200
  let fastBusy ← ask' fastPort
  -- The first send returns what fit after the limit, the next one fails
  -- after another: about two limits in all.
  IO.sleep 4000
  let fastFreed ← ask' fastPort
  fastStaller.close
  /- D3: a Host the server was not told about gets 421. -/
  let req (host : Option String) : Request :=
    { method := .get, path := "/", query := "", body := .empty, version := "HTTP/1.1",
      headers := match host with | some h => #[("host", h)] | none => #[] }
  let dav := allowHosts loopbackHosts (fun _ => pure (Response.text .ok "dav"))
  let st (h : Option String) : IO Nat := return (← dav (req h)).status.code
  let hosts ← [some "127.0.0.1:8021", some "LOCALHOST", some "[::1]:80", some "evil.test:8021",
               some "127.0.0.1.evil.test", none].mapM st
  /- D2: an address the provider did not say it checked is not passed on. -/
  let info (j : String) : LeanTea.Auth.OAuth2.UserInfo :=
    LeanTea.Auth.OAuth2.userInfoOfJson ((Lean.Json.parse j).toOption.getD .null)
  let checked := info "{\"sub\":\"1\",\"preferred_username\":\"al\",\"email\":\"al@x.test\",\"email_verified\":true}"
  let unchecked := info "{\"sub\":\"2\",\"preferred_username\":\"eve\",\"email\":\"boss@x.test\",\"email_verified\":false}"
  let github := info "{\"id\":3,\"login\":\"octo\",\"email\":\"boss@x.test\"}"
  let noSub := info "{\"preferred_username\":\"eve\",\"email\":\"boss@x.test\"}"
  return group "Audit 2026-12-14 (limits, Host, e-mail)" [
    it "a Content-Length over the limit is refused before its body" (status tooBig == "413") tooBig,
    it "a connection over the limit gets 503" (status busy == "503") busy,
    it "a client that reads nothing frees its place after the send timeout" (status freed == "200") freed,
    it s!"a slow but steady reader gets a whole 32 MiB body from a libuv server ({got} bytes in {slowMs} ms)"
      (got == want && got > body4.size && slowMs > 600),
    it "…and its keep-alive connection still answers the next request"
      ((tail.splitOn "again").length > 1) (tail.take 60).toString,
    it "libuv: a client that reads nothing holds its place, then loses it after the send limit"
      (status stallBusy == "503" && status stallFreed == "200") s!"{(stallBusy.take 12).toString} / {(stallFreed.take 12).toString}",
    it "FastServer: a client that reads nothing holds the only place, then loses it after the send limit"
      (status fastBusy == "503" && status fastFreed == "200") s!"{(fastBusy.take 12).toString} / {(fastFreed.take 12).toString}",
    it "loopback names pass, others and a missing Host get 421"
      (hosts == [200, 200, 200, 421, 421, 421]) s!"{hosts}",
    it "hostName drops the port and case" (hostName "Example.COM:80" == "example.com" && hostName "[::1]:8080" == "[::1]"),
    it "a checked address is kept" (checked.email == "al@x.test" && checked.login == "al"),
    it "an unchecked address is dropped, the user name stays"
      (unchecked.email == "" && unchecked.login == "eve") s!"{repr unchecked}",
    it "GitHub's /user address (no flag) is dropped" (github.email == "" && github.login == "octo"),
    it "an unchecked address does not stand in for a missing sub" (noSub.sub == "" && noSub.email == "")
  ]

def allSpecs : LSpec := group "LeanTEA construction-time security" [
  safeHtmlSpec,
  safePathSpec,
  safeCmdSpec,
  safeHeaderSpec,
  safeRedirectSpec,
  cspSpec,
  csrfSpec,
  stateMachineSpec
]

def main : IO Unit := do
  let methods ← methodSpec
  let mcp ← mcpAccessSpec
  let bridge ← mcpBridgeSpec
  let ws ← wsOriginSpec
  let pf ← privateFileSpec
  let au ← audit20261214Spec
  let ab ← auditBSpec
  let code ← lspecIO (group "LeanTEA security" [allSpecs, methods, statusSpec, mediaTypeSpec, mcp, bridge, ws, pf, au, ab])
  -- exit explicitly: a returning `main` waits for the in-process server's task
  IO.Process.exit code.toUInt8
