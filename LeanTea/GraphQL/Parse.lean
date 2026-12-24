module

public import LeanTea.GraphQL.Ast

public section

/-! # Parsing GraphQL documents

A lexer (§2.1) and a recursive-descent parser for executable documents.
Errors name the line and column, as GraphQL clients show them. -/

namespace LeanTea.GraphQL

inductive Tok where
  | punct (c : String)
  | name (s : String)
  | num (text : String)
  | str (s : String)
  deriving Inhabited, BEq, Repr

structure Lexed where
  tok : Tok
  line : Nat
  col : Nat
  deriving Inhabited

private def isNameStart (c : Char) : Bool := c.isAlpha || c == '_'
private def isNameChar (c : Char) : Bool := c.isAlphanum || c == '_'

private def hexVal (c : Char) : Option Nat :=
  if '0' ≤ c && c ≤ '9' then some (c.toNat - '0'.toNat)
  else if 'a' ≤ c && c ≤ 'f' then some (c.toNat - 'a'.toNat + 10)
  else if 'A' ≤ c && c ≤ 'F' then some (c.toNat - 'A'.toNat + 10)
  else none

/-- Block string value (§2.9.4): drop the common indentation and the blank
    first and last lines. -/
private def blockValue (raw : String) : String :=
  let lines := raw.splitOn "\n" |>.map (fun l => if l.endsWith "\r" then String.ofList l.toList.dropLast else l)
  let indentOf (l : String) : Option Nat :=
    let n := (l.toList.takeWhile (fun c => c == ' ' || c == '\t')).length
    if n == l.length then none else some n
  let common := (lines.drop 1).filterMap indentOf |>.foldl (fun acc n => some (match acc with | some a => min a n | none => n)) none
  let lines := match lines, common with
    | l :: ls, some c => l :: ls.map (fun (s : String) => String.ofList (s.toList.drop c))
    | ls, _ => ls
  let blank (l : String) := l.toList.all (fun c => c == ' ' || c == '\t')
  let lines := (lines.dropWhile blank).reverse.dropWhile blank |>.reverse
  "\n".intercalate lines

/-- Split a document into tokens. Commas, whitespace and comments are
    ignored (§2.1.7). -/
partial def lex (src : String) : Except String (Array Lexed) :=
  go src.toList 1 1 #[]
where
  err (line col : Nat) (msg : String) : Except String (Array Lexed) :=
    .error s!"Syntax Error {line}:{col}: {msg}"
  go : List Char → Nat → Nat → Array Lexed → Except String (Array Lexed)
    | [], _, _, acc => .ok acc
    | '\n' :: cs, l, _, acc => go cs (l + 1) 1 acc
    | '\r' :: cs, l, c, acc => go cs l c acc
    | c :: cs, l, col, acc =>
      if c == ' ' || c == '\t' || c == ',' || c == '﻿' then go cs l (col + 1) acc
      else if c == '#' then go (cs.dropWhile (· != '\n')) l col acc
      else if c == '.' then
        match cs with
        | '.' :: '.' :: rest => go rest l (col + 3) (acc.push ⟨.punct "...", l, col⟩)
        | _ => err l col "unexpected ."
      else if "!$&()::=@[]{}|".contains c then
        go cs l (col + 1) (acc.push ⟨.punct c.toString, l, col⟩)
      else if isNameStart c then
        let rest := cs.takeWhile isNameChar
        let s := String.ofList (c :: rest)
        go (cs.drop rest.length) l (col + s.length) (acc.push ⟨.name s, l, col⟩)
      else if c.isDigit || c == '-' then
        let body := cs.takeWhile (fun d => d.isDigit || d == '.' || d == 'e' || d == 'E' || d == '+' || d == '-')
        let text := String.ofList (c :: body)
        match Lean.Json.parse text with
        | .ok (.num _) => go (cs.drop body.length) l (col + text.length) (acc.push ⟨.num text, l, col⟩)
        | _ => err l col s!"invalid number {text}"
      else if c == '"' then
        match cs with
        | '"' :: '"' :: rest => block rest l (col + 3) [] l col acc
        | _ => str cs l (col + 1) [] l col acc
      else err l col s!"unexpected character {repr c}"
  str : List Char → Nat → Nat → List Char → Nat → Nat → Array Lexed → Except String (Array Lexed)
    | [], _, _, _, l0, c0, _ => err l0 c0 "unterminated string"
    | '\n' :: _, _, _, _, l0, c0, _ => err l0 c0 "unterminated string"
    | '"' :: cs, l, c, buf, l0, c0, acc =>
      go cs l (c + 1) (acc.push ⟨.str (String.ofList buf.reverse), l0, c0⟩)
    | '\\' :: e :: cs, l, c, buf, l0, c0, acc =>
      let simple (ch : Char) := str cs l (c + 2) (ch :: buf) l0 c0 acc
      match e with
      | '"' => simple '"' | '\\' => simple '\\' | '/' => simple '/'
      | 'b' => simple '\x08' | 'f' => simple '\x0c' | 'n' => simple '\n'
      | 'r' => simple '\r' | 't' => simple '\t'
      | 'u' =>
        let hex := cs.take 4
        match hex.mapM hexVal with
        | some [a, b, d, f] =>
          let n := ((a * 16 + b) * 16 + d) * 16 + f
          let rest := cs.drop 4
          if n < 0xD800 || n > 0xDFFF then
            str rest l (c + 6) (Char.ofNat n :: buf) l0 c0 acc
          else
            -- a character past U+FFFF is written as a surrogate pair
            match rest with
            | '\\' :: 'u' :: more =>
              match (more.take 4).mapM hexVal with
              | some [a, b, d, f] =>
                let m := ((a * 16 + b) * 16 + d) * 16 + f
                if n < 0xDC00 && 0xDC00 ≤ m && m ≤ 0xDFFF then
                  str (more.drop 4) l (c + 12)
                    (Char.ofNat (0x10000 + (n - 0xD800) * 1024 + (m - 0xDC00)) :: buf) l0 c0 acc
                else err l c "bad \\u surrogate pair"
              | _ => err l c "bad \\u escape"
            | _ => err l c "bad \\u surrogate pair"
        | _ => err l c "bad \\u escape"
      | _ => err l c s!"bad escape \\{e}"
    | ch :: cs, l, c, buf, l0, c0, acc => str cs l (c + 1) (ch :: buf) l0 c0 acc
  block : List Char → Nat → Nat → List Char → Nat → Nat → Array Lexed → Except String (Array Lexed)
    | [], _, _, _, l0, c0, _ => err l0 c0 "unterminated block string"
    | '"' :: '"' :: '"' :: cs, l, c, buf, l0, c0, acc =>
      go cs l (c + 3) (acc.push ⟨.str (blockValue (String.ofList buf.reverse)), l0, c0⟩)
    | '\\' :: '"' :: '"' :: '"' :: cs, l, c, buf, l0, c0, acc =>
      block cs l (c + 4) ('"' :: '"' :: '"' :: buf) l0 c0 acc
    | '\n' :: cs, l, _, buf, l0, c0, acc => block cs (l + 1) 1 ('\n' :: buf) l0 c0 acc
    | ch :: cs, l, c, buf, l0, c0, acc => block cs l (c + 1) (ch :: buf) l0 c0 acc

/-! ## Parser -/

abbrev P := StateT Nat (ReaderT (Array Lexed) (Except String))

namespace P

def peek : P (Option Lexed) := do return (← read)[← get]?

def fail (msg : String) : P α := do
  match ← peek with
  | some t => throw s!"Syntax Error {t.line}:{t.col}: {msg}"
  | none => throw s!"Syntax Error: {msg} at end of document"

def next : P Tok := do
  match ← peek with
  | some t => modify (· + 1); return t.tok
  | none => fail "unexpected end of document"

def isPunct (c : String) : P Bool := do
  return (← peek).any (·.tok == .punct c)

def punct (c : String) : P Unit := do
  if ← isPunct c then modify (· + 1) else fail s!"expected {c}"

/-- Take `c` if it comes next. -/
def opt (c : String) : P Bool := do
  if ← isPunct c then modify (· + 1); return true else return false

def name : P String := do
  match ← peek with
  | some ⟨.name s, _, _⟩ => modify (· + 1); return s
  | _ => fail "expected a name"

def isName (s : String) : P Bool := do
  return (← peek).any (·.tok == .name s)

/-- `open items close`, with at least one item. A loop, not a recursion:
    the number of items is the client's to choose. -/
def many1 (close : String) (item : P α) : P (List α) := do
  let mut out := #[← item]
  repeat
    if ← opt close then break
    out := out.push (← item)
  return out.toList

/-- `open items close`, possibly empty. -/
def many (close : String) (item : P α) : P (List α) := do
  if ← opt close then return [] else many1 close item

partial def value (const : Bool) : P Value := do
  match ← next with
  | .punct "$" =>
    if const then fail "variable in a constant value" else return .var (← name)
  | .num t => match Lean.Json.parse t with
    | .ok (.num n) => return if t.any fun (c : Char) => c == '.' || c == 'e' || c == 'E' then .float n else .int n.mantissa
    | _ => fail s!"invalid number {t}"
  | .str s => return .str s
  | .name "true" => return .bool true
  | .name "false" => return .bool false
  | .name "null" => return .null
  | .name n => return .enum n
  | .punct "[" => return .list (← many "]" (value const))
  | .punct "{" => return .obj (← many "}" (do let n ← name; punct ":"; return (n, ← value const)))
  | _ => modify (· - 1); fail "expected a value"

def arguments (const : Bool) : P (List (String × Value)) := do
  if ← opt "(" then
    many1 ")" (do let n ← name; punct ":"; return (n, ← value const))
  else return []

def directives (const : Bool) : P (List Directive) := do
  let mut out := #[]
  repeat
    unless ← opt "@" do break
    out := out.push { name := ← name, args := ← arguments const }
  return out.toList

/-- A type reference: `[Int!]!`. -/
partial def typeRef : P TypeRef := do
  let base ← if ← opt "[" then do
      let t ← typeRef; punct "]"; pure (.list t)
    else .named <$> name
  return if ← opt "!" then .nonNull base else base

mutual
partial def selectionSet : P (List Selection) := do
  punct "{"; many1 "}" selection

partial def selection : P Selection := do
  if ← opt "..." then
    if ← isName "on" then
      modify (· + 1)
      let t ← name
      return .inline (some t) (← directives false) (← selectionSet)
    else if ← isPunct "{" then
      return .inline none [] (← selectionSet)
    else if ← isPunct "@" then
      let ds ← directives false
      return .inline none ds (← selectionSet)
    else
      let n ← name
      return .spread n (← directives false)
  else
    let first ← name
    let (alias, n) ← if ← opt ":" then do pure (some first, ← name) else pure (none, first)
    let args ← arguments false
    let ds ← directives false
    let sel ← if ← isPunct "{" then selectionSet else pure []
    return .field alias n args ds sel
end

def varDefs : P (List VarDef) := do
  if ← opt "(" then
    many1 ")" do
      punct "$"
      let n ← name
      punct ":"
      let t ← typeRef
      let d ← if ← opt "=" then some <$> value true else pure none
      return { name := n, type := t, default := d, directives := ← directives true }
  else return []

inductive Def where
  | op (o : Operation)
  | frag (f : Fragment)

def definition : P Def := do
  if ← isPunct "{" then
    return .op { kind := .query, sel := ← selectionSet }
  match ← next with
  | .name "fragment" =>
    let n ← name
    if n == "on" then fail "a fragment cannot be named on"
    unless ← isName "on" do fail "expected on"
    modify (· + 1)
    let t ← name
    return .frag { name := n, typeCond := t, directives := ← directives false, sel := ← selectionSet }
  | .name k =>
    let kind ← match k with
      | "query" => pure OpKind.query
      | "mutation" => pure .mutation
      | "subscription" => pure .subscription
      | _ => modify (· - 1); fail s!"unexpected {k}"
    let n ← if (← peek).any (fun t => match t.tok with | .name _ => true | _ => false) then some <$> name else pure none
    let vs ← varDefs
    return .op { kind, name := n, vars := vs, directives := ← directives false, sel := ← selectionSet }
  | _ => modify (· - 1); fail "expected an operation or a fragment"

partial def document : P Document := do
  let mut ops := #[]
  let mut frags := #[]
  repeat
    if (← peek).isNone then break
    match ← definition with
    | .op o => ops := ops.push o
    | .frag f => frags := frags.push f
  if ops.isEmpty then fail "no operation"
  return { ops := ops.toList, frags := frags.toList }

end P

/-- How deep brackets may nest. The parser and the executor recurse once
    per level, so without a limit one request could use up the stack. -/
def maxDepth : Nat := 100

private def checkDepth (toks : Array Lexed) : Except String Unit := do
  let mut depth := 0
  for t in toks do
    match t.tok with
    | .punct "(" | .punct "[" | .punct "{" =>
      depth := depth + 1
      if depth > maxDepth then
        throw s!"Syntax Error {t.line}:{t.col}: nested deeper than {maxDepth} levels"
    | .punct ")" | .punct "]" | .punct "}" => depth := depth - 1
    | _ => pure ()

/-- Parse an executable document. -/
def parse (src : String) : Except String Document := do
  let toks ← lex src
  checkDepth toks
  let (d, _) ← (P.document.run 0).run toks
  return d

end LeanTea.GraphQL
