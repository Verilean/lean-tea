# LeanJs — a Lean-shaped subset that compiles to JavaScript

LeanJs is a small expression language with Lean-style surface syntax
that compiles to plain JavaScript (no runtime required) and — for the
pure, FFI-free fragment — *also* runs through the real Lean compiler
via `lean --run`. Two backends, one source.

```
        ┌── LeanJs.Parser ──► Ast ──► Codegen ──► JS ──► node
source ─┤
        └── LeanJs.Parser ──► Ast ──► LeanEmit ─► Lean ─► lean --run
```

This README is the language reference. For the design story and the
"why parser combinators" rationale, see `docs/08-fay-style.md`. For a
full worked program, see `docs/09-reversi.md` and
`examples/Reversi/Game.leanjs`.

---

## At a glance

```text
-- examples/Hello.leanjs
def double(x) := x * 2
def main := double(21)        -- → 42
```

```bash
$ lake exe leanjs_spec        # runs every pure case through node + lean --run
$ lake exe reversi_serve      # loads + compiles a real .leanjs at startup
```

Files in this directory:

| File             | Role                                                  |
|------------------|-------------------------------------------------------|
| `Ast.lean`       | Abstract syntax — `Expr`, `TopDef`, `Program`         |
| `Parser.lean`    | Lean-shaped surface → `Ast` (parser combinators)      |
| `JsParser.lean`  | JS-shaped surface → `Ast` (same target, different skin)|
| `Codegen.lean`   | `Ast` → JS (via `LeanTea.Js.Expr` so it composes)     |
| `Eval.lean`      | Tree-walking interpreter (used for cross-checks)      |
| `LeanEmit.lean`  | `Ast` → real Lean source for `lean --run`             |
| `Check.lean`     | arity, fields, names, order of definitions, `match`   |
| `Typed.lean`     | typed pure rules → Lean, checked by Lean's elaborator |
| `Embed.lean`     | `leanjs_file% "x.leanjs"`: compiled when Lean builds  |

---

## Grammar

```text
Program ::= TopDef*

TopDef  ::= 'def' ident ('(' params ')')? (':' Type)? ':=' Expr
         |  'async' 'def' ident ('(' params ')')? ':=' Expr
         |  'extern' 'js' '"' raw-js '"' ident
         |  'inductive' ident 'where' ('|' Ctor)+
         |  'class' ident 'where' ident+
         |  'instance' ident ident 'where' Method (',' Method)*

Ctor    ::= ident ('(' Param (',' Param)* ')')?
Method  ::= ident ':=' Expr
Param   ::= ident (':' Type)?        -- type annotation optional
Type    ::= TypeAtom+ (('→' | '->') Type)?   -- Float, Array Foe, Float → Bool
TypeAtom::= ident | '(' Type ')'

Expr    ::= 'let' ident ':=' Expr ';' Expr
         |  'if' Expr 'then' Expr 'else' Expr
         |  'fun' '(' params ')' '=>' Expr
         |  'match' Expr 'with' ('|' Pattern '=>' Expr)+
         |  'await' App
         |  Or

Pattern ::= ident ('(' ident (',' ident)* ')')?

Or      ::= And  ('||' And)*
And     ::= Eq   ('&&' Eq)*
Eq      ::= Cmp  (('=='|'!=') Cmp)*
Cmp     ::= Add  (('<'|'<='|'>'|'>=') Add)*
Add     ::= Mul  (('+'|'-') Mul)*
Mul     ::= App  (('*'|'/'|'%') App)*
App     ::= Atom ( '(' Expr (',' Expr)* ')'
                 | '.' ident
                 | '[' Expr ']' )*
Atom    ::= NUMBER | STRING | ArrayLit | ObjectLit | '(' Expr ')' | IDENT

ArrayLit ::= '[' (Expr (',' Expr)*)? ']'
ObjectLit::= '{' (ident ':' Expr (',' ident ':' Expr)*)? '}'
```

`--` starts a line comment, ended by newline or EOF.

Reserved words: `let in if then else fun def inductive where match
with async await extern js class instance`.

---

## Expressions

### Literals

```text
42            -- number (Int) — emits 42
-7            -- numbers can be signed
0xff          -- hex literal — emits 255
3.14          -- float (text copied verbatim — no rounding at parse)
"hello"       -- string — emits "hello"; escapes \n \t \r \" \\, may span lines
`a ${x} b`    -- template literal — emits `a ${x} b`; escapes \` \$ \\ \n \t \r
/a+b/gi       -- regex literal — emitted as written
true / false  -- boolean — emits true / false
null          -- null — emits null
[1, 2, 3]     -- array literal — emits [1,2,3]
{x: 1, y: 2}  -- object literal — emits {x:1,y:2}
{"a-b": 1, [k]: v, x}  -- quoted key, computed key, shorthand
[...xs, 4]    -- spread in an array literal
{...o, k: v}  -- spread in an object literal — emits ({...o,k:v})
{ p with y := 5 }  -- copy of p with y replaced — emits ({...p,y:5})
```

`{ p with f := v, … }` is the functional way to "change" a record:
`p` is left alone and a new object comes back (Lean's own structure
update syntax, so it also round-trips through `LeanEmit` / `Eval`).
`f: v` is accepted too.

### Variables and access

```text
x             -- variable reference
arr[i]        -- index — emits arr[i]
obj.field     -- dot access — emits obj.field
obj?.field    -- optional chain — emits obj?.field; hops chain: o?.a?.b, o?.a.b
f(a, b)       -- call — emits f(a,b)
f(...xs)      -- spread arguments (also `new C(...xs)`)
new C(a, b)   -- constructor — emits new C(a,b)
!cond         -- logical not — emits (!cond)
typeof x      -- emits (typeof x)
```

`.field` and `?.field` require identifier-shaped names. For dynamic
property access use `obj["some key"]`.

### Assignment

```text
obj.field := value      -- emits (obj.field = value)
arr[i]    := value      -- emits (arr[i]    = value)
x <- value              -- `<-` is the same assignment (older spelling)
```

`:=` assigns anywhere an expression can go — a `do` statement, an
`if` branch, a lambda body.

`x += e` (and `-=`, `*=`, `/=`, `%=`) is `x := x + e`, for the same
left sides. There is no `x++` / `x--` (`--` starts a comment): write
`x += 1`. The left side is evaluated twice, so `a[next()] += 1` calls
`next` twice — bind the index first.

The assignment expression evaluates to the RHS, so it composes
inside `let _ := … ;` to chain side effects:

```text
def tick() :=
  let _ := state.count <- state.count + 1;
  let _ := renderer.render(scene, cam);
  null
```

For named refs prefer `Ref`-shaped helpers via `extern js`:

```text
extern js "(v) => ({v})"             mkRef
extern js "(r) => r.v"               getRef
extern js "(r, v) => (r.v = v)"      setRef
```

### Operators

By precedence (lowest first):

| Level | Operators              | Notes                          |
|-------|------------------------|--------------------------------|
| 1     | `\|\|`                 | logical OR (left-assoc)        |
| 2     | `&&`                   | logical AND                    |
| 3     | `==` `!=` `===` `!==`  | equality (loose / strict)      |
| 4     | `<` `<=` `>` `>=`      | comparison                     |
| 5     | `+` `-`                | arithmetic add / subtract      |
| 6     | `*` `/` `%`            | multiply / divide / modulo     |

Unary minus works on any operand (`-x`, `-f(y)`, `-(a + b)`) and
binds tighter than `*`. A `-` directly before a digit stays part of
the number literal (`-7`). In space application `f -x` still means
`f - x`; write `f(-x)`.

`==` / `!=` emit JS loose equality; `===` / `!==` emit strict
equality. On the Lean side (`LeanEmit`, `Typed`) both are `BEq`. `Eval`
follows JavaScript: `"1.0" == 1` and `"0x1" == 1` are true (the string
goes through ToNumber), `===` between a string and a number is false.
It trims the same whitespace JavaScript does (including no-break space
and the byte-order mark). Where its exact integers and JavaScript's
doubles could disagree — a value beyond ±2^53 on either side, a
fraction with more significant digits than a double keeps, or a value
below 10^-300 in magnitude (`"1e-324"` is 0 in JavaScript; subnormals
such as `"5e-324"` are refused too) — it is an error there rather than
a guess.

### `let`

```text
let x := 1 + 2;
x * 10
```

emits

```js
((x) => x * 10)(1 + 2)
```

`let` is expression-shaped (an IIFE). For a reassignable binding, use
`let mut` inside a `do` block (see *do blocks* below).

### Destructuring

```text
let {a, b: c, d = 0} := obj;   -- fields; `b: c` renames, `d = 0` is a default
let {id, ...props} := obj;     -- `...props`: the other fields, as a new object
let [x, _, y = 1, ...rest] := xs;   -- elements; `_` skips one, `...rest` takes the tail
let {pos: {x, y}} := e;        -- patterns nest
def f({x, y}, [h, ...t]) := …  -- in parameters, also `fun ({x}) => …`
```

Destructuring is sugar: the parser turns it into ordinary `let`s
(`const a = obj.a; …` in a `do` block), so `Check`, `Eval` and `Typed`
see plain code and the names it binds are in scope as usual. The
value is evaluated once, into a hidden `__dN` (a parameter pattern
becomes a hidden `__pN` parameter); a plain variable is read directly
unless the pattern rebinds its name (`let {a: o} := o`). Each property
or element is read once, as in JavaScript: one with a default or a
nested pattern goes into a hidden name first, so a getter runs once.
A default applies when the value is `undefined`. `let mut` takes a
plain name only. An object rest lowers to `Object.fromEntries` over
`Object.keys(obj)` minus the named keys, so those are not read again.

The hidden names the compiler introduces — `__dN`, `__pN` and `__k` for
destructuring, `__m` for a `match`, `__rec` for a record constructor —
all start with `__`, and a program may not name anything that way (a
parse error says so), so they can never capture or shadow your names.
Fields and object keys (`win.__state`, `{__tag: 1}`) are not affected.

### `do` blocks — statements, loops, mutation

`do` introduces a statement block (a synchronous IIFE). Inside it you
get the imperative constructs that don't fit the pure expression core:

```text
def drawGrid(ctx, w, h) := do
  let mut n := 0;
  for x in range(0, w, 32) do
    for y in range(0, h, 32) do (
      fillRect(ctx, x, y, 30, 30);
      n := n + 1
    );
  n
```

- `let x := e;` / `let mut x := e;` — `const` / reassignable `let`
- `x := e` — reassignment (of a `let mut` local or an object field)
- `for v in xs do <stmt>` — for-of over an array; numeric ranges use a
  `range(lo, hi, step)` helper, so one loop form covers everything
- `while c do <stmt>` — statement loop
- multiple statements in a loop/branch body go in parentheses `( … ; … )`
  (`if c then (a := 1; b := 2)`; a nested `do` also works)
- the final statement (no trailing `;`) is the block's value

A nested `do` or parenthesised sequence in statement position is
emitted as a plain `{ … }` block, not another IIFE, so loop bodies
don't allocate a closure per iteration.


### `try` / `catch` / `finally`

```text
def load(s) := do
  let mut v := 0;
  try v := JSON.parse(s) catch e => console.warn(e.message);
  try (send(v); log("sent")) catch _ => retry() finally close();
  v
```

The shape is Lean's: `try` *s* `catch` *e* `=>` *h* `finally` *f*.
Each part is one statement or a parenthesised `( a; b )` sequence;
`catch` or `finally` may be left out (not both), and `catch _ =>`
drops the binder. It emits `try{…}catch(e){…}finally{…}`; at the
tail of a block, the value of whichever part finishes is the block's
value. Used as an expression (`let x := try … catch e => …;`) it runs
in an IIFE, which cannot `await` — in an `async def`, write `try` as a
statement. `Eval`, `LeanEmit` and `Typed` refuse it (JavaScript only).


### `return`, `break`, `continue`, `throw`

```text
def firstNeg(xs) := do
  for x in xs do (if x < 0 then return x);
  return 0

def sumOdd(n) := do
  let mut s := 0;
  for i in range(1, n + 1, 1) do (
    if i % 2 == 0 then continue;
    if s > 100 then break;
    s += i);
  s

def div(a, b) := do
  if b == 0 then throw new Error("by zero");
  a / b
```

They are statements, written as in Lean. `return e` (or a bare
`return`) leaves the innermost function: the `def`, `fun` or `async
def` whose body the `do` block is. A `do` block used as a value
(`let v := (do …);`) compiles to its own function, so a `return` in it
gives `v` its value. `break` / `continue` act on the innermost `for` /
`while` in the same function. `Check` rejects them in value position
(`g(return x)`) and `break` / `continue` outside a loop. `throw e` is a
statement too; used as a value it runs in an IIFE. A `match` arm may be
`| "stop" => break`. All four are JavaScript only (`Eval`, `LeanEmit`
and `Typed` refuse them).

`switch` is not in the language: `match` on string or number literals,
with a `_` arm, does the same.

### Regex literals

`/body/flags` is a regex literal wherever an operand can start (an
argument, a `let` value, after an operator), so `x / 2 / y` stays
division. The literal ends at the first `/` that isn't escaped (`\/`)
or inside a class (`[/]`), may not span lines, and is emitted as
written. In space application write `f(/re/)`, not `f /re/`.

### Lines and top-level forms

Space application (`f a b`) may continue onto the next line, but a
token at **column 0** always starts a new top-level form. So

```text
def boot() := raf(frame)
boot()
```

is a definition followed by a boot call — not `raf(frame, boot)`.

`async def` bodies are statement blocks too (no `do` keyword needed), so
`await`, `for`, and `let mut` compose there directly.

### `if / then / else`

```text
if x == 0 then "zero" else "nonzero"
```

emits a ternary `(x == 0) ? "zero" : "nonzero"`. The `else` branch
may be left out; it is then `null`, which in a statement block means
"do nothing":

```text
def tick(p) := do
  if p.hp <= 0 then p.dead := true;
  if p.dead then (respawn(p); log("respawned"));
  p
```

### `fun`

```text
fun (a, b) => a + b
```

emits `((a, b) => { return a + b; })`. Arrow expressions are always
parenthesized so they're safe to use as a call target inline.

### `await`

```text
def fetchPage := await get("/page")
```

emits `await get("/page")`. Only meaningful inside the body of an
`async def`. Awaitable values come from `extern js` (your binding to
`fetch`, a Promise factory, etc.).

### `match` over `inductive`

```text
inductive Color where
  | RGB(r, g, b)
  | Gray(v)
  | Hex(s)

def name(c) :=
  match c with
    | RGB(r, g, b) => "rgb"
    | Gray(v)      => "gray"
    | Hex(s)       => "hex"
```

A constructor of arity `n` emits as

```js
const RGB = (r, g, b) => ({tag: "RGB", $0: r, $1: g, $2: b});
const Gray = (v)      => ({tag: "Gray", $0: v});
const Hex  = (s)      => ({tag: "Hex",  $0: s});
```

Zero-arity constructors are values, not factories:

```text
inductive Maybe where
  | None
  | Some(v)
```

emits `const None = {tag: "None"};` and `const Some = (v) => ({tag:
"Some", $0: v});`. So you write `None` (not `None()`) for the value
and `Some(42)` to construct.

Patterns nest, and can also be literals, variables or `_`:

```text
def describe(o) := match o with
  | Some(Rect(w, h)) => w * h
  | Some(Circle(r))  => 3 * r * r
  | Some(_)          => 0
  | None             => -1

def fib(n) := match n with | 0 => 0 | 1 => 1 | k => fib(k - 1) + fib(k - 2)
```

A bare name in a pattern is a **constructor if it starts with an
uppercase letter** (`None`) and a variable otherwise (`k`); a name
followed by `( … )` is always a constructor.

`match` lowers to a chain of ternaries: each branch tests the `tag`
fields along its pattern (`__m.tag == "Some" && __m.$0.tag == "Rect"`)
and binds its variables to the matching `$k` paths.

`LeanJs.Check` makes `match` safe:

- every constructor in a pattern must be declared, with the right
  number of fields (`unknown constructor `Rectt` (did you mean `Rect`?)`);
- the arms must be **exhaustive**. A gap is reported as the missing
  pattern — ``in `def describe`: `match` is missing a case: `Some(Circle(_))` `` —
  and a match on string / number literals needs a `_` or variable arm.

---

## Top-level forms

### `def`

```text
def square(x) := x * x
def pi := 314 / 100             -- parameter list is optional
def ratio(a, b) : Int := a / b  -- optional return-type annotation
```

A `def` with no params emits as a `const` value (eagerly evaluated).
With params it emits as an arrow:

```js
const square = (x) => { return x * x; };
const pi     = 314 / 100;
const ratio  = (a, b) => { return a / b; };
```

The return-type and per-param `: Type` annotations are written as in
Lean (`Float`, `Array Foe`, `Float → Float → Bool`). JavaScript ignores
them; `LeanJs.Check` uses a parameter's record type to check its fields
(`f : Foe` makes `f.hpp` an error); `LeanJs.Typed` hands them to Lean,
which checks the whole definition (see *Types through Lean* below);
`LeanEmit` defaults a missing one to `Int`.

Top-level `def main := …` is the conventional entry point used by
the bilingual test runners (its value is printed).

### `async def`

```text
async def page(url) := await fetch(url)
```

emits

```js
const page = async (url) => { return await fetch(url); };
```

Caller must `await` it. Inside an `async def`, `await` can be used
anywhere an expression is.

### `extern js` — the FFI

```text
extern js "(n) => Array(n).fill(0)" mkArray
extern js "(a, b) => '' + a + b" concat
```

binds the named identifier to a raw JS expression. The string is
spliced into the output **verbatim** — LeanJs does not parse or
validate it. Usage looks like an ordinary call:

```text
def init := mkArray(64)
```

emits

```js
const mkArray = (n) => Array(n).fill(0);
const init    = mkArray(64);
```

`extern` is how you reach `console.log`, `Math`, `fetch`, DOM
helpers, anything else from the host.

> **`globalThis.X` for global names.** A naive `extern js "document"
> document` emits `const document = document;` and crashes at module
> load (the LHS local shadows the global it tried to alias, hitting
> the temporal-dead-zone trap). Use `extern js "globalThis.document"
> document` to break the cycle.

> **Bilingual restriction:** `LeanEmit` can't translate `extern js`
> to Lean (the right-hand side is opaque JS), so any program that
> uses an `extern` is JS-only. The spec runner tags those cases
> `(js only)`.

> **Arity checking:** LeanJs's pre-codegen pass (`LeanJs.Check`)
> reads the FFI source, extracts the param count from common arrow
> shapes (`(a, b) => …` and `n => …`), and verifies every call site
> uses the right arg count. Opaque FFIs (a bare `Math.max`, a name
> reference) skip the check.

### `import` — ES modules

```text
import * as THREE from "three"
import { GLTFLoader } from "three/addons/loaders/GLTFLoader.js"
import { VRMLoaderPlugin as VRMP } from "@pixiv/three-vrm"
```

Emits the corresponding `import * as …` / `import { … }` lines at
the top of the JS output. Required for ES-module entry points
(e.g. game / Three.js code that runs in the browser).

### `inductive`

```text
inductive Shape where
  | Rect(w, h)
  | Circle(r)

inductive Event where
  | Damaged(id : Float, amount : Float)   -- typed fields, for LeanJs.Typed
  | Downed
```

See *match* above for the dispatch story. Compare constructors with
`match`, not `==`: in JavaScript `==` on two constructed values
compares the objects, not what they hold.

A `match` in statement position (inside `do`) lowers to a chain of
`if`s, so its arms may reassign `let mut` locals like an `if` branch:

```text
def f(m) := do
  let mut n := 1;
  match m with
    | Idle => (n := 10)
    | Chase(s) => (let k := s * 2; n := n + k)
    | Dead => null;
  n
```

### `class` / `instance`

```text
class Show where
  show

instance Show Int where
  show := fun (n) => "Int:" + n

instance Show String where
  show := fun (s) => "String:" + s
```

`class` emits `const Show = {};`. Each `instance Show Int where m :=
…` emits `Show.Int = { show: …, … };`. Call sites resolve by
explicit qualification: `Show.Int.show(42)`.

There is no automatic dispatch by value type. The instance table is
a typed lookup convention, not a vtable.

---

## How values lower to JS

| LeanJs                 | JS                                         |
|------------------------|--------------------------------------------|
| `42`, `-7`             | `42`, `-7`                                 |
| `"hi"`                 | `"hi"`                                     |
| `[1, 2]`               | `[1, 2]`                                   |
| `{x: 1, y: 2}`         | `{x: 1, y: 2}`                             |
| `obj.field`            | `obj.field`                                |
| `arr[i]`               | `arr[i]`                                   |
| `f(a, b)`              | `f(a, b)`                                  |
| `a + b`                | `(a + b)`                                  |
| `a && b` / `\|\|`      | `(a && b)` / `(a \|\| b)`                  |
| `a == b`               | `(a == b)`                                 |
| `let x := v; body`     | `((x) => body)(v)`                         |
| `if c then a else b`   | `(c ? a : b)`                              |
| `fun (x) => e`         | `((x) => { return e; })`                   |
| `match e with …`       | `((__m) => __m.tag === "C" ? … : null)(e)` |
| `await e`              | `await e`                                  |
| `def main := …`        | `const main = …;` (or arrow if params)     |
| `async def …`          | `const … = async (…) => { return …; };`    |
| `extern js "raw" id`   | `const id = raw;`                          |

Programs end with `console.log(main)` so a `node program.js`
invocation prints the entry value — this is what `Reversi.compileGame`
and `leanjs_spec` rely on.

---

## The bilingual story

`LeanJs.LeanEmit` translates the same `Ast` to Lean source that the
real `lean --run` accepts. For programs that don't touch the FFI,
the two outputs (`node program.js` and `lean --run program.lean`) are
asserted byte-equal in `lake exe leanjs_spec`.

What flows through both ends:

- numbers, strings, arithmetic
- `let`, `if`, `fun`, application
- recursion (accumulator pattern; Reversi's `walkCap`, `countLoop`)
- top-level `def main := …` as entry point

What stays JS-only:

- anything that calls an `extern js` binding
- `await` / `async def` (no Lean equivalent in the harness)
- `inductive` / `match` are JS-only today

This is why Reversi's game logic compiles to JS and is served at
runtime, but the same source isn't smoke-tested with `lean --run` —
it uses `extern js` for `mkArray`, `arrGet`, `arrSet`, `sconcat`.

---

## What's *not* in the language

Deliberate omissions, with the rationale and the workaround:

| Missing             | Why                                                | Workaround                                   |
|---------------------|----------------------------------------------------|----------------------------------------------|
| Ternary `cond ? a : b` | `if c then a else b` is an expression and already emits a ternary; `?` stays reserved for `?.` | `if cond then a else b` |
| `switch`            | `match` on string / number literals covers it      | `match k with \| "a" => … \| _ => …`          |
| `x++` / `x--`       | `--` starts a comment                              | `x += 1` / `x -= 1`                          |
| Type checking       | not built in                                       | `LeanJs.Check` catches the cheap classes (see below); `LeanJs.Typed` has Lean check typed pure rules (`leanjs_compile --typed`) |
| Source maps         | none                                               | column-1 errors in node's stack trace        |

Things you *can* express now (since the imperative extension landed):

* `obj.field <- value` and `arr[i] <- value` — assignment expressions
* `new C(args)` constructor invocation
* `obj?.field` optional chaining
* template literals, destructuring, `...` spread, `===` / `!==`,
  computed and quoted object keys, `try` / `catch` / `finally`
  (see "Destructuring" and "`try`" below)
* `null`, `true`, `false`
* Hex literals `0xff`, float literals `3.14`
* `import * as X from "…"` and `import { a, b as c } from "…"`
* `def f() := …` — explicit 0-arity function (becomes a callable, not a value)
* Top-level expression statements for boot calls (`tick()` at the
  end of a `.leanjs` file)

The combination is enough to write Three.js / VRM game loops
directly in `.leanjs` — see `examples/Breezehollow/` for the worked
example (a pure `Physics.leanjs` plus a three.js shell).

## Checks and error messages

**Parse errors** point at the deepest position the parser reached —
usually the actual mistake, even inside a long `do` block — with the
source line and a caret:

```text
error at line 4, col 16: unexpected `;`
    let b := a + ;
                 ^
```

**`LeanJs.Check`** (run by `compileChecked`, the CLIs and the demo
servers) names the enclosing definition and reports:

- calls with the wrong number of arguments (known `def`s,
  constructors, `extern`s whose JS is an arrow);
- `Record { … }` with a missing or unknown field;
- unknown identifiers, with the closest name in scope —
  ``in `def step`: unknown identifier `heigthAt` (did you mean `heightAt`?)``.
  Standard JS / browser globals (`Math`, `document`, `fetch`, typed
  arrays, …) are known; anything else needs an `extern`;
- fields of top-level object literals:
  `def P := {x: 0, stamina: 100}` fixes `P`'s fields, so `P.stamna`,
  `P.y := 1` and `{ P with z := 1 }` are errors. An empty literal
  (`def keys := {}`) is a dictionary and isn't checked;
- fields of records: a parameter annotated with a record type
  (`def hurt(f : Foe) := { f with hpp := … }`), or a `let` bound to
  `Foe { … }` or to an update of one, has that record's fields;
- a value used before its definition. Every `def` is a JavaScript
  `const`, so code that runs as the module loads (a `def` without
  parameters, a top-level expression, and any function they call) may
  only use names defined above it —
  ``in `def A`: `K` is used before its definition (through `f`)``.
  Function bodies and lambdas may use later names.

## Types through Lean

`LeanJs.Typed` gives pure rules real types without a type checker in
LeanJs: it translates the program to Lean and lets Lean's elaborator
check it (nothing is run; the JavaScript still comes from `Codegen`).

| LeanJs                               | Lean                                      |
|--------------------------------------|-------------------------------------------|
| `record R where x : Float, …`        | `structure R where x : Float …`           |
| `inductive E where \| A(t : Float)`  | `inductive E where \| A (t : Float)`      |
| `def f(x : Float) : R := do …`       | `def f (x : Float) : R := Id.run do …`    |
| `let mut`, `for`, `if`, `match`, `x := e` in `do` | the same statements          |
| `[a, b]`, `xs[i]`                    | `#[a, b]`, `xs[i]!`                       |
| `R {x: 1}`, `{x: 1}`, `{ r with x := 2 }` | structure instances                  |
| `Math.sin`, `xs.concat(ys)` …        | a small prelude                           |

Parameters need types, and so do constants whose literal is an integer
but whose value is a `Float` (`def HERO_HP : Float := 100`). `null`,
`extern js`, `new`, `?.`, `...`, `try`, `async` and assignment to a field
are refused with a message. Template literals become Lean's `s!"…"`. Run it with `lake exe leanjs_compile file.leanjs
--typed` (`--lean` prints the generated Lean); `breezehollow_spec`
checks `examples/Breezehollow/Physics.leanjs` and `Combat.leanjs` this
way.

---

## Worked example — sumLoop, bilingual

```text
def sumLoop(i, acc) :=
  if i == 0 then acc
  else sumLoop(i - 1, acc + i)

def main := sumLoop(10, 0)
```

Compiles to JS:

```js
const sumLoop = (i, acc) => { return ((i == 0) ? acc : sumLoop((i - 1), (acc + i))); };
const main    = sumLoop(10, 0);
console.log(main);
```

…and to Lean:

```lean
partial def sumLoop (i : Int) (acc : Int) : Int :=
  if i == 0 then acc else sumLoop (i - 1) (acc + i)
def main : IO Unit := IO.println (sumLoop 10 0)
```

`lake exe leanjs_spec` runs both and asserts both print `55`.

---

## Where to look next

- [`LeanJs/COMPARISON.md`](COMPARISON.md) — LeanJs vs JS vs Lean,
  with side-by-side translation tables
- `docs/08-fay-style.md` — design rationale, scorecard, the
  bilingual claim
- `docs/09-reversi.md` — a full game written in this subset
- `docs/10-architecture.md` — where LeanJs fits in the bigger
  LeanTea picture
- `examples/Reversi/Game.leanjs` — pure-subset source, ~115 lines
- a `.leanjs` game source — imperative subset, ~200 lines
  with imports, mutation, `new`, optional chaining
- `examples/Tests/LeanJsSpec.lean` — the spec runner, with both
  layers (`node` and `lean --run`)
- `lake exe leanjs_spec` — the receipts, green or red
