module

public import LeanTea
public import LeanJs.Ast
public import LeanJs.Parser
public import LeanJs.Codegen
public import LeanJs.Eval
public import LeanJs.JsParser
public import LeanJs.LeanEmit
public import LeanJs.Includes
public import LeanJs.Typed
public import LeanJs.Embed

public section

/-! # examples/Tests/LeanJsSpec.lean — LSpec tests for the Fay pipeline

Two layers:

  1. **Pure** tests — parse a source string, compile, and check
     the *rendered JavaScript string*. Fast, no shell-out.
  2. **End-to-end** tests — pipe the compiled JS through `node`
     and check the stdout against an expected value.

The LSpec-shaped runner lives in `LeanTea.LSpec`; spec tree values
combine via `group "label" [...]`. `lspecIO` walks the tree, prints
results, and exits non-zero on any failure so this binary doubles
as a CI gate. -/

open LeanTea.LSpec LeanJs.Parser LeanJs.Codegen LeanJs.Eval

/-! ## 1. Pure parse + compile tests -/

private def compiledMatches (src : String) (expected : String) : LSpec :=
  match parseExpressionString src with
  | .error e => it s!"{src} → parse error" false e
  | .ok e =>
    let stmt := LeanTea.Js.S.doE (compileExpr e)
    let js := LeanTea.Js.renderStmt stmt
    -- We tolerate the trailing semicolon `S.doE` adds.
    let rendered :=
      if js.endsWith ";" then (js.dropEnd 1).toString else js
    if rendered == expected then
      it s!"{src} → {expected}" true
    else
      it s!"{src} → {expected}" false s!"got `{rendered}`"

def pureSpecs : LSpec := group "parse + compile" [
  compiledMatches "1 + 2 * 3"            "(1+(2*3))",
  compiledMatches "(1 + 2) * 3"          "((1+2)*3)",
  compiledMatches "foo(bar, 7)"          "foo(bar,7)",
  compiledMatches "let n := 21; n * 2"
                  "((n)=>{return (n*2);})(21)",
  compiledMatches "if c then 10 else 20" "(c?10:20)",
  compiledMatches "(fun (x) => x + 1)(2)"
                  "((x)=>{return (x+1);})(2)"
]

/-! ## 2. End-to-end: compile, run via node, check stdout

We build a tiny program with a `main`, ask the codegen to wrap a
`console.log(main())`, write to a temp file, and invoke `node`. -/

structure NodeCase where
  label    : String
  source   : String
  expected : String
  /-- `true` when the source uses `extern js …` or otherwise relies
      on the JS runtime in a way the Lean evaluator can't simulate.
      Those cases run *only* the node path; the cross-check skips
      them with an explicit ✓ that says so. -/
  jsOnly   : Bool := false

/-- Run one node case: parse, compile, exec via `node`, then —
    unless flagged `jsOnly` — independently evaluate the same AST
    in Lean and assert all three outputs agree.

    Cross-check shape:

      source string  ──parse──►  AST  ──┬── compileToString → js → node → stdout
                                        └── runProgram (Lean eval) → render
      assert: stdout == render == expected -/
def runNodeCase (c : NodeCase) : IO LSpec := do
  match parseProgramString c.source with
  | .error e => return it c.label false s!"parse failed: {e}"
  | .ok prog =>
    let js := compileToString prog
    let path := s!"/tmp/leanjs_test_{c.label}.js".replace " " "_"
    IO.FS.writeFile path js
    let out ← IO.Process.output { cmd := "node", args := #[path] }
    if out.exitCode != 0 then
      return it c.label false s!"node exit {out.exitCode}: {out.stderr}"
    let nodeOut := out.stdout.trimAsciiEnd.toString
    if nodeOut != c.expected then
      return it c.label false s!"node: expected `{c.expected}`, got `{nodeOut}`"
    if c.jsOnly then
      return it s!"{c.label} (js only)" true
    -- Cross-check: Lean evaluator must agree.
    match runProgram prog with
    | .error e =>
      return it c.label false s!"lean eval failed: {e}"
    | .ok v =>
      let leanOut := render v
      if leanOut == c.expected then
        return it s!"{c.label} ✓ js == lean" true
      else
        return it c.label false
          s!"node = `{nodeOut}` but lean = `{leanOut}` (expected `{c.expected}`)"

def nodeCases : List NodeCase := [
  { label := "constant",  source := "def main := 42",                expected := "42" },
  { label := "arith",     source := "def main := 1 + 2 * 3",         expected := "7" },
  { label := "let",       source := "def main := let n := 21; n + n", expected := "42" },
  { label := "if",        source := "def main := if 1 then 10 else 20",
                          expected := "10" },
  { label := "fn",        source := "def double(x) := x * 2\ndef main := double(21)",
                          expected := "42" },
  /- sum types via inductive + match -/
  { label := "sumNone",   source :=
      "inductive Option where | None | Some(x)\n"
   ++ "def main := match None with | None => 0 | Some(x) => x",
    expected := "0" },
  { label := "sumSome",   source :=
      "inductive Option where | None | Some(x)\n"
   ++ "def main := match Some(7) with | None => 0 | Some(x) => x + 10",
    expected := "17" },
  { label := "shape",     source :=
      "inductive Shape where | Square(s) | Rect(w, h)\n"
   ++ "def area(sh) := match sh with | Square(s) => s * s | Rect(w, h) => w * h\n"
   ++ "def main := area(Square(4)) + area(Rect(3, 5))",
    expected := "31" },
  /- string match + wildcard fall-through (new in this round) -/
  { label := "strMatch",  source :=
      "def pick(s) := match s with | \"a\" => 1 | \"b\" => 2 | _ => 0\n"
   ++ "def main := pick(\"a\") + pick(\"b\") + pick(\"z\")",
    expected := "3" },
  /- record + named-args construction. Round-trips an object, then
     picks one field to print so `node` prints a number. -/
  { label := "record",    source :=
      "record Pt where x : Int, y : Int\n"
   ++ "def main := Pt { x: 7, y: 35 }.y",
    expected := "35", jsOnly := true },
  /- FFI: pull in JS's Math.sqrt and use it. Cross-check skips —
     Lean can't run a foreign JS expression. -/
  { label := "ffiMath",    source :=
      "extern js \"Math.sqrt\" sqrt\n"
   ++ "def main := sqrt(81)",
    expected := "9", jsOnly := true },
  /- Dot-access for FFI: stringify a number via `.toString()` -/
  { label := "dotAccess",  source :=
      "extern js \"(n) => n\" id\n"
   ++ "def main := id(7).toString()",
    expected := "7", jsOnly := true },
  /- async / await — run a promise that resolves to 42 -/
  { label := "asyncAwait", source :=
      "extern js \"() => Promise.resolve(42)\" makePromise\n"
   ++ "async def main := await makePromise()",
    expected := "42", jsOnly := true },
  /- async + let-chain + await + branch. Regression test for the
     `let`-IIFE / await interaction — the codegen flattens `let` to
     `const` inside async bodies so `await` survives. -/
  { label := "asyncLetAwait", source :=
      "extern js \"(n) => Promise.resolve(n * 2)\" twiceP\n"
   ++ "extern js \"(a, b) => a + b\" add\n"
   ++ "async def f(x) :=\n"
   ++ "  let bumped := add(x, 1);\n"
   ++ "  let doubled := await twiceP(bumped);\n"
   ++ "  if doubled == 0 then 99 else add(doubled, 100)\n"
   ++ "async def main := await f(20)",
    expected := "142", jsOnly := true },
  /- Minimal typeclasses — explicit instance lookup (no inference) -/
  { label := "classBasic", source :=
      "class Show where show\n"
   ++ "extern js \"(x) => String(x)\" jsStr\n"
   ++ "instance Show Int  where show := fun (x) => jsStr(x)\n"
   ++ "instance Show Bool where show := fun (x) => if x then \"true\" else \"false\"\n"
   ++ "def main := Show.Int.show(42)",
    expected := "42", jsOnly := true },
  { label := "classBool", source :=
      "class Show where show\n"
   ++ "instance Show Bool where show := fun (x) => if x then \"yes\" else \"no\"\n"
   ++ "def main := Show.Bool.show(0)",
    expected := "no" },
  { label := "classMulti", source :=
      "class Pair where mk fst\n"
   ++ "instance Pair Int where mk := fun (a, b) => a * 100 + b , fst := fun (p) => p / 100\n"
   ++ "def main := Pair.Int.fst(Pair.Int.mk(7, 0))",
    expected := "7" },
  /- Arrays + indexing -/
  { label := "arrIdx", source :=
      "def main := [10, 20, 30, 40][2]",
    expected := "30" },
  /- Array length via `.length` -/
  { label := "arrLen", source :=
      "def main := [1, 2, 3, 4, 5].length",
    expected := "5" },
  /- Objects + key access -/
  { label := "objField", source :=
      "def player := {name: \"alice\", score: 42}\n"
   ++ "def main := player.score",
    expected := "42" },
  /- Object indexed by computed string key -/
  { label := "objIndex", source :=
      "def cfg := {host: \"localhost\", port: 11211}\n"
   ++ "def main := cfg[\"port\"]",
    expected := "11211" },
  /- Top-level recursion via name reference inside the body. The
     Lean evaluator now ties the knot (`apply` threads `globals`,
     `.var` lookup falls through), so this cross-checks both sides. -/
  { label := "recur", source :=
      "def fact(n) := if n then n * fact(n - 1) else 1\n"
   ++ "def main := fact(5)",
    expected := "120" },
  /- Accumulator pattern via recursion — what `let mut`/`set` would
     give you in an imperative language. Stays expression-shaped and
     cross-emits to Lean. -/
  { label := "accum", source :=
      "def sumLoop(i, acc) := if i == 0 then acc else sumLoop(i - 1, acc + i)\n"
   ++ "def main := sumLoop(10, 0)",
    expected := "55" },
  /- Mutual recursion across top-level defs — exercises the
     globals-fallback lookup, since `isEven` references `isOdd`
     declared after it. -/
  { label := "mutualRec", source :=
      "def isEven(n) := if n == 0 then 1 else isOdd(n - 1)\n"
   ++ "def isOdd(n)  := if n == 0 then 0 else isEven(n - 1)\n"
   ++ "def main := isEven(8) * 10 + isEven(7)",
    expected := "10" },
  /- ── visual-novel-style chat helpers ─────────────────────────────────
     These mirror the equivalent `.leanjs` app so a refactor of
     `buildHistLine` / `findOutfit` / `pickFrame` that breaks the
     real client will fail the suite here first. -/
  { label := "chatHistLinePlain", source :=
      "extern js \"(a, b) => '' + a + b\" sconcat\n"
   ++ "def buildHistLine(mood, reply, inner) :=\n"
   ++ "  let head := sconcat(sconcat(\"[mood:\", mood), \"] \");\n"
   ++ "  if inner == \"\" then sconcat(head, reply)\n"
   ++ "  else sconcat(sconcat(sconcat(head, reply), \"|\"), inner)\n"
   ++ "def main := buildHistLine(\"smile\", \"hi\", \"\")",
    expected := "[mood:smile] hi", jsOnly := true },
  { label := "chatHistLineInner", source :=
      "extern js \"(a, b) => '' + a + b\" sconcat\n"
   ++ "def buildHistLine(mood, reply, inner) :=\n"
   ++ "  let head := sconcat(sconcat(\"[mood:\", mood), \"] \");\n"
   ++ "  if inner == \"\" then sconcat(head, reply)\n"
   ++ "  else sconcat(sconcat(sconcat(head, reply), \"|\"), inner)\n"
   ++ "def main := buildHistLine(\"smile\", \"hi\", \"sleepy\")",
    expected := "[mood:smile] hi|sleepy", jsOnly := true },
  { label := "chatFindOutfit", source :=
      "extern js \"(arr, i) => arr[i]\" arrAt\n"
   ++ "extern js \"(arr) => arr.length\" arrLen\n"
   ++ "def findOutfitLoop(outfits, target, i, fallback) :=\n"
   ++ "  if i >= arrLen(outfits) then fallback\n"
   ++ "  else\n"
   ++ "    let o := arrAt(outfits, i);\n"
   ++ "    if o.id == target then o\n"
   ++ "    else findOutfitLoop(outfits, target, i + 1, fallback)\n"
   ++ "def findOutfit(profile, outfitId) :=\n"
   ++ "  let outfits := profile.outfits;\n"
   ++ "  if arrLen(outfits) == 0 then null\n"
   ++ "  else findOutfitLoop(outfits, outfitId, 0, arrAt(outfits, 0))\n"
   ++ "def profile := {outfits: [{id: \"swim\", v: 10}, {id: \"maid\", v: 20}]}\n"
   ++ "def main := findOutfit(profile, \"maid\").v",
    expected := "20", jsOnly := true },
  { label := "chatFindOutfitFallback", source :=
      "extern js \"(arr, i) => arr[i]\" arrAt\n"
   ++ "extern js \"(arr) => arr.length\" arrLen\n"
   ++ "def findOutfitLoop(outfits, target, i, fallback) :=\n"
   ++ "  if i >= arrLen(outfits) then fallback\n"
   ++ "  else\n"
   ++ "    let o := arrAt(outfits, i);\n"
   ++ "    if o.id == target then o\n"
   ++ "    else findOutfitLoop(outfits, target, i + 1, fallback)\n"
   ++ "def findOutfit(profile, outfitId) :=\n"
   ++ "  let outfits := profile.outfits;\n"
   ++ "  if arrLen(outfits) == 0 then null\n"
   ++ "  else findOutfitLoop(outfits, outfitId, 0, arrAt(outfits, 0))\n"
   ++ "def profile := {outfits: [{id: \"swim\", v: 10}, {id: \"maid\", v: 20}]}\n"
   ++ "def main := findOutfit(profile, \"unknown\").v",
    expected := "10", jsOnly := true },
  { label := "vnPickFrameDirect", source :=
      "extern js \"(o, k) => o[k]\" objGet\n"
   ++ "extern js \"(o) => Object.keys(o)\" objKeys\n"
   ++ "extern js \"(arr, i) => arr[i]\" arrAt\n"
   ++ "def pickFrame(outfit, mood, mouthOpen) :=\n"
   ++ "  let moods := outfit.moods;\n"
   ++ "  let direct := objGet(moods, mood);\n"
   ++ "  let viaDefault :=\n"
   ++ "    if direct == null then objGet(moods, \"default\") else direct;\n"
   ++ "  let safe :=\n"
   ++ "    if viaDefault == null\n"
   ++ "    then objGet(moods, arrAt(objKeys(moods), 0))\n"
   ++ "    else viaDefault;\n"
   ++ "  if mouthOpen == true then\n"
   ++ "    if safe.open == null then safe.closed else safe.open\n"
   ++ "  else safe.closed\n"
   ++ "def outfit := {moods: {default: {open: \"O.png\", closed: \"C.png\"},"
   ++ " smile: {open: \"SO.png\", closed: \"SC.png\"}}}\n"
   ++ "def main := pickFrame(outfit, \"smile\", true)",
    expected := "SO.png", jsOnly := true },
  { label := "vnPickFrameFallback", source :=
      "extern js \"(o, k) => o[k]\" objGet\n"
   ++ "extern js \"(o) => Object.keys(o)\" objKeys\n"
   ++ "extern js \"(arr, i) => arr[i]\" arrAt\n"
   ++ "def pickFrame(outfit, mood, mouthOpen) :=\n"
   ++ "  let moods := outfit.moods;\n"
   ++ "  let direct := objGet(moods, mood);\n"
   ++ "  let viaDefault :=\n"
   ++ "    if direct == null then objGet(moods, \"default\") else direct;\n"
   ++ "  let safe :=\n"
   ++ "    if viaDefault == null\n"
   ++ "    then objGet(moods, arrAt(objKeys(moods), 0))\n"
   ++ "    else viaDefault;\n"
   ++ "  if mouthOpen == true then\n"
   ++ "    if safe.open == null then safe.closed else safe.open\n"
   ++ "  else safe.closed\n"
   ++ "def outfit := {moods: {default: {open: \"O.png\", closed: \"C.png\"},"
   ++ " smile: {open: \"SO.png\", closed: \"SC.png\"}}}\n"
   ++ "def main := pickFrame(outfit, \"angry\", false)",
    expected := "C.png", jsOnly := true },
  /- ── do-blocks + imperative loops (this round) ──────────────────
     `do` lowers to a sync IIFE; `let mut` → `let`; `for x in xs do`
     → for-of; reassignment `x := e` → `x = e`. All JS-only (the pure
     Lean evaluator doesn't model mutation / loops). -/
  { label := "doForSum", source :=
      "extern js \"(lo,hi,step) => { const a=[]; for(let i=lo;i<hi;i+=(step||1)) a.push(i); return a; }\" range\n"
   ++ "def sumTo(n) := do\n"
   ++ "  let mut s := 0;\n"
   ++ "  for x in range(0, n, 1) do\n"
   ++ "    s := s + x;\n"
   ++ "  s\n"
   ++ "def main := sumTo(5)",
    expected := "10", jsOnly := true },
  { label := "doForOfArray", source :=
      "def sumArr(xs) := do\n"
   ++ "  let mut s := 0;\n"
   ++ "  for x in xs do\n"
   ++ "    s := s + x;\n"
   ++ "  s\n"
   ++ "def main := sumArr([3, 4, 5])",
    expected := "12", jsOnly := true },
  { label := "doWhile", source :=
      "def countDown(n) := do\n"
   ++ "  let mut i := n;\n"
   ++ "  let mut acc := 0;\n"
   ++ "  while i > 0 do (\n"
   ++ "    acc := acc + i;\n"
   ++ "    i := i - 1\n"
   ++ "  );\n"
   ++ "  acc\n"
   ++ "def main := countDown(4)",
    expected := "10", jsOnly := true },
  { label := "doNestedFor", source :=
      "extern js \"(lo,hi,step) => { const a=[]; for(let i=lo;i<hi;i+=(step||1)) a.push(i); return a; }\" range\n"
   ++ "def grid(w, h) := do\n"
   ++ "  let mut n := 0;\n"
   ++ "  for x in range(0, w, 32) do\n"
   ++ "    for y in range(0, h, 32) do\n"
   ++ "      n := n + 1;\n"
   ++ "  n\n"
   ++ "def main := grid(64, 96)",
    expected := "6", jsOnly := true }
]

/-! ## 3. Dual-flavour parity

Each row gives a Lean-shaped source and a JS-shaped source that
*should* mean the same thing. We parse both, evaluate both with the
same Lean interpreter, and assert the rendered values agree. -/

structure DualCase where
  label : String
  lean  : String
  js    : String

def dualCases : List DualCase := [
  { label := "addition", lean := "1 + 2 * 3",         js := "1 + 2 * 3" },
  { label := "ternary",  lean := "if 1 then 10 else 20",
                         js   := "1 ? 10 : 20" },
  { label := "arrow",    lean := "(fun (a) => a + 1)(41)",
                         js   := "((a) => a + 1)(41)" },
  { label := "call",     lean := "(fun (g, x) => g(x))(fun (n) => n * 2, 21)",
                         js   := "((g, x) => g(x))((n) => n * 2, 21)" },
  { label := "array",    lean := "[10, 20, 30][1]",   js := "[10, 20, 30][1]" },
  { label := "object",   lean := "{a: 1, b: 42}.b",   js := "{a: 1, b: 42}.b" },
  { label := "dot",      lean := "{x: {y: {z: 99}}}.x.y.z",
                         js   := "{x: {y: {z: 99}}}.x.y.z" }
]

def runDualCase (c : DualCase) : LSpec :=
  match parseExpressionString c.lean,
        LeanJs.JsParser.parseExpressionString c.js with
  | .error e, _ => it c.label false s!"lean parse: {e}"
  | _, .error e => it c.label false s!"js   parse: {e}"
  | .ok eLean, .ok eJs =>
    match eval [] [] eLean, eval [] [] eJs with
    | .error l, _ => it c.label false s!"lean eval: {l}"
    | _, .error r => it c.label false s!"js   eval: {r}"
    | .ok vLean, .ok vJs =>
      let rL := render vLean
      let rJ := render vJs
      if rL == rJ then it s!"{c.label} ✓ {rL}" true
      else it c.label false s!"lean=`{rL}` js=`{rJ}`"

def dualSpecs : LSpec := group "lean source ⇔ js source ⇒ same value"
  (dualCases.map runDualCase)

/-! ## 4. Lean-source emission — `lean --run` on the same program

For each non-FFI case we already verified via node, we *also*
emit Lean source via `LeanJs.LeanEmit`, write it to a temp file,
run it through `lean --run`, and assert it prints the same value
as the node pipeline. This makes the "same source, both sides"
claim concrete on the *real* Lean compiler. -/

structure LeanRunCase where
  label    : String
  source   : String
  expected : String

/-- Pure-subset cases — no extern/class/instance/objects. These can
    flow to Lean. The Reversi-style programs that use FFI live in the
    `nodeCases` suite and stay JS-only by design. -/
def leanRunCases : List LeanRunCase := [
  { label := "constant", source := "def main := 42",                expected := "42" },
  { label := "arith",    source := "def main := 1 + 2 * 3",         expected := "7" },
  { label := "let",      source := "def main := let n := 21; n + n", expected := "42" },
  { label := "if",       source := "def main := if 1 == 1 then 10 else 20",
                         expected := "10" },
  { label := "fn",       source := "def double (x : Int) : Int := x * 2\ndef main := double(21)",
                         expected := "42" },
  { label := "recur",    source :=
      "def fact (n : Int) : Int := if n == 0 then 1 else n * fact(n - 1)\n"
   ++ "def main := fact(5)",
    expected := "120" },
  /- Accumulator via recursion — the answer to "do we need `set`?". -/
  { label := "accum",    source :=
      "def sumLoop (i : Int, acc : Int) : Int :=\n"
   ++ "  if i == 0 then acc else sumLoop(i - 1, acc + i)\n"
   ++ "def main := sumLoop(10, 0)",
    expected := "55" },
  { label := "template-strict", source :=
      "def n := 6\ndef main := if n === 6 && n !== 7 then `n is ${n * 7} {ok}` else `no`",
    expected := "n is 42 {ok}" }
]

def runLeanCase (c : LeanRunCase) : IO LSpec := do
  match parseProgramString c.source with
  | .error e => return it c.label false s!"parse: {e}"
  | .ok prog =>
    match LeanJs.LeanEmit.emitProgram prog with
    | .error e => return it c.label false s!"emit:  {e}"
    | .ok body =>
      let leanSrc := LeanJs.LeanEmit.wrapForLeanRun body
      let path := s!"/tmp/leanjs_lean_{c.label}.lean".replace " " "_"
      IO.FS.writeFile path leanSrc
      let out ← IO.Process.output {
        cmd := "lean", args := #["--run", path] }
      if out.exitCode != 0 then
        return it c.label false s!"lean --run exit {out.exitCode}: {out.stderr}"
      let leanOut := out.stdout.trimAsciiEnd.toString
      if leanOut == c.expected then
        return it s!"{c.label} ✓ lean --run = {leanOut}" true
      else
        return it c.label false
          s!"expected `{c.expected}`, got `{leanOut}`"

/-! ## 5. `include` resolution

Round-trips a two-file program through `LeanJs.Includes.resolve` and
verifies the included def is callable from the main file. -/

def runIncludeSpec : IO LSpec := do
  let dir := "/tmp/leanjs_inc_spec"
  IO.FS.createDirAll dir
  let utilPath := s!"{dir}/util.leanjs"
  let mainPath := s!"{dir}/main.leanjs"
  IO.FS.writeFile utilPath "def square(n) := n * n\ndef cube(n) := n * square(n)\n"
  IO.FS.writeFile mainPath "include \"util.leanjs\"\ndef main := square(4) + cube(3)\n"
  let src ← IO.FS.readFile mainPath
  match parseProgramString src with
  | .error e => return it "include" false s!"parse: {e}"
  | .ok prog0 =>
    let prog ← LeanJs.Includes.resolve mainPath prog0
    match runProgram prog with
    | .error e => return it "include" false s!"eval: {e}"
    | .ok v    =>
      let r := render v
      if r == "43" then return it s!"include ✓ {r}" true
      else return it "include" false s!"expected 43, got {r}"

/-! ## 6. Language ergonomics

Error positions, the column-0 rule for space application, optional
`else`, `:=` assignment in expressions, `( a; b )` sequences, unary
minus, string escapes, inlined nested `do` blocks, and check errors
that name the enclosing definition. -/

def has (h n : String) : Bool := (h.splitOn n).length > 1

def parseErr (src : String) : String :=
  match parseProgramString src with
  | .error e => e
  | .ok _ => "<parsed>"

def compileErr (src : String) : String :=
  match parseProgramString src with
  | .error e => s!"parse: {e}"
  | .ok p => match compileChecked p with
    | .error e => e
    | .ok _ => "<compiled>"

def compiled (src : String) : String :=
  match parseProgramString src with
  | .error e => s!"parse: {e}"
  | .ok p => compileToString p

def ergonomicNodeCases : List NodeCase := [
  { label := "match-statement-reassigns", jsOnly := true, source :=
      "inductive Mode where | Idle | Chase(speed) | Dead\n"
   ++ "def f(m) := do\n  let mut n := 1;\n  match m with\n    | Idle => (n := 10)\n"
   ++ "    | Chase(s) => (let k := s * 2; n := n + k)\n    | Dead => null;\n  n\n"
   ++ "def main := f(Idle) + f(Chase(3)) + f(Dead)",
    expected := "18" },
  { label := "col0-stops-space-app", jsOnly := true, source :=
      "def logged := []\ndef push1(v) := logged.push(v)\ndef boot() := push1(1)\nboot()\n"
   ++ "def main := logged.length",
    expected := "1" },
  { label := "if-without-else", jsOnly := true, source :=
      "def f(x) := do\n  let mut n := 0;\n  if x > 1 then n := 5;\n  n\n"
   ++ "def main := f(3) + f(0)",
    expected := "5" },
  { label := "paren-sequence-in-branch", jsOnly := true, source :=
      "def f(x) := do\n  let mut a := 0;\n  let mut b := 0;\n"
   ++ "  if x then (a := 1; b := 2) else (a := 10);\n  a + b\n"
   ++ "def main := f(true) * 100 + f(false)",
    expected := "310" },
  { label := "unary-minus", jsOnly := true, source :=
      "def neg(x) := -x * 2\ndef main := neg(3) + -(1 + 1)",
    expected := "-8" },
  { label := "record-update", source :=
      "def p := {x: 1, y: 2}\ndef q := { p with y := 5 }\n"
   ++ "def main := p.y * 100 + q.y * 10 + q.x",
    expected := "251" },
  { label := "nested-patterns", source :=
      "inductive Shape where | Circle(r) | Rect(w, h) | Empty\n"
   ++ "inductive Opt where | None | Some(v)\n"
   ++ "def describe(o) := match o with\n"
   ++ "  | Some(Rect(w, h)) => w * h\n  | Some(Circle(r)) => r\n  | Some(Empty) => 5\n  | None => 0\n"
   ++ "def main := describe(Some(Rect(3, 4))) * 100 + describe(Some(Circle(7))) * 10 + describe(None)",
    expected := "1270" },
  { label := "literal-and-variable-patterns", source :=
      "def fib(n) := match n with | 0 => 0 | 1 => 1 | k => fib(k - 1) + fib(k - 2)\n"
   ++ "def main := fib(10)",
    expected := "55" },
  { label := "string-escapes", jsOnly := true, source :=
      "def main := \"a\\\"b\\\\c\".length * 10 + \"x\\ny\".length",
    expected := "53" }
]

def ergonomicSpecs : LSpec := group "ergonomics" [
  it "parse error points at the line inside the do block"
    (has (parseErr "def ok := 1\ndef f(x) := do\n  let a := x;\n  let b := a + ;\n  b\n") "line 4"),
  it "parse error shows the source line and a caret"
    (has (parseErr "def x := (1 + \n") "^"),
  it "line numbers survive multi-byte characters"
    (has (parseErr "-- a — b — c\n-- ✓ é\ndef x := )\n") "line 3"),
  it "nested do in an if branch is inlined, not an IIFE"
    (let js := compiled "def f(x) := do\n  if x then (do let y := 1; g(y));\n  0\ndef g(v) := v";
     has js "{const y=1;" && !has js "(()=>{const y"),
  it "check errors name the enclosing def"
    (has (compileErr "def g(a) := a\ndef f() := g(1, 2)") "in `def f`"),
  it "unknown identifier, with the closest name suggested"
    (has (compileErr "def heightAt(x) := x\ndef f() := heigthAt(1)")
      "unknown identifier `heigthAt` (did you mean `heightAt`?)"),
  it "field typo on a top-level object literal (read or write)"
    (has (compileErr "def P := {x: 0, stamina: 1}\ndef f() := P.stamna")
      "`P` has no field `stamna` (did you mean `stamina`?)" &&
     has (compileErr "def P := {x: 0}\ndef f() := do\n  P.y := 1;\n  null") "`P` has no field `y`"),
  it "binders, JS globals, empty dictionaries and shadowing are fine"
    (compileErr ("def keys := {}\ndef P := {x: 0}\n"
      ++ "def f(xs) := do\n  for v in xs do (let w := v * 2; keys[w] := Math.max(w, P.x));\n"
      ++ "  let P := {y: 1};\n  P.y\n"
      ++ "def g(o) := match o with | Some(v) => v | _ => 0\ninductive Opt where | None | Some(v)")
      == "<compiled>"),
  it "record update can't add a field to a known-shape object"
    (has (compileErr "def P := {x: 0}\ndef f() := { P with z := 1 }") "`P` has no field `z`"),
  it "match: a missing constructor is reported"
    (has (compileErr ("inductive Shape where | Circle(r) | Rect(w, h) | Empty\n"
      ++ "def f(s) := match s with | Circle(r) => r | Rect(w, h) => w"))
      "in `def f`: `match` is missing a case: `Empty`"),
  it "match: a missing nested case is reported as a pattern"
    (has (compileErr ("inductive Shape where | Circle(r) | Rect(w, h)\ninductive Opt where | None | Some(v)\n"
      ++ "def f(o) := match o with | Some(Rect(w, h)) => w | None => 0"))
      "missing a case: `Some(Circle(_))`"),
  it "match: literals need a catch-all arm"
    (has (compileErr "def f(s) := match s with | \"a\" => 1 | \"b\" => 2") "missing a case: `_`"),
  it "match: complete nested coverage passes"
    (compileErr ("inductive Shape where | Circle(r) | Rect(w, h)\ninductive Opt where | None | Some(v)\n"
      ++ "def f(o) := match o with | Some(Rect(_, h)) => h | Some(Circle(r)) => r | None => 0")
      == "<compiled>"),
  it "pattern: unknown constructor, with a suggestion"
    (has (compileErr "inductive Shape where | Circle(r) | Rect(w, h)\ndef f(s) := match s with | Rectt(w, h) => w | _ => 0")
      "unknown constructor `Rectt` in pattern (did you mean `Rect`?)"),
  it "pattern: wrong number of fields"
    (has (compileErr "inductive Shape where | Circle(r) | Rect(w, h)\ndef f(s) := match s with | Rect(w) => w | _ => 0")
      "`Rect` has 2 field(s), the pattern gives 1"),
  it "pattern: a lowercase constructor name gets a hint"
    (has (compileErr "inductive Msg where | inc | dec\ndef f(m) := match m with | inc => 1 | _ => 0")
      "`inc` is a constructor"),
  it "a value used before its definition"
    (has (compileErr "def a := later + 1\ndef later := 2")
      "in `def a`: `later` is used before its definition"),
  it "use before definition, through a function called at load"
    (has (compileErr "def f(x) := x + K\ndef A := f(1)\ndef K := 3")
      "`K` is used before its definition (through `f`)"),
  it "functions and lambdas may use later names"
    (compileErr ("def f(x) := x + K\ndef K := 3\ndef A := f(1)\n"
      ++ "def g() := B\ndef h := fun () => B\ndef B := 1\ndef C := g()")
      == "<compiled>"),
  it "a parameter of a record type has that record's fields"
    (has (compileErr "record Foe where hp : Float, kind : String\ndef hurt(f : Foe, d) := { f with hpp := f.hp - d }")
      "`f` (a `Foe`) has no field `hpp` (did you mean `hp`?)"),
  it "so does a let bound to a record (or an update of one)"
    (has (compileErr "record Foe where hp : Float, kind : String\ndef k(f : Foe) := let g := { f with hp := 1 }; g.kidn")
      "`g` (a `Foe`) has no field `kidn`"),
  it "types: applications, arrows and constructor fields parse"
    (compileErr ("record T where f : Float → Float, xs : Array (List Float)\n"
      ++ "inductive E where | Hit(id : Float, big : Bool) | Gone\n"
      ++ "def g(t : T, e : E) : Array Float := match e with | Hit(i, _) => [t.f(i)] | Gone => []")
      == "<compiled>"),
  it "every node-case program passes the checks (no false positives)"
    ((nodeCases ++ ergonomicNodeCases).all fun c =>
      match parseProgramString c.source with
      | .ok p => (match LeanJs.Check.check p with | .ok _ => true | .error _ => false)
      | .error _ => true)
]

/-! ## JavaScript coverage

Template literals, destructuring, spread, `try`/`catch`, strict
equality, optional chains and computed / quoted object keys. Cases the
Lean evaluator can follow are cross-checked against it too. -/

def coverageNodeCases : List NodeCase := [
  { label := "template-literal", source :=
      r#"def name := "ada"
def main := `hi ${name}, ${1 + 2} \`q\` \${no} $x`"#,
    expected := "hi ada, 3 `q` ${no} $x" },
  { label := "template-nested", source :=
      r#"def main := `a${ `b${1}c` }d`"#,
    expected := "ab1cd" },
  { label := "destructure-let", source :=
      r#"def main := let {a, b: c} := {a: 1, b: 2}; let [x, y] := [30, 400]; a + c + x + y"#,
    expected := "433" },
  { label := "destructure-params", source :=
      r#"def f({x, y}, [p, _, q]) := x * 1000 + y * 100 + p * 10 + q
def main := f({x: 1, y: 2}, [3, 9, 4]) + (fun ({k}) => k + 1)({k: 0})"#,
    expected := "1235" },
  { label := "destructure-defaults-rest", jsOnly := true, source :=
      r#"def f({a = 5, n: {m}}, [h, ...t]) := a * 100 + m * 10 + h + t.length
def main := f({n: {m: 2}}, [1, 7, 7, 7])"#,
    expected := "524" },
  { label := "destructure-in-do", jsOnly := true, source :=
      r#"def main := do
  let {w, h} := {w: 3, h: 4};
  let mut n := 0;
  for p in [[1, 2], [3, 4]] do (let [a, b] := p; n := n + a * b);
  w * h + n"#,
    expected := "26" },
  { label := "spread-args-and-arrays", source :=
      r#"def add3(a, b, c) := a + b + c
def xs := [1, 2, 3]
def main := add3(...xs) * 100 + [0, ...xs, ...[4, 5]].length"#,
    expected := "606" },
  { label := "spread-objects-computed-keys", source :=
      r#"def base := {a: 1, b: 2}
def k := "c"
def o := {...base, [k]: 3, a: 10, "d-e": 4}
def main := o.a * 1000 + o.b * 100 + o["c"] * 10 + o["d-e"]"#,
    expected := "10234" },
  { label := "spread-new", jsOnly := true, source :=
      r#"def parts := [2020, 0, 2]
def main := new Date(...parts).getDate()"#,
    expected := "2" },
  { label := "strict-equality", source :=
      r#"def main := if 1 === 1 && "1" !== 1 && !(2 === 3) then 1 else 0"#,
    expected := "1" },
  { label := "strict-vs-loose", jsOnly := true, source :=
      r#"def main := `${1 == "1"} ${1 === "1"} ${null !== undefined}`"#,
    expected := "true false true" },
  { label := "optional-chain-hops", jsOnly := true, source :=
      r#"def f(o) := o?.a?.b
def g(o) := o?.a.b
def main := `${f(null)} ${f({a: null})} ${f({a: {b: 1}})} ${g({a: {b: 2}})} ${g(undefined)}`"#,
    expected := "undefined undefined 1 2 undefined" },
  { label := "try-catch-statement", jsOnly := true, source :=
      r#"def parse(s) := do
  let mut r := 0;
  try r := JSON.parse(s) catch _ => r := 0 - 1;
  r
def main := parse("5") * 10 + parse("{")"#,
    expected := "49" },
  { label := "try-catch-finally", jsOnly := true, source :=
      r#"def log := []
def f(s) := do
  try (let v := JSON.parse(s); v + 1) catch e => e.name finally log.push(s)
def main := `${f("1")} ${f("x")} ${log.length}`"#,
    expected := "2 SyntaxError 2" },
  { label := "try-expression", jsOnly := true, source :=
      r#"def main := (try JSON.parse("{") catch e => 7) + 1"#,
    expected := "8" },
  { label := "try-in-async", jsOnly := true, source :=
      r#"async def get(p) := do
  try (let v := await p; v) catch e => e.message
async def main := do
  let a := await get(Promise.resolve(1));
  let b := await get(Promise.reject(new Error("no")));
  `${a} ${b}`"#,
    expected := "1 no" },
  { label := "break-continue", jsOnly := true, source :=
      r#"def sumOdd(n) := do
  let mut s := 0;
  let mut i := 0;
  while true do (
    i += 1;
    if i > n then break;
    if i % 2 == 0 then continue;
    s += i);
  s
def main := sumOdd(9)"#,
    expected := "25" },
  { label := "break-in-for-match", jsOnly := true, source :=
      r#"def upTo(xs, stop) := do
  let mut n := 0;
  for x in xs do (match x with | "stop" => break | _ => (n += 1));
  n
def main := upTo(["a", "b", "stop", "c"], 0)"#,
    expected := "2" },
  { label := "compound-assignment", jsOnly := true, source :=
      r#"def main := do
  let o := {v: 10};
  let a := [7, 9];
  let mut x := 1;
  x += 4; x *= 3; x -= 5; x /= 2; x %= 3;
  o.v -= 3; o.v *= 2;
  a[1] /= 3; a[0] %= 4;
  `${x} ${o.v} ${a}`"#,
    expected := "2 14 3,3" },
  { label := "early-return", jsOnly := true, source :=
      r#"def firstNeg(xs) := do
  for x in xs do (if x < 0 then return x);
  return 0
def kind(x) := do
  match x with
    | 0 => return "zero"
    | _ => null;
  if x < 0 then return "neg";
  "pos"
async def find(xs) := do
  for x in xs do (if x > 1 then return await Promise.resolve(x));
  return
async def main := do
  let a := await find([1, 5, 7]);
  let b := await find([0]);
  `${firstNeg([3, -2, -5])} ${firstNeg([1])} ${kind(0)} ${kind(-1)} ${kind(2)} ${a} ${b}`"#,
    expected := "-2 0 zero neg pos 5 undefined" },
  { label := "return-from-do-value", jsOnly := true, source :=
      r#"def f(x) := do
  let v := (do if x then return 1; 2);
  v * 10
def main := f(true) + f(false)"#,
    expected := "30" },
  { label := "throw", jsOnly := true, source :=
      r#"def div(a, b) := do
  if b == 0 then throw new Error("by zero");
  a / b
def main := `${try div(1, 0) catch e => e.message} ${div(6, 3)}`"#,
    expected := "by zero 2" },
  { label := "typeof", source :=
      r#"def main := `${typeof 1} ${typeof "s"} ${typeof true} ${typeof (fun (x) => x)}`"#,
    expected := "number string boolean function" },
  { label := "regex-literals", jsOnly := true, source :=
      r#"def slug(s) := s.toLowerCase().replace(/[^a-z0-9\/]+/g, "-")
def parts(s) := s.split(/\//)
def half(x) := x / 2 / 2
def main := `${slug("A b/C")} ${parts("x/y").length} ${half(8)} ${/^\d+$/.test("42")}`"#,
    expected := "a-b/c 2 2 true" },
  { label := "object-rest", jsOnly := true, source :=
      r#"def strip({id, ...props}) := JSON.stringify(props)
def main := let {a, "b-c": bc, ...others} := {a: 1, "b-c": 2, c: 3, d: 4}; `${a}${bc} ${JSON.stringify(others)} ${strip({id: 1, x: 2})}`"#,
    expected := "12 {\"c\":3,\"d\":4} {\"x\":2}" },
  /- Review follow-ups: equality never concatenates, values print the
     same in Eval and node, destructuring reads once and keeps reading
     the outer value when a binder reuses its name. -/
  { label := "strict-eq-str-int-value", source := r#"def main := "1" === 1"#, expected := "false" },
  { label := "strict-neq-str-int-value", source := r#"def main := "1" !== 1"#, expected := "true" },
  { label := "loose-eq-str-int-value", source := r#"def main := "1" == 1"#, expected := "true" },
  { label := "loose-neq-str-int-value", source := r#"def main := 1 != "2""#, expected := "true" },
  { label := "strict-eq-type", source :=
      r#"def main := `${typeof ("1" === 1)} ${typeof (1 !== "1")} ${typeof ("1" == 1)}`"#,
    expected := "boolean boolean boolean" },
  { label := "template-array", source := r#"def main := `v=${[1, 2]}`"#, expected := "v=1,2" },
  { label := "template-nested-array", source := r#"def main := `${[[1, 2], [3]]}|${[]}`"#, expected := "1,2,3|" },
  { label := "template-object-bool", source := r#"def main := `${{a: 1}} ${true}`"#,
    expected := "[object Object] true" },
  { label := "concat-array-bool", source := r#"def main := "a" + [1, [2, 3]] + true"#, expected := "a1,2,3true" },
  { label := "destructure-reuses-source-name", source :=
      r#"def f(o) := let {a: o, b} := o; b
def g(o) := let {a: {x: o}, b} := o; b * 10 + o
def h(xs) := let [xs, y] := xs; y
def main := f({a: {b: 99}, b: 2}) * 1000 + g({a: {x: 1}, b: 3}) * 10 + h([5, 6])"#,
    expected := "2316" },
  { label := "destructure-reads-once", jsOnly := true, source :=
      r#"extern js "() => { const o = { n: 0 }; const def = (k, v) => Object.defineProperty(o, k, { get() { o.n += 1; return v; }, enumerable: true }); def('a', 7); def('p', { q: undefined }); def('xs', [undefined, 4]); return o; }" counted
def main := do
  let o := counted();
  let {a = 0} := o;
  let {p: {q = 5}} := o;
  let {xs: [u = 1, w = 2]} := o;
  let {a: a2, ...others} := o;
  `${a} ${q} ${u} ${w} ${a2} ${Object.keys(others)} ${o.n}`"#,
    expected := "7 5 1 4 7 n,p,xs 6" },
  /- Loose `==` reads the string with JavaScript's ToNumber, both ways. -/
  { label := "loose-eq-tonumber", source :=
      r#"def t(b) := if b then "T" else "F"
def main := t("1.0" == 1) + t("1e0" == 1) + t("0x1" == 1) + t(" 10 " == 10) + t("" == 0)
  + t(1 == "1.0") + t(1 == "1e0") + t(1 == "0x1") + t(16 == "0x10") + t(2 == "0b10")
  + t("1.5" == 1) + t("abc" == 0) + t("-0x1" == -1) + t("Infinity" == 1) + t("12e-1" == 1)
  + t("1.0" != 1) + t(1 != "0x1") + t("1.5" != 1) + t("3e2" == 300) + t("-.5e1" == -5)"#,
    expected := "TTTTTTTTTTFFFFFFFTTT" },
  { label := "loose-eq-js-whitespace-and-2^53", source :=
      "def t(b) := if b then \"T\" else \"F\"\n"
   ++ "def main := t(\"\u00A01\u00A0\" == 1) + t(1 == \"\uFEFF1\") + t(\"\u20281\u3000\" != 1)\n"
   ++ "  + t(\"9007199254740992\" == 9007199254740992) + t(9007199254740992 != \"0x20000000000000\")\n"
   ++ "  + t(-9007199254740992 == \"-9007199254740992\") + t(\"\u00851\" == 1)",
    expected := "TTFTFTF" },
  /- What Eval refuses: node rounds these to doubles. -/
  { label := "loose-eq-underflow-in-js", jsOnly := true, source :=
      r#"def t(b) := if b then "T" else "F"
def main := t("1e-324" == 0) + t(0 != "1e-400") + t("-1e-401" == 0) + t("5e-324" == 0)
  + t("4e-324" == 0) + t(0 == "2e-324")"#,
    expected := "TFTFFT" },
  { label := "loose-eq-small-exact", source :=
      r#"def t(b) := if b then "T" else "F"
def main := t("1e-5" == 0) + t(0 != "1e-5") + t("-1e-300" == 0) + t(0 == "1e-300") + t("1.5e-10" != 0)"#,
    expected := "FTFFT" },
  { label := "loose-eq-rounded-in-js", jsOnly := true, source :=
      r#"def t(b) := if b then "T" else "F"
def main := t("0x20000000000001" == 9007199254740992) + t("1e23" == 99999999999999991611392)
  + t("1.0000000000000001" == 1) + t(1 != "1.0000000000000001")"#,
    expected := "TTTF" },
  { label := "destructure-rest-hidden-names", jsOnly := true, source :=
      r#"def f(o) := let {a, ...rest} := o; rest.b
def g({a, ...rest}) := a + rest.b
def h(o) := let {p: {x, ...inner}, ...outer} := o; x + inner.y + outer.z
def main := f({a: 1, b: 2}) * 100 + g({a: 3, b: 4}) * 10 + h({p: {x: 1, y: 2}, z: 3})"#,
    expected := "276" },
  { label := "keyword-keys", jsOnly := true, source :=
      r#"def o := {catch: 1, finally: 2, x: 3}
def x := 4
def main := o.catch + o.finally + {x}.x"#,
    expected := "7" }
]

def coverageSpecs : LSpec := group "JavaScript coverage" [
  it "a template literal emits a JS template"
    (has (compiled "def n := 1\ndef s := `a${n}b`") "`a${n}b`"),
  it "an unterminated template literal is a parse error"
    (has (parseErr "def s := `abc") "error at line 1"),
  it "a plain object literal stays a plain object (no spread syntax)"
    (has (compiled "def o := {a: 1, \"b-c\": 2}") "{a:1,'b-c':2}"),
  it "destructuring binds names the checks can see"
    (compileErr "def f(o) := let {a, b: c} := o; a + c" == "<compiled>"),
  it "a name the pattern doesn't bind is still unknown"
    (has (compileErr "def f(o) := let {a} := o; b") "unknown identifier `b`"),
  it "the catch binder is in scope in the handler only"
    (compileErr "def f() := do\n  try g() catch e => e.message\ndef g() := 1" == "<compiled>" &&
     has (compileErr "def f() := do\n  try g() catch e => 1;\n  e\ndef g() := 1") "unknown identifier `e`"),
  it "`try` needs `catch` or `finally`"
    (parseErr "def f() := do\n  try g();\n  1" != "<parsed>"),
  it "a spread argument skips the arity check"
    (compileErr "def f(a, b) := a + b\ndef xs := [1, 2]\ndef m := f(...xs)" == "<compiled>"),
  it "spread outside a call, array or object is an error"
    (has (compileErr "def xs := [1]\ndef m := 1 + ...xs") "`...`" ||
     parseErr "def xs := [1]\ndef m := 1 + ...xs" != "<parsed>"),
  it "`===` is not read as `==` followed by `=`"
    (has (compiled "def m := 1 === 1") "(1===1)" && has (compiled "def m := 1 !== 2") "(1!==2)"),
  it "names starting with `__` are reserved (no capture of hidden names)"
    (has (parseErr "def f(__k) := let {a, ...rest} := __k; rest.b") "reserved for the compiler" &&
     has (parseErr "def f(o) := let __m := o; __m") "reserved for the compiler" &&
     has (parseErr "def f(o) := let {a: __d1} := o; 1") "reserved for the compiler" &&
     parseErr "def f(win) := win.__state" == "<parsed>"),
  it "loose == beyond 2^53 or with a long fraction is an Eval error"
    (["\"0x20000000000001\" == 9007199254740992", "\"1e23\" == 99999999999999991611392",
      "9007199254740992 != \"0x20000000000001\"", "\"1.0000000000000001\" == 1",
      "1 != \"1.0000000000000001\"", "\"1\" == 9007199254740993",
      "\"1e-324\" == 0", "0 != \"1e-400\"", "\"-1e-401\" == 0", "0 == \"-1e-324\"",
      "\"5e-324\" == 0", "0 != \"5e-324\"", "\"4e-324\" == 0", "\"2.4703282292062328e-324\" == 0",
      "\"1e-301\" == 0"].all fun e =>
      match parseProgramString s!"def main := {e}" with
      | .ok p => (match runProgram p with | .error _ => true | .ok _ => false)
      | .error _ => false),
  it "a string Eval can't convert exactly is an error, not a guess"
    (match parseProgramString "def main := \"1.00000000000000000001\" == 1" with
     | .ok p => (match runProgram p with | .error e => has e "exactly" | .ok _ => false)
     | .error _ => false),
  it "`return` as a value is an error"
    (has (compileErr "def g(v) := v\ndef f(x) := g(return x)") "are statements"),
  it "`break` outside a loop is an error"
    (has (compileErr "def f(x) := do\n  if x then break;\n  1") "`break` outside a `for` / `while` loop"),
  it "a loop outside a `do` used as a value doesn't count"
    (has (compileErr "def f(xs) := do\n  for x in xs do (let v := (do continue; 1); v);\n  0")
      "`continue` outside"),
  it "`return` in a fun body needs a `do`"
    (has (compileErr "def f := fun (x) => return x") "are statements" &&
     compileErr "def g(x) := x\ndef m := g(fun (x) => do (return x))" == "<compiled>"),
  it "`a /= 2` and `a / 2` both parse"
    (has (compiled "def f(a) := do\n  let mut b := a;\n  b /= 2;\n  b / 2") "b=(b/2);"),
  it "a regex literal is emitted as written"
    (has (compiled "def r := /a\\/b[/]c/gi") "/a\\/b[/]c/gi"),
  it "`x / 2` is never taken as a regex, even with a later slash"
    (has (compiled "def f(x, y) := x / 2 + y / 3") "((x/2)+(y/3))"),
  (let bad := coverageNodeCases.filterMap fun c =>
      match parseProgramString c.source with
      | .ok p => (match LeanJs.Check.check p with | .ok _ => none | .error e => some s!"{c.label}: {e}")
      | .error e => some s!"{c.label}: {e}"
   it "every coverage program passes the checks" bad.isEmpty (String.intercalate "; " bad))
]

/-! ## Types through Lean (`LeanJs.Typed`) -/

/-- A small typed rule set: records, an inductive with typed fields, a
    `do` block with `let mut`, `for` and a `match` statement. -/
def typedOk : String :=
  "inductive Mode where | Idle | Hurt(t : Float)\n"
  ++ "record Foe where hp : Float, mode : Mode, hit : Bool\n"
  ++ "def MAX : Float := 10\n"
  ++ "def hurt(f : Foe, d : Float) : Foe := { f with hp := Math.max(0, f.hp - d), mode := Hurt(0) }\n"
  ++ "def total(fs : Array Foe) : Float := do\n  let mut n := 0;\n"
  ++ "  for f in fs do (match f.mode with | Hurt(t) => (n := n + t) | Idle => (n := n + 1));\n  n\n"

def typedErr (src : String) : IO String := do
  match parseProgramString src with
  | .error e => return s!"parse: {e}"
  | .ok p => match ← LeanJs.Typed.check p with
    | .ok () => return "<typed>"
    | .error e => return e

def typedSpecs : IO LSpec := do
  let ok := typedOk
  return group "typed (Lean)" [
    it "typed records, inductives and do blocks elaborate" ((← typedErr ok) == "<typed>") (← typedErr ok),
    it "a field typo in an update is a Lean error"
      (has (← typedErr (ok.replace "hp := Math.max" "hpp := Math.max")) "hpp"),
    it "a Float where a Bool belongs is a Lean error"
      (has (← typedErr (ok ++ "def bad(f : Foe) : Foe := { f with hit := f.hp }\n")) "Type mismatch"),
    it "an untyped parameter is refused"
      (has (← typedErr "def f(x) : Float := x") "parameter `x` needs a type"),
    it "null is refused, with the alternative"
      (has (← typedErr "def f(x : Float) : Array Float := [x, null]") "`null` has no type"),
    it "template literals and `===` elaborate"
      ((← typedErr "def f(x : Float) : String := if x === 1 then `one {${x}}` else `other`") == "<typed>"),
    it "return / break / throw are refused, as JavaScript only"
      (has (← typedErr "def f(xs : Array Float) : Float := do\n  for x in xs do (if x > 0 then break);\n  0") "JavaScript only"),
    it "spread is refused, as JavaScript only"
      (has (← typedErr "def f(xs : Array Float) : Array Float := [...xs]") "JavaScript only")
  ]

/-- Reversi's client, compiled while this file was built. -/
def reversiAtBuild : String := leanjs_file% "../Reversi/Game.leanjs"

def embedSpecs : IO LSpec := do
  let atRun ← LeanJs.Embed.compileFile "examples/Reversi/Game.leanjs"
  let bad ← LeanJs.Embed.compileFile "examples/Tests/fixtures/arity.leanjs"
  return group "leanjs_file%" [
    it "compiles at build time to what the run-time path gives"
      (atRun.toOption == some reversiAtBuild && has reversiAtBuild "const update"),
    it "a check failure names the file (a build error under leanjs_file%)"
      (match bad with | .error e => has e "arity.leanjs" && has e "double" | .ok _ => false)
  ]

def main : IO UInt32 := do
  IO.println "── LeanJs pure tests ─────────────────────────────────────"
  let pureCode ← lspecIO pureSpecs

  IO.println ""
  IO.println "── LeanJs end-to-end (node) ──────────────────────────────"
  let mut leaves : List LSpec := []
  for c in nodeCases do
    leaves := leaves ++ [(← runNodeCase c)]
  let nodeCode ← lspecIO (group "node exec" leaves)

  IO.println ""
  IO.println "── LeanJs dual-flavour parity ────────────────────────────"
  let dualCode ← lspecIO dualSpecs

  IO.println ""
  IO.println "── LeanJs `lean --run` ───────────────────────────────────"
  let mut leanLeaves : List LSpec := []
  for c in leanRunCases do
    leanLeaves := leanLeaves ++ [(← runLeanCase c)]
  let leanCode ← lspecIO (group "lean --run" leanLeaves)

  IO.println ""
  IO.println "── LeanJs `include` resolution ───────────────────────────"
  let incCode ← lspecIO (group "include" [← runIncludeSpec])

  IO.println ""
  IO.println "── LeanJs ergonomics ─────────────────────────────────────"
  let mut ergLeaves : List LSpec := [ergonomicSpecs]
  for c in ergonomicNodeCases do
    ergLeaves := ergLeaves ++ [(← runNodeCase c)]
  let ergCode ← lspecIO (group "ergonomics" ergLeaves)

  IO.println ""
  IO.println "── LeanJs JavaScript coverage ────────────────────────────"
  let mut covLeaves : List LSpec := [coverageSpecs]
  for c in coverageNodeCases do
    covLeaves := covLeaves ++ [(← runNodeCase c)]
  let covCode ← lspecIO (group "coverage" covLeaves)

  IO.println ""
  IO.println "── LeanJs types through Lean ─────────────────────────────"
  let typedCode ← lspecIO (← typedSpecs)

  IO.println ""
  IO.println "── LeanJs compiled at build time ─────────────────────────"
  let embedCode ← lspecIO (← embedSpecs)

  return pureCode + nodeCode + dualCode + leanCode + incCode + ergCode + covCode + typedCode + embedCode
