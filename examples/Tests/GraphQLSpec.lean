import LeanTea.GraphQL
import LeanTea.Schema.Deriving
import LeanTea.LSpec

/-! # GraphQL: parse, validate, execute against derived schemas -/

open Lean (Json ToJson FromJson)
open LeanTea LeanTea.LSpec LeanTea.GraphQL

namespace GraphQLSpec

inductive Role where
  | admin | member
  deriving ToJson, FromJson, Schema

structure User where
  id    : Nat
  name  : String
  email : Option String
  role  : Role
  deriving ToJson, FromJson, Schema

inductive Shape where
  | circle (radius : Float)
  | rect (width height : Float)
  deriving ToJson, FromJson, Schema

structure UserArgs where
  id : Nat
  deriving FromJson, Schema

structure AddArgs where
  name : String
  deriving FromJson, Schema

structure Query where
  x : Nat
  deriving ToJson, Schema

structure BadArgs where
  __n : Nat
  deriving FromJson, Schema

structure Nothing where
  deriving ToJson, Schema

def users : List User := [
  { id := 1, name := "ada", email := some "ada@example.com", role := .admin },
  { id := 2, name := "bob", email := none, role := .member } ]

def api (added : IO.Ref Nat) : Api where
  query := [
    .const "users" (pure users),
    .typed "user" fun (a : UserArgs) => pure (users.find? (·.id == a.id)),
    .const "shapes" (pure [Shape.circle 1.5, .rect 2 3]),
    { name := "broken", ty := .optional (.scalar .string), run := fun _ => pure (.error "disk on fire") },
    { name := "mustName", ty := Schema.ty User, decls := Schema.decls User,
      run := fun _ => pure (.ok (Json.mkObj [("id", 3), ("name", .null), ("role", "admin")])) } ]
  mutation := [
    .typed "addUser" fun (a : AddArgs) => do
      added.modify (· + 1)
      pure ({ id := 3, name := a.name, email := none, role := .member } : User) ]

def run (q : String) (vars : Json := Json.mkObj []) (op : Option String := none) : IO String := do
  let added ← IO.mkRef 0
  return (← execute (api added) q vars op).compress

def apiSdl : String := "type Query {
  users: [User!]!
  user(id: Int!): User
  shapes: [Shape!]!
  broken: String
  mustName: User!
}

type Mutation {
  addUser(name: String!): User!
}

type User {
  id: Int!
  name: String!
  email: String
  role: Role!
}

enum Role {
  admin
  member
}

type ShapeCircle {
  radius: Float!
}

type ShapeRect {
  width: Float!
  height: Float!
}

union Shape = ShapeCircle | ShapeRect
"

/-- Nine fragments that each spread the next one ten times. -/
def bomb : String :=
  "{ users { ...f0 } }" ++ String.join ((List.range 9).map fun i =>
    s!" fragment f{i} on User \{" ++ String.join (List.replicate 10 s!" ...f{i + 1}") ++ " }")
    ++ " fragment f9 on User { id }"

def hasSub (s sub : String) : Bool := (s.splitOn sub).length > 1

/-- Send a raw request through the handler; give status and body. -/
def http (a : Api) (head : String) (body : String := "") : IO (Nat × String) := do
  let raw := head ++ s!"Host: x\r\nContent-Length: {body.utf8ByteSize}\r\n\r\n"
  let some req := Net.Http.parseRequest raw.toUTF8 body.toUTF8 | return (0, "unparsed")
  let h := handler a "/graphql" fun _ => pure Net.Http.Response.notFound
  let r ← h req
  return (r.status.code, String.fromUTF8! r.body)

def spec : IO LSpec := do
  let added ← IO.mkRef 0
  let a := api added
  let post ← http a "POST /graphql HTTP/1.1\r\nContent-Type: application/json\r\n"
    "{\"query\":\"query($i:Int!){user(id:$i){name}}\",\"variables\":{\"i\":1}}"
  let formPost ← http a "POST /graphql HTTP/1.1\r\nContent-Type: text/plain\r\n"
    "{\"query\":\"mutation{addUser(name:\\\"x\\\"){id}}\"}"
  let get ← http a "GET /graphql?query=%7Busers%7Bid%7D%7D HTTP/1.1\r\n"
  let getMutation ← http a "GET /graphql?query=mutation%7BaddUser(name%3A%22x%22)%7Bid%7D%7D HTTP/1.1\r\n"
  let badMutation ← execute a "mutation { addUser(name: \"x\") { nosuch } }"
  return group "GraphQL" [
    it "the schema in SDL comes from the Lean types" (a.sdl.toOption == some apiSdl),
    it "a type named like a root type is refused"
      (match ({ query := [.const "q" (pure ({ x := 1 } : Query))] } : Api).sdl with
       | .error e => hasSub e "reserved" | .ok _ => false),
    it "a root field or an argument with a bad name is refused, and so is an empty Query"
      (let bad (fs : List RootField) (why : String) := match ({ query := fs } : Api).sdl with
         | .error e => hasSub e why | .ok _ => false
       bad [.const "a b" (pure 1)] "not a valid name" && bad [.const "__x" (pure 1)] "__x"
         && bad [.const "x" (pure 1), .const "x" (pure 2)] "there twice"
         && bad [.typed "x" fun (a : BadArgs) => pure a.__n] "arguments of Query.x"
         && bad [] "at least one"),
    it "the null field of a type without fields can be asked for"
      ((← (execute { query := [.const "n" (pure ({} : Nothing))] } "{ n { _ __typename } }")).compress ==
        "{\"data\":{\"n\":{\"_\":null,\"__typename\":\"Nothing\"}}}"),
    it "only the selected fields come back"
      ((← run "{ users { name } }") == "{\"data\":{\"users\":[{\"name\":\"ada\"},{\"name\":\"bob\"}]}}"),
    it "arguments, aliases and variables"
      ((← run "query Q($i: Int!) { first: user(id: 1) { name } other: user(id: $i) { name email } }"
          (Json.mkObj [("i", 2)])) ==
        "{\"data\":{\"first\":{\"name\":\"ada\"},\"other\":{\"email\":null,\"name\":\"bob\"}}}"),
    it "a missing user is null, since the field is nullable"
      ((← run "{ user(id: 9) { name } }") == "{\"data\":{\"user\":null}}"),
    it "fragments and enum values"
      ((← run "{ users { ...u } } fragment u on User { id role }") ==
        "{\"data\":{\"users\":[{\"id\":1,\"role\":\"admin\"},{\"id\":2,\"role\":\"member\"}]}}"),
    it "a union is read with inline fragments and __typename"
      ((← run "{ shapes { __typename ... on ShapeCircle { radius } ... on ShapeRect { width } } }") ==
        "{\"data\":{\"shapes\":[{\"__typename\":\"ShapeCircle\",\"radius\":1.5},{\"__typename\":\"ShapeRect\",\"width\":2}]}}"),
    it "@skip and @include"
      ((← run "query($s: Boolean!) { users { id @skip(if: $s) name @include(if: false) } }"
          (Json.mkObj [("s", true)])) == "{\"data\":{\"users\":[{},{}]}}"),
    it "an unknown field is refused before anything runs"
      (hasSub (← run "{ users { nosuch } }") "Cannot query field \\\"nosuch\\\" on type \\\"User\\\""),
    it "…so a mutation that asks for one does not run" (hasSub badMutation.compress "nosuch" && (← added.get) == 0),
    it "a mutation runs and returns its selection"
      ((← run "mutation { addUser(name: \"cy\") { id name } }") ==
        "{\"data\":{\"addUser\":{\"id\":3,\"name\":\"cy\"}}}"),
    it "a missing required argument is an error"
      (hasSub (← run "{ user { name } }") "argument \\\"id\\\" of type \\\"Int!\\\" is required"),
    it "a resolver error is null in place, with the path"
      ((← run "{ broken }") ==
        "{\"data\":{\"broken\":null},\"errors\":[{\"message\":\"disk on fire\",\"path\":[\"broken\"]}]}"),
    it "a null in a non-null field makes the nearest nullable parent null"
      (hasSub (← run "{ mustName { id name } }") "\"data\":null"),
    it "a syntax error names line and column, and there is no data"
      ((← run "{ users {\n  name\n  !\n}}") == "{\"errors\":[{\"message\":\"Syntax Error 3:3: expected a name\"}]}"),
    it "two operations need a name to pick one"
      (hasSub (← run "query A { users { id } } query B { users { name } }") "Must provide operation name"),
    it "…and the named one runs"
      ((← run "query A { users { id } } query B { users { name } }" (Json.mkObj []) (some "A")) ==
        "{\"data\":{\"users\":[{\"id\":1},{\"id\":2}]}}"),
    it "POST /graphql with JSON runs the query"
      (post == (200, "{\"data\":{\"user\":{\"name\":\"ada\"}}}")) (toString post),
    it "a POST that is not application/json is refused (415), so a form cannot post a mutation"
      (formPost.1 == 415 && (← added.get) == 0),
    it "GET runs a query" (get == (200, "{\"data\":{\"users\":[{\"id\":1},{\"id\":2}]}}")) (toString get),
    it "GET refuses a mutation (405)" (getMutation.1 == 405 && (← added.get) == 0) (toString getMutation),
    it "a fragment that spreads itself is refused, directly or through another"
      (hasSub (← run "{ users { ...a } } fragment a on User { id ...a }") "within itself"
        && hasSub (← run "{ users { ...a } } fragment a on User { ...b } fragment b on User { ...a }") "within itself"),
    it "short fragments that expand to a huge query are refused"
      (hasSub (← run bomb) "selects more than"),
    it "brackets nested past the limit are a syntax error, not a stack overflow"
      (hasSub (← run ("{ user(id: " ++ String.ofList (List.replicate 1000000 '[') ++ ") { id } }")) "nested deeper"),
    it "a list of 100000 items parses"
      ((parse ("{ a(x: [" ++ String.ofList (List.replicate 100000 '1' |>.intersperse ',') ++ "]) }")).toOption.isSome),
    it "one key for two different fields is refused"
      (hasSub (← run "{ users { id id: name } }") "conflict"
        && hasSub (← run "{ user(id: 1) { id } user(id: 2) { id } }") "conflict"),
    it "a field no case of the union has is refused"
      (hasSub (← run "{ shapes { nosuch } }") "Cannot query field"
        && hasSub (← run "{ shapes { ... on ShapeCircle { width } } }") "Cannot query field"),
    it "a surrogate pair is one character, half of one is an error"
      ((parse "{ a(s: \"\\ud83d\\ude00\") }").toOption ==
          some { ops := [{ kind := .query, sel := [.field none "a" [("s", .str "😀")] [] []] }], frags := [] }
        && (parse "{ a(s: \"\\ud83d\") }").toOption.isNone),
    it "block strings and escapes parse"
      ((parse "{ a(s: \"\\u00e9\\n\", t: \"\"\"\n    x\n      y\n  \"\"\") }").toOption ==
        some { ops := [{ kind := .query, sel := [.field none "a"
          [("s", .str "é\n"), ("t", .str "x\n  y")] [] []] }], frags := [] })
  ]

end GraphQLSpec

def main : IO UInt32 := do lspecIO (← GraphQLSpec.spec)
