module

public import LeanTea.GraphQL.Exec
public import LeanTea.GraphQL.WebSocket
public import LeanTea.Rpc

public section

/-! # LeanTea.GraphQL

A GraphQL server whose schema is the Lean types:

```lean
structure User where
  id : Nat
  name : String
  deriving ToJson, Schema

structure UserArgs where id : Nat deriving FromJson, Schema

def api : GraphQL.Api where
  query := [
    .const "users" listUsers,
    .typed "user" fun (a : UserArgs) => findUser a.id ]
```

`api.sdl` is the schema in SDL, or why GraphQL cannot express it.
`GraphQL.execute api query vars` runs a request, and `GraphQL.handler api`
serves it at `/graphql`. It also answers
introspection queries.

A subscription gives a `Source`, usually from a `Topic` that a mutation
publishes to. `GraphQL.router api` serves it over a WebSocket:

```lean
def api (messages : Topic Message) : GraphQL.Api where
  query := [.const "hello" (pure "hi")]
  mutation := [.typed "say" fun (m : Message) => do messages.publish m; pure m]
  subscription := [.const "messages" messages.subscribe]

serveConcurrent 8080 "127.0.0.1" (GraphQL.handler api next) (ws := GraphQL.router api)
```

A request is checked as a whole, down to every argument, before the first
resolver runs. A structure `Filter` used inside an argument is the type
`input FilterInput` in the schema, since GraphQL keeps the types of
arguments and results apart.

Response fields come back in key order, not in the order the query asked
for them: `Lean.Json` objects are sorted maps. -/

namespace LeanTea.GraphQL

open Lean (Json)
open LeanTea.Net.Http

/-- The request's `query`, `variables` and `operationName`. -/
private def params (j : Json) : Option (String × Json × Option String) := do
  let q ← (j.getObjValAs? String "query").toOption
  let vars := (j.getObjVal? "variables").toOption.getD (Json.mkObj [])
  let op := (j.getObjValAs? String "operationName").toOption
  return (q, vars, op)

private def queryParams (qs : String) : List (String × String) :=
  (qs.splitOn "&").filterMap fun kv => match kv.splitOn "=" with
    | k :: v => some (Rpc.percentDecode k, Rpc.percentDecode ("=".intercalate v))
    | [] => none

/-- Serve `api` at `path` (GraphQL over HTTP):

    * `POST` with a JSON body `{"query", "variables", "operationName"}`.
      The body must be `application/json`: a browser sends that only
      after a CORS preflight, so another site cannot post a mutation
      with a plain form.
    * `GET ?query=…&variables=…` for queries only; a mutation over `GET`
      is refused, since links and prefetches send `GET`.

    The answer is always `application/json`; errors are in its `errors`. -/
def handler (api : Api) (path : String := "/graphql") (next : Handler) : Handler := fun req => do
  if req.path != path then return ← next req
  let reply (j : Json) := Response.json .ok j
  let bad (msg : String) := Response.json .badRequest (errorResponse [msg])
  if req.method == .post then
    let ct := (req.header? "content-type").getD ""
    unless ct.startsWith "application/json" do
      return Response.json .unsupportedMediaType (errorResponse ["Send the request as application/json."])
    let some body := String.fromUTF8? req.body | return bad "The body is not UTF-8."
    let .ok j := Json.parse body | return bad "The body is not JSON."
    let some (q, vars, op) := params j | return bad "No query in the body."
    return reply (← execute api q vars op)
  else if req.method == .get then
    let ps := queryParams req.query
    let some q := ps.lookup "query" | return bad "No query parameter."
    let vars ← match ps.lookup "variables" with
      | some v => match Json.parse v with
        | .ok j => pure j
        | .error _ => return bad "The variables are not JSON."
      | none => pure (Json.mkObj [])
    let op := ps.lookup "operationName"
    if let .ok doc := parse q then
      let picked := match op with
        | some n => doc.ops.find? (fun (o : Operation) => o.name == some n)
        | none => doc.ops.head?
      if picked.any (·.kind != .query) then
        return (Response.json .methodNotAllowed (errorResponse ["Only queries can be sent with GET."])).setHeader! "allow" "GET, POST"
    return reply (← execute api q vars op)
  else
    return (Response.json .methodNotAllowed (errorResponse ["Use GET or POST."])).setHeader! "allow" "GET, POST"

end LeanTea.GraphQL
