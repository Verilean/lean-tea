module

public import LeanTea
public import LeanTea.Crypto.Sha256
public import LeanTea.Crypto.Hmac
public import LeanTea.Crypto.Pbkdf2
public import LeanTea.Crypto.Base64
public import LeanTea.Crypto.Password
public import LeanTea.Crypto.Jwt
public import LeanTea.Crypto.Native
public import LeanTea.Auth.Saml
public import LeanTea.Auth.Security
public import Lean.Data.Json
public import Sheet.App
public import Sheet.Store

public section

/-! # examples/Tests/PureSpec.lean — pure-Lean subsystems in one binary.

Consolidates the template + crypto smokes into a single LSpec runner.

  * Template — `{{var}}` / `{{#each}}` / `{{#if}}` / `{{#include}}`
  * Crypto — FIPS 180-4 SHA-256, RFC 4231 HMAC, PBKDF2-HMAC-SHA256
    RFC 6070 vectors, Base64 round-trips, Password hash/verify, JWT
    HS256 sign+verify (including alg=none forgery reject), SAML
    parsing, native libcrypto FFI parity, `Auth.Security.safeUrl` +
    `checkParams`.

Same CI shape as `persist_spec` / `security_spec`: one binary, one
step, exit non-zero on any failure. -/

open LeanTea LeanTea.LSpec

/-! ## Group 1 — Template engine (was `template_smoke`). -/

namespace TemplateGroup

open LeanTea.Template

def flatSrc    : String := "Hello, {{name}}! You have {{count}} new messages."
def escapeSrc  : String := "<p title=\"{{v}}\">{{v}}</p>{{{html}}}"
def listSrc    : String := "<ul>{{#each fruits}}<li>{{this}}</li>{{/each}}</ul>"
def dictSrc    : String :=
  "<ul>{{#each users}}<li>{{name}} ({{age}})</li>{{/each}}</ul>"
def ifSrc      : String :=
  "{{#if banner}}<b>{{banner}}</b>{{else}}<em>no banner</em>{{/if}}"
def includeSrc : String :=
  "[main start] {{#include \"examples/Smoke/fixtures/partial.html\"}} [main end]"

def run : IO LSpec := do
  let flat    ← (parse flatSrc).renderFlat [("name", "Junji"), ("count", "3")]
  let unclosedRaw ← (parse "a {{{b").renderFlat [("b", "x")]
  let unclosedMb ← (parse "a {{{あ").renderFlat []
  let unclosed ← (parse "a {{b c").renderFlat [("b", "x")]
  let escaped ← (parse escapeSrc).renderFlat
    [("v", "<script>alert('x')</script>\" onmouseover=\"x & y"), ("html", "<b>ok</b>")]
  let listOut ← (parse listSrc).render
    [("fruits", .list [.str "apple", .str "banana", .str "cherry"])]
  let dictOut ← (parse dictSrc).render
    [("users", .list [
      .dict [("name", .str "Alice"), ("age", .str "30")],
      .dict [("name", .str "Bob"),   ("age", .str "25")]
    ])]
  let ifTrue   ← (parse ifSrc).renderFlat [("banner", "compile error")]
  let ifEmpty  ← (parse ifSrc).renderFlat [("banner", "")]
  let ifAbsent ← (parse ifSrc).renderFlat []
  let inc      ← (parse includeSrc).renderFlat [("name", "Partial-san")]

  return group "Template engine" [
    it "flat substitution"
      (flat == "Hello, Junji! You have 3 new messages."),
    it "an opener without a closer stays text (no panic, nothing dropped)"
      (unclosedRaw == "a {{{b" && unclosedMb == "a {{{あ" && unclosed == "a {{b c"),
    it "{{v}} is HTML-escaped in text and attributes; {{{v}}} is inserted as is"
      (escaped == "<p title=\"&lt;script&gt;alert(&#39;x&#39;)&lt;/script&gt;&quot; onmouseover=&quot;x &amp; y\">" ++
        "&lt;script&gt;alert(&#39;x&#39;)&lt;/script&gt;&quot; onmouseover=&quot;x &amp; y</p><b>ok</b>"),
    it "#each over string list" (listOut.endsWith "</ul>" && listOut.startsWith "<ul>"
                                  && (listOut.splitOn "<li>").length == 4),
    it "#each over dict list — Alice"  ((dictOut.splitOn "Alice (30)").length == 2),
    it "#each over dict list — Bob"    ((dictOut.splitOn "Bob (25)").length == 2),
    it "#if truthy → then branch"      ((ifTrue.splitOn "<b>compile error</b>").length == 2),
    it "#if empty string → else"       ((ifEmpty.splitOn "no banner").length == 2),
    it "#if absent key → else"         ((ifAbsent.splitOn "no banner").length == 2),
    it "#include splices a partial"
      ((inc.splitOn "main start").length == 2
        && (inc.splitOn "main end").length == 2
        && inc != "[main start]  [main end]")
  ]

end TemplateGroup

/-! ## Group 2 — Crypto known-answer + FFI parity (was `crypto_smoke`). -/

namespace CryptoGroup

open LeanTea.Crypto

private def k1 : ByteArray := Id.run do
  let mut b : ByteArray := .empty
  for _ in [:20] do b := b.push 0x0b
  return b

private def forgedToken : String :=
  Base64.encodeUrl "{\"alg\":\"none\",\"typ\":\"JWT\"}".toUTF8 ++ "." ++
  Base64.encodeUrl "{\"sub\":\"attacker\"}".toUTF8 ++ "."

private def samlXml : String :=
  "<samlp:Response xmlns:samlp=\"urn:oasis:names:tc:SAML:2.0:protocol\">" ++
  "<saml:Assertion ID=\"a1\" xmlns:saml=\"urn:oasis:names:tc:SAML:2.0:assertion\">" ++
  "<saml:Issuer>https://idp.example.com</saml:Issuer>" ++
  "<saml:Subject>" ++
  "<saml:NameID Format=\"urn:oasis:names:tc:SAML:1.1:nameid-format:emailAddress\">alice@example.com</saml:NameID>" ++
  "</saml:Subject>" ++
  "<saml:Conditions NotBefore=\"2026-06-17T00:00:00Z\" NotOnOrAfter=\"2026-06-17T01:00:00Z\">" ++
  "<saml:AudienceRestriction>" ++
  "<saml:Audience>https://sp.example.com</saml:Audience>" ++
  "</saml:AudienceRestriction>" ++
  "</saml:Conditions>" ++
  "<saml:AttributeStatement>" ++
  "<saml:Attribute Name=\"groups\">" ++
  "<saml:AttributeValue>engineers</saml:AttributeValue>" ++
  "<saml:AttributeValue>oncall</saml:AttributeValue>" ++
  "</saml:Attribute>" ++
  "</saml:AttributeStatement>" ++
  "</saml:Assertion>" ++
  "</samlp:Response>"

def run : IO LSpec := do
  /- Password — needs IO for random salt. -/
  let stored ← Password.hash "correct horse battery staple" 1000
  let acceptsRight := Password.verify "correct horse battery staple" stored
  let rejectsWrong := !(Password.verify "wrong" stored)
  let flagsRehash  := Password.needsRehash stored 100000

  /- JWT — verifyHS256 is pure but lives behind `Except`. -/
  let claims := Lean.Json.mkObj [
    ("sub", Lean.Json.str "user-42"),
    ("iss", Lean.Json.str "leantea-test"),
    ("exp", Lean.Json.num (2_000_000_000 : Int))]
  let secret := "hunter2-rotate-me"
  let token := Jwt.signHS256 claims secret
  let jwtOK    := Jwt.verifyHS256 token secret 1_700_000_000
                  { algs := [.hs256], issuer := some "leantea-test" }
  let jwtBadKey := Jwt.verifyHS256 token "wrong-secret" 1_700_000_000 {}
  let jwtNoneAlg := Jwt.verifyHS256 forgedToken secret 1_700_000_000 {}
  let jwtBadIss  := Jwt.verifyHS256 token secret 1_700_000_000
                    { issuer := some "other" }
  let signWith := fun (fields : List (String × Lean.Json)) => Jwt.signHS256 (Lean.Json.mkObj fields) secret
  let rejects := fun (r : Except String Jwt.Claims) => match r with | .ok _ => false | .error _ => true
  let noExp := signWith [("sub", Lean.Json.str "u")]
  let jwtNoExpDefault := Jwt.verifyHS256 noExp secret 1_700_000_000 {}
  let jwtNoExpRequired := Jwt.verifyHS256 noExp secret 1_700_000_000 { requireExp := true }
  let fracExp := signWith [("exp", (Lean.Json.parse "2000000000.5").toOption.getD Lean.Json.null)]
  let strExp := signWith [("exp", Lean.Json.str "2000000000")]
  let expired := signWith [("exp", Lean.Json.num (1_600_000_000 : Int))]
  let notYet := signWith [("exp", Lean.Json.num (2_000_000_000 : Int)), ("nbf", Lean.Json.num (1_800_000_000 : Int))]
  let badUtf8 := Base64.encodeUrl ⟨#[0xff, 0xfe]⟩ ++ "." ++ Base64.encodeUrl "{}".toUTF8 ++ ".x"

  /- SAML — pure parse. -/
  let saml := LeanTea.Auth.Saml.parseResponse samlXml

  /- Native FFI — optional. -/
  let nativeOn := Native.isAvailable
  let nativeSha ← if nativeOn then Native.sha256 "abc".toUTF8 else pure .empty
  let nativeMac ← if nativeOn then Native.hmacSha256 k1 "Hi There".toUTF8 else pure .empty
  let nativePbk ← if nativeOn then Native.pbkdf2Sha256 "password".toUTF8 "salt".toUTF8 1 32
                  else pure .empty

  let baseGroups : List LSpec := [
    group "SHA-256 (FIPS 180-4 vectors)" [
      it "empty"
        (Sha256.hashHex "" ==
          "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"),
      it "abc"
        (Sha256.hashHex "abc" ==
          "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"),
      it "56-byte boundary"
        (Sha256.hashHex "abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq" ==
          "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1")
    ],
    group "HMAC-SHA256 (RFC 4231 tc1)" [
      it "20-byte 0x0b key, 'Hi There'"
        (Hmac.sha256Hex k1 "Hi There".toUTF8 ==
          "b0344c61d8db38535ca8afceaf0bf12b881dc200c9833da726e9376c2e32cff7")
    ],
    group "PBKDF2-HMAC-SHA256 (RFC 6070-shape)" [
      it "iter=1, dkLen=32"
        (Sha256.toHex (Pbkdf2.derive "password".toUTF8 "salt".toUTF8 1 32) ==
          "120fb6cffcf8b32c43e7225256c4f837a86548c92ccc35480805987cb70be17b")
    ],
    group "Base64 round-trips" [
      it "encode"
        (Base64.encode "any carnal pleasure.".toUTF8 == "YW55IGNhcm5hbCBwbGVhc3VyZS4="),
      it "decode"
        (String.fromUTF8! ((Base64.decode "YW55IGNhcm5hbCBwbGVhc3VyZS4=").getD .empty) ==
          "any carnal pleasure."),
      it "encodeUrl drops padding"
        (Base64.encodeUrl "any+carnal/pleasure?".toUTF8 == "YW55K2Nhcm5hbC9wbGVhc3VyZT8")
    ],
    group "Password hash/verify (PBKDF2 storage format)" [
      it "verify accepts matching password" acceptsRight,
      it "verify rejects wrong password"    rejectsWrong,
      it "needsRehash flags low iteration"  flagsRehash
    ],
    group "JWT HS256 sign + verify" [
      it "sign + verify ok"
        (match jwtOK with | .ok _ => true | .error _ => false),
      it "rejects wrong secret"
        (match jwtBadKey with | .ok _ => false | .error _ => true),
      it "rejects alg=none forgery"
        (match jwtNoneAlg with | .ok _ => false | .error _ => true),
      it "rejects wrong issuer"
        (match jwtBadIss with | .ok _ => false | .error _ => true),
      it "a token without exp passes by default and fails with requireExp"
        (!rejects jwtNoExpDefault && rejects jwtNoExpRequired),
      it "a fractional or string exp is refused, not skipped"
        (rejects (Jwt.verifyHS256 fracExp secret 1_700_000_000 {}) &&
          rejects (Jwt.verifyHS256 strExp secret 1_700_000_000 {})),
      it "an expired token and a not-yet-valid token are refused"
        (rejects (Jwt.verifyHS256 expired secret 1_700_000_000 {}) &&
          rejects (Jwt.verifyHS256 notYet secret 1_700_000_000 {})),
      it "a segment that is not UTF-8 is an error, not a panic"
        (rejects (Jwt.verifyHS256 badUtf8 secret 1_700_000_000 {}))
    ],
    group "SAML 2.0 assertion parse" (
      match saml with
      | .error e => [it s!"SAML parse: {e}" false]
      | .ok a => [
          it "issuer"        (a.issuer == "https://idp.example.com"),
          it "nameId"        (a.nameId == "alice@example.com"),
          it "nameIdFormat"
            (a.nameIdFormat == "urn:oasis:names:tc:SAML:1.1:nameid-format:emailAddress"),
          it "notBefore"     (a.notBefore == "2026-06-17T00:00:00Z"),
          it "notOnOrAfter"  (a.notOnOrAfter == "2026-06-17T01:00:00Z"),
          it "audience"      (a.audiences.headD "" == "https://sp.example.com"),
          it "attribute name + values"
            (match a.attributes.head? with
             | some attr => attr.name == "groups"
                            && String.intercalate "," attr.values == "engineers,oncall"
             | none => false)
        ]),
    group "Auth.Security helpers (XSS / SQLi pre-flight)" [
      it "safeUrl rejects javascript: scheme"
        ((LeanTea.Auth.Security.safeUrl "javascript:alert(1)").isNone),
      it "safeUrl accepts https://"
        ((LeanTea.Auth.Security.safeUrl "https://example.com/x").isSome),
      it "safeUrl accepts relative path"
        ((LeanTea.Auth.Security.safeUrl "/relative/path").isSome),
      it "checkParams accepts matching count"
        (LeanTea.Auth.Security.checkParams
          "SELECT * FROM u WHERE id = ? AND name = ?" #["7", "alice"]).ok,
      it "checkParams flags injection-shaped mismatch"
        !(LeanTea.Auth.Security.checkParams
          "SELECT * FROM u WHERE id = ? AND name = ?" #["7"]).ok
    ]
  ]

  let nativeGroups : List LSpec :=
    if nativeOn then [
      group "Native libcrypto FFI parity (LEANTEA_CRYPTO=1)" [
        it "FFI available"            true,
        it "native SHA-256 abc matches pure Lean"
          (Sha256.toHex nativeSha == Sha256.hashHex "abc"),
        it "native HMAC-SHA256 matches pure Lean"
          (Sha256.toHex nativeMac == Hmac.sha256Hex k1 "Hi There".toUTF8),
        it "native PBKDF2 iter=1 matches pure Lean"
          (Sha256.toHex nativePbk ==
            Sha256.toHex (Pbkdf2.derive "password".toUTF8 "salt".toUTF8 1 32))
      ]
    ] else [
      group "Native libcrypto FFI parity" [
        it "skipped — rebuild with LEANTEA_CRYPTO=1 for FFI tests" true
      ]
    ]

  return group "Crypto" (baseGroups ++ nativeGroups)

end CryptoGroup

/-! ## Hardening checks that stop before any crypto or network -/

namespace HardeningGroup

open LeanTea.Auth.Passkey in
def passkeyReq (flags : UInt8) (counter stored : UInt32) (clientData : ByteArray) : AuthenticateRequest :=
  let rpHash := LeanTea.Crypto.Sha256.hashString "example.com"
  let ad := rpHash.push flags |>.push (counter >>> 24).toUInt8 |>.push (counter >>> 16).toUInt8
            |>.push (counter >>> 8).toUInt8 |>.push counter.toUInt8
  { authenticatorData := ad, clientDataJSON := clientData, signature := .empty,
    expectedChallenge := "abc", expectedOrigin := "https://example.com", expectedRpId := "example.com",
    stored := { credId := "c", publicKeyPem := "", signCount := stored, rpId := "example.com" } }

def run : IO LSpec := do
  let cd := "{\"type\":\"webauthn.get\",\"challenge\":\"abc\",\"origin\":\"https://example.com\"}".toUTF8
  let errText := fun (r : Except String UInt32) => match r with | .ok _ => "" | .error e => e
  let has := fun (s sub : String) => (s.splitOn sub).length > 1
  let cloneZero ← LeanTea.Auth.Passkey.verifyAuthentication (passkeyReq 0x01 0 5 cd)
  let noUp ← LeanTea.Auth.Passkey.verifyAuthentication (passkeyReq 0x00 6 5 cd)
  let badUtf8 ← LeanTea.Auth.Passkey.verifyAuthentication (passkeyReq 0x01 6 5 ⟨#[0xff, 0xfe]⟩)
  let gemini : LeanTea.Cloud.Gemini.Config := { apiKey := "unused" }
  let optRev ← try
      let _ ← LeanTea.Cloud.Gemini.reviewDiff gemini "." "--output=/tmp/leantea-pwned" "HEAD"
      pure ""
    catch e => pure (toString e)
  return group "Hardening" [
    it "passkey: a counter of 0 after a non-zero count is refused (clone)"
      (has (errText cloneZero) "signCount") (errText cloneZero),
    it "passkey: an assertion without the User Present flag is refused"
      (has (errText noUp) "user presence") (errText noUp),
    it "passkey: clientDataJSON that is not UTF-8 is an error, not a panic"
      (has (errText badUtf8) "UTF-8") (errText badUtf8),
    it "reviewDiff refuses a revision that looks like a git option"
      (has optRev "may not start with '-'" && !(← System.FilePath.pathExists "/tmp/leantea-pwned")) optRev
  ]

end HardeningGroup

/-! ## Entry point. -/

/-! ## Sheet's model in the `X-Model` header -/

namespace SheetGroup

/-- What a browser does to a header value: drop spaces and tabs at the ends. -/
def trimmed (s : String) : String := s.trimAscii.toString

def roundTrips (m : Sheet.Model) : Bool :=
  match Sheet.decodeModel (trimmed (Sheet.encodeModel m)) with
  | some m' => m'.selected == m.selected && m'.cells == m.cells &&
    m'.extent == m.extent && m'.charts == m.charts
  | none => false

def run : IO LSpec := do
  let empty : Sheet.Model := { selected := "B2" }
  let awkward : Sheet.Model := {
    selected := "C3"
    cells := [("A1", "6*7"), ("B2", "A1 + 1 "), ("C3", "a|b;c\td/e,f:g%h+i"), ("D4", " ")] }
  return group "Sheet model codec (X-Model header)" [
    it "an empty sheet survives header trimming" (roundTrips empty) (Sheet.encodeModel empty),
    it "values with spaces, tabs, separators, % and + round-trip" (roundTrips awkward)
      (Sheet.encodeModel awkward),
    it "the encoding never starts or ends with whitespace"
      ([empty, awkward].all fun m => trimmed (Sheet.encodeModel m) == Sheet.encodeModel m)
  ]

end SheetGroup

/-! ## Sheet on disk (`sheet_serve --data DIR`) -/

namespace SheetStoreGroup

/-- `ls -ld`'s mode column, e.g. `-rw-------`. -/
def modeOf (p : System.FilePath) : IO String := do
  let out ← IO.Process.output { cmd := "ls", args := #["-ld", p.toString] }
  return (out.stdout.splitOn " ").headD ""

def run : IO LSpec := do
  let base ← IO.FS.createTempDir
  let dir := base / "data" / "sheet"
  let m : Sheet.Model := { selected := "B2", cells := [("A1", "6*7"), ("B2", "A1 + 1\t/,:")] }
  let (before, _) ← Sheet.Store.load dir
  Sheet.Store.save dir m
  let (after, warn) ← Sheet.Store.load dir
  let fileMode ← modeOf (Sheet.Store.path dir)
  let dirMode ← modeOf dir
  let tmpLeft ← System.FilePath.pathExists ((Sheet.Store.path dir).toString ++ ".tmp")
  -- a second save replaces the first
  Sheet.Store.save dir { m with cells := [] }
  let (emptied, _) ← Sheet.Store.load dir
  -- a file that does not decode is kept aside, not overwritten
  IO.FS.writeFile (Sheet.Store.path dir) "not a sheet\n"
  let (bad, badWarn) ← Sheet.Store.load dir
  let kept ← (← dir.readDir).filterMapM fun e => do
    if e.fileName.startsWith "sheet.model.bad-" then return some (← IO.FS.readFile e.path)
    else return none
  let goneAfterBad := !(← (Sheet.Store.path dir).pathExists)
  -- a file with its version line and a good cell, but a cell cut short
  let dir2 := base / "partial"
  IO.FS.createDirAll dir2
  let partialFile := "leantea-sheet 1\nA1/A1:42,B2\n"
  IO.FS.writeFile (Sheet.Store.path dir2) partialFile
  let (part, partWarn) ← Sheet.Store.load dir2
  let asides := fun (d : System.FilePath) => do
    let es ← d.readDir
    es.filterMapM fun e => do
      if e.fileName.startsWith "sheet.model.bad-" then return some (← IO.FS.readFile e.path)
      else return none
  let partKept ← asides dir2
  let partGone := !(← (Sheet.Store.path dir2).pathExists)
  Sheet.Store.save dir2 m
  let partKeptAfterSave ← asides dir2
  IO.FS.removeDirAll base
  let same (x : Option Sheet.Model) (y : Sheet.Model) : Bool :=
    match x with
    | some x => x.selected == y.selected && x.cells == y.cells
    | none => false
  return group "Sheet on disk (sheet_serve --data)" [
    it "nothing saved yet loads as none" before.isNone,
    it "a saved sheet loads back, values with tabs and separators included"
      (same after m && warn.isNone),
    it "the file is readable by its owner only (0600)" (fileMode == "-rw-------") fileMode,
    it "a directory it creates is owner-only (0700)" (dirMode == "drwx------") dirMode,
    it "no temporary file is left behind" (!tmpLeft),
    it "a later save replaces the earlier one" (same emptied { m with cells := [] }),
    it "a file that does not decode loads as none, with a warning"
      (bad.isNone && badWarn.isSome),
    it "and is moved aside with its content, not overwritten"
      (kept == #["not a sheet\n"] && goneAfterBad) s!"{kept}",
    it "a file with one broken cell among good ones loads as none, with a warning"
      (part.isNone && partWarn.isSome),
    it "and is moved aside byte for byte, the original path gone"
      (partKept == #[partialFile] && partGone) s!"{partKept}",
    it "a save afterwards leaves the moved-aside file as it was"
      (partKeptAfterSave == #[partialFile]) s!"{partKeptAfterSave}",
    it "a bad escape or a non-canonical line does not decode"
      ([ "leantea-sheet 1\nA1/A1:%zz\n", "leantea-sheet 1\nA1/A1:4+2\n",
         "leantea-sheet 1\nA1/A1:42,\n", "leantea-sheet 1\nA1/A1:4:2\n" ].all
        fun f => (Sheet.Store.parse f).isNone),
    it "the file starts with a version line" ((Sheet.Store.render m).startsWith "leantea-sheet 1\n"),
    it "a file without the version line does not decode"
      (Sheet.Store.parse (Sheet.encodeModel m ++ "\n")).isNone
  ]

end SheetStoreGroup

/-! ## Sheet formulas (`Sheet.Formula`) -/

namespace SheetFormulaGroup

def sheet : List (String × String) := [
  ("A1", "Month"), ("B1", "Sales"), ("C1", "Cost"),
  ("A2", "Jan"), ("B2", "120"), ("C2", "80"),
  ("A3", "Feb"), ("B3", "150"), ("C3", "95.5"),
  ("A4", "Mar"), ("B4", "90"), ("C4", "70"),
  ("D1", "=SUM(B2:B4)"), ("D2", "=AVERAGE(B2:C4)"), ("D3", "=B2/0"),
  ("D4", "=E4"), ("E4", "=D4"), ("D5", "=F5"), ("F5", "=D4+1"),
  ("D6", "=IF(B2>100, \"big\", 1/0)"), ("D7", "=ROUND(2/3, 3)"),
  ("D8", "=SUMIF(B2:B4, \">=120\")"), ("D9", "=COUNTIF(A1:A4, \"feb\")"),
  ("D10", "=NOPE(1)"), ("D11", "=1+"), ("D12", "=\"x\"&B2&\"y\""),
  ("D13", "=-2^2"), ("D14", "=50%*B2"), ("D15", "=COUNT(A1:C4)"),
  ("D16", "=0.1+0.2"), ("D17", "=MOD(-7, 3)"), ("D18", "=Z99"),
  ("D19", "=IFERROR(D3, \"none\")"), ("D20", "=MEDIAN(B2:B4)"), ("D21", "=G1"),
  ("D22", "'=1+1"), ("D23", "1/3"), ("D24", "=B2>=B3"), ("D25", "=A2=\"JAN\""),
  ("D26", "=MAX(B2:B4)-MIN(B2:B4)"), ("D27", "=1e20*3"), ("D28", "12%"),
  ("D29", "=SQRT(-1)"), ("D30", "=LEN(A2)&UPPER(A3)"), ("D31", "=B2+A2"),
  ("D32", "=AND(B2>100, OR(C2<0, TRUE))"), ("D33", "=SUM(B2:B4"), ("D34", "=PI()*0") ]

def v (ref : String) : String := (Sheet.Formula.valueOf sheet ref).toText

def run : IO LSpec := do
  let cases : List (String × String × String) := [
    ("D1", "360", "SUM over a range"),
    ("D2", "100.9166667", "AVERAGE over two columns"),
    ("D3", "#DIV/0!", "division by zero"),
    ("D4", "#CYCLE!", "a two-cell cycle"),
    ("E4", "#CYCLE!", "the other cell of the cycle"),
    ("D5", "#CYCLE!", "a cell that depends on a cycle"),
    ("D6", "big", "IF does not evaluate the branch it does not take"),
    ("D7", "0.667", "ROUND to three digits"),
    ("D8", "270", "SUMIF with a >= criterion"),
    ("D9", "1", "COUNTIF compares text ignoring case"),
    ("D10", "#NAME?", "an unknown function"),
    ("D11", "#ERROR!", "a formula that does not parse"),
    ("D12", "x120y", "& joins text"),
    ("D13", "4", "unary minus binds tighter than ^"),
    ("D14", "60", "a postfix %"),
    ("D15", "6", "COUNT counts number cells only"),
    ("D16", "0.3", "0.1 + 0.2 shows as 0.3"),
    ("D17", "2", "MOD takes the sign of the divisor"),
    ("D18", "#REF!", "a reference past the grid"),
    ("D19", "none", "IFERROR catches an error"),
    ("D20", "120", "MEDIAN"),
    ("D21", "0", "a formula over an empty cell is 0"),
    ("D22", "=1+1", "a leading ' keeps text as it is"),
    ("D23", "1/3", "text that is not a number stays text"),
    ("D24", "FALSE", "comparison"),
    ("D25", "TRUE", "text equality ignores case"),
    ("D26", "60", "MAX - MIN"),
    ("D27", "3E+20", "large numbers use an exponent"),
    ("D28", "0.12", "a literal percentage"),
    ("D29", "#NUM!", "SQRT of a negative number"),
    ("D30", "3FEB", "LEN and UPPER"),
    ("D31", "#VALUE!", "adding text that is not a number"),
    ("D32", "TRUE", "AND and OR"),
    ("D33", "#ERROR!", "a missing )"),
    ("D34", "0", "PI()") ]
  let unimplemented := Sheet.Formula.catalogue.filter fun (name, _, _) =>
    let probe := match name with
      | "PI" => s!"={name}()"
      | "IF" | "IFERROR" | "POWER" | "MOD" | "ROUNDUP" | "ROUNDDOWN" | "SUMIF" | "COUNTIF"
      | "AVERAGEIF" | "LEFT" | "RIGHT" => s!"={name}(1, 1)"
      | _ => s!"={name}(1)"
    Sheet.Formula.valueOf [("A1", probe)] "A1" |>.toText == "#NAME?"
  /- Small sheets of their own: (cells, cell to read, expected, name). -/
  let one (f : String) : List (String × String) := [("A1", f)]
  let ifs : List (String × String) :=
    [("A1", "1"), ("A2", "2"), ("B1", "=1/0"), ("B2", "5")]
  let blanks : List (String × String) :=
    [("A1", "x"), ("A3", "=\"\""), ("A4", "0")]
  let extra : List (List (String × String) × String × String × String) := [
    (one "=IFERROR(1e309, 42)", "A1", "42", "an overflowing literal in a formula is an error IFERROR sees"),
    ([("A1", "1e309"), ("B1", "=IFERROR(A1, 42)")], "B1", "42", "an overflowing literal cell is an error"),
    ([("A1", "1e309"), ("B1", "=A1>0")], "B1", "#NUM!", "and comparing with it is an error"),
    (one "=10^400", "A1", "#NUM!", "an overflowing power"),
    (one "=IFERROR(MAX(1e308, 1)*10, 42)", "A1", "42", "an overflowing product of a function result"),
    (one "=ROUND(1, 400)", "A1", "1", "ROUND to more digits than a double holds keeps the number"),
    (one "=IFERROR(ROUND(1e308*10, 2), 42)", "A1", "42", "ROUND of an overflow is an error"),
    (one "=ROUND(1.234e-16, 17)", "A1", "1.2E-16", "ROUND of a small number to more than 15 decimals"),
    (one "=ROUND(1.5e-20, 20)", "A1", "2E-20", "ROUND half away from zero at 20 decimals"),
    (one "=ROUND(1.26e-305, 306)", "A1", "1.3E-305", "ROUND where 10^n would overflow"),
    (one "=ROUND(1e308, 1)", "A1", "1E+308", "ROUND of a very large finite number does not overflow"),
    (one "=ROUND(-1e308, 2)", "A1", "-1E+308", "nor of a very large negative one"),
    (one "=ROUND(1e308, -307)", "A1", "1E+308", "ROUND of a very large number to tens of digits"),
    (one "=ROUND(999.5, 0)", "A1", "1000", "ROUND carries into the next digit"),
    (one "=ROUND(-2.5, 0)", "A1", "-3", "ROUND of a negative half"),
    (one "=ROUND(1234.5678, -2)", "A1", "1200", "ROUND to hundreds"),
    (one "=ROUND(0.004, 2)", "A1", "0", "ROUND to 0"),
    (one "=ROUNDUP(-1.21, 1)", "A1", "-1.3", "ROUNDUP of a negative number goes away from zero"),
    (one "=ROUNDDOWN(-1.29, 1)", "A1", "-1.2", "ROUNDDOWN of a negative number goes toward zero"),
    (one "=ROUNDUP(0.0001, 2)", "A1", "0.01", "ROUNDUP of a number below the last digit"),
    (one "=ROUNDDOWN(0.0001, 2)", "A1", "0", "ROUNDDOWN of a number below the last digit"),
    (one "=ROUNDUP(1.234e-16, 17)", "A1", "1.3E-16", "ROUNDUP at more than 15 decimals"),
    (one "=ROUNDDOWN(-1.234e-16, 17)", "A1", "-1.2E-16", "ROUNDDOWN of a small negative number"),
    (ifs ++ [("C1", "=SUMIF(A1:A2, \">0\", B1:B2)")], "C1", "#DIV/0!", "SUMIF: an error on a matching row is the result"),
    (ifs ++ [("C1", "=SUMIF(A1:A2, \">1\", B1:B2)")], "C1", "5", "SUMIF: an error on a row that does not match is ignored"),
    (ifs ++ [("C1", "=AVERAGEIF(A1:A2, \">0\", B1:B2)")], "C1", "#DIV/0!", "AVERAGEIF: an error on a matching row is the result"),
    (ifs ++ [("C1", "=AVERAGEIF(A1:A2, \">1\", B1:B2)")], "C1", "5", "AVERAGEIF: an error on a row that does not match is ignored"),
    (one "=COUNTIF(B1:B2, \"\")", "A1", "2", "COUNTIF \"\" counts empty cells"),
    (blanks ++ [("C1", "=COUNTIF(A1:A4, \"\")")], "C1", "2", "COUNTIF \"\": an empty cell and a formula giving \"\", not x or 0"),
    (blanks ++ [("C1", "=COUNTIF(A1:A4, \"<>\")")], "C1", "2", "COUNTIF \"<>\": x and 0, not the empty cell"),
    (blanks ++ [("C1", "=COUNTIF(A1:A4, \"<>x\")")], "C1", "3", "COUNTIF \"<>x\" counts blanks too"),
    (blanks ++ [("C1", "=COUNTIF(A1:A4, 0)")], "C1", "1", "COUNTIF 0 does not count blanks") ]
  let finiteOk := [one "1e309", one "=1e309", one "=10^400", one "=-1e308*10", one "=ROUND(1e308*10, 0)"].all
    fun cs => match Sheet.Formula.valueOf cs "A1" with
      | .num x => !(x.isNaN || x.isInf)
      | _ => true
  return group "Sheet formulas" (
    (cases.map fun (r, want, name) => it s!"{r}: {name}" (v r == want) s!"got {v r}") ++
    (extra.map fun (cs, r, want, name) =>
      let got := (Sheet.Formula.valueOf cs r).toText
      it name (got == want) s!"got {got}") ++
    [it "no cell ever holds an infinite or NaN number" finiteOk] ++
    [it "every function in the editor's list is implemented" unimplemented.isEmpty
      s!"{unimplemented.map (·.1)}",
     it "numbers print without float noise"
      ([Sheet.Formula.fmtNum 2.5, Sheet.Formula.fmtNum 1234567.891, Sheet.Formula.fmtNum (-0.000012345),
        Sheet.Formula.fmtNum 100] == ["2.5", "1234567.891", "-0.000012345", "100"])])

end SheetFormulaGroup

/-! ## Sheet editing, charts and the saved form -/

namespace SheetEditGroup

open Sheet in
def run : IO LSpec := do
  let base : Model := { cells := [("A1", "Item"), ("B1", "Qty"), ("A2", "pen"), ("B2", "3"),
                                  ("A3", "ink"), ("B3", "5")] }
  let steps (m : Model) (msgs : List String) : Model :=
    msgs.foldl (fun m s => match decodeMsg s with | some msg => update msg m | none => m) m
  let typed := steps { } ["set:ref=A1&formula=%3D1%2B1&move=down", "set:ref=A2&formula=x&move=right"]
  let moved := steps { selected := "B2" } ["move:up", "move:up", "move:left", "grow:down", "grow:right"]
  let summed := steps base ["select:B4", "autosum"]
  let summedRange := steps base ["range:B2:B3", "autosum"]
  let pasted := steps { selected := "C5" } [s!"paste:{LeanTea.Auth.urlEncode "a	b
1	2
"}"]
  let cleared := steps base ["range:A2:B3", "clear"]
  let charted := steps base ["range:A1:B3", "chart:bar", "select:A1", "chart:pie", "chart-kind:0:line", "chart-del:1"]
  let data := Chart.dataOf (rangeValues (Formula.evalAll (Std.HashMap.ofList base.cells)) "A1:B3")
  let svg := (Chart.render .bar data).render
  let pie := (Chart.render .pie data).render
  let withAll : Model := { charted with extent := "C9" }
  let dir := (← IO.currentDir) / ".lake" / "pure-spec-sheet-edit"
  try IO.FS.removeDirAll dir catch _ => pure ()
  Sheet.Store.save dir withAll
  let (loaded, _) ← Sheet.Store.load dir
  let page := (view charted).render
  return group "Sheet editing, charts and the saved form" [
    it "Enter writes the cell and moves down, Tab moves right"
      (typed.cells == [("A1", "=1+1"), ("A2", "x")] && typed.selected == "B2") s!"{typed.selected}",
    it "arrows stop at the edge; shift+arrows grow a range"
      (moved.selected == "A1" && moved.extent == "B2" && moved.rangeName == "A1:B2")
      s!"{moved.selected} {moved.extent}",
    it "Σ under a column sums the numbers above"
      (summed.formulaOf "B4" == "=SUM(B2:B3)") (summed.formulaOf "B4"),
    it "Σ on a range writes a sum under it"
      (summedRange.formulaOf "B4" == "=SUM(B2:B3)") (summedRange.formulaOf "B4"),
    it "paste writes rows from the active cell and selects them"
      (pasted.cells == [("C5", "a"), ("D5", "b"), ("C6", "1"), ("D6", "2")] && pasted.rangeName == "C5:D6")
      s!"{pasted.cells} {pasted.rangeName}",
    it "clear empties the selected range only"
      (cleared.cells == [("A1", "Item"), ("B1", "Qty")]) s!"{cleared.cells}",
    it "charts are added for the selection, change kind and are removed"
      (charted.charts == [{ kind := .line, range := "A1:B3" }]) s!"{repr charted.charts}",
    it "chart data: text column as labels, text row as series names"
      (data.labels == ["pen", "ink"] && data.series.map (·.1) == ["Qty"] &&
       data.series.map (·.2) == [[3, 5]]) s!"{repr data}",
    it "a bar chart draws one bar per value" ((svg.splitOn "<rect").length - 1 == 2) svg,
    it "a pie chart labels its slices with percentages"
      (pie.contains "pen · 37.5%" ∧ pie.contains "ink · 62.5%"),
    it "a range and charts round-trip through the header and the file"
      (SheetGroup.roundTrips withAll && (loaded.map encodeModel) == some (encodeModel withAll))
      (encodeModel withAll),
    it "a sheet saved before ranges and charts still loads"
      ((Sheet.Store.parse "leantea-sheet 1\nB2/A1:42\n").map (·.cells) == some [("A1", "42")]),
    it "the page shows values, not formulas, with numbers marked for right alignment"
      ((view typed).render.contains "data-r=\"A1\" class=\"num\">2<"),
    it "the page has no title banner, a formula bar and a chart panel"
      (!page.contains "<h1" && page.contains "id=\"fx-input\"" && page.contains "class=\"chart-svg\"")
  ]

end SheetEditGroup

/-! ## Wake (a counter its waiters sleep on) -/

namespace WakeGroup

open LeanTea (Wake)

/-- How long `act` took, in milliseconds. -/
def timed (act : IO Unit) : IO Nat := do
  let t0 ← IO.monoMsNow
  act
  return (← IO.monoMsNow) - t0

def run : IO LSpec := do
  let w ← Wake.new 5
  let start ← w.get
  w.bump; w.bump
  let bumped ← w.get
  -- already moved: no wait at all, even with a long timeout
  let moved ← timed (Wake.waitAny [(w, start)] 5000)
  -- nothing moves: the timeout ends it
  let idle ← timed (Wake.waitAny [(w, bumped)] 150)
  -- a bump from another thread wakes the waiter long before the timeout
  let _ ← IO.asTask (prio := .dedicated) do IO.sleep 50; w.bump
  let woken ← timed (Wake.waitAny [(w, bumped)] 5000)
  let afterWoken ← w.get
  -- several: the second one moving is enough
  let a ← Wake.new
  let b ← Wake.new
  let _ ← IO.asTask (prio := .dedicated) do IO.sleep 50; b.bump
  let either ← timed (Wake.waitAny [(a, 0), (b, 0)] 5000)
  let (av, bv) := (← a.get, ← b.get)
  -- `wait` returns the new value
  let c ← Wake.new
  let _ ← IO.asTask (prio := .dedicated) do IO.sleep 50; c.bump
  let cv ← c.wait 0 5000
  -- bumps from several threads are all counted
  let d ← Wake.new
  let bumpers ← (List.range 4).mapM fun _ =>
    IO.asTask (prio := .dedicated) do for _ in [0:250] do d.bump
  for t in bumpers do let _ ← IO.wait t
  let dv ← d.get
  return group "Wake" [
    it "starts at the value given and counts bumps" (start == 5 && bumped == 7) s!"{start} {bumped}",
    it "a value that has already moved returns at once" (moved < 1000) s!"{moved} ms",
    it "with nothing moving, the wait ends after ms" (idle ≥ 100 && idle < 2000) s!"{idle} ms",
    it "a bump from another thread wakes the waiter" (woken < 2000 && afterWoken == 8) s!"{woken} ms",
    it "waitAny returns when any one of them moves" (either < 2000 && av == 0 && bv == 1) s!"{either} ms",
    it "wait returns the new value" (cv == 1) s!"{cv}",
    it "concurrent bumps are all counted" (dv == 1000) s!"{dv}"
  ]

end WakeGroup

/-! ## Prometheus text format (`LeanTea.Metrics.Prometheus`) -/

namespace PrometheusGroup

open LeanTea.Metrics.Prometheus

/-- The value of the sample line for `series` (`name{labels}`), if any. -/
def value? (text series : String) : Option String :=
  (text.splitOn "\n").findSome? fun l =>
    if l.startsWith (series ++ " ") then some (String.ofList (l.toList.drop (series.length + 1))) else none

def run : IO LSpec := do
  let h := (((Hist.new #[1000, 2000]).observe 500).observe 1500).observe 5000
  let byCode : Std.HashMap String Nat := ({} : Std.HashMap String Nat).insert "404" 1 |>.insert "200" 7
  let fam := family "counter" "r_total" "By code."
    ((sorted byCode).map fun (c, v) => ([("code", c)], v))
  let proc ← processMetrics
  let rss ← rssBytes
  return group "Prometheus text format" [
    it "microseconds as exact decimal seconds"
      (fmtMicros 0 == "0" && fmtMicros 1000 == "0.001" && fmtMicros 1500 == "0.0015" &&
       fmtMicros 2000000 == "2" && fmtMicros 1250000 == "1.25" && fmtMicros 7 == "0.000007"),
    it "a counter: HELP, TYPE and the value"
      (counter "x_total" "Things." 3 == "# HELP x_total Things.\n# TYPE x_total counter\nx_total 3\n"),
    it "a gauge" (gauge "g" "G." 0 == "# HELP g G.\n# TYPE g gauge\ng 0\n"),
    it "HELP text escapes backslash and newline"
      (header "x" "a\\b\nc" "gauge" == "# HELP x a\\\\b\\nc\n# TYPE x gauge\n"),
    it "label values are escaped (quote, backslash, newline)"
      (labels [("a", "q\"b\\c\nd")] == "{a=\"q\\\"b\\\\c\\nd\"}" && labels [] == ""),
    it "a family from a map, in a stable order"
      (fam == "# HELP r_total By code.\n# TYPE r_total counter\nr_total{code=\"200\"} 7\nr_total{code=\"404\"} 1\n") fam,
    it "a histogram: cumulative buckets in seconds, +Inf, sum and count"
      (histogram "t_seconds" "h" h ==
        "# HELP t_seconds h\n# TYPE t_seconds histogram\nt_seconds_bucket{le=\"0.001\"} 1\nt_seconds_bucket{le=\"0.002\"} 2\nt_seconds_bucket{le=\"+Inf\"} 3\nt_seconds_sum 0.007\nt_seconds_count 3\n")
      (histogram "t_seconds" "h" h),
    it "a histogram's labels go on every line, le last"
      (let t := histogram "t_seconds" "h" h [("route", "/x")]
       value? t "t_seconds_bucket{route=\"/x\",le=\"0.001\"}" == some "1" &&
       value? t "t_seconds_bucket{route=\"/x\",le=\"+Inf\"}" == some "3" &&
       value? t "t_seconds_sum{route=\"/x\"}" == some "0.007" &&
       value? t "t_seconds_count{route=\"/x\"}" == some "3"),
    it "a bound is inclusive and a sample above every bound goes to +Inf only"
      (((Hist.new latencyBuckets).observe 1000).counts.getD 3 0 == 1 &&
       ((Hist.new latencyBuckets).observe 5000000).counts.getD latencyBuckets.size 0 == 1),
    it "a seconds counter" (secondsCounter "c_seconds_total" "C." 1500000 ==
      "# HELP c_seconds_total C.\n# TYPE c_seconds_total counter\nc_seconds_total 1.5\n"),
    it "utime + stime from /proc/<pid>/stat, counted after the name's parenthesis"
      (parseCpuMicros "1234 (a b) S 1 2 3 4 5 6 7 8 9 10 250 50 0 0 20 0" == 3000000 &&
       parseCpuMicros "1 (x) y) S 1 2 3 4 5 6 7 8 9 10 1 2 0" == 30000 &&
       parseCpuMicros "" == 0),
    it "VmRSS from /proc/<pid>/status, in bytes"
      (parseVmRss "Name:\tapp\nVmPeak:\t  9 kB\nVmRSS:\t    1234 kB\nThreads: 4\n" == 1234 * 1024 &&
       parseVmRss "Name:\tx\n" == 0),
    it "processMetrics names both process families"
      ((value? proc "process_resident_memory_bytes").isSome &&
       (value? proc "process_cpu_seconds_total").isSome) proc,
    it "this process's memory is read on Linux (0 elsewhere)"
      (if System.Platform.isOSX || System.Platform.isWindows then rss == 0 else rss > 1024 * 1024) s!"{rss}"
  ]

end PrometheusGroup

/-! ## MCP tool arguments (`LeanTea.Mcp.arg*`) -/

namespace McpArgsGroup

open LeanTea.Mcp
open Lean (Json)

def args : Json :=
  (Json.parse ("{\"s\":\"hi\",\"n\":42,\"neg\":-7,\"frac\":1.5,\"whole\":3.0,\"exp\":1e3," ++
    "\"expFrac\":1.5e1,\"small\":2e-1,\"tiny\":1e-100000,\"ns\":\"17\",\"nsNeg\":\"-17\"," ++
    "\"b\":true,\"nul\":null,\"arr\":[1]}")).toOption.getD Json.null

def err? {α} (r : Except String α) : String := match r with | .ok _ => "" | .error e => e

def run : IO LSpec := do
  return group "MCP tool arguments" [
    it "argStr reads a string, else the default"
      (argStr args "s" == "hi" && argStr args "missing" "d" == "d" && argStr args "n" "d" == "d" &&
       argStr args "nul" "d" == "d"),
    it "argStr? names the key when missing or not a string"
      (err? (argStr? args "missing") == "missing argument 'missing'" &&
       err? (argStr? args "n") == "argument 'n' must be a string" &&
       err? (argStr? args "nul") == "missing argument 'nul'" &&
       (argStr? args "s").toOption == some "hi"),
    it "argNat: integers, including 3.0, 1e3 and 1.5e1"
      (argNat args "n" == 42 && argNat args "whole" == 3 && argNat args "exp" == 1000 &&
       argNat args "expFrac" == 15),
    it "argNat: a fraction or a negative number gives the default"
      (argNat args "frac" 9 == 9 && argNat args "small" 9 == 9 && argNat args "neg" 9 == 9 &&
       argNat args "tiny" 9 == 9),
    it "argNat?: clear errors for missing, fractional, negative and non-number values"
      (err? (argNat? args "missing") == "missing argument 'missing'" &&
       err? (argNat? args "frac") == "argument 'frac' must be a non-negative integer" &&
       err? (argNat? args "neg") == "argument 'neg' must be a non-negative integer" &&
       err? (argNat? args "s") == "argument 's' must be a non-negative integer" &&
       err? (argNat? args "arr") == "argument 'arr' must be a non-negative integer"),
    it "argInt: negatives are fine, fractions are not"
      (argInt args "neg" == -7 && argInt args "n" == 42 && argInt args "frac" 5 == 5 &&
       (argInt? args "neg").toOption == some (-7) &&err? (argInt? args "frac") == "argument 'frac' must be an integer"),
    it "numbers sent as digit strings are accepted"
      (argNat args "ns" == 17 && argInt args "nsNeg" == -17 && argNat args "nsNeg" 1 == 1 &&
       argNat args "s" 1 == 1),
    it "jsonNumInt? on raw numbers"
      (jsonNumInt? ⟨1500, 2⟩ == some 15 && jsonNumInt? ⟨150, 2⟩ == none &&jsonNumInt? ⟨-150, 1⟩ == some (-15) &&
       jsonNumInt? ⟨15, 1⟩ == none && jsonNumInt? ⟨0, 1000000⟩ == some 0 &&
       jsonNumInt? ⟨7, 1000000000⟩ == none),
    it "argBool and argFloat"
      (argBool args "b" == true && argBool args "s" == false && argBool args "missing" true == true &&
       err? (argBool? args "n") == "argument 'n' must be true or false" &&
       argFloat args "frac" == 1.5 && argFloat args "n" == 42 && argFloat args "s" 2.5 == 2.5 &&
       err? (argFloat? args "s") == "argument 's' must be a number"),
    it "jsonContent pretty-prints JSON as text content"
      (jsonContent (Json.mkObj [("a", 1)]) == textContent (Json.mkObj [("a", 1)]).pretty),
    it "schema shorthands"
      (strArg "x" "X" == argSchema "x" "string" "X" && numArg "x" "X" == argSchema "x" "number" "X" &&
       intArg "x" "X" == argSchema "x" "integer" "X" && boolArg "x" "X" == argSchema "x" "boolean" "X")
  ]

end McpArgsGroup

def main : IO Unit := do
  let t ← TemplateGroup.run
  let c ← CryptoGroup.run
  let h ← HardeningGroup.run
  let sh ← SheetGroup.run
  let ss ← SheetStoreGroup.run
  let sf ← SheetFormulaGroup.run
  let se ← SheetEditGroup.run
  let pm ← PrometheusGroup.run
  let wk ← WakeGroup.run
  let ma ← McpArgsGroup.run
  let tree := group "LeanTEA pure-Lean subsystems" [t, c, h, sh, ss, sf, se, pm, wk, ma]
  let code ← lspecIO tree
  if code != 0 then IO.Process.exit code.toUInt8
