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

/-- Also a result, so it needs two names in the schema. -/
structure Filter where
  term : String
  role : Option Role
  deriving ToJson, FromJson, Schema

structure SearchArgs where
  filter : Filter
  tags   : List String
  limit  : Option Nat
  deriving FromJson, Schema

structure ShapeArgs where
  shape : Shape
  deriving FromJson, Schema

structure SumArgs where
  a : Nat
  b : Nat
  deriving FromJson, Schema

structure HalfArgs where
  x : Float
  deriving FromJson, Schema

structure CountArgs where
  n : Nat
  deriving FromJson, Schema

/-- Refuses what its schema cannot say. -/
structure Even where
  n : Nat
  deriving Schema

instance : FromJson Even where
  fromJson? j := do
    let n ← j.getObjValAs? Nat "n"
    if n % 2 == 0 then return { n } else throw "n is odd"

def hasSub (s sub : String) : Bool := (s.splitOn sub).length > 1

def users : List User := [
  { id := 1, name := "ada", email := some "ada@example.com", role := .admin },
  { id := 2, name := "bob", email := none, role := .member } ]

def api (added : IO.Ref Nat) : Api where
  query := [
    .const "users" (pure users),
    .typed "user" fun (a : UserArgs) => pure (users.find? (·.id == a.id)),
    .const "shapes" (pure [Shape.circle 1.5, .rect 2 3]),
    { name := "broken", ty := .optional (.scalar .string), run := fun _ => .ok (throw (IO.userError "disk on fire") : IO Json) },
    { name := "mustName", ty := Schema.ty User, decls := Schema.decls User,
      run := fun _ => .ok (pure (Json.mkObj [("id", 3), ("name", .null), ("role", "admin")])) } ]
  mutation := [
    .typed "addUser" fun (a : AddArgs) => do
      added.modify (· + 1)
      pure ({ id := 3, name := a.name, email := none, role := .member } : User) ]

def run (q : String) (vars : Json := Json.mkObj []) (op : Option String := none) : IO String := do
  let added ← IO.mkRef 0
  return (← execute (api added) q vars op).compress

/-- The query tools send to learn a schema. -/
def toolQuery : String := "query IntrospectionQuery { __schema { description queryType { name } mutationType { name } subscriptionType { name }
  types { ...FullType } directives { name description isRepeatable locations args { ...InputValue } } } }
fragment FullType on __Type { kind name description specifiedByURL
  fields(includeDeprecated: true) { name description args { ...InputValue } type { ...TypeRef } isDeprecated deprecationReason }
  inputFields { ...InputValue } interfaces { ...TypeRef }
  enumValues(includeDeprecated: true) { name description isDeprecated deprecationReason } possibleTypes { ...TypeRef } }
fragment InputValue on __InputValue { name description type { ...TypeRef } defaultValue }
fragment TypeRef on __Type { kind name ofType { kind name ofType { kind name ofType { kind name ofType { kind name
  ofType { kind name ofType { kind name ofType { kind name } } } } } } } }"

/-- `set` counts its calls. -/
def counting (calls : IO.Ref Nat) : Api where
  query := [
    .const "user" (pure (users.head?)),
    .typed "search" fun (a : SearchArgs) => pure s!"{a.filter.term}/{a.tags}/{a.limit}",
    .typed "echo" fun (a : SearchArgs) => pure a.filter,
    .typed "sum" fun (a : SumArgs) => do calls.modify (· + 1); pure (a.a + a.b),
    .typed "half" fun (a : HalfArgs) => pure (a.x / 2),
    .const "nan" (pure (0.0 / 0.0 : Float)) ]
  mutation := [
    .typed "set" fun (a : CountArgs) => do calls.modify (· + 1); pure a.n,
    .typed "even" fun (a : Even) => do calls.modify (· + 1); pure a.n ]

/-- Every request is refused with an error that has `why`, there is no
    `data`, and no resolver has run. -/
def refusedAll (cases : List (String × Json × String)) : IO (List String) := do
  let mut wrong := []
  for (q, vars, why) in cases do
    let calls ← IO.mkRef 0
    let r := (← execute (counting calls) q vars).compress
    unless hasSub r why && !hasSub r "\"data\"" && (← calls.get) == 0 do
      wrong := wrong ++ [s!"{q}: calls={← calls.get} {r}"]
  return wrong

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
  let none' := Json.mkObj []
  let vn (j : Json) := Json.mkObj [("n", j)]
  let badValues ← refusedAll [
    ("mutation { a: set(n: 1) b: set(n: \"bad\") }", none', "not a value of type"),
    ("mutation { a: set(n: 1) b: set(n: -1) }", none', "is negative"),
    ("mutation { a: set(n: 1) b: set(n: 1.5) }", none', "not a value of type"),
    ("mutation { a: set(n: 1) b: set(n: 2.0) }", none', "not a value of type"),
    ("mutation { a: set(n: 1) b: set(n: 2e0) }", none', "not a value of type"),
    ("mutation($n: Int! = 2.0) { set(n: $n) }", none', "The default"),
    ("{ half(x: 1e400) }", none', "not a value of type"),
    ("{ sum(a: 1, b: 2) sum(b: 1, a: 2) }", none', "conflict"),
    ("query($x: Int!, $y: Int!) { sum(a: $x, b: $y) sum(a: $y, b: $x) }",
      Json.mkObj [("x", 1), ("y", 1)], "conflict"),
    ("{ search(filter: {term: \"x\"}, tags: [\"a\", \"b\"]) search(filter: {term: \"x\"}, tags: [\"b\", \"a\"]) }",
      none', "conflict"),
    ("mutation { a: set(n: 1) b: set(n: 2147483648) }", none', "not a value of type"),
    ("mutation { a: set(n: 1) b: set(n: null) }", none', "not a value of type"),
    ("mutation { a: set(n: 1) b: set }", none', "is required"),
    ("mutation { a: set(n: 1) b: set(n: 1, n: 2) }", none', "given twice"),
    ("mutation { a: set(n: 1) b: even(n: 3) }", none', "n is odd"),
    ("mutation { a: set(n: 1) b: set(n: \"bad\") @skip(if: true) }", none', "not a value of type"),
    ("{ search(filter: {term: 1}, tags: []) }", none', "not a value of type"),
    ("{ search(filter: {}, tags: []) }", none', "is required"),
    ("{ search(filter: {term: \"x\", nosuch: 1}, tags: []) }", none', "no field"),
    ("{ search(filter: {term: \"x\", role: \"admin\"}, tags: []) }", none', "not a value of type"),
    ("{ search(filter: {term: \"x\", role: owner}, tags: []) }", none', "not a value of type")]
  let badVars ← refusedAll [
    ("mutation M($n: String!) { set(n: $n) }", vn 1, "is used where"),
    ("mutation M($n: Int!) { a: set(n: 1) b: set(n: $n) }", vn "bad", "not a value of type"),
    ("mutation M($n: Int!) { set(n: $n) }", none', "was not provided"),
    ("mutation M($n: Int) { set(n: $n) }", vn 1, "is used where"),
    ("mutation M($n: Int = 1) { set(n: $n) }", vn .null, "is null"),
    ("mutation M($n: Int = \"x\") { set(n: $n) }", none', "The default"),
    ("mutation M { set(n: $n) }", vn 1, "is not defined"),
    ("mutation M($n: Int!) { set(n: 1) }", vn 1, "is never used"),
    ("mutation M($n: Int!, $n: Int!) { set(n: $n) }", vn 1, "defined twice"),
    ("query Q($n: User) { user { id } search(filter: $n, tags: []) }", none', "is not an input type")]
  let badDirectives ← refusedAll [
    ("mutation { set(n: 1) @skpi(if: true) }", none', "Unknown directive"),
    ("mutation @skip(if: true) { set(n: 1) }", none', "may only be on"),
    ("mutation { set(n: 1) @skip }", none', "is required"),
    ("mutation { set(n: 1) @skip(if: 1) }", none', "not a value of type"),
    ("mutation { set(n: 1) @skip(unless: true) }", none', "Unknown argument"),
    ("mutation { set(n: 1) @skip(if: false) @skip(if: false) }", none', "given twice"),
    ("mutation { set(n: 1) ...f } fragment f on Mutation @nosuch { x: set(n: 1) }", none', "Unknown directive")]
  let badFields ← refusedAll [
    ("{ user { name(bogus: 1) } }", none', "Unknown argument"),
    ("mutation { set(n: 1) t: __typename(bogus: 1) }", none', "Unknown argument"),
    ("mutation { set(n: 1) t: __typename { x } }", none', "must not have a selection"),
    ("{ user }", none', "must have a selection"),
    ("{ user { nosuch @skip(if: true) } }", none', "Cannot query field"),
    ("{ user { ...f } } fragment f on Nosuch { id }", none', "cannot be on"),
    ("{ user { ... on Filter { term } } }", none', "can never apply"),
    ("{ user { id } } fragment f on User { id }", none', "never used"),
    ("mutation A { set(n: 1) } query B { user { nosuch } }", none', "Cannot query field")]
  let calls ← IO.mkRef 0
  let c := counting calls
  let one (q : String) (vars : Json := none') : IO String := return (← execute c q vars).compress
  -- what tools send first (from the reference implementation)
  let all := (← execute c toolQuery).compress
  let onOwnTypes := (← execute c "{ __type(name: \"__Type\") { kind fields { name type { ...t } } } } fragment t on __Type { kind name ofType { kind name ofType { kind name ofType { name } } } }").compress
  -- from every type to the types of its fields, nine times over
  let circles := "{ __schema { types { ...c0 } } } " ++ String.join ((List.range 9).map fun i =>
    let next := s!"...c{i + 1} "
    s!"fragment c{i} on __Type \{ fields \{ type \{ ofType \{ {next}ofType \{ {next}} } } } } ") ++
    "fragment c9 on __Type { name }"
  let t0 ← IO.monoMsNow
  -- one short name asked for under many others, on every field of every type
  let typenames (n : Nat) := "{ __schema { types { fields { "
    ++ " ".intercalate ((List.range n).map (s!"a{·}: __typename")) ++ " } } } }"
  let names ← run (typenames 9000)
  let fewer ← run (typenames 10)
  let deep := (← execute c circles).compress
  let deepMs := (← IO.monoMsNow) - t0
  let hidden := { c with introspection := false }
  let twice ← one "mutation($n: Int = 5) { a: set(n: $n) b: set(n: 2) }"
  let twiceCalls ← calls.get
  let whole ← one "mutation($n: Int!) { set(n: $n) }" (vn (.num ⟨20, 1⟩))
  calls.set 0
  let merged ← one "{ sum(a: 1, b: 2) ...f sum(b: 2, a: 1) } fragment f on Query { sum(b: 2, a: 1) }"
  let mergedCalls ← calls.get
  let mergedObj ← one "{ search(filter: {term: \"x\", role: admin}, tags: []) search(tags: [], filter: {role: admin, term: \"x\"}) }"
  let csdl := c.sdl.toOption.getD ""
  return group "GraphQL" [
    it "a bad argument anywhere is refused before the first resolver runs"
      (badValues.isEmpty) (toString badValues),
    it "variables are checked where they are defined, given and used" (badVars.isEmpty) (toString badVars),
    it "a directive that is unknown, misplaced or misused is refused" (badDirectives.isEmpty) (toString badDirectives),
    it "arguments, selections and fragments are checked at every depth" (badFields.isEmpty) (toString badFields),
    it "a mutation's fields all run when the request is right"
      (twice == "{\"data\":{\"a\":5,\"b\":2}}" && twiceCalls == 2) twice,
    it "a variable given as 2.0 is an integer, unlike the literal 2.0" (whole == "{\"data\":{\"set\":2}}") whole,
    it "arguments and input fields in another order are the same field, which runs once"
      (merged == "{\"data\":{\"sum\":3}}" && mergedCalls == 1 && mergedObj == "{\"data\":{\"search\":\"x/[]/none\"}}")
      s!"{merged} {mergedCalls} {mergedObj}",
    it "a Float takes an integer literal, and one that is not finite is an error"
      ((← one "{ half(x: 3) }") == "{\"data\":{\"half\":1.5}}"
        && hasSub (← one "{ nan }") "is not a value of type \\\"Float\\\""),
    it "a structure in an argument is an input type, apart from the result of that name"
      (hasSub csdl "search(filter: FilterInput!, tags: [String!]!, limit: Int): String!"
        && hasSub csdl "input FilterInput {\n  term: String!\n  role: Role\n}"
        && hasSub csdl "type Filter {\n  term: String!\n  role: Role\n}") csdl,
    it "a union in an argument is refused"
      (match ({ query := [.typed "s" fun (_ : ShapeArgs) => pure 1] } : Api).sdl with
       | .error e => hasSub e "Shape is a union" | .ok _ => false),
    it "__type says what a type is made of"
      ((← one "{ __type(name: \"FilterInput\") { kind name fields { name } inputFields { name defaultValue type { kind name ofType { name } } } } }") ==
          "{\"data\":{\"__type\":{\"fields\":null,\"inputFields\":[" ++
          "{\"defaultValue\":null,\"name\":\"term\",\"type\":{\"kind\":\"NON_NULL\",\"name\":null,\"ofType\":{\"name\":\"String\"}}}," ++
          "{\"defaultValue\":null,\"name\":\"role\",\"type\":{\"kind\":\"ENUM\",\"name\":\"Role\",\"ofType\":null}}]," ++
          "\"kind\":\"INPUT_OBJECT\",\"name\":\"FilterInput\"}}}"
        && (← one "query($n: String!) { t: __type(name: $n) { enumValues(includeDeprecated: true) { name isDeprecated } } }"
            (Json.mkObj [("n", "Role")])) ==
          "{\"data\":{\"t\":{\"enumValues\":[{\"isDeprecated\":false,\"name\":\"admin\"},{\"isDeprecated\":false,\"name\":\"member\"}]}}}"
        && (← one "{ __type(name: \"Nope\") { name } }") == "{\"data\":{\"__type\":null}}"),
    it "a union names its cases"
      ((← run "{ __type(name: \"Shape\") { kind possibleTypes { name __typename } } }") ==
        "{\"data\":{\"__type\":{\"kind\":\"UNION\",\"possibleTypes\":[{\"__typename\":\"__Type\",\"name\":\"ShapeCircle\"},{\"__typename\":\"__Type\",\"name\":\"ShapeRect\"}]}}}"),
    it "the query that tools send is answered whole" (hasSub all "\"queryType\":{\"name\":\"Query\"}" && !hasSub all "errors") all,
    it "introspection describes itself" (hasSub onOwnTypes "\"name\":\"ofType\"" && !hasSub onOwnTypes "errors"
        && hasSub all "{\"defaultValue\":\"false\",\"description\":null,\"name\":\"includeDeprecated\"") onOwnTypes,
    it "__typename counts towards that limit as any value does"
      (hasSub names "asks for more than" && !hasSub names "\"data\"" && hasSub fewer "\"data\""),
    it "a query that goes round in circles is stopped, not answered" (hasSub deep "asks for more than" && !hasSub deep "\"data\"")
      s!"{deepMs} ms: {deep.take 200}",
    it "it can run beside other fields, and is checked like them"
      ((← one "{ __schema { queryType { name } } sum(a: 1, b: 2) }") ==
          "{\"data\":{\"__schema\":{\"queryType\":{\"name\":\"Query\"}},\"sum\":3}}"
        && hasSub (← one "{ __schema { nosuch } }") "Cannot query field"
        && hasSub (← one "{ __type { name } }") "is required"
        && hasSub (← one "mutation { __schema { queryType { name } } }") "Cannot query field"),
    it "it can be turned off, and __typename stays"
      (hasSub (← execute hidden "{ __schema { queryType { name } } }").compress "Cannot query field"
        && hasSub (← execute hidden "{ __type(name: \"Role\") { name } }").compress "Cannot query field"
        && (← execute hidden "{ __typename }").compress == "{\"data\":{\"__typename\":\"Query\"}}"),
    it "nested arguments, from literals and from variables; one value stands for a list of one"
      ((← one "{ search(filter: {term: \"x\", role: admin}, tags: \"t\", limit: 3) }") ==
          "{\"data\":{\"search\":\"x/[t]/(some 3)\"}}"
        && (← one "query($f: FilterInput!, $t: [String!]!) { echo(filter: $f, tags: $t) { term role } }"
            (Json.mkObj [("f", Json.mkObj [("term", "y"), ("role", "member")]), ("t", .arr #["a"])])) ==
          "{\"data\":{\"echo\":{\"role\":\"member\",\"term\":\"y\"}}}"),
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

/-- `graphql_spec DIR` writes the schema and the answer to `toolQuery`, to
    compare them with another implementation. -/
def main (args : List String) : IO UInt32 := do
  if let [dir] := args then
    let a := GraphQLSpec.counting (← IO.mkRef 0)
    let a := { a with query := a.query ++ (GraphQLSpec.api (← IO.mkRef 0)).query.drop 2 }
    IO.FS.writeFile s!"{dir}/schema.graphql" (← IO.ofExcept a.sdl)
    IO.FS.writeFile s!"{dir}/introspection.json" (← execute a GraphQLSpec.toolQuery).compress
    return 0
  lspecIO (← GraphQLSpec.spec)
