module

public import Std.Internal.Parsec
public import LeanJs.Ast

public section

/-! # LeanJs.Parser — `Std.Internal.Parsec` combinators

We avoid hand-rolling a tokenizer. Tokens are absorbed inline using
`pchar` / `skipString` plus a shared `whitespace` skipper.

Operator precedence climbs: `parseAdd` chains `parseMul`, which
chains `parseApp`, which chains `parseAtom`. Same shape as the
recursive-descent demo from Chapter 7, just expressed via the
combinator library rather than by hand.

## Error positions

The grammar leans on `attempt` for backtracking, and a plain
`attempt` rewinds the error position to where the construct started
— so a typo deep inside a `do` block used to be reported at the
`def` (or at end of input). The input type here, `Src`, also carries
the *furthest* position any alternative reached before failing, and
`attempt` folds each failure into it. A failed parse reports that
position (as line / column, with the source line and a caret), which
is almost always where the actual mistake is. -/

namespace LeanJs.Parser

open LeanJs.Ast
open Std.Internal (Parsec)
open Std.Internal.Parsec (ParseResult Input many many1 manyChars satisfy peek? fail eof)

/-! ## Input with furthest-failure tracking -/

structure Src where
  cs     : Array Char
  i      : Nat := 0
  /-- Deepest position a failed alternative reached, and its message. -/
  far    : Nat := 0
  farMsg : String := ""

instance : Input Src Char Nat where
  pos it := it.i
  next it := { it with i := it.i + 1 }
  curr it := it.cs[it.i]!
  hasNext it := it.i < it.cs.size
  next' it _ := { it with i := it.i + 1 }
  curr' it _ := it.cs[it.i]!

abbrev Parser (α : Type) : Type := Parsec Src α

/-- Fold the failure carried by `rem` (its own deepest failure, or its
    position with `msg`) into `it`, keeping whichever is further. -/
private def Src.noteFail (it rem : Src) (msg : String) : Src :=
  let (f, m) := if rem.far > rem.i then (rem.far, rem.farMsg) else (rem.i, msg)
  if f ≥ it.far then { it with far := f, farMsg := m } else it

/-- Backtracking: on failure, rewind to where `p` started but remember
    how far it got. -/
@[inline] def attempt (p : Parser α) : Parser α := fun it =>
  match p it with
  | .success rem a => .success rem a
  | .error rem err => .error (it.noteFail rem (toString err)) err

def skipString (str : String) : Parser Unit := attempt do
  for c in str.toList do
    let _ ← satisfy (· == c)
  pure ()

def pchar (c : Char) : Parser Char := do
  -- look before consuming, so a mismatch is reported at the char itself
  match ← peek? with
  | some d => if d == c then satisfy (fun _ => true) else fail s!"expected '{c}'"
  | none => fail s!"expected '{c}'"

def skipChar (c : Char) : Parser Unit := do let _ ← pchar c; pure ()

/-- True when the next token begins a line at column 0 — the start of
    a new top-level form, which ends any expression in progress. -/
def atLineStart : Parser Bool := fun it =>
  .success it (it.i > 0 && it.cs[it.i - 1]! == '\n')

/-- `(line, col)` (1-based) of a character index. -/
def lineColOfIndex (src : Array Char) (idx : Nat) : Nat × Nat := Id.run do
  let mut line := 1
  let mut col := 1
  for k in [:min idx src.size] do
    if src[k]! == '\n' then
      line := line + 1
      col := 1
    else col := col + 1
  return (line, col)

/-- `error at line L, col C: unexpected …`, then the source line and a
    caret. Single-character expectations (`expected '"'`) only say which
    alternative happened to be tried last, so they're left out; any
    other message (e.g. `reserved word: do`) is kept. -/
def formatError (src : Array Char) (idx : Nat) (msg : String) : String :=
  let (line, col) := lineColOfIndex src idx
  let text := ((String.ofList src.toList).splitOn "\n")[line - 1]?.getD ""
  let caret := String.ofList (List.replicate (col - 1) ' ') ++ "^"
  let found := match src[idx]? with
    | some '\n' => "unexpected end of line"
    | some c => s!"unexpected `{c}`"
    | none => "unexpected end of input"
  let detail := if msg.startsWith "expected '" || msg.isEmpty || msg == "condition not satisfied"
    then "" else s!" ({msg})"
  s!"error at line {line}, col {col}: {found}{detail}\n  {text}\n  {caret}"

/-- Run a parser over the whole string, reporting the deepest failure. -/
def runParser (p : Parser α) (src : String) : Except String α :=
  let cs := src.toList.toArray
  match p { cs } with
  | .success _ a => .ok a
  | .error rem err =>
    let (pos, msg) := if rem.far > rem.i then (rem.far, rem.farMsg) else (rem.i, toString err)
    .error (formatError cs pos msg)

/-! ## Whitespace + lexemes -/

private partial def whitespace : Parser Unit := do
  let _ ← many (satisfy fun c => c == ' ' || c == '\n' || c == '\t' || c == '\r')
  -- Strip `-- …` line comments and resume.
  if (← optional (attempt (skipString "--"))).isSome then
    let _ ← many (satisfy (· != '\n'))
    let _ ← optional (pchar '\n')
    whitespace

/-- `lex p` runs `p` then eats trailing whitespace. -/
private def lex (p : Parser α) : Parser α := do
  let v ← p
  whitespace
  return v

private def sym (str : String) : Parser Unit := lex (skipString str)

private def keyword (k : String) : Parser Unit := attempt do
  skipString k
  -- Make sure it isn't a prefix of a longer ident (e.g. `let` vs `letter`).
  match ← peek? with
  | some c => if c.isAlphanum || c == '_' then fail s!"unexpected keyword prefix '{k}'" else pure ()
  | none   => pure ()
  whitespace

/-! ## Atoms -/

private def reserved : List String :=
  ["let", "in", "if", "then", "else", "fun", "def",
   "inductive", "where", "match", "with",
   "async", "await", "extern", "js",
   "class", "instance", "record",
   "null", "new", "import", "from", "as", "include",
   "true", "false",
   "do", "for", "while", "mut",
   "try", "catch", "finally",
   "return", "break", "continue", "throw", "typeof"]

private def hexDigitValue (c : Char) : Nat :=
  if c.isDigit then c.toNat - '0'.toNat
  else if 'a' ≤ c ∧ c ≤ 'f' then c.toNat - 'a'.toNat + 10
  else if 'A' ≤ c ∧ c ≤ 'F' then c.toNat - 'A'.toNat + 10
  else 0

/-- Number literal — decimal (with optional leading `-` for negation)
    or hex `0xABCD`. Hex is convenient for colour constants in the
    Three.js-flavoured examples; otherwise the parser stays simple. -/
private def number : Parser Expr := attempt do
  let negOpt ← optional (pchar '-')
  /- Try hex form first: `0x` then ≥1 hex digit. -/
  let hexOpt ← optional (attempt do
    skipString "0x"
    let head ← satisfy (fun c => c.isDigit ∨ ('a' ≤ c ∧ c ≤ 'f') ∨ ('A' ≤ c ∧ c ≤ 'F'))
    let rest ← manyChars (satisfy (fun c => c.isDigit ∨ ('a' ≤ c ∧ c ≤ 'f') ∨ ('A' ≤ c ∧ c ≤ 'F')))
    let digits := String.singleton head ++ rest
    let n : Nat := digits.toList.foldl (fun acc c => acc * 16 + hexDigitValue c) 0
    return n)
  whitespace
  match hexOpt with
  | some n =>
    let signed : Int := Int.ofNat n
    return .num (if negOpt.isSome then -signed else signed)
  | none =>
    let head ← satisfy (·.isDigit)
    let intPart ← manyChars (satisfy (·.isDigit))
    let intStr := String.singleton head ++ intPart
    /- Optional fractional part: `.dddd`. If a `.` is followed by a
       digit, this is a float literal — recorded as `.numF` so the
       emitter copies the text verbatim (no rounding). -/
    let fracOpt ← optional (attempt do
      skipChar '.'
      let h ← satisfy (·.isDigit)
      let r ← manyChars (satisfy (·.isDigit))
      return String.singleton h ++ r)
    whitespace
    match fracOpt with
    | some frac =>
      let lit := (if negOpt.isSome then "-" else "") ++ intStr ++ "." ++ frac
      return .numF lit
    | none =>
      let n : Int := intStr.toInt!
      return .num (if negOpt.isSome then -n else n)

/-- One character of a string literal: `\n` `\t` `\r` `\"` `\\` are
    escapes; any other backslash is kept as-is. Literals may span lines. -/
private def strChar : Parser String := do
  let c ← satisfy (· != '"')
  if c != '\\' then return String.singleton c
  match ← peek? with
  | some 'n'  => let _ ← satisfy (fun _ => true); return "\n"
  | some 't'  => let _ ← satisfy (fun _ => true); return "\t"
  | some 'r'  => let _ ← satisfy (fun _ => true); return "\r"
  | some '"'  => let _ ← satisfy (fun _ => true); return "\""
  | some '\\' => let _ ← satisfy (fun _ => true); return "\\"
  | _ => return "\\"

private def stringLit : Parser Expr := attempt do
  let _ ← pchar '"'
  let parts ← many strChar
  let _ ← pchar '"'
  whitespace
  return .str (String.join parts.toList)

private def identCore : Parser String := attempt do
  let head ← satisfy (fun c => c.isAlpha || c == '_')
  let rest ← manyChars (satisfy (fun c => c.isAlphanum || c == '_'))
  return String.singleton head ++ rest

/-- An identifier that isn't a reserved keyword. -/
private def ident : Parser String := attempt do
  let s ← identCore
  if reserved.contains s then fail s!"reserved word: {s}"
  -- Names the compiler introduces (`__m` for a match, `__dN` / `__pN` /
  -- `__k` for destructuring, `__rec`) all start with `__`; a program
  -- can't spell one, so they never capture or shadow a user's name.
  -- Fields (`win.__x`) and object keys aren't affected.
  if s.startsWith "__" then fail s!"`{s}`: names starting with `__` are reserved for the compiler"
  whitespace
  return s

private def varExpr : Parser Expr := do
  let n ← ident
  return .var n

private def parenExpr (parseExpr : Parser Expr) : Parser Expr := do
  sym "("
  let e ← parseExpr
  sym ")"
  return e

/-- The current input position (a character index). Used to give the
    hidden names destructuring introduces a spelling unique in the file. -/
private def curPos : Parser Nat := fun it => .success it it.i

/-- The character after the next one, without consuming anything. -/
private def peek2 : Parser (Option Char) := fun it => .success it it.cs[it.i + 1]?

/-- A destructuring pattern on the left of `let` or in a parameter:
    `x`, `{a, b: c, d = 0}`, `[x, _, y = 1, ...rest]`. Destructuring is
    sugar: the parser lowers it to ordinary `let`s (`desugarBind`), so
    every later pass (Check, Eval, Codegen, Typed) sees plain code. -/
inductive BindPat where
  | name (n : String)
  /-- fields: key, sub-pattern, default; then the `...rest` name -/
  | obj  (fields : List (String × BindPat × Option Expr)) (rest : Option String)
  /-- elements (`none` = a hole), then the `...rest` name -/
  | arr  (elems : List (Option (BindPat × Option Expr))) (rest : Option String)
  deriving Inhabited

private def isIdentKey (k : String) : Bool :=
  !k.isEmpty && !k.front.isDigit && k.all (fun c => c.isAlphanum || c == '_')

/-- `e.k`, or `e["k"]` for a key that isn't an identifier. -/
private def fieldOf (e : Expr) (k : String) : Expr :=
  if isIdentKey k then .dotE e k else .idxE e (.str k)

/-- `v`, or `d` when `v` is `undefined` (JavaScript's default rule).
    `v` must be a variable: it is read twice. -/
private def withDefault (v : Expr) : Option Expr → Expr
  | none => v
  | some d => .ifE (.binop "===" v (.var "undefined")) d v

/-- Every name a pattern binds. -/
partial def BindPat.binders : BindPat → List String
  | .name n => [n]
  | .obj fs rest => fs.flatMap (·.2.1.binders) ++ rest.toList
  | .arr es rest => es.flatMap (fun | some (p, _) => p.binders | none => []) ++ rest.toList

mutual

/-- The bindings that unpack one part of a value, `acc` (a property or
    element read). The read happens once: a part with a default or a
    nested pattern is first bound to the hidden `tmp`, so a getter runs
    exactly once, as in JavaScript. -/
partial def bindPart (tmp : String) (acc : Expr) (p : BindPat) (d : Option Expr) : List (String × Expr) :=
  match p, d with
  | .name n, none => [(n, acc)]
  | _, none => (tmp, acc) :: bindsOf tmp (.var tmp) p
  | .name n, some _ => [(tmp, acc), (n, withDefault (.var tmp) d)]
  | _, some _ =>
    let v := tmp ++ "v"
    [(tmp, acc), (v, withDefault (.var tmp) d)] ++ bindsOf v (.var v) p

/-- The bindings a pattern makes from `src` (a variable), in order.
    `tmp` prefixes the hidden names for intermediate parts. -/
partial def bindsOf (tmp : String) (src : Expr) : BindPat → List (String × Expr)
  | .name n => [(n, src)]
  | .obj fs rest =>
    fs.zipIdx.flatMap (fun ((k, p, d), i) => bindPart s!"{tmp}_{i}" (fieldOf src k) p d)
    ++ (match rest with
      | some r =>
        -- the other fields, without reading the named ones:
        -- Object.fromEntries(Object.keys(src)
        --   .filter((k) => !["a", …].includes(k)).map((k) => [k, src[k]]))
        let keys := Expr.arrE (fs.map fun (k, _, _) => .str k)
        let keep := Expr.fnE ["__k"] (.unopE "!" (.app (.dotE keys "includes") [.var "__k"]))
        let pair := Expr.fnE ["__k"] (.arrE [.var "__k", .idxE src (.var "__k")])
        let names := Expr.app (.dotE (.var "Object") "keys") [src]
        let kept := Expr.app (.dotE (.app (.dotE names "filter") [keep]) "map") [pair]
        [(r, .app (.dotE (.var "Object") "fromEntries") [kept])]
      | none => [])
  | .arr es rest =>
    let elems := es.zipIdx.flatMap fun
      | (some (p, d), k) => bindPart s!"{tmp}_{k}" (.idxE src (.num k)) p d
      | (none, _) => []
    elems ++ (match rest with
      | some r => [(r, .app (.dotE src "slice") [.num es.length])]
      | none => [])

end

/-- `let pat := value; body` as plain `let`s. The value is bound once,
    to `tmp`, so it is evaluated only once — unless it is a variable no
    binder of the pattern rebinds (`let {a: o} := o` must keep reading
    the outer `o`). -/
def desugarBind (tmp : String) (pat : BindPat) (value body : Expr) : Expr :=
  match pat with
  | .name n => .letE n value body
  | _ =>
    let (pre, src) := match value with
      | .var v => if pat.binders.contains v then ([(tmp, value)], .var tmp) else ([], value)
      | _ => ([(tmp, value)], .var tmp)
    (pre ++ bindsOf tmp src pat).foldr (fun (n, v) b => .letE n v b) body

/-! ## let / if / fun / app / arithmetic — mutually recursive -/

mutual

partial def parseExpr : Parser Expr := do
  if let some _ ← peek? then
    (parseDo <|> parseTry <|> parseJump <|> parseLet <|> parseIf <|> parseFun <|> parseMatch
      <|> parseAwait <|> parseAssign)
  else
    fail "empty expression"

/-- `do <statements>` — a statement block (compiles to a sync IIFE).
    Statements are `;`-separated; `let` / `let mut` absorb the rest of
    the block as their continuation, other statements sequence via
    `seqE`, and the final statement (no trailing `;`) is the block's
    result value. This is the only place the imperative constructs
    (`for`, `while`, reassignment `x := e`) are meaningful. -/
partial def parseDo : Parser Expr := attempt do
  keyword "do"
  let body ← parseStmtSeq
  return .doBlock body

/-- `return e` / `return`, `break`, `continue`, `throw e`. A bare
    `return` is one followed by `;`, `)`, the end, or a new line at
    column 0. -/
partial def parseJump : Parser Expr :=
  (attempt do
    keyword "return"
    if ← atLineStart then return .returnE none
    match ← peek? with
    | none | some ';' | some ')' => return .returnE none
    | _ => return .returnE (some (← parseExpr)))
  <|> (attempt do keyword "break"; return .breakE)
  <|> (attempt do keyword "continue"; return .continueE)
  <|> (attempt do keyword "throw"; return .throwE (← parseExpr))

/-- `try body catch e => handler finally fin` (Lean's shape). Each part
    is a statement or a parenthesised `( a; b )` sequence; `catch` or
    `finally` may be left out, not both. The binder may be `_`. -/
partial def parseTry : Parser Expr := attempt do
  keyword "try"
  let body ← parseStmtBody
  let handler ← optional (attempt do
    keyword "catch"
    let e ← ident
    sym "=>"
    let h ← parseStmtBody
    return (e, h))
  let fin ← optional (attempt do keyword "finally"; parseStmtBody)
  if handler.isNone && fin.isNone then fail "`try` needs `catch` or `finally`"
  return .tryE body handler fin

partial def parseStmtSeq : Parser Expr :=
  parseLetStmt <|> (do
    let s ← parseStmt
    (attempt do
       sym ";"
       let rest ← parseStmtSeq
       return .seqE s rest)
     <|> pure s)

partial def parseLetStmt : Parser Expr := attempt do
  keyword "let"
  let isMut ← (do keyword "mut"; pure true) <|> pure false
  let at_ ← curPos
  let pat ← if isMut then (BindPat.name <$> ident) else parseBindPat
  sym ":="
  let val ← parseExpr
  sym ";"
  let body ← parseStmtSeq
  match pat with
  | .name name => return (if isMut then .letMutE name val body else .letE name val body)
  | _ => return desugarBind s!"__d{at_}" pat val body

/-- A destructuring pattern (`BindPat`): a name, `{…}` or `[…]`. -/
partial def parseBindPat : Parser BindPat :=
  (attempt do
    sym "{"
    let field : Parser (String × BindPat × Option Expr) := attempt do
      let k ← (do let s ← stringLitRaw; pure s) <|> ident
      let sub ← (attempt do sym ":"; parseBindPat) <|> (if isIdentKey k then pure (.name k) else fail "a quoted key needs `: name`")
      let d ← parseBindDefault
      return (k, sub, d)
    let fs ← sepBy field (sym ",")
    let rest ← optional (attempt do
      if !fs.isEmpty then sym ","
      sym "..."
      ident)
    sym "}"
    return .obj fs.toList rest)
  <|> (attempt do
    sym "["
    let elem : Parser (Option (BindPat × Option Expr)) :=
      (attempt do
        skipChar '_'
        match ← peek? with
        | some c => if c.isAlphanum || c == '_' then fail "ident starting with _" else pure ()
        | none => pure ()
        whitespace
        return none)
      <|> (do let p ← parseBindPat; let d ← parseBindDefault; return some (p, d))
    let es ← sepBy (attempt (do
      match ← peek? with
      | some '.' => fail "rest"
      | _ => elem)) (sym ",")
    let rest ← optional (attempt do
      if !es.isEmpty then sym ","
      sym "..."
      ident)
    sym "]"
    return .arr es.toList rest)
  <|> (BindPat.name <$> ident)

/-- `= default` after a pattern element (not `==` or `=>`). -/
partial def parseBindDefault : Parser (Option Expr) :=
  optional (attempt do
    skipChar '='
    match ← peek? with
    | some '=' | some '>' => fail "not a default"
    | _ => whitespace
    parseAdd)

/-- One non-binding statement: a `for` / `while` loop, or an
    expression optionally followed by `:= rhs` (reassignment). -/
partial def parseStmt : Parser Expr :=
  parseForStmt <|> parseWhileStmt <|> parseReassign

partial def parseForStmt : Parser Expr := attempt do
  keyword "for"
  let v ← ident
  keyword "in"
  let iter ← parseExpr
  keyword "do"
  let body ← parseStmtBody
  return .forE v iter body

partial def parseWhileStmt : Parser Expr := attempt do
  keyword "while"
  let c ← parseExpr
  keyword "do"
  let body ← parseStmtBody
  return .whileE c body

/-- Body of a `for` / `while`: a parenthesised statement sequence
    `( … )` for multiple statements, or a single statement. -/
partial def parseStmtBody : Parser Expr :=
  (attempt do sym "("; let s ← parseStmtSeq; sym ")"; return s)
    <|> parseStmt

partial def parseReassign : Parser Expr := do
  let e ← parseExpr
  (attempt do
     sym ":="
     let rhs ← parseExpr
     return .assignE e rhs)
   <|> pure e

/-- Assignment `lhs <- rhs`, right-associative. LHS is whatever
    `parseAdd` produces (typically a `var`, `dotE`, `optDotE`, or
    `idxE`); the parser doesn't enforce that — codegen emits
    whatever the user wrote and JS rejects it at runtime if the LHS
    isn't a reference. Lower-precedence than every binary operator
    so `obj.field <- a || b` reads as expected. RHS is a full
    `parseExpr`, so `x <- if cond then a else b` works. -/
partial def parseAssign : Parser Expr := do
  let head ← parseAdd
  -- `x := e` and `x <- e` are the same assignment, usable anywhere an
  -- expression is (a branch of `if`, a lambda body, …).
  match ← optional (attempt ((skipString "<-" <|> skipString ":=") <* whitespace)) with
  | some _ =>
    let rhs ← parseExpr
    return .assignE head rhs
  | none   =>
    -- `x += e` (also `-=`, `*=`, `/=`, `%=`) is `x := x + e`
    let op? ← optional (attempt do
      let c ← satisfy (fun c => c == '+' || c == '-' || c == '*' || c == '/' || c == '%')
      skipChar '='
      whitespace
      return String.singleton c)
    match op? with
    | some op => return .assignE head (.binop op head (← parseExpr))
    | none => return head

partial def parseAwait : Parser Expr := attempt do
  keyword "await"
  let e ← parseApp
  return .awaitE e

partial def parseMatch : Parser Expr := attempt do
  keyword "match"
  let scrutinee ← parseExpr
  keyword "with"
  let branches ← many1 parseMatchBranch
  return .matchE scrutinee branches.toList

/-- A (possibly nested) pattern: `"lit"`, `42`, `_`, `x`, `None`,
    `Some(p)`, `Pair(Some(x), _)`. A bare name is a constructor when it
    starts with an uppercase letter, otherwise a variable binder. -/
partial def parsePattern : Parser Pattern :=
  (attempt do
    let _ ← pchar '"'
    let body ← manyChars (satisfy (· != '"'))
    let _ ← pchar '"'
    whitespace
    return Pattern.strLit body)
  <|> (attempt do
    match ← number with
    | .num n => return Pattern.numLit n
    | _ => fail "float literal patterns are not supported")
  <|> (attempt do
    skipChar '_'
    match ← peek? with
    | some c => if c.isAlphanum || c == '_' then fail "ident starting with _" else pure ()
    | none   => pure ()
    whitespace
    return Pattern.wildcard)
  <|> (do
    let name ← ident
    let args ← optional (attempt do
      sym "("
      let xs ← sepBy parsePattern (sym ",")
      sym ")"
      return xs.toList)
    match args with
    | some xs => return Pattern.ctor name xs
    | none => return (if name.front.isUpper then Pattern.ctor name [] else Pattern.var name))

partial def parseMatchBranch : Parser MatchBranch := attempt do
  sym "|"
  let pat ← parsePattern
  sym "=>"
  let body ← parseJump <|> parseAdd  -- nested `match` requires explicit parens
  return .mk pat body

partial def parseLet : Parser Expr := attempt do
  keyword "let"
  let at_ ← curPos
  let pat ← parseBindPat
  sym ":="
  let val ← parseExpr
  sym ";"
  let body ← parseExpr
  return desugarBind s!"__d{at_}" pat val body

/-- `if c then a else b`. The `else` branch may be left out: it is
    then `null`, which in a statement block means "do nothing". -/
partial def parseIf : Parser Expr := attempt do
  keyword "if"
  let c ← parseExpr
  keyword "then"
  let t ← parseExpr
  let f ← (do keyword "else"; parseExpr) <|> pure .nullE
  return .ifE c t f

partial def parseFun : Parser Expr := attempt do
  keyword "fun"
  sym "("
  let params ← sepBy parsePatParam (sym ",")
  sym ")"
  sym "=>"
  let body ← parseExpr
  return .fnE (params.toList.map (·.1)) (wrapParams params.toList body)

/-- A parameter that may be a destructuring pattern. A pattern becomes
    a hidden parameter `__pN`, unpacked at the top of the body. -/
partial def parsePatParam : Parser (String × Option BindPat) := do
  let at_ ← curPos
  match ← parseBindPat with
  | .name n => return (n, none)
  | p => return (s!"__p{at_}", some p)

/-- Unpack the pattern parameters at the start of `body`. -/
partial def wrapParams (ps : List (String × Option BindPat)) (body : Expr) : Expr :=
  ps.foldr (fun (n, p?) b => match p? with
    | some p => desugarBind n p (.var n) b
    | none => b) body

-- Precedence climb:
--   || (lowest) → && → == != → < <= > >= → + - → * / %  (tightest)
-- `parseAdd` is the historical entry point; we now route it through
-- the lowest-precedence rule so existing callers (parseMatchBranch
-- etc.) compose with the new operators without edits.

partial def parseAdd : Parser Expr := do
  let v ← parseOr
  return v

partial def parseOr : Parser Expr := do
  let head ← parseAnd
  parseOrTail head

partial def parseOrTail (acc : Expr) : Parser Expr := do
  if (← optional (attempt (skipString "||" <* whitespace))).isSome then
    let rhs ← parseAnd
    parseOrTail (.binop "||" acc rhs)
  else return acc

partial def parseAnd : Parser Expr := do
  let head ← parseEq
  parseAndTail head

partial def parseAndTail (acc : Expr) : Parser Expr := do
  if (← optional (attempt (skipString "&&" <* whitespace))).isSome then
    let rhs ← parseEq
    parseAndTail (.binop "&&" acc rhs)
  else return acc

partial def parseEq : Parser Expr := do
  let head ← parseCmp
  parseEqTail head

partial def parseEqTail (acc : Expr) : Parser Expr := do
  if (← optional (attempt (skipString "===" <* whitespace))).isSome then
    let rhs ← parseCmp; parseEqTail (.binop "===" acc rhs)
  else if (← optional (attempt (skipString "!==" <* whitespace))).isSome then
    let rhs ← parseCmp; parseEqTail (.binop "!==" acc rhs)
  else if (← optional (attempt (skipString "==" <* whitespace))).isSome then
    let rhs ← parseCmp; parseEqTail (.binop "==" acc rhs)
  else if (← optional (attempt (skipString "!=" <* whitespace))).isSome then
    let rhs ← parseCmp; parseEqTail (.binop "!=" acc rhs)
  else return acc

partial def parseCmp : Parser Expr := do
  let head ← parseAddSub
  parseCmpTail head

partial def parseCmpTail (acc : Expr) : Parser Expr := do
  if (← optional (attempt (skipString "<=" <* whitespace))).isSome then
    let rhs ← parseAddSub; parseCmpTail (.binop "<=" acc rhs)
  else if (← optional (attempt (skipString ">=" <* whitespace))).isSome then
    let rhs ← parseAddSub; parseCmpTail (.binop ">=" acc rhs)
  else if (← optional (attempt (do
      skipChar '<'
      -- Don't swallow the `<` of `<-` (assignment). Peeking for `-`
      -- after `<` is enough — `<-something` is unambiguous given
      -- LeanJs has no `<-` operator outside assignment.
      match ← peek? with
      | some '-' => fail "looks like <-"
      | _ => whitespace))).isSome then
    let rhs ← parseAddSub; parseCmpTail (.binop "<" acc rhs)
  else if (← optional (attempt (do skipChar '>'; whitespace))).isSome then
    let rhs ← parseAddSub; parseCmpTail (.binop ">" acc rhs)
  else return acc

partial def parseAddSub : Parser Expr := do
  let head ← parseMul
  parseAddTail head

partial def parseAddTail (acc : Expr) : Parser Expr := do
  -- `+=` / `-=` belong to the assignment (`parseAssign`)
  if (← peek2) == some '=' then return acc
  match ← peek? with
  | some '+' => let _ ← sym "+"; let rhs ← parseMul; parseAddTail (.binop "+" acc rhs)
  | some '-' => let _ ← sym "-"; let rhs ← parseMul; parseAddTail (.binop "-" acc rhs)
  | _        => return acc

partial def parseMul : Parser Expr := do
  let head ← parseApp
  parseMulTail head

partial def parseMulTail (acc : Expr) : Parser Expr := do
  if (← peek2) == some '=' then return acc
  match ← peek? with
  | some '*' => let _ ← sym "*"; let rhs ← parseApp; parseMulTail (.binop "*" acc rhs)
  | some '/' => let _ ← sym "/"; let rhs ← parseApp; parseMulTail (.binop "/" acc rhs)
  | some '%' => let _ ← sym "%"; let rhs ← parseApp; parseMulTail (.binop "%" acc rhs)
  | _        => return acc

partial def parseApp : Parser Expr := do
  /- Unary prefix `!expr` (logical not). `-expr` is handled by
     `number` for the literal case and at parseAddSub for the
     binary form; standalone unary `-` is rare enough that we don't
     surface it explicitly (use `0 - x`). -/
  if (← optional (attempt (do skipChar '!'; whitespace))).isSome then
    let e ← parseApp
    return .unopE "!" e
  if (← optional (keyword "typeof")).isSome then
    let e ← parseApp
    return .unopE "typeof" e
  -- Unary minus: `-x`, `-f(y)`. A `-` before a digit stays part of the
  -- number literal (`-7`), so constant folding / emitted text don't change.
  if (← optional (attempt (do
      skipChar '-'
      match ← peek? with
      | some c => if c.isDigit then fail "numeric literal" else whitespace
      | none => fail "eof"))).isSome then
    let e ← parseApp
    return .unopE "-" e
  let head ← parseAtom
  let head ← parseAppTail head
  /- Lean-prover-style space-separated application: `f a b` lowers
     to `f(a, b)`. Runs after the JS-style chain (parseAppTail)
     so `f(a)(b)`, `f.x()`, etc. all keep their existing semantics.
     Boundaries: any reserved keyword (`let`, `if`, …), operator,
     or punctuation makes parseAtom fail inside the `attempt`,
     so collection naturally stops at expression edges. -/
  parseSpaceApp head

partial def parseAppTail (acc : Expr) : Parser Expr := do
  match ← peek? with
  | some '(' =>
    /- After consuming `(args)` as a call, only chase member-access
       chains (`.x`, `?.x`, `[i]`). A subsequent `(...)` is left
       for parseSpaceApp, which merges it into the existing arg list
       rather than treating it as a separate (curried) call. -/
    sym "("
    let args ← sepBy parseArg (sym ",")
    sym ")"
    parseAppTailMembers (.app acc args.toList)
  | some '?' =>
    /- Optional chain `?.field`. We peek for `?.` and bail if it's
       just a `?` (which LeanJs doesn't otherwise use). -/
    let opt ← optional (attempt (do skipString "?."; let f ← identCore; return f))
    match opt with
    | none   => return acc  -- `?` without `.field` — leave for outer to error
    | some f =>
      whitespace
      parseAppTail (.optDotE acc f)
  | some '.' =>
    -- `.field` access. Identifier-form names only.
    let _ ← pchar '.'
    let f ← identCore
    whitespace
    parseAppTail (.dotE acc f)
  | some '[' =>
    /- `[` is ambiguous between indexing (`arr[k]`) and Lean-style
       space-application with an array literal (`f [1, 2, 3]`).
       We disambiguate after parsing the first inner expression:
       a trailing `,` means it's an array literal being applied,
       a plain `]` means it's an index. After consuming the call,
       chain only member access (parseAppTailMembers) so a follow-up
       `(...)` becomes a parseSpaceApp arg rather than a curried call. -/
    sym "["
    let first ← parseArg
    match ← peek?, first with
    | some ',', _ =>
      sym ","
      let rest ← sepBy parseArg (sym ",")
      sym "]"
      let arrArg := Expr.arrE (first :: rest.toList)
      parseAppTailMembers (.app acc [arrArg])
    | _, .spreadE _ =>
      sym "]"
      parseAppTailMembers (.app acc [.arrE [first]])
    | _, _ =>
      sym "]"
      parseAppTailMembers (.idxE acc first)
  | _ => return acc

/-- After a call has been consumed, keep chasing only member-access
    chains (`.x`, `?.x`, `[i]`). A new `(` is left for parseSpaceApp
    so `f(a) (b)` becomes `f(a, b)` rather than the JS-curry
    `f(a)(b)`. The existing code base has no curried-call usage,
    and the Lean-style merge is more useful. -/
partial def parseAppTailMembers (acc : Expr) : Parser Expr := do
  match ← peek? with
  | some '?' =>
    let opt ← optional (attempt (do skipString "?."; let f ← identCore; return f))
    match opt with
    | none   => return acc
    | some f =>
      whitespace
      /- After a member access, allow a fresh `(args)` chain via
         parseAppTail — that's how JS method calls work. -/
      parseAppTail (.optDotE acc f)
  | some '.' =>
    let _ ← pchar '.'
    let f ← identCore
    whitespace
    parseAppTail (.dotE acc f)
  | some '[' =>
    sym "["
    let first ← parseArg
    match ← peek?, first with
    | some ',', _ =>
      sym ","
      let rest ← sepBy parseArg (sym ",")
      sym "]"
      let arrArg := Expr.arrE (first :: rest.toList)
      parseAppTailMembers (.app acc [arrArg])
    | _, .spreadE _ =>
      sym "]"
      parseAppTailMembers (.app acc [.arrE [first]])
    | _, _ =>
      sym "]"
      parseAppTailMembers (.idxE acc first)
  | _ => return acc

/-- Lean-prover-style space-separated application. Greedily consumes
    additional atoms (numbers, strings, idents, paren-exprs, array /
    object literals) as if they were extra call arguments. We wrap
    each candidate in `attempt` so a reserved keyword or operator
    cleanly aborts collection without consuming input. Resulting
    AST: `f a b c` → `.app f [a, b, c]` (single multi-arg node, so
    codegen emits `f(a, b, c)` rather than `f(a)(b)(c)`). -/
partial def parseSpaceApp (head : Expr) : Parser Expr := do
  /- Lean-style space app only makes sense for callable heads. If
     the head is a bare literal (number / string / array / record
     literal / lambda etc.), don't try to apply it — otherwise
         def main := 0
         tick()
     would be misparsed as `0(tick)` and the trailing `()` would
     be left at top level. Restrict to identifiers, member access,
     and existing call results. -/
  let isCallable :=
    match head with
    | .var _      => true
    | .dotE _ _   => true
    | .optDotE _ _ => true
    | .app _ _    => true
    | .idxE _ _   => true
    | _           => false
  if !isCallable then return head
  /- Excluded starters:
     * `[`  — owned by parseAppTail (indexing / array-literal-as-arg
              via the comma trick).
     * `-`  — ambiguous with binary subtract. `f - 1` would otherwise
              be parsed as `f(-1)` because `number` accepts a unary
              `-`. Users who want `f` applied to `-1` must write
              `f (-1)` or `f(-1)`. -/
  let canStartArg ← (do
    match ← peek? with
    | some c => return c != '[' && c != '-' && c != '/'
    | none   => return false)
  if !canStartArg then return head
  /- A token at column 0 starts the next top-level form: `boot()` on
     the line after a def ending in `raf(frame)` is not an argument. -/
  if ← atLineStart then return head
  /- The arg's own chain is restricted to member access — a stray
     `(` after the atom belongs to the OUTER space-app, not to this
     arg. Using parseAppTail here would over-eat: `add 1 (dbl 3)`
     would treat `(dbl 3)` as call args of `1`. -/
  let argOpt ← optional (attempt do
    let a ← parseAtom
    parseAppTailMembers a)
  match argOpt with
  | none     => return head
  | some arg =>
    let newHead := match head with
      | .app f xs => .app f (xs ++ [arg])
      | _         => .app head [arg]
    parseSpaceApp newHead

partial def parseNew : Parser Expr := attempt do
  keyword "new"
  /- `new Cls(args)` or `new (path.to.Cls)(args)`. We consume the
     constructor name (or paren-expr) via parseApp's atom layer,
     then the call args manually. -/
  let cls ← (do
    /- Atom path only — no fancy chaining inside `new`. -/
    let head ← parseAtom
    /- Allow `.` chains so `new THREE.Vector3()` works. -/
    let rec dots (acc : Expr) : Parser Expr := do
      match ← peek? with
      | some '.' =>
        let _ ← pchar '.'
        let f ← identCore
        whitespace
        dots (.dotE acc f)
      | _ => return acc
    dots head)
  let args ← (do
    sym "("
    let xs ← sepBy parseArg (sym ",")
    sym ")"
    return xs.toList) <|> pure []
  return .newE cls args

partial def parseNullLit : Parser Expr := attempt do
  keyword "null"
  return .nullE

partial def parseBoolLit : Parser Expr := attempt do
  (do keyword "true"; return .boolE true) <|>
  (do keyword "false"; return .boolE false)

/-- `Cls { f1: v1, f2: v2, … }` — record-literal construction.
    Distinguished from a bare object literal by the leading
    identifier. `attempt` so a plain `ident` (not followed by `{`)
    rolls back and falls through to `varExpr`. -/
partial def parseRecordLit : Parser Expr := attempt do
  let cls ← ident
  sym "{"
  let parseField : Parser (String × Expr) := attempt do
    let k ← ident
    sym ":"
    let v ← parseExpr
    return (k, v)
  let fields ← sepBy parseField (sym ",")
  sym "}"
  return .recordLitE cls fields.toList

partial def parseAtom : Parser Expr :=
  parseNullLit <|> parseBoolLit <|> parseNew
    <|> number <|> stringLit <|> templateLit <|> regexLit <|> arrayLit <|> updateLit <|> objectLit
    <|> parenExpr parseStmtSeq <|> parseRecordLit <|> varExpr

/-- `/body/flags`. Only an atom can start with `/` (division follows an
    operand), so the literal is unambiguous; it may not span lines, and
    `\/` or a `/` inside `[…]` doesn't end it. -/
partial def regexLit : Parser Expr := attempt do
  skipChar '/'
  match ← peek? with
  | some '/' | some '*' | some ' ' | some '\n' => fail "not a regex"
  | _ => pure ()
  let rec go (acc : String) (cls : Bool) : Parser String := do
    match ← peek? with
    | none | some '\n' => fail "unterminated regex literal"
    | some '/' =>
      if cls then do skipChar '/'; go (acc.push '/') cls
      else do skipChar '/'; return acc
    | some '\\' =>
      skipChar '\\'
      match ← peek? with
      | none | some '\n' => fail "unterminated regex literal"
      | some c => do let _ ← satisfy (fun _ => true); go ((acc.push '\\').push c) cls
    | some c =>
      let _ ← satisfy (fun _ => true)
      go (acc.push c) (if c == '[' then true else if c == ']' then false else cls)
  let body ← go "" false
  let flags ← manyChars (satisfy (·.isAlpha))
  whitespace
  return .regexE body flags

/-- An element of an argument list or array literal: `...e` or `e`. -/
partial def parseArg : Parser Expr :=
  (attempt do sym "..."; let e ← parseAdd; return .spreadE e) <|> parseExpr

/-- `` `text ${expr} more` ``. Escapes: `` \` `` `\$` `\\` `\n` `\t` `\r`;
    any other backslash is dropped, as in JavaScript. -/
partial def templateLit : Parser Expr := attempt do
  skipChar '`'
  let rec go (cur : String) (parts : Array String) (exprs : Array Expr) : Parser Expr := do
    match ← peek? with
    | none => fail "unterminated template literal"
    | some '`' =>
      skipChar '`'
      whitespace
      return .tmplE (parts.push cur).toList exprs.toList
    | some '\\' =>
      skipChar '\\'
      let c ← satisfy (fun _ => true)
      let d := match c with
        | 'n' => "\n" | 't' => "\t" | 'r' => "\r"
        | c => String.singleton c
      go (cur ++ d) parts exprs
    | some '$' =>
      skipChar '$'
      match ← peek? with
      | some '{' =>
        skipChar '{'
        whitespace
        let e ← parseExpr
        skipChar '}'
        go "" (parts.push cur) (exprs.push e)
      | _ => go (cur ++ "$") parts exprs
    | some c =>
      let _ ← satisfy (fun _ => true)
      go (cur.push c) parts exprs
  go "" #[] #[]

partial def arrayLit : Parser Expr := attempt do
  sym "["
  let xs ← sepBy parseArg (sym ",")
  sym "]"
  return .arrE xs.toList

/-- `{ base with f := v, g := w }` (`f: v` also accepted). -/
partial def updateLit : Parser Expr := attempt do
  sym "{"
  let base ← parseApp
  keyword "with"
  let field : Parser (String × Expr) := attempt do
    let k ← ident
    (sym ":=" <|> sym ":")
    let v ← parseExpr
    return (k, v)
  let fields ← sepBy field (sym ",")
  sym "}"
  return .updE base fields.toList

/-- `{k: v, "a-b": v, [key]: v, ...base, name}`. A literal of plain
    `key: value` fields (and shorthand names) stays an `objE`; one with
    a spread or a computed key becomes an `objXE`. -/
partial def objectLit : Parser Expr := attempt do
  sym "{"
  let entries ← sepBy parseObjEntry (sym ",")
  sym "}"
  let plain := entries.toList.filterMap fun | .field k v => some (k, v) | _ => none
  if plain.length == entries.size then return .objE plain
  return .objXE entries.toList

partial def parseObjEntry : Parser ObjEntry :=
  (attempt do sym "..."; let e ← parseAdd; return .spread e)
  <|> (attempt do
    sym "["
    let k ← parseExpr
    sym "]"
    sym ":"
    let v ← parseExpr
    return .computed k v)
  <|> (attempt do
    -- a quoted key, or any identifier (keywords are fine as keys)
    let k ← stringLitRaw <|> (do let k ← identCore; whitespace; pure k)
    sym ":"
    let v ← parseExpr
    return .field k v)
  <|> (attempt do
    -- shorthand `{x}` = `{x: x}`
    let n ← ident
    return .field n (.var n))

/-- A double-quoted string literal's text. -/
partial def stringLitRaw : Parser String := do
  match ← stringLit with
  | .str s => return s
  | _ => fail "string"

partial def sepBy (p : Parser α) (sep : Parser Unit) : Parser (Array α) := do
  match ← (optional p) with
  | none   => return #[]
  | some a => sepByLoop p sep #[a]

partial def sepByLoop (p : Parser α) (sep : Parser Unit) (acc : Array α)
    : Parser (Array α) := do
  match ← optional (attempt (do sep; p)) with
  | some b => sepByLoop p sep (acc.push b)
  | none   => return acc

end

/-! ## Top-level defs and programs -/

/-- A type, as written: names applied to arguments and arrows —
    `Float`, `Array Foe`, `Float → Float → Float`, `(Float → Bool)`.
    Kept as text; `LeanJs.Typed` hands it to Lean. A name at column 0
    starts the next top-level form, so it is never part of a type. -/
partial def parseType : Parser String := do
  let atom : Parser String :=
    (attempt do sym "("; let t ← parseType; sym ")"; return s!"({t})") <|> ident
  let head ← atom
  let args ← many (attempt do
    if ← atLineStart then fail "type: next form"
    atom)
  let app := String.intercalate " " (head :: args.toList)
  let rest ← optional (attempt do (sym "→" <|> sym "->"); parseType)
  return match rest with
    | some r => s!"{app} → {r}"
    | none => app

/-- `: Type` after a name, unless the colon starts `:=`. -/
partial def parseTypeAnn : Parser (Option String) :=
  (attempt do
    sym ":"
    match ← peek? with
    | some '=' => fail "that was :="
    | _ => return some (← parseType)) <|> pure none

/-- A formal parameter `name` or `name : Type` (type optional). -/
partial def parseParam : Parser Param := do
  let name ← ident
  let type? ← parseTypeAnn
  return { name, type? }

/-- A `def` parameter: `name`, `name : Type`, or a destructuring pattern
    (a hidden `__pN` parameter unpacked at the top of the body). -/
partial def parseDefParam : Parser (Param × Option BindPat) :=
  (do let p ← parseParam; return (p, none))
  <|> (do
    let (n, p?) ← parsePatParam
    return ({ name := n }, p?))

/-- Unpack the pattern parameters at the start of a `def` body. -/
def wrapDefParams (ps : List (Param × Option BindPat)) (body : Expr) : Expr :=
  wrapParams (ps.map fun (p, b) => (p.name, b)) body

partial def parseDef : Parser TopDef := do
  keyword "def"
  let name ← ident
  /- We need to tell `def f` apart from `def f()`:
     * `def f := body`   — a value binding (no parens at all)
     * `def f() := body` — a 0-arity function
     * `def f(a) := body` — a 1-arity function
     Lowering happens here: the 0-arity-function case wraps the body
     in an explicit `fun () =>` so Codegen treats it as a callable. -/
  let parens ← optional (do
    sym "("
    let ps ← sepBy parseDefParam (sym ",")
    sym ")"
    return ps.toList)
  -- Optional return-type annotation: `def f(...) : Int := …`
  -- `attempt` so that bare `:=` (no return type) doesn't consume the colon.
  let retType? ← parseTypeAnn
  sym ":="
  let body ← parseExpr
  match parens with
  | some [] => return .defE name [] retType? (.fnE [] body)
  | some ps => return .defE name (ps.map (·.1)) retType? (wrapDefParams ps body)
  | none    => return .defE name [] retType? body

partial def parseAsyncDef : Parser TopDef := attempt do
  keyword "async"
  keyword "def"
  let name ← ident
  let params ← (do
    sym "("
    let ps ← sepBy parseDefParam (sym ",")
    sym ")"
    return ps.toList) <|> pure []
  sym ":="
  -- Async bodies use the statement grammar directly (no `do` wrapper):
  -- a sync `do` IIFE would break `await`. This gives async functions
  -- `let` / `let mut` / `for` / `while` / reassignment natively, and
  -- `compileAsyncDefE` lowers the same chain into an async arrow.
  let body ← parseStmtSeq
  return .asyncDefE name (params.map (·.1)) (wrapDefParams params body)

partial def parseExtern : Parser TopDef := attempt do
  keyword "extern"
  keyword "js"
  -- A string literal carrying the raw JS expression.
  let _ ← pchar '"'
  let raw ← manyChars (satisfy (· != '"'))
  let _ ← pchar '"'
  whitespace
  let name ← ident
  return .externE name raw

partial def parseCtorDecl : Parser CtorDecl := attempt do
  sym "|"
  let name ← ident
  let args ← (do
    sym "("
    let xs ← sepBy parseParam (sym ",")
    sym ")"
    return xs.toList) <|> pure []
  return { name, arity := args.length, fields := args }

partial def parseInductive : Parser TopDef := attempt do
  keyword "inductive"
  let name ← ident
  keyword "where"
  let ctors ← many1 parseCtorDecl
  return .indE name ctors.toList

partial def parseClass : Parser TopDef := attempt do
  keyword "class"
  let name ← ident
  keyword "where"
  let methods ← many1 ident
  return .classE name methods.toList

partial def parseInstanceMethod : Parser (String × Expr) := attempt do
  let m ← ident
  sym ":="
  let body ← parseExpr
  return (m, body)

partial def parseInstance : Parser TopDef := attempt do
  keyword "instance"
  let cls ← ident
  let ty  ← ident
  keyword "where"
  let head ← parseInstanceMethod
  let rest ← many (attempt (do sym ","; parseInstanceMethod))
  return .instE cls ty (head :: rest.toList)

/-- `import * as Foo from "src"` — namespace import. -/
partial def parseImportStar : Parser TopDef := attempt do
  keyword "import"
  sym "*"
  keyword "as"
  let alias ← ident
  keyword "from"
  let _ ← pchar '"'
  let src ← manyChars (satisfy (· != '"'))
  let _ ← pchar '"'
  whitespace
  return .importE [{ name := "*", namespaceAs := some alias }] src

/-- `import { a, b as c } from "src"` — named imports. -/
partial def parseImportNamed : Parser TopDef := attempt do
  keyword "import"
  sym "{"
  let one : Parser ImportBinding := attempt do
    let n ← ident
    let alias ← (attempt do keyword "as"; let a ← ident; return some a) <|> pure none
    return { name := n, namespaceAs := alias }
  let binds ← sepBy one (sym ",")
  sym "}"
  keyword "from"
  let _ ← pchar '"'
  let src ← manyChars (satisfy (· != '"'))
  let _ ← pchar '"'
  whitespace
  return .importE binds.toList src

partial def parseImportTop : Parser TopDef :=
  parseImportStar <|> parseImportNamed

/-- `include "path.leanjs"` — splice another LeanJs file's top defs
    into this program at the include site. Resolved by
    `LeanJs.Includes.resolve` before Check / Codegen / Eval run. -/
partial def parseIncludeTop : Parser TopDef := attempt do
  keyword "include"
  let _ ← pchar '"'
  let src ← manyChars (satisfy (· != '"'))
  let _ ← pchar '"'
  whitespace
  return .includeE src

/-- `record Name where f1 : T1, f2 : T2, …` — declares a record shape.
    Types are advisory (LeanJs doesn't elaborate them) but field names
    are kept and `Check` verifies every `Name {…}` construction. -/
partial def parseRecord : Parser TopDef := attempt do
  keyword "record"
  let name ← ident
  keyword "where"
  let parseField : Parser (String × String) := attempt do
    let fname ← ident
    sym ":"
    let ftype ← parseType
    return (fname, ftype)
  let fields ← sepBy parseField (sym ",")
  return .recordE name fields.toList

/-- A trailing top-level expression statement — handy for boot calls
    like `tick()` that need to run at module load. We *don't* allow
    bare expressions that would shadow a `def` keyword (parseTopDef
    tries everything else first). -/
partial def parseExprTop : Parser TopDef := attempt do
  let e ← parseExpr
  return .exprE e

partial def parseTopDef : Parser TopDef :=
  parseIncludeTop <|> parseImportTop <|> parseRecord <|> parseInductive
   <|> parseExtern <|> parseAsyncDef <|> parseClass <|> parseInstance
   <|> parseDef <|> parseExprTop

partial def parseProgram : Parser Program := do
  whitespace
  let defs ← many parseTopDef
  eof
  return defs

/-! ## Public entry -/

def parseExpressionString (src : String) : Except String Expr :=
  runParser (whitespace *> parseExpr <* eof) src

def parseProgramString (src : String) : Except String Program :=
  runParser parseProgram src

end LeanJs.Parser
