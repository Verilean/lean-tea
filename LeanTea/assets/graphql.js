// The browser's side of LeanTea.GraphQL.Browser. Lean writes the list of
// operations (`ops`: kind, name, document and shape); nothing here is
// specific to an app.
(function (url, ops) {
'use strict'

// GraphQL says which case of a union a value is in `__typename`; Lean's
// JSON has the case as a key. A shape says where the unions are:
// [s] a list, { f: { field: s } } an object, { u: { Type: case } } a union,
// null nothing to change.
function toLean(shape, v) {
  if (!shape || v == null) return v
  if (Array.isArray(shape)) return v.map(x => toLean(shape[0], x))
  if (shape.u) {
    const found = shape.u[v.__typename]
    if (!found) throw new Error(v.__typename + ' is not a case that this page knows')
    const [name, positional, fields] = found
    if (!fields.length) return name
    const vals = fields.map(([key, field, s]) => [field, toLean(s, v[key])])
    if (!positional) return { [name]: Object.fromEntries(vals) }
    return { [name]: vals.length === 1 ? vals[0][1] : vals.map(x => x[1]) }
  }
  const out = Object.assign({}, v)
  for (const k in shape.f) out[k] = toLean(shape.f[k], v[k])
  return out
}

function failure(op, errors, data) {
  const e = new Error('GraphQL ' + op.name + ': ' + errors.map(x => x.message).join('; '))
  e.errors = errors
  e.data = data
  return e
}

// The value in a response, or throw. When there is a value and errors
// both, the error has the value as `data`.
function read(op, reply) {
  const errors = (reply && reply.errors) || []
  const has = reply && reply.data && op.name in reply.data
  const value = has ? toLean(op.shape, reply.data[op.name]) : null
  if (errors.length || !has) throw failure(op, errors.length ? errors : [{ message: 'no data' }], value)
  return value
}

function request(op, args) {
  return { query: op.document, operationName: op.name, variables: args || {} }
}

async function call(op, args) {
  const r = await fetch(url, { method: 'POST', headers: { 'content-type': 'application/json' },
    body: JSON.stringify(request(op, args)) })
  let reply
  try { reply = await r.json() }
  catch (e) { throw failure(op, [{ message: 'HTTP ' + r.status + ', and the answer is not JSON' }], null) }
  return read(op, reply)
}

// ── Subscriptions (graphql-transport-ws) ──
// One socket carries all of them. It opens with the first and closes
// after the last.
let socket = null

function connect() {
  const at = new URL(url, location.href)
  at.protocol = at.protocol === 'https:' ? 'wss:' : 'ws:'
  const ws = new WebSocket(at.href, 'graphql-transport-ws')
  const s = { ws, acked: false, count: 0, live: new Map() }
  s.send = m => { if (ws.readyState === WebSocket.OPEN) ws.send(JSON.stringify(m)) }
  s.start = (id, x) => s.send({ type: 'subscribe', id, payload: x.request })
  s.closeIfIdle = () => {
    if (s.live.size) return
    if (socket === s) socket = null
    ws.close(1000)
  }
  // `error` is null when the server said that there is no more
  s.end = (id, error) => {
    const x = s.live.get(id)
    if (!x) return
    s.live.delete(id)
    try { x.onEnd(error) } finally { s.closeIfIdle() }
  }
  ws.onopen = () => s.send({ type: 'connection_init' })
  ws.onmessage = e => {
    const m = JSON.parse(e.data)
    if (m.type === 'connection_ack') { s.acked = true; s.live.forEach((x, id) => s.start(id, x)); return }
    if (m.type === 'ping') { s.send({ type: 'pong' }); return }
    const x = s.live.get(m.id)
    if (!x) return
    if (m.type === 'complete') s.end(m.id, null)
    else if (m.type === 'error') s.end(m.id, failure(x.op, m.payload, null))
    else if (m.type === 'next') {
      let value
      try { value = read(x.op, m.payload) }
      catch (error) { s.send({ type: 'complete', id: m.id }); s.end(m.id, error); return }
      x.onValue(value)
    }
  }
  ws.onclose = e => {
    if (socket === s) socket = null
    for (const [id, x] of [...s.live]) {
      const why = 'the connection closed (' + e.code + (e.reason ? ' ' + e.reason : '') + ')'
      s.end(id, failure(x.op, [{ message: why }], null))
    }
  }
  return s
}

function subscribe(op, args, onValue, onEnd) {
  const s = socket || (socket = connect())
  const id = String(++s.count)
  const x = { op, request: request(op, args), onValue, onEnd: onEnd || (e => { if (e) console.error(e) }) }
  s.live.set(id, x)
  if (s.acked) s.start(id, x)
  return () => {
    if (!s.live.delete(id)) return
    if (s.acked) s.send({ type: 'complete', id })
    s.closeIfIdle()
  }
}

const client = {}
for (const op of ops) {
  client[op.name] = op.kind === 'subscription'
    ? (args, onValue, onEnd) => subscribe(op, args, onValue, onEnd)
    : args => call(op, args)
}
return Object.freeze(client)
})
