module

public import Std.Data.HashMap
public import Std.Data.HashSet

public section

/-! # Sheet.Formula — the cell language.

A cell holds either a literal or a formula. A literal is a number
(`42`, `-1.5`, `12%`, `1e3`), `TRUE` / `FALSE`, or text; a leading `'`
forces text. A formula starts with `=` and is an expression over
numbers, text in double quotes, cell references (`A1`, `$B$2`), ranges
(`A1:C3`, only as function arguments), the operators
`+ - * / ^ & = <> < > <= >=` and a suffixed `%`, and calls of the
functions in `catalogue`.

Numbers are `Float`s. Errors are values (`#DIV/0!`, `#VALUE!`,
`#NAME?`, `#REF!`, `#NUM!`, `#CYCLE!`, `#ERROR!` for a formula that does
not parse) and spread through whatever uses them, except where a
function such as `IFERROR` or `IF` takes them apart.

`evalAll` evaluates every non-empty cell once, memoised, so a sheet is
linear in its cells and references; a cell met again while it is being
evaluated is part of a cycle and becomes `#CYCLE!`. -/

namespace Sheet.Formula

/-! ## The grid -/

def cols : Nat := 26
def rows : Nat := 50

/-- A cell position, 0-based. -/
structure Pos where
  col : Nat
  row : Nat
  deriving BEq, Inhabited, Repr

def colName (c : Nat) : String := (Char.ofNat ('A'.toNat + c)).toString

def Pos.toRef (p : Pos) : String := s!"{colName p.col}{p.row + 1}"

/-- `A1`, `$a$12` → a position inside the grid. -/
def parseRef (s : String) : Option Pos :=
  let cs := (s.toList.filter (· != '$')).map Char.toUpper
  match cs with
  | c :: ds =>
    if c < 'A' || c > 'Z' || ds.isEmpty || !ds.all Char.isDigit then none else
    let n := (String.ofList ds).toNat!
    let col := c.toNat - 'A'.toNat
    if n == 0 || n > rows || col >= cols then none else some ⟨col, n - 1⟩
  | [] => none

/-- Every position of the rectangle spanned by `a` and `b`, row by row. -/
def rangePositions (a b : Pos) : List Pos :=
  let c0 := min a.col b.col
  let c1 := max a.col b.col
  let r0 := min a.row b.row
  let r1 := max a.row b.row
  (List.range (r1 - r0 + 1)).flatMap fun dr =>
    (List.range (c1 - c0 + 1)).map fun dc => ⟨c0 + dc, r0 + dr⟩

/-! ## Values -/

inductive Value where
  | empty
  | num  (x : Float)
  | text (s : String)
  | bool (b : Bool)
  | err  (code : String)
  deriving Inhabited, Repr

def Value.isErr : Value → Bool
  | .err _ => true
  | _      => false

/-- Digits of a natural number, padded on the left to `width`. -/
private def padDigits (n width : Nat) : String :=
  let s := toString n
  String.ofList (List.replicate (width - s.length) '0') ++ s

/-- Up to ten significant digits, no trailing zeros, no exponent between
    1e-9 and 1e15: `2.5`, `0.333333333`, `1234567`, `1.5E+20`. -/
def fmtNum (x : Float) : String :=
  if x.isNaN || x.isInf then "#NUM!" else
  if x == 0 then "0" else
  let sign := if x < 0 then "-" else ""
  let a := x.abs
  let e : Int := a.log10.floor.toInt64.toInt
  if a >= 1e15 || a < 1e-9 then
    let m := a / Float.pow 10 (Float.ofInt e)
    let mInt := (m * 1e5).round.toUInt64.toNat
    let (mInt, e) := if mInt >= 1000000 then (mInt / 10, e + 1) else (mInt, e)
    let whole := mInt / 100000
    let frac := (padDigits (mInt % 100000) 5).toList.reverse.dropWhile (· == '0') |>.reverse
    let fracS := if frac.isEmpty then "" else "." ++ String.ofList frac
    let eS := if e < 0 then s!"E-{padDigits e.natAbs 2}" else s!"E+{padDigits e.toNat 2}"
    s!"{sign}{whole}{fracS}{eS}"
  else
    let decimals : Nat := (9 - e).toNat
    let scaled := (a * Float.pow 10 decimals.toFloat).round.toUInt64.toNat
    let p := 10 ^ decimals
    let whole := scaled / p
    let frac := if decimals == 0 then [] else
      (padDigits (scaled % p) decimals).toList.reverse.dropWhile (· == '0') |>.reverse
    let fracS := if frac.isEmpty then "" else "." ++ String.ofList frac
    if whole == 0 && frac.isEmpty then "0" else s!"{sign}{whole}{fracS}"

def Value.toText : Value → String
  | .empty  => ""
  | .num x  => fmtNum x
  | .text s => s
  | .bool b => if b then "TRUE" else "FALSE"
  | .err c  => c

/-! ## Numbers in text -/

/-- `12`, `-3.5`, `.5`, `1e3`, `2.5E-2`, `12%` (= 0.12). Nothing else. -/
def parseNumber (s : String) : Option Float :=
  let s := s.trimAscii.toString
  let (neg, s) :=
    if s.startsWith "-" then (true, (s.drop 1).toString)
    else if s.startsWith "+" then (false, (s.drop 1).toString)
    else (false, s)
  let (pct, s) := if s.endsWith "%" then (true, (s.dropEnd 1).toString) else (false, s)
  let (mant, expPart) := match s.splitOn "e", s.splitOn "E" with
    | [m, x], _ => (m, some x)
    | _, [m, x] => (m, some x)
    | _, _      => (s, none)
  let (intS, fracS) := match mant.splitOn "." with
    | [i]    => (i, "")
    | [i, f] => (i, f)
    | _      => ("x", "")
  if (intS.isEmpty && fracS.isEmpty) || !intS.all Char.isDigit || !fracS.all Char.isDigit then none
  else
    let exp : Option Int := match expPart with
      | none => some 0
      | some x =>
        let (en, xd) :=
          if x.startsWith "-" then (true, (x.drop 1).toString)
          else if x.startsWith "+" then (false, (x.drop 1).toString)
          else (false, x)
        if xd.isEmpty || !xd.all Char.isDigit then none
        else some (if en then -(xd.toNat! : Int) else xd.toNat!)
    match exp with
    | none => none
    | some ex =>
      let m := (intS ++ fracS).toNat!
      let e10 : Int := ex - fracS.length - (if pct then 2 else 0)
      let v := if e10 < 0 then Float.ofScientific m true e10.natAbs
               else Float.ofScientific m false e10.toNat
      some (if neg then -v else v)

/-! ## Expressions -/

inductive Expr where
  | num   (x : Float)
  | str   (s : String)
  | bool  (b : Bool)
  | ref   (p : Pos)
  | range (a b : Pos)
  | neg   (e : Expr)
  | pct   (e : Expr)
  | bin   (op : String) (a b : Expr)
  | call  (name : String) (args : List Expr)
  | bad   (code : String)
  deriving Inhabited, Repr

inductive Tok where
  | num   (x : Float)
  | str   (s : String)
  | word  (s : String)
  | op    (s : String)
  | lp | rp | comma | colon
  deriving Inhabited, Repr, BEq

private def isWordChar (c : Char) : Bool := c.isAlphanum || c == '$' || c == '_' || c == '.'

private def twoCharOps : List String := ["<=", ">=", "<>"]
private def oneCharOps : List Char := ['+', '-', '*', '/', '^', '&', '=', '<', '>', '%']

partial def lex (src : String) : Except String (Array Tok) :=
  let rec go (cs : List Char) (acc : Array Tok) : Except String (Array Tok) :=
    match cs with
    | [] => .ok acc
    | c :: rest =>
      if c.isWhitespace then go rest acc
      else if c == '(' then go rest (acc.push .lp)
      else if c == ')' then go rest (acc.push .rp)
      else if c == ',' || c == ';' then go rest (acc.push .comma)
      else if c == ':' then go rest (acc.push .colon)
      else if c == '"' then
        /- `""` inside a string is one quote. -/
        let rec str (cs : List Char) (out : String) : Except String (String × List Char) :=
          match cs with
          | [] => .error "unterminated string"
          | '"' :: '"' :: r => str r (out.push '"')
          | '"' :: r => .ok (out, r)
          | d :: r => str r (out.push d)
        match str rest "" with
        | .ok (s, r) => go r (acc.push (.str s))
        | .error e => .error e
      else if c.isDigit || (c == '.' && (rest.head?.map Char.isDigit).getD false) then
        let body := (c :: rest).takeWhile (fun d => d.isDigit || d == '.')
        let after := (c :: rest).drop body.length
        /- An exponent: `e`/`E`, an optional sign, digits. -/
        let (expS, after) := match after with
          | e :: s :: d :: r =>
            if (e == 'e' || e == 'E') && (s == '+' || s == '-') && d.isDigit then
              let ds := (d :: r).takeWhile Char.isDigit
              (String.ofList (e :: s :: ds), (d :: r).drop ds.length)
            else if (e == 'e' || e == 'E') && s.isDigit then
              let ds := (s :: d :: r).takeWhile Char.isDigit
              (String.ofList (e :: ds), (s :: d :: r).drop ds.length)
            else ("", after)
          | e :: s :: [] =>
            if (e == 'e' || e == 'E') && s.isDigit then (String.ofList [e, s], []) else ("", after)
          | _ => ("", after)
        match parseNumber (String.ofList body ++ expS) with
        | some x => go after (acc.push (.num x))
        | none => .error "bad number"
      else if c.isAlpha || c == '$' || c == '_' then
        let w := (c :: rest).takeWhile isWordChar
        go ((c :: rest).drop w.length) (acc.push (.word (String.ofList w)))
      else
        match rest with
        | d :: r =>
          let two := String.ofList [c, d]
          if twoCharOps.contains two then go r (acc.push (.op two))
          else if oneCharOps.contains c then go rest (acc.push (.op c.toString))
          else .error s!"unexpected '{c}'"
        | [] =>
          if oneCharOps.contains c then go rest (acc.push (.op c.toString))
          else .error s!"unexpected '{c}'"
  go src.toList #[]

/-- Recursive descent over the token array; the state is the index of
    the next token. -/
abbrev P := StateT Nat (Except String)

namespace Parse

def peek (ts : Array Tok) : P (Option Tok) := do return ts[← get]?
def advance : P Unit := modify (· + 1)

def expect (ts : Array Tok) (t : Tok) (what : String) : P Unit := do
  if (← peek ts) == some t then advance else throw s!"expected {what}"

def binLevel (ops : List String) (next : P Expr) (ts : Array Tok) : P Expr := do
  let mut lhs ← next
  repeat
    match ← peek ts with
    | some (.op o) =>
      if ops.contains o then
        advance
        let rhs ← next
        lhs := .bin o lhs rhs
      else break
    | _ => break
  return lhs

mutual
  partial def expr (ts : Array Tok) : P Expr :=
    binLevel ["=", "<>", "<", ">", "<=", ">="] (concat ts) ts

  partial def concat (ts : Array Tok) : P Expr := binLevel ["&"] (additive ts) ts
  partial def additive (ts : Array Tok) : P Expr := binLevel ["+", "-"] (term ts) ts
  partial def term (ts : Array Tok) : P Expr := binLevel ["*", "/"] (power ts) ts
  partial def power (ts : Array Tok) : P Expr := binLevel ["^"] (unary ts) ts

  partial def unary (ts : Array Tok) : P Expr := do
    match ← peek ts with
    | some (.op "-") => advance; return .neg (← unary ts)
    | some (.op "+") => advance; unary ts
    | _ => suffixed ts

  partial def suffixed (ts : Array Tok) : P Expr := do
    let mut e ← primary ts
    repeat
      if (← peek ts) == some (.op "%") then advance; e := .pct e else break
    return e

  partial def args (ts : Array Tok) : P (List Expr) := do
    if (← peek ts) == some .rp then advance; return []
    let mut out := #[← expr ts]
    repeat
      match ← peek ts with
      | some .comma => advance; out := out.push (← expr ts)
      | some .rp    => advance; break
      | _           => throw "expected , or )"
    return out.toList

  partial def primary (ts : Array Tok) : P Expr := do
    match ← peek ts with
    | some (.num x) => advance; return .num x
    | some (.str s) => advance; return .str s
    | some .lp =>
      advance
      let e ← expr ts
      expect ts .rp ")"
      return e
    | some (.word w) =>
      advance
      let up := w.toUpper
      if (← peek ts) == some .lp then
        advance
        return .call up (← args ts)
      match parseRef w with
      | some a =>
        if (← peek ts) == some .colon then
          advance
          match ← peek ts with
          | some (.word w2) =>
            advance
            match parseRef w2 with
            | some b => return .range a b
            | none => return .bad "#REF!"
          | _ => throw "expected a cell after :"
        else return .ref a
      | none =>
        if up == "TRUE" then return .bool true
        else if up == "FALSE" then return .bool false
        /- `A99` past the last row, `AA1`: a reference, but not to a cell here. -/
        else if (w.toList.filter (· != '$')).head?.map Char.isAlpha |>.getD false then
          let ds := w.toList.filter (· != '$') |>.dropWhile Char.isAlpha
          if !ds.isEmpty && ds.all Char.isDigit then return .bad "#REF!"
          else return .bad "#NAME?"
        else return .bad "#NAME?"
    | some t => throw s!"unexpected {repr t}"
    | none => throw "unexpected end"
end

end Parse

/-- Parse the text after `=`. -/
def parse (src : String) : Except String Expr := do
  let ts ← lex src
  if ts.isEmpty then throw "empty formula"
  let (e, i) ← (Parse.expr ts).run 0
  if i < ts.size then throw "unexpected input after the formula"
  return e

/-! ## Evaluation -/

/-- A function argument: one value, or the cells of a range. -/
inductive Arg where
  | one   (v : Value)
  | cells (vs : List Value)
  deriving Inhabited

def Arg.values : Arg → List Value
  | .one v    => [v]
  | .cells vs => vs

def toNum : Value → Except String Float
  | .empty  => .ok 0
  | .num x  => .ok x
  | .bool b => .ok (if b then 1 else 0)
  | .text s => match parseNumber s with
    | some x => .ok x
    | none   => .error "#VALUE!"
  | .err c  => .error c

def toBool : Value → Except String Bool
  | .empty  => .ok false
  | .bool b => .ok b
  | .num x  => .ok (x != 0)
  | .text s =>
    let u := s.toUpper
    if u == "TRUE" then .ok true else if u == "FALSE" then .ok false else .error "#VALUE!"
  | .err c  => .error c

def numResult (x : Float) : Value := if x.isNaN || x.isInf then .err "#NUM!" else .num x

/-- Keep the invariant that every number a cell or an expression yields
    is finite: an overflow or a NaN becomes `#NUM!`, an error value that
    `IFERROR`, references and comparisons see as one. -/
def finite : Value → Value
  | .num x => numResult x
  | v => v

/-- Order across types: numbers < text < booleans; text ignores case. -/
def compare (a b : Value) : Except String Ordering := do
  let rank : Value → Nat
    | .num _ => 0 | .text _ => 1 | .bool _ => 2 | _ => 0
  let fill : Value → Value → Value
    | .empty, .text _ => .text ""
    | .empty, .bool _ => .bool false
    | .empty, _       => .num 0
    | v, _            => v
  match a, b with
  | .err c, _ => throw c
  | _, .err c => throw c
  | _, _ =>
    let a' := fill a b
    let b' := fill b a
    match a', b' with
    | .num x, .num y => return (if x < y then .lt else if x > y then .gt else .eq)
    | .text x, .text y => return Ord.compare x.toLower y.toLower
    | .bool x, .bool y => return Ord.compare x y
    | _, _ => return Ord.compare (rank a') (rank b')

def binop (op : String) (a b : Value) : Value :=
  let arith (f : Float → Float → Value) : Value :=
    match toNum a, toNum b with
    | .ok x, .ok y => f x y
    | .error c, _ => .err c
    | _, .error c => .err c
  let cmp (ok : Ordering → Bool) : Value :=
    match compare a b with
    | .ok o => .bool (ok o)
    | .error c => .err c
  match op with
  | "+" => arith fun x y => numResult (x + y)
  | "-" => arith fun x y => numResult (x - y)
  | "*" => arith fun x y => numResult (x * y)
  | "/" => arith fun x y => if y == 0 then .err "#DIV/0!" else numResult (x / y)
  | "^" => arith fun x y => numResult (Float.pow x y)
  | "&" =>
    match a, b with
    | .err c, _ => .err c
    | _, .err c => .err c
    | _, _ => .text (a.toText ++ b.toText)
  | "="  => cmp (· == .eq)
  | "<>" => cmp (· != .eq)
  | "<"  => cmp (· == .lt)
  | ">"  => cmp (· == .gt)
  | "<=" => cmp (· != .gt)
  | ">=" => cmp (· != .lt)
  | _ => .err "#ERROR!"

/-- Numbers for `SUM` and friends: from a range only number cells count
    (text and blanks are skipped); a value given directly is converted. -/
def numbersOf (args : List Arg) : Except String (List Float) := do
  let mut out := #[]
  for a in args do
    match a with
    | .cells vs =>
      for v in vs do
        match v with
        | .num x => out := out.push x
        | .err c => throw c
        | _ => pure ()
    | .one v => out := out.push (← toNum v)
  return out.toList

/-- 10^k for an integer `k`, as a `Float`. -/
def pow10 (k : Int) : Float := Float.pow 10 (Float.ofInt k)

/-- Round `x` to `n` decimals (`n` may be negative): half away from zero,
    or away from / toward zero for `mode` `"up"` / `"down"`.

    `x = m · 10^e` with `1 ≤ m < 10`, so the result keeps `k = e + 1 + n`
    significant digits. More than a double holds (17) leaves `x` as it
    is, so `ROUND(1e308, 1)` does not overflow and `ROUND(1, 400)` is 1;
    fewer than none rounds to 0 (or away from it, for `"up"`). Otherwise
    `x · 10^n` is below 10^17 and is rounded directly, unless 10^n itself
    would leave the range of a double (`ROUND(1.5E-320, 321)`); then the
    mantissa is scaled by `10^(k-1)` instead. -/
def roundTo (x : Float) (n : Int) (mode : String := "half") : Float :=
  if x == 0 || x.isNaN || x.isInf then x else
  let a := x.abs
  let e : Int := a.log10.floor.toInt64.toInt
  let k := e + 1 + n
  let signed (r : Float) : Float := if x < 0 then -r else r
  if k > 17 then x
  else if k < -1 then signed (if mode == "up" then pow10 (-n) else 0)
  else
    let rnd (v : Float) : Float := match mode with
      | "up"   => v.ceil
      | "down" => v.floor
      | _      => (v + 0.5).floor
    if -300 ≤ n && n ≤ 300 then
      /- `a · 10^n` stays below 10^17 here, and 10^n is a normal double. -/
      let p := pow10 n
      signed (rnd (a * p) / p)
    else
      /- 10^n itself would overflow or underflow: scale the mantissa
         `a / 10^e` by 10^(k-1) (at most 10^16) instead, without forming
         10^e below the smallest normal double. -/
      let m := if e < -300 then a * 1e300 / pow10 (e + 300) else a / pow10 e
      let back := rnd (m * pow10 (k - 1)) / pow10 (k - 1)
      signed (if e < -300 then back * pow10 (e + 300) / 1e300 else back * pow10 e)

/-- A criterion of `SUMIF` / `COUNTIF`: `5`, `">=5"`, `"<>x"`, `"apple"`. -/
def meets (crit : Value) (v : Value) : Bool :=
  let (op, rhs) : String × Value := match crit with
    | .text s =>
      let ops := [">=", "<=", "<>", ">", "<", "="]
      match ops.find? (s.startsWith ·) with
      | some o =>
        let rest := (s.drop o.length).toString
        (o, match parseNumber rest with | some x => .num x | none => .text rest)
      | none => ("=", match parseNumber s with | some x => .num x | none => .text s)
    | c => ("=", c)
  match v, rhs with
  /- An empty cell equals the empty criterion `""` (or `"="`) and differs
     from everything else. -/
  | .empty, .text "" => op == "="
  | .empty, _ => op == "<>"
  | .text _, .num _ => op == "<>"
  | .num _, .text _ => op == "<>"
  | _, _ =>
    match compare v rhs with
    | .ok o =>
      match op with
      | ">=" => o != .lt | "<=" => o != .gt | "<>" => o != .eq
      | ">" => o == .gt | "<" => o == .lt | _ => o == .eq
    | .error _ => false

/-- One value out of an argument; a one-cell range counts. -/
def single : Arg → Value
  | .one v => v
  | .cells [v] => v
  | .cells _ => .err "#VALUE!"

def withNum (a : Arg) (f : Float → Value) : Value :=
  match toNum (single a) with
  | .ok x => f x
  | .error c => .err c

def withNum2 (a b : Arg) (f : Float → Float → Value) : Value :=
  match toNum (single a), toNum (single b) with
  | .ok x, .ok y => f x y
  | .error c, _ => .err c
  | _, .error c => .err c

def withText (a : Arg) (f : String → Value) : Value :=
  match single a with
  | .err c => .err c
  | v => f v.toText

def aggregate (args : List Arg) (f : List Float → Value) : Value :=
  match numbersOf args with
  | .ok xs => f xs
  | .error c => .err c

def sumF (xs : List Float) : Float := xs.foldl (· + ·) 0

/-- The pairs `(tested, taken)` of a `SUMIF`-style call. -/
def ifPairs (range : Arg) (other : Option Arg) : List (Value × Value) :=
  let tested := range.values
  let taken := match other with
    | some a => a.values
    | none => tested
  tested.zip taken

/-- The numbers taken where the criterion holds. An error taken on a row
    that matches is the result; text and blanks are skipped, and rows
    that do not match are not looked at. -/
def matchedNumbers (crit : Value) (pairs : List (Value × Value)) : Except String (List Float) := do
  let mut out := #[]
  for (t, v) in pairs do
    if meets crit t then
      match v with
      | .num x => out := out.push x
      | .err e => throw e
      | _ => pure ()
  return out.toList

def countBy (args : List Arg) (f : Arg → Nat) : Nat := args.foldl (fun n a => n + f a) 0

def median (xs : List Float) : Value :=
  if xs.isEmpty then .err "#NUM!" else
  let s := xs.toArray.qsort (· < ·)
  let n := s.size
  if n % 2 == 1 then .num s[n / 2]! else .num ((s[n / 2 - 1]! + s[n / 2]!) / 2)

/-- Every function a formula can call (except `IF` and `IFERROR`, which
    `eval` handles itself so the branch not taken is never evaluated). -/
def callFn (name : String) (args : List Arg) : Value :=
  match name, args with
  | "SUM", _ => aggregate args (numResult ∘ sumF)
  | "PRODUCT", _ => aggregate args fun xs => numResult (xs.foldl (· * ·) 1)
  | "AVERAGE", _ => aggregate args fun xs =>
      if xs.isEmpty then .err "#DIV/0!" else numResult (sumF xs / xs.length.toFloat)
  | "MIN", _ => aggregate args fun xs => match xs with
      | [] => .num 0 | x :: r => .num (r.foldl min x)
  | "MAX", _ => aggregate args fun xs => match xs with
      | [] => .num 0 | x :: r => .num (r.foldl max x)
  | "MEDIAN", _ => aggregate args median
  | "COUNT", _ => .num (countBy args fun
      | .cells vs => (vs.filter fun | .num _ => true | _ => false).length
      | .one v => if (toNum v).toOption.isSome then 1 else 0).toFloat
  | "COUNTA", _ => .num (countBy args fun a =>
      (a.values.filter fun | .empty => false | _ => true).length).toFloat
  | "COUNTBLANK", _ => .num (countBy args fun a =>
      (a.values.filter fun | .empty => true | .text "" => true | _ => false).length).toFloat
  | "ROUND", [x] => withNum x fun v => .num (roundTo v 0)
  | "ROUND", [x, n] => withNum2 x n fun v d => .num (roundTo v d.floor.toInt64.toInt)
  | "ROUNDUP", [x, n] => withNum2 x n fun v d => .num (roundTo v d.floor.toInt64.toInt "up")
  | "ROUNDDOWN", [x, n] => withNum2 x n fun v d => .num (roundTo v d.floor.toInt64.toInt "down")
  | "INT", [x] => withNum x fun v => .num v.floor
  | "ABS", [x] => withNum x fun v => .num v.abs
  | "SQRT", [x] => withNum x fun v => if v < 0 then .err "#NUM!" else .num v.sqrt
  | "POWER", [x, y] => withNum2 x y fun a b => numResult (Float.pow a b)
  | "MOD", [x, y] => withNum2 x y fun a b =>
      if b == 0 then .err "#DIV/0!" else numResult (a - b * (a / b).floor)
  | "PI", [] => .num 3.141592653589793
  | "AND", _ :: _ =>
    match args.flatMap Arg.values |>.mapM toBool with
    | .ok bs => .bool (bs.all id)
    | .error c => .err c
  | "OR", _ :: _ =>
    match args.flatMap Arg.values |>.mapM toBool with
    | .ok bs => .bool (bs.any id)
    | .error c => .err c
  | "NOT", [x] =>
    match toBool (single x) with
    | .ok b => .bool !b
    | .error c => .err c
  | "CONCAT", _ =>
    let vs := args.flatMap Arg.values
    match vs.find? Value.isErr with
    | some e => e
    | none => .text (String.join (vs.map Value.toText))
  | "LEN", [s] => withText s fun t => .num t.length.toFloat
  | "UPPER", [s] => withText s fun t => .text t.toUpper
  | "LOWER", [s] => withText s fun t => .text t.toLower
  | "TRIM", [s] => withText s fun t =>
      .text (" ".intercalate ((t.splitOn " ").filter (!·.isEmpty)))
  | "LEFT", [s] => withText s fun t => .text (t.take 1).toString
  | "LEFT", [s, n] => withText s fun t => withNum n fun k =>
      if k < 0 then .err "#VALUE!" else .text (t.take k.toUInt64.toNat).toString
  | "RIGHT", [s] => withText s fun t => .text (t.drop (t.length - 1)).toString
  | "RIGHT", [s, n] => withText s fun t => withNum n fun k =>
      if k < 0 then .err "#VALUE!" else .text (t.drop (t.length - k.toUInt64.toNat)).toString
  | "SUMIF", r :: c :: rest =>
    match matchedNumbers (single c) (ifPairs r rest.head?) with
    | .ok xs => numResult (sumF xs)
    | .error e => .err e
  | "AVERAGEIF", r :: c :: rest =>
    match matchedNumbers (single c) (ifPairs r rest.head?) with
    | .ok [] => .err "#DIV/0!"
    | .ok xs => numResult (sumF xs / xs.length.toFloat)
    | .error e => .err e
  | "COUNTIF", [r, c] => .num (r.values.filter (meets (single c))).length.toFloat
  | _, _ =>
    if ["SUM", "PRODUCT", "AVERAGE", "MIN", "MAX", "MEDIAN", "COUNT", "COUNTA",
        "COUNTBLANK", "ROUND", "ROUNDUP", "ROUNDDOWN", "INT", "ABS", "SQRT", "POWER",
        "MOD", "PI", "AND", "OR", "NOT", "CONCAT", "LEN", "UPPER", "LOWER", "TRIM",
        "LEFT", "RIGHT", "SUMIF", "AVERAGEIF", "COUNTIF"].contains name
    then .err "#VALUE!" else .err "#NAME?"

/-- The functions offered in the editor: name, how to call it, what it does. -/
def catalogue : List (String × String × String) := [
  ("SUM", "SUM(A1:A10, …)", "Adds the numbers"),
  ("AVERAGE", "AVERAGE(A1:A10, …)", "Mean of the numbers"),
  ("MIN", "MIN(A1:A10, …)", "Smallest number"),
  ("MAX", "MAX(A1:A10, …)", "Largest number"),
  ("COUNT", "COUNT(A1:A10, …)", "How many cells hold numbers"),
  ("COUNTA", "COUNTA(A1:A10, …)", "How many cells are not empty"),
  ("COUNTBLANK", "COUNTBLANK(A1:A10)", "How many cells are empty"),
  ("MEDIAN", "MEDIAN(A1:A10, …)", "Middle number"),
  ("PRODUCT", "PRODUCT(A1:A10, …)", "Multiplies the numbers"),
  ("IF", "IF(test, then, else)", "Chooses by a condition"),
  ("IFERROR", "IFERROR(value, fallback)", "Fallback when value is an error"),
  ("AND", "AND(test, …)", "TRUE when all are TRUE"),
  ("OR", "OR(test, …)", "TRUE when any is TRUE"),
  ("NOT", "NOT(test)", "Flips TRUE and FALSE"),
  ("SUMIF", "SUMIF(range, \">5\", sum_range)", "Adds where the criterion holds"),
  ("COUNTIF", "COUNTIF(range, \">5\")", "Counts where the criterion holds"),
  ("AVERAGEIF", "AVERAGEIF(range, \">5\", avg_range)", "Mean where the criterion holds"),
  ("ROUND", "ROUND(x, digits)", "Rounds half away from zero"),
  ("ROUNDUP", "ROUNDUP(x, digits)", "Rounds away from zero"),
  ("ROUNDDOWN", "ROUNDDOWN(x, digits)", "Rounds toward zero"),
  ("INT", "INT(x)", "Rounds down to an integer"),
  ("ABS", "ABS(x)", "Absolute value"),
  ("SQRT", "SQRT(x)", "Square root"),
  ("POWER", "POWER(x, y)", "x to the power y"),
  ("MOD", "MOD(x, y)", "Remainder, with the sign of y"),
  ("PI", "PI()", "3.14159…"),
  ("CONCAT", "CONCAT(text, …)", "Joins text"),
  ("LEN", "LEN(text)", "Number of characters"),
  ("UPPER", "UPPER(text)", "Upper case"),
  ("LOWER", "LOWER(text)", "Lower case"),
  ("TRIM", "TRIM(text)", "Removes extra spaces"),
  ("LEFT", "LEFT(text, n)", "First n characters"),
  ("RIGHT", "RIGHT(text, n)", "Last n characters")
]

/-- Cell contents by reference (`"A1"`). -/
abbrev Sources := Std.HashMap String String

/-- Values computed so far, and the cells being computed right now. -/
structure EvalState where
  done     : Std.HashMap String Value := {}
  visiting : Std.HashSet String := {}

abbrev EvalM := StateM EvalState

/-- A literal cell: number, boolean, `'text`, or text. -/
def literal (s : String) : Value :=
  let t := s.trimAscii.toString
  if t.isEmpty then .empty
  else if t.startsWith "'" then .text (t.drop 1).toString
  else match parseNumber t with
    | some x => numResult x
    | none =>
      let u := t.toUpper
      if u == "TRUE" then .bool true else if u == "FALSE" then .bool false else .text s

mutual
  partial def cellValue (src : Sources) (ref : String) : EvalM Value := do
    let st ← get
    if let some v := st.done[ref]? then return v
    if st.visiting.contains ref then return .err "#CYCLE!"
    set { st with visiting := st.visiting.insert ref }
    let v ← match src[ref]? with
      | none => pure .empty
      | some raw => evalSource src raw
    modify fun st => { done := st.done.insert ref v, visiting := st.visiting.erase ref }
    return v

  partial def evalSource (src : Sources) (raw : String) : EvalM Value := do
    let t := raw.trimAscii.toString
    if t.startsWith "=" && t.length > 1 then
      match parse (t.drop 1).toString with
      | .error _ => return .err "#ERROR!"
      | .ok e =>
        match ← eval src e with
        | .empty => return .num 0
        | v => return v
    else return literal raw

  partial def evalArg (src : Sources) : Expr → EvalM Arg
    | .range a b => do
      return .cells (← (rangePositions a b).mapM fun p => cellValue src p.toRef)
    | e => return .one (← eval src e)

  partial def eval (src : Sources) : Expr → EvalM Value
    | .num x => return numResult x
    | .str s => return .text s
    | .bool b => return .bool b
    | .bad c => return .err c
    | .ref p => cellValue src p.toRef
    | .range _ _ => return .err "#VALUE!"
    | .neg e => do
      match toNum (← eval src e) with
      | .ok x => return numResult (-x)
      | .error c => return .err c
    | .pct e => do
      match toNum (← eval src e) with
      | .ok x => return numResult (x / 100)
      | .error c => return .err c
    | .bin op a b => do return binop op (← eval src a) (← eval src b)
    | .call "IF" args => do
      match args with
      | [c, t] | [c, t, _] =>
        match toBool (← eval src c) with
        | .error code => return .err code
        | .ok true => eval src t
        | .ok false =>
          match args with
          | [_, _, f] => eval src f
          | _ => return .bool false
      | _ => return .err "#VALUE!"
    | .call "IFERROR" args => do
      match args with
      | [v, alt] =>
        let x ← eval src v
        if x.isErr then eval src alt else return x
      | _ => return .err "#VALUE!"
    | .call f args => do return finite (callFn f (← args.mapM (evalArg src)))
end

/-- Evaluate every cell in `src`. -/
def evalAll (src : Sources) : Std.HashMap String Value :=
  let keys := src.toList.map (·.1)
  let (_, st) := (keys.forM fun k => discard (cellValue src k)).run {}
  st.done

/-- The value of one cell of a sheet given as a list. -/
def valueOf (cells : List (String × String)) (ref : String) : Value :=
  let src : Sources := Std.HashMap.ofList cells
  ((cellValue src ref).run {}).1

end Sheet.Formula
