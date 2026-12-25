module

public import LeanTea.GraphQL.Api
public import Lean.Data.Json.FromToJson

public section

/-! # One declaration of an operation, for the server and the client

```lean
def user : GraphQL.Query UserArgs User := ⟨"user"⟩

-- server
def api : GraphQL.Api where
  query := [user.serve fun a => findUser a.id]

-- client
let u ← client.call user { id := 1 }
```

The types are the declaration: the client's document asks for every field
of the result type, and its variables are the fields of the argument type.
For somebody else's server, write the structures with the fields you want
of it; the server may well have more. -/

namespace LeanTea.GraphQL

open Lean (Json ToJson FromJson)
open LeanTea.Schema (Ty Decl Field)

/-- The root field `name`, with the fields of the structure `α` as its
    arguments and a result of type `β`. -/
structure Op (kind : OpKind) (α β : Type) where
  name : String

abbrev Query := Op .query
abbrev Mutation := Op .mutation
abbrev Subscription := Op .subscription

/-- The arguments of a field that has none: `def users : Query NoArgs (List User)`,
    called with `{}`. -/
structure NoArgs where
  deriving Inhabited, Repr

instance : ToJson NoArgs := ⟨fun _ => Json.mkObj []⟩
instance : FromJson NoArgs := ⟨fun _ => .ok {}⟩
instance : Schema NoArgs := ⟨.named "NoArgs", [.record "NoArgs" []]⟩

section Serve
variable [FromJson α] [Schema α] [ToJson β] [Schema β]

/-- The server's side of the operation, for `Api.query`. -/
def Query.serve (op : Query α β) (f : α → IO β) : RootField := .typed op.name f

/-- For `Api.mutation`. -/
def Mutation.serve (op : Mutation α β) (f : α → IO β) : RootField := .typed op.name f

/-- For `Api.subscription`. -/
def Subscription.serve (op : Subscription α β) (f : α → IO (Source β)) : StreamField := .typed op.name f

end Serve

/-! ## What the client sends -/

/-- Two cases of a union may have a field of one name with two types, which
    a selection cannot ask for under that name (§5.3.2). So each case's
    fields are asked for under names of their own. -/
def caseKey (case_ : Nat) (field : String) : String := s!"c{case_}_{field}"

/-- Whether a case's arguments have no names. Lean's JSON has them by
    position then: a list, or for a single one the value alone. -/
def positional (fs : List Field) : Bool :=
  !fs.isEmpty && fs.map (·.name) == (List.range fs.length).map (s!"field{· + 1}")

/-- Everything there is to select in a `t`: `" { id name }"`, or nothing
    for a scalar. `inside` are the types around it. -/
private partial def selection (decls : List Decl) (inside : List String) : Ty → Except String String
  | .scalar _ => return ""
  | .optional t | .list t => selection decls inside t
  | .named n => do
    if inside.contains n then
      throw s!"{n} contains itself, so a selection of all its fields has no end"
    let field (key : String) (f : Field) : Except String String := do
      let alias_ := if key == f.name then "" else s!"{key}: "
      return s!" {alias_}{f.name}{← selection decls (n :: inside) f.ty}"
    match decls.find? (·.name == n) with
    | some (.enum ..) => return ""
    | some (.record _ fs) =>
      return " {" ++ String.join (← (Schema.GraphQL.objectFields fs).mapM fun f => field f.name f) ++ " }"
    | some (.union _ cs) =>
      let cases ← cs.zipIdx.mapM fun ((c, fs), i) => do
        if fs.isEmpty then return ""
        return s!" ... on {Schema.caseTypeName n c} \{{String.join (← fs.mapM fun f => field (caseKey i f.name) f)} }"
      return " { __typename" ++ String.join cases ++ " }"
    | none => throw s!"{n} has no declaration"

/-- The operation as GraphQL text: its variables, and every field of `β`.

    `query user($id: Int!) { user(id: $id) { id name } }` -/
def Op.document (op : Op kind α β) [Schema α] [Schema β] : Except String String := do
  let (args, argDecls) := argsOf α
  let decls := Schema.declsOf β
  Schema.GraphQL.checkNames "operations" [op.name]
  Schema.GraphQL.checkNames s!"arguments of {op.name}" (args.map (·.name))
  Schema.GraphQL.check decls
  if let some n := argDecls.findSome? fun | .union n _ => some n | _ => none then
    throw s!"{n} is a union, which GraphQL does not allow in an argument"
  let vars := args.map fun a => s!"${a.name}: {inputRef argDecls a.ty}"
  let given := args.map fun a => s!"{a.name}: ${a.name}"
  let parens (xs : List String) := if xs.isEmpty then "" else "(" ++ ", ".intercalate xs ++ ")"
  let kindName := match kind with
    | .query => "query" | .mutation => "mutation" | .subscription => "subscription"
  return s!"{kindName} {op.name}{parens vars} \{ {op.name}{parens given}{← selection decls [] (Schema.ty β)} }"

/-! ## What comes back -/

/-- The answer for a `t` in the form that `FromJson` reads. Only unions
    differ: Lean writes the case as a key, GraphQL as `__typename`. -/
private partial def toLean (decls : List Decl) : Ty → Json → Except String Json
  | .scalar _, j => return j
  | .optional t, j => if j.isNull then return j else toLean decls t j
  | .list t, .arr xs => return .arr (← xs.mapM (toLean decls t))
  | .list _, _ => throw "a list was expected"
  | .named n, j => do
    let fields (key : String → String) (fs : List Field) : Except String (List (String × Json)) :=
      fs.mapM fun f => do
        let v := (j.getObjVal? (key f.name)).toOption.getD .null
        return (f.name, ← (toLean decls f.ty v).mapError fun e => s!"{n}.{f.name}: {e}")
    match decls.find? (·.name == n) with
    | some (.record _ fs) =>
      unless j matches .obj _ do throw s!"an object ({n}) was expected"
      return Json.mkObj (← fields id fs)
    | some (.union _ cs) =>
      let t ← j.getObjValAs? String "__typename"
      let some ((c, fs), i) := cs.zipIdx.find? fun ((c, _), _) => Schema.caseTypeName n c == t
        | throw s!"{t} is not a case of {n}"
      if fs.isEmpty then return .str c
      let vs ← fields (caseKey i) fs
      let payload := if positional fs
        then match vs with
          | [(_, v)] => v
          | vs => .arr (vs.map (·.2)).toArray
        else Json.mkObj vs
      return Json.mkObj [(c, payload)]
    | _ => return j

/-- An error a GraphQL server reported (§7.1.2). -/
structure Error where
  message : String
  /-- Where in the result: field names and list positions. -/
  path : List Json := []
  /-- Whatever else the server says, `code` often among it. -/
  extensions : Json := .null
  deriving Inhabited

instance : ToString Error where
  toString e := if e.path.isEmpty then e.message
    else e.message ++ " (at " ++ ".".intercalate (e.path.map fun | .str s => s | j => j.compress) ++ ")"

/-- What a server answered. It can be a value and errors both, when the
    errors are in fields that may be null. -/
structure Reply (β : Type) where
  data   : Option β
  errors : List Error := []

/-- The value; any error is thrown. -/
def Reply.get (r : Reply β) : IO β :=
  match r with
  | { data := some b, errors := [] } => return b
  | { errors, .. } => throw <| IO.userError <| "GraphQL: " ++
      if errors.isEmpty then "no data" else "; ".intercalate (errors.map toString)

/-- The errors in `errors`, or in the payload of a WebSocket `error`. -/
def Error.ofJson (j : Json) : List Error :=
  ((j.getArr?).toOption.getD #[]).toList.map fun e => {
    message := (e.getObjValAs? String "message").toOption.getD e.compress
    path := ((e.getObjValAs? (List Json) "path").toOption.getD [])
    extensions := (e.getObjVal? "extensions").toOption.getD .null }

/-- Read a response object. An error if it is not one, or if its data is
    not a `β`. -/
def Op.reply (op : Op kind α β) [Schema β] [FromJson β] (j : Json) : Except String (Reply β) := do
  let errors := Error.ofJson ((j.getObjVal? "errors").toOption.getD .null)
  let data := (j.getObjVal? "data").toOption
  if data.isNone && errors.isEmpty then throw "neither data nor errors"
  let v := (data.bind fun d => (d.getObjVal? op.name).toOption)
  match v with
  | none => if errors.isEmpty then throw s!"no \"{op.name}\" in the data" else return { data := none, errors }
  | some v =>
    let read : Except String β := do FromJson.fromJson? (← toLean (Schema.declsOf β) (Schema.ty β) v)
    match read with
    | .ok b => return { data := some b, errors }
    | .error e => if errors.isEmpty then throw s!"{op.name}: {e}" else return { data := none, errors }

end LeanTea.GraphQL
