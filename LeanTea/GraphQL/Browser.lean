module

public import LeanTea.GraphQL.Op

public section

/-! # The GraphQL client for the browser, from the same declarations

```lean
def user : GraphQL.Query UserArgs User := ⟨"user"⟩
def messages : GraphQL.Subscription NoArgs Message := ⟨"messages"⟩

def client : Except String String :=
  GraphQL.browserClient [user.browser, messages.browser]
```

The result is a script that defines `api`. An app writes no GraphQL and no
code for the protocol:

```js
const u = await api.user({ id: 1 })     // a User, or it throws
const stop = api.messages({}, m => show(m), error => …)
```

Values are in the JSON that `ToJson` writes and `FromJson` reads, unions
too, so they can go on to any other part of the app. A thrown error has
the server's as `errors`. -/

namespace LeanTea.GraphQL

open Lean (Json)
open LeanTea.Schema (Ty Decl Field)

/-- An operation as the script needs it. -/
structure BrowserOp where
  name     : String
  kind     : OpKind
  document : String
  /-- Where in the result the unions are; see `assets/graphql.js`. -/
  shape    : Json
  /-- For `LeanJs.TypeCheck`. -/
  stub     : String

/-- `null` when there is no union in a `t`. Only for types that `document`
    has accepted, which do not contain themselves. -/
private partial def shapeOf (decls : List Decl) : Ty → Json
  | .scalar _ => .null
  | .optional t => shapeOf decls t
  | .list t => match shapeOf decls t with
    | .null => .null
    | s => .arr #[s]
  | .named n => match decls.find? (·.name == n) with
    | some (.record _ fs) =>
      match fs.filterMap fun f => match shapeOf decls f.ty with
        | .null => none
        | s => some (f.name, s) with
      | [] => .null
      | fs => Json.mkObj [("f", Json.mkObj fs)]
    | some (.union _ cs) =>
      let cases := cs.zipIdx.map fun (c, i) =>
        let fields := c.fields.map fun f => Json.arr #[.str (caseKey i f.name), .str f.name, shapeOf decls f.ty]
        (Schema.caseTypeName n c.name, Json.arr #[.str c.name, .bool c.positional, .arr fields.toArray])
      Json.mkObj [("u", Json.mkObj cases)]
    | _ => .null

/-- A type as Lean writes it. -/
private def leanType : Ty → String
  | .scalar .bool => "Bool" | .scalar .nat => "Nat" | .scalar .int => "Int"
  | .scalar .float => "Float" | .scalar .string => "String"
  | .optional t => s!"(Option {leanType t})"
  | .list t => s!"(List {leanType t})"
  | .named n => n

/-- The operation for `browserClient`, or why GraphQL cannot say it. -/
def Op.browser (op : Op kind α β) [Schema α] [Schema β] : Except String BrowserOp := do
  return {
    name := op.name, kind, document := ← op.document
    shape := shapeOf (Schema.declsOf β) (Schema.ty β)
    stub := s!"  «{op.name}» : {leanType (Schema.ty α)} → Async {leanType (Schema.ty β)}" }

private def runtime : String := include_str "../assets/graphql.js"

/-- A value as JavaScript that can stand in a `<script>`: with no `<` there
    is no `</script>` or `<!--`. In JSON a `<` is always inside a string. -/
private def embed (j : Json) : String := j.compress.replace "<" "\\u003c"

/-- Names that a script cannot give to a `const` of its own. -/
private def jsReserved : List String := [
  -- the language
  "arguments", "await", "break", "case", "catch", "class", "const", "continue", "debugger", "default",
  "delete", "do", "else", "enum", "eval", "export", "extends", "false", "finally", "for", "function", "if",
  "implements", "import", "in", "instanceof", "interface", "let", "new", "null", "package", "private",
  "protected", "public", "return", "static", "super", "switch", "this", "throw", "true", "try", "typeof",
  "var", "void", "while", "with", "yield",
  -- what a page has and does not let go of
  "Infinity", "NaN", "undefined", "window", "document", "location", "top", "chrome",
  -- what `assets/graphql.js` uses, and would no longer find
  "Array", "Error", "JSON", "Map", "Object", "String", "URL", "WebSocket", "console", "fetch"]

private def checkClientName (name : String) : Except String Unit := do
  Schema.checkNames "client" [name]
  if jsReserved.contains name then throw s!"client: \"{name}\" already means something in JavaScript"

/-- The script that defines `name` with a function for each operation. It
    has no `</script>` in it, whatever is in `ops` and `url`, so it can go
    into a page as it is. -/
def browserClient (ops : List (Except String BrowserOp)) (url : String := "/graphql")
    (name : String := "api") : Except String String := do
  let ops ← ops.mapM id
  checkClientName name
  Schema.GraphQL.checkNames s!"operations of {name}" (ops.map (·.name))
  let kind : OpKind → String
    | .query => "query" | .mutation => "mutation" | .subscription => "subscription"
  let list := Json.arr <| (ops.map fun op => Json.mkObj
    [("name", .str op.name), ("kind", .str (kind op.kind)), ("document", .str op.document),
     ("shape", op.shape)]).toArray
  return s!"const {name} = {runtime.trimAscii}({embed (.str url)}, {embed list});\n"

/-- What `LeanJs.TypeCheck` needs in its prelude to check the calls of a
    `.leanjs` page against the Lean types: `api.user : UserArgs → Async User`.
    The argument and result types must be in scope there by their short
    names. Queries and mutations only: LeanJs has no type for a callback
    that is called again and again. -/
def browserStubs (ops : List (Except String BrowserOp)) (name : String := "api") : Except String String := do
  let ops ← ops.mapM id
  checkClientName name
  let stubs := (ops.filter (·.kind != .subscription)).map (·.stub)
  let type := s!"{name}Operations"
  return "\n".intercalate
    ([s!"structure «{type}» where"] ++ stubs ++ ["  deriving Inhabited", s!"opaque «{name}» : «{type}»"])

end LeanTea.GraphQL
