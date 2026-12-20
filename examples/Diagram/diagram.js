'use strict'
// The diagram editor: the picture on the left, its Mermaid text on the
// right, one diagram behind both. Typing redraws the picture; work on the
// picture is sent to the server as an edit (`/api/op`), which rewrites only
// the lines that change and hands back the new text and picture. Every
// change is saved from the revision it was made on (`/api/save`); a change
// made meanwhile elsewhere is never written over.

const SVGNS = 'http://www.w3.org/2000/svg'
// The namespace of the diagram's text written into an exported SVG.
const EMBED_NS = 'urn:lean-tea:diagram'
const NAME_RE = /^[A-Za-z0-9_][A-Za-z0-9_.-]{0,63}$/
const GRID = 20
const SHAPES = [
  ['rect', 'Box'], ['round', 'Rounded'], ['stadium', 'Pill'], ['decision', 'Decision'],
  ['circle', 'Circle'], ['cylinder', 'Database'], ['hexagon', 'Hexagon'],
  ['subroutine', 'Subroutine'], ['lean-right', 'Input / output'], ['trapezoid', 'Trapezoid'],
  ['odd', 'Flag'], ['double-circle', 'Double circle']
]

// Mermaid 11 shapes (`@{ shape: … }`), by the name the library shows, and
// every name Mermaid accepts for each, to the drawing below.
const SHAPES11 = [
  ['doc', 'Document'], ['docs', 'Documents'], ['lin-doc', 'Lined document'], ['tag-doc', 'Tagged document'],
  ['card', 'Card'], ['delay', 'Delay'], ['h-cyl', 'Direct access storage'], ['lin-cyl', 'Disk storage'],
  ['display', 'Display'], ['div-rect', 'Divided process'], ['st-rect', 'Multi-process'],
  ['tag-rect', 'Tagged process'], ['lin-rect', 'Lined process'], ['win-pane', 'Internal storage'],
  ['bow-rect', 'Stored data'], ['sl-rect', 'Manual input'], ['notch-pent', 'Loop limit'],
  ['tri', 'Extract'], ['flip-tri', 'Manual file'], ['hourglass', 'Collate'], ['fork', 'Fork / join'],
  ['sm-circ', 'Start'], ['fr-circ', 'Stop'], ['f-circ', 'Junction'], ['cross-circ', 'Summary'],
  ['bolt', 'Communication link'], ['brace', 'Comment'], ['flag', 'Paper tape'], ['cloud', 'Cloud'],
  ['bang', 'Bang'], ['text', 'Text']
]
const ALIAS = {
  rect: 'rect', rectangle: 'rect', process: 'rect', proc: 'rect',
  rounded: 'round', event: 'round', round: 'round',
  stadium: 'stadium', pill: 'stadium', terminal: 'stadium',
  subproc: 'subroutine', subprocess: 'subroutine', subroutine: 'subroutine', 'framed-rectangle': 'subroutine', 'fr-rect': 'subroutine',
  cyl: 'cylinder', cylinder: 'cylinder', database: 'cylinder', db: 'cylinder',
  circle: 'circle', circ: 'circle', 'dbl-circ': 'double-circle', 'double-circle': 'double-circle',
  odd: 'odd', diam: 'decision', diamond: 'decision', decision: 'decision', question: 'decision',
  hex: 'hexagon', hexagon: 'hexagon', prepare: 'hexagon', preparation: 'hexagon',
  'lean-r': 'lean-right', 'lean-right': 'lean-right', 'in-out': 'lean-right', 'data-input-output': 'lean-right',
  'lean-l': 'lean-left', 'lean-left': 'lean-left', 'out-in': 'lean-left',
  'trap-b': 'trapezoid', trapezoid: 'trapezoid', priority: 'trapezoid', 'trapezoid-bottom': 'trapezoid',
  'trap-t': 'trapezoid-alt', 'trapezoid-alt': 'trapezoid-alt', manual: 'trapezoid-alt', 'inv-trapezoid': 'trapezoid-alt', 'trapezoid-top': 'trapezoid-alt',
  doc: 'doc', document: 'doc', docs: 'docs', documents: 'docs', 'st-doc': 'docs', 'stacked-document': 'docs',
  'lin-doc': 'lin-doc', 'lined-document': 'lin-doc', 'tag-doc': 'tag-doc', 'tagged-document': 'tag-doc',
  'notch-rect': 'card', card: 'card', 'notched-rectangle': 'card',
  delay: 'delay', 'half-rounded-rectangle': 'delay',
  'h-cyl': 'h-cyl', das: 'h-cyl', 'horizontal-cylinder': 'h-cyl',
  'lin-cyl': 'lin-cyl', disk: 'lin-cyl', 'lined-cylinder': 'lin-cyl',
  'curv-trap': 'display', display: 'display', 'curved-trapezoid': 'display',
  'div-rect': 'div-rect', 'divided-process': 'div-rect', 'div-proc': 'div-rect', 'divided-rectangle': 'div-rect',
  'st-rect': 'st-rect', 'multi-process': 'st-rect', 'processes': 'st-rect', 'stacked-rectangle': 'st-rect',
  'tag-rect': 'tag-rect', 'tagged-process': 'tag-rect', 'tag-proc': 'tag-rect', 'tagged-rectangle': 'tag-rect',
  'lin-rect': 'lin-rect', 'lined-process': 'lin-rect', 'lin-proc': 'lin-rect', 'lined-rectangle': 'lin-rect', 'shaded-process': 'lin-rect',
  'win-pane': 'win-pane', 'internal-storage': 'win-pane', 'window-pane': 'win-pane',
  'bow-rect': 'bow-rect', 'stored-data': 'bow-rect', 'bow-tie-rectangle': 'bow-rect',
  'sl-rect': 'sl-rect', 'manual-input': 'sl-rect', 'sloped-rectangle': 'sl-rect',
  'notch-pent': 'notch-pent', 'loop-limit': 'notch-pent', 'notched-pentagon': 'notch-pent',
  tri: 'tri', extract: 'tri', triangle: 'tri', 'flip-tri': 'flip-tri', 'manual-file': 'flip-tri', 'flipped-triangle': 'flip-tri',
  hourglass: 'hourglass', collate: 'hourglass', fork: 'fork', join: 'fork',
  'sm-circ': 'sm-circ', start: 'sm-circ', 'small-circle': 'sm-circ',
  'fr-circ': 'fr-circ', stop: 'fr-circ', 'framed-circle': 'fr-circ',
  'f-circ': 'f-circ', junction: 'f-circ', 'filled-circle': 'f-circ',
  'cross-circ': 'cross-circ', summary: 'cross-circ', 'crossed-circle': 'cross-circ',
  bolt: 'bolt', 'com-link': 'bolt', 'lightning-bolt': 'bolt',
  brace: 'brace', comment: 'brace', 'brace-l': 'brace', 'brace-r': 'brace-r', braces: 'braces',
  flag: 'flag', 'paper-tape': 'flag', 'flag-shape': 'flag',
  cloud: 'cloud', bang: 'bang', text: 'text'
}
const ARROWS = [
  ['-->', 'Arrow'], ['---', 'Line'], ['-.->', 'Dotted arrow'], ['-.-', 'Dotted line'],
  ['==>', 'Thick arrow'], ['===', 'Thick line'], ['--o', 'Circle end'], ['--x', 'Cross end'],
  ['<-->', 'Both ways']
]

const S = {
  name: 'main', rev: 0, by: null,
  source: '', saved: '', scene: null,
  sel: new Set(), selEdges: new Set(), selLines: new Set(),
  // The line tool, and the line being drawn with it.
  tool: null, pen: null,
  arrow: '-->', snap: true, zoom: 1,
  undo: [], redo: [],
  saving: null, saveTimer: 0, sceneTimer: 0, conflict: null, watching: 0,
  // One more each time a diagram is opened, the same one again too.
  opened: 0,
  drag: null, hover: null, editing: null,
  // Changes an AI proposed (kept by the server until accepted or
  // rejected), the stamp they were read at, and the one being looked at.
  proposals: [], props: 0, preview: null,
  // Proposals on every name, the open one's too: name → how many wait.
  pendingBy: {}, allProps: 0
}

const $ = id => document.getElementById(id)
const el = (tag, attrs, parent) => {
  const e = document.createElementNS(SVGNS, tag)
  for (const k in attrs || {}) e.setAttribute(k, attrs[k])
  if (parent) parent.appendChild(e)
  return e
}
const snapV = v => S.snap ? Math.round(v / GRID) * GRID : Math.round(v)

// Every style property the format bar sets; Clear removes them all.
const STYLE_KEYS = ['fill', 'stroke', 'stroke-width', 'stroke-dasharray', 'opacity', 'color', 'font-size', 'font-family',
  'font-weight', 'font-style', 'text-decoration', 'text-align', 'vertical-align']
// Where a node's text sits: [property, value, title].
const ALIGN = [['text-align', 'left', 'Text to the left'], ['text-align', 'center', 'Text centred'],
  ['text-align', 'right', 'Text to the right'], ['vertical-align', 'top', 'Text at the top'],
  ['vertical-align', 'middle', 'Text in the middle'], ['vertical-align', 'bottom', 'Text at the bottom']]
const NONE_ICON = '<svg viewBox="0 0 16 16" width="16" height="16"><rect x="2.5" y="2.5" width="11" height="11" fill="none" stroke="currentColor"/><path d="M3 13L13 3" stroke="#c5221f" stroke-width="1.5"/></svg>'

// A small picture of lines placed as `v` says.
function alignIcon (v) {
  const rows = { left: [[2, 12], [2, 8], [2, 10]], center: [[2, 12], [4, 8], [3, 10]], right: [[2, 12], [6, 8], [4, 10]] }
  if (rows[v]) return '<svg viewBox="0 0 16 16" width="16" height="16">' + rows[v].map(([x, w], i) => '<path d="M' + x + ' ' + (4 + i * 4) + 'h' + w + '" stroke="currentColor" stroke-width="1.6"/>').join('') + '</svg>'
  const y = { top: 4, middle: 8, bottom: 12 }[v]
  return '<svg viewBox="0 0 16 16" width="16" height="16"><rect x="1.5" y="1.5" width="13" height="13" fill="none" stroke="currentColor" opacity=".5"/><path d="M4 ' + y + 'h8" stroke="currentColor" stroke-width="2"/></svg>'
}

// Light or dark to start with: what the host asks for (`?theme=dark`, for
// a page embedded where nothing can be stored), else what this browser
// chose last, else the system's preference. Without storage the choice
// still holds while the page is open, as the clipboard of boxes does.
function startTheme () {
  const asked = new URLSearchParams(location.search).get('theme')
  if (asked === 'dark' || asked === 'light') return asked
  try { const t = localStorage.getItem('diagram-theme'); if (t === 'dark' || t === 'light') return t } catch (_) {}
  return window.matchMedia && matchMedia('(prefers-color-scheme: dark)').matches ? 'dark' : 'light'
}

const LINE_KEYS = ['stroke', 'stroke-width', 'stroke-dasharray', 'opacity']

// Turn a quarter clockwise, or flip (`h`, `v`) as seen on the screen.
// A flip both ways is a half turn.
function turned (lk, how) {
  let turn = lk.turn; let h = lk.flip === 'h'; let v = lk.flip === 'v'
  if (how === 'rotate') turn += 90
  else {
    // Flipping what is already turned: the turn goes the other way.
    turn = -turn
    if (how === 'h') h = !h; else v = !v
  }
  if (h && v) { h = false; v = false; turn += 180 }
  turn = ((turn % 360) + 360) % 360
  return { turn: turn ? String(turn) : '', flip: h ? 'h' : v ? 'v' : '' }
}

function turnSel (how) {
  const ids = selNodes()
  if (ids.length) op(ids.map(id => ({ type: 'look', ids: [id], props: turned(lookOf(boxOf(id)), how) })))
}

// To the front (above every box) or the back, keeping their own order.
function layerSel (front) {
  const ids = selNodes()
  if (!ids.length) return
  const zs = S.scene.nodes.map(n => lookOf(n).z)
  const order = S.scene.nodes.filter(n => ids.includes(n.id)).sort((p, q) => lookOf(p).z - lookOf(q).z)
  const base = front ? Math.max(...zs) + 1 : Math.min(...zs) - order.length
  op(order.map((n, k) => ({ type: 'look', ids: [n.id], props: { z: String(base + k) } })))
}

function setTool (t) {
  S.tool = t; S.pen = null
  $('tool-line').classList.toggle('on', t === 'line')
  $('wrap').classList.toggle('drawing', t === 'line')
  render()
}

// The next point of the line being drawn: on the grid, and straight
// across or down from the last one unless Shift is held.
function penAt (p, free) {
  let q = [snapV(p.x), snapV(p.y)]
  const last = S.pen && S.pen.pts[S.pen.pts.length - 1]
  if (last && !free) q = Math.abs(q[0] - last[0]) >= Math.abs(q[1] - last[1]) ? [q[0], last[1]] : [last[0], q[1]]
  return q
}

function penPoint (p, free) {
  const q = penAt(p, free)
  if (!S.pen) S.pen = { pts: [q], at: null }
  else {
    const last = S.pen.pts[S.pen.pts.length - 1]
    if (q[0] !== last[0] || q[1] !== last[1]) S.pen.pts.push(q)
  }
  render()
}

async function finishPen () {
  const pen = S.pen
  setTool(null)
  if (!pen || pen.pts.length < 2) return
  const id = await op({ type: 'line', points: pen.pts.map(([x, y]) => ({ x, y })) })
  if (id) { clearSel(); S.selLines.add(id); render() }
}

const lineOf = id => ((S.scene && S.scene.lines) || []).find(l => l.id === id)

function clearSel () { S.sel.clear(); S.selEdges.clear(); S.selLines.clear() }

async function api (path, body, signal) {
  const opts = body === undefined ? {} : {
    method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(body)
  }
  if (signal) opts.signal = signal
  const r = await fetch(path, opts)
  let j = null
  try { j = await r.json() } catch (_) {}
  return { status: r.status, json: j || {} }
}

// ── Page ──

function build () {
  const app = $('app')
  app.innerHTML = ''
  const tb = document.createElement('div')
  tb.className = 'toolbar'
  tb.innerHTML =
    '<select id="pick" title="Diagram"></select>' +
    '<button id="new" title="New diagram">New</button>' +
    '<button id="import" title="Open an SVG exported from here (Export SVG) as a diagram again">Open SVG…</button>' +
    '<input id="import-file" type="file" accept=".svg,image/svg+xml" hidden>' +
    '<span class="sep"></span><span class="palette" id="palette"></span>' +
    '<button id="tool-line" title="Draw a line joining no boxes (a waveform, a mark): click each point, double-click or Enter to end, Esc to stop; Shift for any angle">Line</button>' +
    '<span class="sep"></span>' +
    '<select id="arrow" title="Arrow for new links"></select>' +
    '<select id="line" title="How links are drawn: the selected links, or every link when none is selected">' +
    '<option value="elbow">Elbow</option><option value="straight">Straight</option><option value="curved">Curved</option></select>' +
    '<select id="shape" title="Shape of the selected boxes" disabled><option value="">Shape…</option></select>' +
    '<span class="sep"></span>' +
    '<select id="arrange" title="Arrange the selected boxes" disabled><option value="">Arrange…</option>' +
    '<option value="left">Align left</option><option value="center">Align centre</option><option value="right">Align right</option>' +
    '<option value="top">Align top</option><option value="middle">Align middle</option><option value="bottom">Align bottom</option>' +
    '<option value="hspace">Distribute horizontally</option><option value="vspace">Distribute vertically</option>' +
    '<option value="width">Same width</option><option value="height">Same height</option><option value="size">Same size</option>' +
    '</select>' +
    '<button id="rotate" title="Turn the selected boxes a quarter clockwise">⟳</button>' +
    '<button id="flip-h" title="Flip the selected boxes left to right">⇋</button>' +
    '<button id="flip-v" title="Flip the selected boxes top to bottom">⇅</button>' +
    '<button id="front" title="Bring the selected boxes to the front">Front</button>' +
    '<button id="back" title="Send the selected boxes to the back">Back</button>' +
    '<button id="frame" title="Add an empty frame (a region, a zone) to drop boxes into; drag its corner to size it">Frame</button>' +
    '<button id="group" title="Group (Ctrl+G)">Group</button>' +
    '<button id="ungroup" title="Ungroup (Ctrl+Shift+G)">Ungroup</button>' +
    '<button id="delete" title="Delete (Del)">Delete</button>' +
    '<span class="sep"></span>' +
    '<button id="undo" title="Undo (Ctrl+Z)">Undo</button>' +
    '<button id="redo" title="Redo (Ctrl+Shift+Z)">Redo</button>' +
    '<button id="tidy" title="Lay out every box again">Tidy</button>' +
    '<span class="sep"></span>' +
    '<button id="zoomout" title="Zoom out">−</button><button id="zoomin" title="Zoom in">+</button>' +
    '<button id="zoom100" title="Actual size">100%</button><button id="fit" title="Zoom to fit (selection, or everything)">Fit</button>' +
    '<select id="output" title="Export, copy, print"><option value="">Output…</option>' +
    '<option value="svg">Export SVG</option><option value="png">Export PNG</option>' +
    '<option value="svg-sel">Export selection as SVG</option><option value="png-sel">Export selection as PNG</option><option value="copy">Copy Mermaid text</option>' +
    '<option value="print">Print</option></select>' +
    '<button id="theme" title="Light or dark">◐</button>' +
    '<button id="history" title="Earlier revisions">History</button>' +
    '<label class="tb"><input type="checkbox" id="snap" checked> Snap</label>' +
    '<span class="sep"></span><span class="format" id="format">' +
    '<label class="tb" title="Fill">Fill <input type="color" id="f-fill" value="#ffffff"></label>' +
    '<button id="f-nofill" class="ico" title="No fill (transparent)">' + NONE_ICON + '</button>' +
    '<label class="tb" title="Line colour">Line <input type="color" id="f-stroke" value="#3c4043"></label>' +
    '<button id="f-noline" class="ico" title="No line">' + NONE_ICON + '</button>' +
    '<select id="f-width" title="Line width"><option value="">Width</option><option>1px</option><option>2px</option><option>3px</option><option>4px</option><option>6px</option></select>' +
    '<select id="f-dash" title="Line pattern"><option value="">Pattern</option><option value="none">Solid</option><option value="6 4">Dashed</option><option value="2 3">Dotted</option></select>' +
    '<select id="f-opacity" title="Opacity"><option value="">Opacity</option><option value="1">100%</option><option value="0.75">75%</option><option value="0.5">50%</option><option value="0.25">25%</option></select>' +
    '<label class="tb" title="Text colour">Text <input type="color" id="f-color" value="#1f1f1f"></label>' +
    '<select id="f-size" title="Text size"><option value="">Size</option><option>11px</option><option>13px</option><option>16px</option><option>20px</option><option>24px</option></select>' +
    '<select id="f-font" title="Typeface"><option value="">Font</option><option value="sans-serif">Sans</option><option value="serif">Serif</option><option value="monospace">Mono</option></select>' +
    '<select id="f-corner" title="Rounded corners"><option value="">Corners</option><option value="0px">Square</option><option value="4px">Slight</option><option value="8px">Round</option><option value="16px">Rounder</option></select>' +
    '<button id="f-shadow" title="Shadow">Shadow</button>' +
    '<button id="f-bold" title="Bold"><b>B</b></button>' +
    '<button id="f-italic" title="Italic"><i>I</i></button>' +
    '<button id="f-under" title="Underline"><u>U</u></button>' +
    ALIGN.map(([k, v, t]) => '<button id="f-' + v + '" class="ico" title="' + t + '">' + alignIcon(v) + '</button>').join('') +
    '<button id="f-clear" title="Remove the formatting of the selection">Clear</button>' +
    '</span>' +
    '<span class="status" id="status"></span>'
  app.appendChild(tb)
  const bar = document.createElement('div')
  bar.className = 'bar'; bar.id = 'bar'; bar.hidden = true
  bar.innerHTML = '<span id="bar-text"></span>' +
    '<button id="keep">Save mine over theirs</button><button id="take">Take theirs</button>'
  app.appendChild(bar)
  const pbar = document.createElement('div')
  pbar.className = 'bar proposal'; pbar.id = 'proposal-bar'; pbar.hidden = true
  pbar.innerHTML = '<span id="prop-text"></span>' +
    '<button id="prop-show">Show</button><button id="prop-accept">Accept</button><button id="prop-reject">Reject</button>'
  app.appendChild(pbar)
  // Proposals waiting on other diagrams, new ones an AI proposed among
  // them; each opens that diagram, where its bar takes it.
  const obar = document.createElement('div')
  obar.className = 'bar proposal'; obar.id = 'others-bar'; obar.hidden = true
  obar.innerHTML = '<span>Proposals on other diagrams:</span><span id="others-list"></span>'
  app.appendChild(obar)
  const main = document.createElement('div')
  main.className = 'main'
  main.innerHTML =
    '<div class="library" id="library"><div class="lib-top">' +
    '<input id="lib-search" type="search" placeholder="Search shapes and icons">' +
    '<button id="lib-fold" title="Fold the library away">‹</button></div>' +
    '<div class="lib-add"><input id="lib-pack" value="custom" title="The pack the symbols join" spellcheck="false">' +
    '<button id="lib-add" title="Add symbols: SVG files, or a pack in Iconify JSON">Add symbols…</button>' +
    '<input id="lib-files" type="file" multiple accept=".svg,.json,image/svg+xml,application/json" hidden></div>' +
    '<div class="lib-list" id="lib-list"></div></div>' +
    '<div class="canvas-wrap" id="wrap" tabindex="0"><svg class="canvas" id="svg"></svg>' +
    '<div class="notice" id="notice" hidden></div>' +
    '<canvas class="ruler ruler-x" id="ruler-x"></canvas><canvas class="ruler ruler-y" id="ruler-y"></canvas>' +
    '<svg class="minimap" id="minimap"></svg></div>' +
    '<div class="history" id="history-panel" hidden><div class="code-head">History <button id="history-close">×</button></div>' +
    '<div id="history-list" class="history-list"></div></div>' +
    '<div class="code"><div class="code-head">Mermaid</div>' +
    '<textarea id="code" spellcheck="false" autocomplete="off"></textarea>' +
    '<div class="hint">Drag boxes; drag from a dot to link; double-click to rename or to add a box. ' +
    'Places are kept as %% @pos comments.</div></div>'
  app.appendChild(main)

  const pal = $('palette')
  for (const [shape, title] of SHAPES.slice(0, 8)) {
    const b = document.createElement('button')
    b.className = 'shape'; b.title = title; b.draggable = true; b.dataset.shape = shape
    const s = el('svg', { viewBox: '0 0 52 36' }, b)
    shapeInto(s, shape, 3, 3, 46, 30)
    b.addEventListener('dragstart', e => { e.dataTransfer.setData('text/x-shape', shape) })
    b.addEventListener('click', () => addAtView(shape))
    pal.appendChild(b)
  }
  for (const [k, t] of ARROWS) $('arrow').add(new Option(t + '  ' + k, k))
  for (const [k, t] of SHAPES.concat(SHAPES11)) $('shape').add(new Option(t, k))
  $('lib-search').addEventListener('input', buildLibrary)
  $('lib-fold').addEventListener('click', () => foldLibrary(!$('library').classList.contains('folded')))
  foldLibrary(libPrefs().folded === true)
  $('lib-add').addEventListener('click', () => $('lib-files').click())
  $('lib-files').addEventListener('change', async e => {
    const files = [...e.target.files]
    e.target.value = ''
    await addSymbolFiles(files, $('lib-pack').value.trim() || 'custom')
  })

  $('arrow').addEventListener('change', e => { S.arrow = e.target.value })
  $('line').addEventListener('change', e => {
    const edges = [...S.selEdges]
    op(edges.length ? { type: 'route', edges, style: e.target.value } : { type: 'route', style: e.target.value })
  })
  $('shape').addEventListener('change', e => {
    const v = e.target.value
    e.target.value = ''
    if (v) for (const id of selNodes()) op({ type: 'shape', id, shape: v })
  })
  const fmt = (props) => {
    const ids = [...S.sel]; const edges = [...S.selEdges]
    const ops = []
    if (ids.length || edges.length) ops.push({ type: 'style', ids, edges, props })
    // A line on its own takes its line properties (a dash as 6,4).
    const lp = {}
    for (const k of LINE_KEYS) if (k in props) lp[k] = String(props[k]).replace(/ /g, ',')
    if (Object.keys(lp).length) for (const id of S.selLines) ops.push({ type: 'line', id, props: lp })
    if (ops.length) op(ops)
  }
  $('f-fill').addEventListener('change', e => fmt({ fill: e.target.value }))
  $('f-nofill').addEventListener('click', () => fmt({ fill: 'transparent' }))
  $('f-noline').addEventListener('click', () => fmt({ stroke: 'none' }))
  // 100% is written too, so it wins over a class that fades the box.
  $('f-opacity').addEventListener('change', e => { const v = e.target.value; e.target.value = ''; if (v) fmt({ opacity: v }) })
  $('f-font').addEventListener('change', e => { const v = e.target.value; e.target.value = ''; if (v) fmt({ 'font-family': v }) })
  // A toggle turns off when the first selected box, or else link, already has it.
  const firstStyle = () => {
    if (!S.scene) return {}
    const b = boxOf([...S.sel][0] || '')
    if (b) return b.style || {}
    const ed = S.scene.edges[[...S.selEdges][0]]
    return (ed && ed.style) || {}
  }
  $('f-italic').addEventListener('click', () => fmt({ 'font-style': firstStyle()['font-style'] === 'italic' ? 'normal' : 'italic' }))
  $('f-under').addEventListener('click', () => fmt({ 'text-decoration': firstStyle()['text-decoration'] === 'underline' ? 'none' : 'underline' }))
  // Centre is written too, so it wins over a class that places the text.
  for (const [k, v] of ALIGN) $('f-' + v).addEventListener('click', () => { if (S.sel.size) fmt({ [k]: v }) })
  $('f-stroke').addEventListener('change', e => fmt({ stroke: e.target.value }))
  $('f-color').addEventListener('change', e => fmt({ color: e.target.value }))
  $('f-width').addEventListener('change', e => { const v = e.target.value; e.target.value = ''; if (v) fmt({ 'stroke-width': v }) })
  $('f-dash').addEventListener('change', e => {
    const v = e.target.value; e.target.value = ''
    if (v) fmt({ 'stroke-dasharray': v === 'none' ? '' : v })
  })
  $('f-size').addEventListener('change', e => { const v = e.target.value; e.target.value = ''; if (v) fmt({ 'font-size': v }) })
  $('f-bold').addEventListener('click', () => fmt({ 'font-weight': firstStyle()['font-weight'] === 'bold' ? 'normal' : 'bold' }))
  $('f-clear').addEventListener('click', () => fmt(Object.fromEntries(STYLE_KEYS.map(k => [k, '']))))
  // Square is written too (0px), so it wins over a class that rounds the box.
  $('f-corner').addEventListener('change', e => { const v = e.target.value; e.target.value = ''; if (v) fmt({ rx: v }) })
  $('f-shadow').addEventListener('click', () => {
    const ids = selNodes()
    if (ids.length) op({ type: 'look', ids, props: { shadow: lookOf(boxOf(ids[0])).shadow ? '' : 'on' } })
  })
  $('rotate').addEventListener('click', () => turnSel('rotate'))
  $('flip-h').addEventListener('click', () => turnSel('h'))
  $('flip-v').addEventListener('click', () => turnSel('v'))
  $('front').addEventListener('click', () => layerSel(true))
  $('back').addEventListener('click', () => layerSel(false))
  $('tool-line').addEventListener('click', () => setTool(S.tool === 'line' ? null : 'line'))
  $('frame').addEventListener('click', async () => {
    const w = $('wrap')
    const x = snapV((w.scrollLeft + w.clientWidth / 2) / S.zoom - 200); const y = snapV((w.scrollTop + w.clientHeight / 2) / S.zoom - 130)
    const id = await op({ type: 'frame', title: 'Region', x, y, w: 400, h: 260 })
    if (id) { clearSel(); S.sel.add(id); render() }
  })
  $('arrange').addEventListener('change', e => {
    const v = e.target.value
    e.target.value = ''
    if (v) arrange(v)
  })
  $('group').addEventListener('click', groupSel)
  $('ungroup').addEventListener('click', ungroupSel)
  $('delete').addEventListener('click', deleteSel)
  $('undo').addEventListener('click', undo)
  $('redo').addEventListener('click', redo)
  $('tidy').addEventListener('click', tidy)
  $('zoomin').addEventListener('click', () => setZoom(S.zoom * 1.25))
  $('zoomout').addEventListener('click', () => setZoom(S.zoom / 1.25))
  $('zoom100').addEventListener('click', () => setZoom(1))
  $('fit').addEventListener('click', fit)
  $('output').addEventListener('change', e => { const v = e.target.value; e.target.value = ''; output(v) })
  $('theme').addEventListener('click', () => {
    const dark = document.documentElement.dataset.theme !== 'dark'
    document.documentElement.dataset.theme = dark ? 'dark' : 'light'
    try { localStorage.setItem('diagram-theme', dark ? 'dark' : 'light') } catch (_) {}
    render()
  })
  $('history').addEventListener('click', toggleHistory)
  $('prop-show').addEventListener('click', () => S.preview ? endPreview() : startPreview())
  $('prop-accept').addEventListener('click', acceptProposal)
  $('prop-reject').addEventListener('click', rejectProposal)
  document.documentElement.dataset.theme = startTheme()
  $('wrap').addEventListener('scroll', drawChrome)
  $('snap').addEventListener('change', e => { S.snap = e.target.checked })
  $('new').addEventListener('click', newDiagram)
  $('import').addEventListener('click', () => $('import-file').click())
  $('import-file').addEventListener('change', e => {
    const f = e.target.files[0]
    e.target.value = ''
    if (f) importSvg(f)
  })
  $('pick').addEventListener('change', e => open(e.target.value))
  $('keep').addEventListener('click', keepMine)
  $('take').addEventListener('click', takeTheirs)

  const code = $('code')
  code.addEventListener('input', () => {
    if (S.undo[S.undo.length - 1] !== S.source && !S.typing) S.undo.push(S.source)
    S.typing = true
    S.redo = []
    S.source = code.value
    clearTimeout(S.sceneTimer)
    S.sceneTimer = setTimeout(() => { S.typing = false; redrawFromText() }, 220)
    scheduleSave()
  })
  code.addEventListener('keydown', e => {
    if (e.key === 'Tab') {
      e.preventDefault()
      const a = code.selectionStart
      code.setRangeText('    ', a, code.selectionEnd, 'end')
      code.dispatchEvent(new Event('input'))
    }
  })

  const svg = $('svg')
  svg.addEventListener('pointerdown', onDown)
  svg.addEventListener('pointermove', onMove)
  svg.addEventListener('pointerup', onUp)
  // The picture is drawn again on every press, so the two presses of a
  // double click land on different elements and no dblclick comes:
  // count them on mousedown instead.
  // preventDefault: the press would otherwise move the focus to the
  // canvas after the text field opened, and close it at once.
  svg.addEventListener('mousedown', e => { if (e.button === 0 && e.detail === 2) { e.preventDefault(); onDouble(e) } })
  svg.addEventListener('pointerleave', () => { if (!S.drag) setHover(null) })
  const wrap = $('wrap')
  wrap.addEventListener('keydown', onKey)
  wrap.addEventListener('dragover', e => {
    if (e.dataTransfer.types.includes('text/x-shape') || e.dataTransfer.types.includes('text/x-icon')) e.preventDefault()
  })
  wrap.addEventListener('drop', e => {
    const shape = e.dataTransfer.getData('text/x-shape')
    const icon = e.dataTransfer.getData('text/x-icon')
    if (!shape && !icon) return
    e.preventDefault()
    const p = toDiagram(e)
    const g = groupAt(p, new Set())
    if (shape) addNode(shape, p.x - 50, p.y - 20, g)
    else addIcon(icon, icon.split(':')[1].replace(/-/g, ' '), p.x - 40, p.y - 40, g)
  })
  wrap.addEventListener('wheel', e => {
    if (!e.ctrlKey) return
    e.preventDefault()
    setZoom(S.zoom * (e.deltaY < 0 ? 1.1 : 1 / 1.1))
  }, { passive: false })
}

function setStatus (t) { $('status').textContent = t }

function setZoom (z) {
  S.zoom = Math.max(0.3, Math.min(3, z))
  render()
}

// ── Loading and saving ──

// The diagrams, and names that only have proposals so far (a new
// diagram an AI proposed, rev 0), with how many wait on each.
async function refreshList () {
  const r = await api('api/list')
  const pick = $('pick')
  const list = r.json.diagrams || []
  S.pendingBy = {}
  for (const d of list) if (d.pending) S.pendingBy[d.name] = d.pending
  if (r.json.allProps !== undefined) S.allProps = r.json.allProps
  const names = list.map(d => d.name)
  if (!names.includes(S.name)) names.push(S.name)
  names.sort()
  pick.innerHTML = ''
  for (const n of names) {
    const c = S.pendingBy[n]
    const d = list.find(x => x.name === n)
    pick.add(new Option(n + (c ? ' (' + c + ' proposed' + (d && !d.rev ? ', new' : '') + ')' : ''), n))
  }
  pick.value = S.name
  showOthers()
}

function showOthers () {
  const others = Object.keys(S.pendingBy).filter(n => n !== S.name).sort()
  $('others-bar').hidden = !others.length
  const box = $('others-list')
  box.innerHTML = ''
  for (const n of others) {
    const b = document.createElement('button')
    b.className = 'prop-other'; b.dataset.name = n
    b.textContent = n + ' (' + S.pendingBy[n] + ')'
    b.addEventListener('click', () => open(n))
    box.appendChild(b)
  }
}

// False when it was not opened: changes here were kept, or another
// diagram was opened meanwhile.
async function open (name) {
  const untouched = S.rev === 0 && S.source === 'flowchart TB\n'
  if (S.source !== S.saved && !untouched && !confirm('This diagram has changes not saved yet. Leave it?')) {
    $('pick').value = S.name
    history.replaceState(null, '', '#' + encodeURIComponent(S.name))
    return false
  }
  S.name = name
  // A line half drawn belongs to the diagram it was drawn on.
  if (S.tool) setTool(null)
  const me = ++S.opened
  history.replaceState(null, '', '#' + encodeURIComponent(name))
  const r = await api('api/get?name=' + encodeURIComponent(name))
  // Another diagram was opened while this one was on its way.
  if (S.opened !== me) return false
  S.rev = r.json.rev || 0
  S.by = r.json.by
  S.source = S.saved = r.json.source || ''
  if (S.rev === 0 && !S.source) {
    S.source = 'flowchart TB\n'
    S.saved = ''
  }
  S.undo = []; S.redo = []
  clearSel()
  hideConflict()
  $('history-panel').hidden = true
  $('code').value = S.source
  S.scene = r.json.scene || null
  if (!S.scene) await redrawFromText()
  else render()
  await refreshList()
  S.preview = null
  await loadProposals()
  watch()
  setStatus(S.rev ? 'Saved' : 'New')
  return S.opened === me
}

// Nothing typed here that is not saved: a new diagram nobody has
// touched yet counts as such too.
function unedited () {
  return S.source === S.saved || (S.rev === 0 && S.saved === '' && S.source === 'flowchart TB\n')
}

// ── Proposals ──

async function loadProposals () {
  const me = S.opened
  const r = await api('api/proposals?name=' + encodeURIComponent(S.name))
  if (S.opened !== me) return
  S.proposals = r.json.proposals || []
  S.props = r.json.props || 0
  const p = S.proposals[0]
  if (S.preview && (!p || p.id !== S.preview.id)) endPreview()
  showProposals()
}

// The bar, as the first proposal stands against the diagram now: one made
// from an earlier revision can only be rejected.
function showProposals () {
  const p = S.proposals[0]
  $('proposal-bar').hidden = !p
  if (p) {
    $('prop-text').textContent = 'A change was proposed' + (p.by ? ' by ' + p.by : '') +
      (S.proposals.length > 1 ? ' (and ' + (S.proposals.length - 1) + ' more)' : '') +
      (p.baseRev !== S.rev ? '; the diagram changed since, so it can only be rejected' : '') + '.'
    $('prop-accept').disabled = p.baseRev !== S.rev
  }
}

// The picture and the text as the proposal would leave them; nothing can
// be edited until it ends.
function startPreview () {
  const p = S.proposals[0]
  if (!p) return
  S.preview = { id: p.id, scene: S.scene }
  S.scene = p.scene
  const code = $('code')
  code.value = p.source; code.readOnly = true
  $('prop-show').textContent = 'Back'
  S.sel.clear(); S.selEdges.clear()
  render()
  setStatus('Showing the proposed change')
}

function endPreview () {
  if (!S.preview) return
  S.scene = S.preview.scene
  S.preview = null
  const code = $('code')
  code.value = S.source; code.readOnly = false
  $('prop-show').textContent = 'Show'
  render()
}

async function acceptProposal () {
  const p = S.proposals[0]
  if (!p) return
  // The diagram it was accepted on: answers that come back after another
  // one was opened are not put on that one.
  const name = S.name; const me = S.opened
  const here = () => S.opened === me && S.name === name
  const r = await api('api/proposal/accept', { name, id: p.id })
  if (!here()) return
  endPreview()
  if (r.status === 409) setStatus('The diagram changed since that was proposed; it was not taken')
  else if (r.status !== 200) setStatus((r.json && r.json.error) || 'Could not accept it')
  else {
    const g = await api('api/get?name=' + encodeURIComponent(name))
    if (!here()) return
    // Typed meanwhile: that stays, and the bar offers the saved one.
    if (!unedited()) { showConflict({ rev: g.json.rev, source: g.json.source, by: g.json.by }); return }
    S.rev = g.json.rev; S.by = g.json.by
    S.undo.push(S.source)
    S.source = S.saved = g.json.source || ''
    $('code').value = S.source
    S.scene = g.json.scene
    render()
    setStatus('Accepted the proposed change')
  }
  await loadProposals()
}

async function rejectProposal () {
  const p = S.proposals[0]
  if (!p) return
  const name = S.name; const me = S.opened
  endPreview()
  await api('api/proposal/reject', { name, id: p.id })
  if (S.opened !== me || S.name !== name) return
  setStatus('Rejected the proposed change')
  await loadProposals()
}

async function newDiagram () {
  const n = prompt('Name of the new diagram (letters, digits, - _ .)', '')
  if (!n) return
  if (!NAME_RE.test(n)) { alert('Letters, digits, - _ and . only'); return }
  await open(n)
}

// The diagram written into an SVG by Export SVG: {name, source}, or
// null when the file holds none. The file is only parsed, never shown
// or run, and what it holds is taken as text typed into the page.
function embeddedDiagram (text) {
  const doc = new DOMParser().parseFromString(text, 'image/svg+xml')
  if (doc.getElementsByTagName('parsererror').length) return null
  if (doc.documentElement.namespaceURI !== SVGNS || doc.documentElement.localName !== 'svg') return null
  const ds = doc.getElementsByTagNameNS(EMBED_NS, 'diagram')
  if (ds.length !== 1) return null
  const source = ds[0].textContent
  if (!source.trim()) return null
  return { name: ds[0].getAttribute('name') || '', source }
}

// Open an exported SVG as a diagram again: under a name asked for (the
// one it was exported from at first), as a new revision when the name
// is taken, so what was there before stays in History.
async function importSvg (file) {
  if (file.size > 8 * 1024 * 1024) { alert('That file is too large to open.'); return }
  const d = embeddedDiagram(await file.text())
  if (!d) { alert('This SVG holds no diagram. Only a whole diagram exported from here (Export SVG) can be opened again.'); return }
  const guess = NAME_RE.test(d.name) ? d.name : iconFileName(file.name)
  const n = prompt('Open it as (letters, digits, - _ .)', guess)
  if (!n) return
  if (!NAME_RE.test(n)) { alert('Letters, digits, - _ and . only'); return }
  const g = await api('api/get?name=' + encodeURIComponent(n))
  const seen = g.json.rev || 0
  if (seen && g.json.source !== d.source &&
      !confirm('"' + n + '" already exists. Replace it with the drawing in the file? What is there now stays in History.')) return
  if (!(await open(n))) return
  // Made or changed elsewhere since it was asked about: asked again about
  // what is there now. The save is made on the revision opened, so a
  // change after this one is a conflict, never replaced unasked.
  if (S.rev !== seen && S.source !== d.source &&
      !confirm('"' + n + '" was ' + (seen ? 'changed' : 'made') + ' elsewhere just now. Replace it with the drawing in the file? What is there now stays in History.')) return
  setSource(d.source)
}

function scheduleSave () {
  clearTimeout(S.saveTimer)
  setStatus('Editing…')
  S.saveTimer = setTimeout(save, 700)
}

// One save at a time; a change made while one is on its way is saved
// when it comes back.
async function save () {
  if (S.conflict) return
  if (S.saving) { S.saveAgain = true; return }
  const text = S.source
  if (text === S.saved) { setStatus('Saved'); return }
  if (!text.trim()) { setStatus('Empty text is not saved'); return }
  S.saving = text
  setStatus('Saving…')
  try {
    const r = await api('api/save', { name: S.name, source: text, baseRev: S.rev })
    if (r.status === 200) {
      S.rev = r.json.rev
      S.saved = text
      S.by = 'page'
      setStatus('Saved')
      if (S.rev && !$('pick').querySelector('option[value="' + CSS.escape(S.name) + '"]')) refreshList()
    } else if (r.status === 409) {
      showConflict(r.json)
    } else {
      setStatus('Not saved: ' + (r.json.error || ('HTTP ' + r.status)))
    }
  } catch (e) {
    setStatus('Not saved: ' + e.message)
  } finally {
    S.saving = null
  }
  if (S.saveAgain || (S.source !== S.saved && !S.conflict)) { S.saveAgain = false; scheduleSave() }
}

function showConflict (c) {
  S.conflict = c
  $('bar-text').textContent = c.rev
    ? 'This diagram was changed elsewhere' + (c.by ? ' (by ' + c.by + ')' : '') + ' while you were editing. Your text is kept here.'
    : 'This diagram was removed elsewhere while you were editing. Your text is kept here.'
  $('bar').hidden = false
  setStatus('Not saved')
}

function hideConflict () { S.conflict = null; $('bar').hidden = true }

async function keepMine () {
  const c = S.conflict
  if (!c) return
  S.rev = c.rev || 0
  hideConflict()
  await save()
}

async function takeTheirs () {
  const c = S.conflict
  hideConflict()
  // A save waiting to go out would write the text being given up.
  clearTimeout(S.saveTimer); S.saveAgain = false
  if (!c) return
  if (c.source == null) {
    // Removed elsewhere: the text here goes too (undo brings it back).
    S.rev = 0; S.by = c.by
    setSource('', null, { save: false })
    S.saved = ''
    setStatus('Removed elsewhere')
    return
  }
  S.rev = c.rev; S.by = c.by
  setSource(c.source, null, { save: false })
  S.saved = c.source
  setStatus('Saved')
}

// Changes made elsewhere (another page, an AI over MCP) come in here.
// One wait at a time: the one for the diagram open before is called off,
// so waits left behind never take the connections the page has to the
// server (a browser opens only a few to one server).
async function watch () {
  const me = ++S.watching
  if (S.waitAbort) S.waitAbort.abort()
  const stop = S.waitAbort = new AbortController()
  while (me === S.watching) {
    let r
    try {
      r = await api('api/wait?name=' + encodeURIComponent(S.name) + '&rev=' + S.rev + '&props=' + S.props + '&all=' + S.allProps + '&icons=' + S.iconsAt, undefined, stop.signal)
    } catch (_) {
      if (me !== S.watching) return
      await new Promise(res => setTimeout(res, 2000))
      continue
    }
    if (me !== S.watching) return
    if (r.json.props !== undefined && r.json.props !== S.props) await loadProposals()
    if (r.json.allProps !== undefined && r.json.allProps !== S.allProps) await refreshList()
    if (r.json.icons !== undefined && r.json.icons !== S.iconsAt) {
      S.iconsAsked = {}
      // A pack that did not come leaves the stamp as it was, so the next
      // wait returns at once and tries again: after a pause that doubles,
      // up to 30 s, so a server that keeps failing is not asked in a loop.
      if (await loadIcons()) {
        S.iconsAt = Math.max(S.iconsAt, r.json.icons)
        S.iconsBackoff = 0
      } else {
        S.iconsBackoff = Math.min(30000, (S.iconsBackoff || 500) * 2)
        await new Promise(res => setTimeout(res, S.iconsBackoff))
        if (me !== S.watching) return
      }
    }
    if (me !== S.watching) return
    const rev = r.json.rev
    if (rev === undefined || rev === S.rev || S.saving) continue
    if (S.preview) endPreview()
    const g = await api('api/get?name=' + encodeURIComponent(S.name))
    if (me !== S.watching || g.json.rev === S.rev) continue
    if (unedited() && !S.drag && !S.editing) {
      S.rev = g.json.rev; S.by = g.json.by
      S.undo.push(S.source)
      S.source = S.saved = g.json.source || ''
      $('code').value = S.source
      S.scene = g.json.scene
      render()
      setStatus('Updated by ' + (g.json.by || 'someone'))
    } else {
      showConflict({ rev: g.json.rev, source: g.json.rev ? g.json.source : null, by: g.json.by })
    }
  }
}

// ── Text and picture ──

async function redrawFromText () {
  const text = S.source
  const r = await api('api/scene', { source: text })
  if (text !== S.source) return
  S.scene = r.json
  render()
}

// A new text from an edit: into the editor, the picture, the undo list.
function setSource (text, scene, opts) {
  opts = opts || {}
  if (opts.undo !== false && text !== S.source) { S.undo.push(S.source); S.redo = [] }
  S.source = text
  const code = $('code')
  if (code.value !== text) {
    const top = code.scrollTop
    code.value = text
    code.scrollTop = top
  }
  if (scene) { S.scene = scene; render() } else redrawFromText()
  if (opts.save !== false) scheduleSave()
}

// A request made on the text, answered for the text it was sent with.
// When the text changes on the way (typing, undo, a change from
// elsewhere) the answer is not taken: the request is made again on the
// text there now, so nothing written meanwhile is lost. Null when a
// diagram was opened since the request was asked for (`opened`), even
// the same one again: it is not made on that one.
async function onText (path, body, opened) {
  for (let i = 0; i < 3; i++) {
    if (S.opened !== opened) return null
    const sent = S.source
    const r = await api(path, body(sent))
    if (S.opened !== opened) return null
    if (S.source === sent || r.status !== 200) return r
  }
  return { status: 409, json: { error: 'Not made: the text kept changing; try again' } }
}

// Edits go one after another, each on the text the last one left. An
// array of edits is one change (one undo step); an edit in it may name
// what an earlier one made as "$k".
let queue = Promise.resolve()
function op (o) {
  // Nothing is changed while a proposal is shown.
  if (S.preview) return Promise.resolve(null)
  const opened = S.opened
  const p = queue.then(async () => {
    const r = await onText('api/op', src => Array.isArray(o) ? { source: src, ops: o } : { source: src, op: o }, opened)
    if (!r) return null
    if (r.status !== 200) { setStatus(r.json.error || 'Edit refused'); render(); return null }
    setSource(r.json.source, r.json.scene)
    return Array.isArray(o) ? (r.json.made || []) : r.json.id
  })
  queue = p.catch(() => null)
  return p
}

async function tidy () {
  const ids = selNodes()
  const r = await onText('api/layout', src => ids.length >= 2 ? { source: src, ids } : { source: src, fresh: true }, S.opened)
  if (!r) return
  if (r.status === 200) setSource(r.json.source, r.json.scene)
  else setStatus(r.json.error || 'Cannot lay out this diagram')
}

function undo () {
  if (!S.undo.length) return
  S.redo.push(S.source)
  setSource(S.undo.pop(), null, { undo: false })
}

function redo () {
  if (!S.redo.length) return
  S.undo.push(S.source)
  setSource(S.redo.pop(), null, { undo: false })
}

// ── Drawing ──

function shapeInto (parent, shape, x, y, w, h) {
  const cls = { class: 'body' }
  const poly = pts => el('polygon', Object.assign({ points: pts.map(p => p.join(',')).join(' ') }, cls), parent)
  const pth = (d, extra) => el('path', Object.assign({ d }, cls, extra || {}), parent)
  const line = (x1, y1, x2, y2) => el('line', { x1, y1, x2, y2, class: 'body' }, parent)
  const r = x + w; const b = y + h; const cx = x + w / 2; const cy = y + h / 2
  const k = Math.min(16, w / 5)
  const wave = Math.min(8, h / 5)
  shape = ALIAS[shape] || shape
  switch (shape) {
    case 'odd': return poly([[x, y], [r, y], [r, b], [x, b], [x + k, cy]])
    case 'doc': return pth(`M${x},${y} H${r} V${b - wave} Q${x + w * 0.75},${b - wave * 2.2} ${cx},${b - wave} T${x},${b - wave} Z`)
    case 'lin-doc': {
      pth(`M${x},${y} H${r} V${b - wave} Q${x + w * 0.75},${b - wave * 2.2} ${cx},${b - wave} T${x},${b - wave} Z`)
      return line(x + 10, y, x + 10, b - wave)
    }
    case 'tag-doc': {
      pth(`M${x},${y} H${r} V${b - wave} Q${x + w * 0.75},${b - wave * 2.2} ${cx},${b - wave} T${x},${b - wave} Z`)
      return pth(`M${r - 16},${b - wave * 1.4} L${r},${b - wave * 2.6}`)
    }
    case 'docs': {
      pth(`M${x + 8},${y} H${r} V${b - wave - 8}`, { 'fill-opacity': 0 })
      pth(`M${x + 4},${y + 4} H${r - 4} V${b - wave - 4}`, { 'fill-opacity': 0 })
      return pth(`M${x},${y + 8} H${r - 8} V${b - wave} Q${x + (w - 8) * 0.75},${b - wave * 2.2} ${x + (w - 8) / 2},${b - wave} T${x},${b - wave} Z`)
    }
    case 'card': return poly([[x + 12, y], [r, y], [r, b], [x, b], [x, y + 12]])
    case 'delay': return pth(`M${x},${y} H${r - h / 2} A${h / 2},${h / 2} 0 0 1 ${r - h / 2},${b} H${x} Z`)
    case 'h-cyl': {
      const e = Math.min(10, w / 6)
      pth(`M${x + e},${y} H${r - e} A${e},${h / 2} 0 0 1 ${r - e},${b} H${x + e} A${e},${h / 2} 0 0 1 ${x + e},${y} Z`)
      return pth(`M${r - e},${y} A${e},${h / 2} 0 0 0 ${r - e},${b}`, { 'fill-opacity': 0 })
    }
    case 'lin-cyl': {
      const e = Math.min(8, h / 5)
      pth(`M${x},${y + e} A${w / 2},${e} 0 0 1 ${r},${y + e} V${b - e} A${w / 2},${e} 0 0 1 ${x},${b - e} Z`)
      pth(`M${x},${y + e} A${w / 2},${e} 0 0 0 ${r},${y + e}`, { 'fill-opacity': 0 })
      return pth(`M${x},${y + e * 2.4} A${w / 2},${e} 0 0 0 ${r},${y + e * 2.4}`, { 'fill-opacity': 0 })
    }
    case 'display': return pth(`M${x},${cy} L${x + k},${y} H${r - h / 2} A${h / 2},${h / 2} 0 0 1 ${r - h / 2},${b} H${x + k} Z`)
    case 'div-rect': { el('rect', Object.assign({ x, y, width: w, height: h }, cls), parent); return line(x, y + 12, r, y + 12) }
    case 'st-rect': {
      el('rect', Object.assign({ x: x + 8, y, width: w - 8, height: h - 8 }, cls), parent)
      el('rect', Object.assign({ x: x + 4, y: y + 4, width: w - 8, height: h - 8 }, cls), parent)
      return el('rect', Object.assign({ x, y: y + 8, width: w - 8, height: h - 8 }, cls), parent)
    }
    case 'tag-rect': { el('rect', Object.assign({ x, y, width: w, height: h }, cls), parent); return poly([[r - 14, b], [r, b], [r, b - 14]]) }
    case 'lin-rect': { el('rect', Object.assign({ x, y, width: w, height: h }, cls), parent); return line(x + 8, y, x + 8, b) }
    case 'win-pane': {
      el('rect', Object.assign({ x, y, width: w, height: h }, cls), parent)
      line(x + 10, y, x + 10, b); return line(x, y + 10, r, y + 10)
    }
    case 'bow-rect': return pth(`M${x + 10},${y} H${r} A10,${h / 2} 0 0 0 ${r},${b} H${x + 10} A10,${h / 2} 0 0 1 ${x + 10},${y} Z`)
    case 'sl-rect': return poly([[x, y + h * 0.3], [r, y], [r, b], [x, b]])
    case 'notch-pent': return poly([[x + k, y], [r - k, y], [r, y + k], [r, b], [x, b], [x, y + k]])
    case 'tri': return poly([[cx, y], [r, b], [x, b]])
    case 'flip-tri': return poly([[x, y], [r, y], [cx, b]])
    case 'hourglass': return poly([[x, y], [r, y], [x, b], [r, b]])
    case 'fork': return el('rect', Object.assign({ x, y: cy - 5, width: w, height: 10, style: 'fill: var(--node-stroke)' }, cls), parent)
    case 'sm-circ': { const rr = Math.min(w, h) / 2; return el('circle', Object.assign({ cx, cy, r: Math.min(rr, 14) }, cls), parent) }
    case 'fr-circ': {
      const rr = Math.min(14, Math.min(w, h) / 2)
      el('circle', Object.assign({ cx, cy, r: rr }, cls), parent)
      return el('circle', { cx, cy, r: rr - 5, class: 'body', style: 'fill: var(--node-stroke)' }, parent)
    }
    case 'f-circ': return el('circle', { cx, cy, r: 6, class: 'body', style: 'fill: var(--node-stroke)' }, parent)
    case 'cross-circ': {
      const rr = Math.min(w, h) / 2
      el('circle', Object.assign({ cx, cy, r: rr }, cls), parent)
      const q = rr * 0.707
      line(cx - q, cy - q, cx + q, cy + q); return line(cx + q, cy - q, cx - q, cy + q)
    }
    case 'bolt': return pth(`M${x + w * 0.55},${y} L${x + w * 0.2},${cy + 4} H${cx} L${x + w * 0.45},${b} L${x + w * 0.8},${cy - 4} H${cx} Z`)
    case 'brace': { el('rect', { x, y, width: w, height: h, class: 'body', style: 'fill: transparent; stroke: none' }, parent); return pth(`M${x + 12},${y} Q${x + 4},${y} ${x + 4},${y + 8} V${cy - 6} L${x},${cy} L${x + 4},${cy + 6} V${b - 8} Q${x + 4},${b} ${x + 12},${b}`, { 'fill-opacity': 0 }) }
    case 'brace-r': { el('rect', { x, y, width: w, height: h, class: 'body', style: 'fill: transparent; stroke: none' }, parent); return pth(`M${r - 12},${y} Q${r - 4},${y} ${r - 4},${y + 8} V${cy - 6} L${r},${cy} L${r - 4},${cy + 6} V${b - 8} Q${r - 4},${b} ${r - 12},${b}`, { 'fill-opacity': 0 }) }
    case 'braces': {
      el('rect', { x, y, width: w, height: h, class: 'body', style: 'fill: transparent; stroke: none' }, parent)
      pth(`M${x + 12},${y} Q${x + 4},${y} ${x + 4},${y + 8} V${cy - 6} L${x},${cy} L${x + 4},${cy + 6} V${b - 8} Q${x + 4},${b} ${x + 12},${b}`, { 'fill-opacity': 0 })
      return pth(`M${r - 12},${y} Q${r - 4},${y} ${r - 4},${y + 8} V${cy - 6} L${r},${cy} L${r - 4},${cy + 6} V${b - 8} Q${r - 4},${b} ${r - 12},${b}`, { 'fill-opacity': 0 })
    }
    case 'flag': return pth(`M${x},${y + wave} Q${x + w / 4},${y - wave} ${cx},${y + wave} T${r},${y + wave} V${b - wave} Q${x + w * 0.75},${b + wave} ${cx},${b - wave} T${x},${b - wave} Z`)
    case 'cloud': return pth(`M${x + w * 0.25},${b} A${w * 0.18},${h * 0.3} 0 0 1 ${x + w * 0.15},${cy} A${w * 0.2},${h * 0.32} 0 0 1 ${x + w * 0.38},${y + h * 0.18} A${w * 0.2},${h * 0.32} 0 0 1 ${x + w * 0.7},${y + h * 0.16} A${w * 0.18},${h * 0.3} 0 0 1 ${x + w * 0.88},${cy} A${w * 0.16},${h * 0.3} 0 0 1 ${x + w * 0.75},${b} Z`)
    case 'bang': {
      const pts = []
      for (let i = 0; i < 16; i++) {
        const a = i / 16 * Math.PI * 2; const f = i % 2 ? 0.72 : 1
        pts.push([cx + Math.cos(a) * w / 2 * f, cy + Math.sin(a) * h / 2 * f])
      }
      return poly(pts)
    }
    case 'text': return el('rect', { x, y, width: w, height: h, class: 'body', style: 'fill: transparent; stroke: none' }, parent)
    case 'round': return el('rect', Object.assign({ x, y, width: w, height: h, rx: 10 }, cls), parent)
    case 'stadium': return el('rect', Object.assign({ x, y, width: w, height: h, rx: h / 2 }, cls), parent)
    case 'circle': return el('ellipse', Object.assign({ cx, cy, rx: w / 2, ry: h / 2 }, cls), parent)
    case 'double-circle': {
      el('ellipse', Object.assign({ cx, cy, rx: w / 2, ry: h / 2 }, cls), parent)
      return el('ellipse', Object.assign({ cx, cy, rx: w / 2 - 5, ry: h / 2 - 5 }, cls), parent)
    }
    case 'decision': return poly([[cx, y], [r, cy], [cx, b], [x, cy]])
    case 'hexagon': return poly([[x + k, y], [r - k, y], [r, cy], [r - k, b], [x + k, b], [x, cy]])
    case 'lean-right': return poly([[x + k, y], [r, y], [r - k, b], [x, b]])
    case 'lean-left': return poly([[x, y], [r - k, y], [r, b], [x + k, b]])
    case 'trapezoid': return poly([[x + k, y], [r - k, y], [r, b], [x, b]])
    case 'trapezoid-alt': return poly([[x, y], [r, y], [r - k, b], [x + k, b]])
    case 'flag': return poly([[x, y], [r, y], [r, b], [x, b], [x + k, cy]])
    case 'cylinder': {
      const e = Math.min(8, h / 5)
      el('path', Object.assign({
        d: `M${x},${y + e} A${w / 2},${e} 0 0 1 ${r},${y + e} V${b - e} A${w / 2},${e} 0 0 1 ${x},${b - e} Z`
      }, cls), parent)
      return el('path', { d: `M${x},${y + e} A${w / 2},${e} 0 0 0 ${r},${y + e}`, class: 'body', 'fill-opacity': 0 }, parent)
    }
    case 'subroutine': {
      el('rect', Object.assign({ x, y, width: w, height: h }, cls), parent)
      el('line', { x1: x + 8, y1: y, x2: x + 8, y2: b, class: 'body' }, parent)
      return el('line', { x1: r - 8, y1: y, x2: r - 8, y2: b, class: 'body' }, parent)
    }
    default: return el('rect', Object.assign({ x, y, width: w, height: h, rx: 2 }, cls), parent)
  }
}

// ── Icons ──
//
// Packs in Iconify's JSON: the built-in ones and those a team added to the
// server. An icon is drawn from plain shape elements only: anything else
// in a pack (scripts, links, foreign content, event attributes) is left out.

const ICON_TAGS = new Set(['g', 'path', 'circle', 'ellipse', 'rect', 'line', 'polyline', 'polygon'])
const ICON_ATTRS = new Set(['d', 'cx', 'cy', 'r', 'rx', 'ry', 'x', 'y', 'width', 'height', 'x1', 'y1', 'x2', 'y2',
  'points', 'fill', 'stroke', 'stroke-width', 'stroke-linecap', 'stroke-linejoin', 'stroke-dasharray',
  'stroke-miterlimit', 'fill-rule', 'clip-rule', 'opacity', 'fill-opacity', 'stroke-opacity', 'transform'])

S.icons = {}
S.iconUrls = {}
S.iconsAt = 0

// The packs, fetched again only when their address changed (a pack
// people added to has a new one each time). `iconsAt` is the stamp the
// page waits on to learn of packs added from another page.
// Gives whether the list and every pack in it came; a pack that came is
// kept and not fetched again, one that did not is tried on the next call.
// Only when all came does the page take the stamp they were listed at.
async function loadIcons () {
  let all = true
  try {
    const r = await api('api/icons')
    if (r.status !== 200) throw new Error('icons: ' + r.status)
    for (const p of r.json.packs || []) {
      if (S.iconUrls[p.prefix] === p.url && S.icons[p.prefix]) continue
      try {
        const res = await fetch(p.url)
        if (!res.ok) throw new Error(p.url + ': ' + res.status)
        S.icons[p.prefix] = await res.json()
        S.iconUrls[p.prefix] = p.url
      } catch (_) { all = false }
    }
    if (all && r.json.stamp !== undefined) S.iconsAt = Math.max(S.iconsAt, r.json.stamp)
  } catch (_) { all = false }
  buildLibrary()
  render()
  return all
}

// An icon from a pack this page has not got: look once more, as someone
// may have added it since the page loaded.
S.iconsAsked = {}
function askForPack (pfx) {
  if (S.iconsAsked[pfx]) return
  S.iconsAsked[pfx] = true
  setTimeout(loadIcons, 0)
}

function safeCopy (src, into) {
  for (const c of src.childNodes) {
    if (c.nodeType !== 1 || !ICON_TAGS.has(c.localName)) continue
    const n = document.createElementNS(SVGNS, c.localName)
    for (const a of c.attributes) {
      const v = a.value
      if (ICON_ATTRS.has(a.name) && !/url\(|javascript:|expression/i.test(v)) n.setAttribute(a.name, v)
    }
    into.appendChild(n)
    safeCopy(c, n)
  }
}

// Draw icon `ref` ("pack:name") at x, y in a size × size box.
function iconInto (parent, ref, x, y, size) {
  const [pfx, name] = String(ref).split(':')
  const pack = S.icons[pfx]
  const icon = pack && pack.icons && pack.icons[name]
  if (!icon) {
    if (pfx) askForPack(pfx)
    el('rect', { x, y, width: size, height: size, rx: 6, class: 'missing-icon' }, parent)
    return
  }
  const w = icon.width || pack.width || 24; const h = icon.height || pack.height || 24
  const sc = size / Math.max(w, h)
  const g = el('g', { class: 'icon', transform: `translate(${x + (size - w * sc) / 2},${y + (size - h * sc) / 2}) scale(${sc})` }, parent)
  const doc = new DOMParser().parseFromString('<svg xmlns="' + SVGNS + '">' + icon.body + '</svg>', 'image/svg+xml')
  if (doc.documentElement.localName === 'svg') safeCopy(doc.documentElement, g)
}

// ── Library ──

function libraryItems () {
  const items = []
  for (const [k, t] of SHAPES) items.push({ group: 'Flowchart', kind: 'shape', value: k, title: t })
  for (const [k, t] of SHAPES11) items.push({ group: 'More shapes', kind: 'shape', value: k, title: t })
  const names = { infra: 'Infrastructure', cloud: 'Cloud', circuit: 'Electrical', logic: 'Digital logic' }
  for (const [pfx, pack] of Object.entries(S.icons)) {
    for (const name of Object.keys(pack.icons || {})) {
      items.push({ group: names[pfx] || pfx, kind: 'icon', value: pfx + ':' + name, title: name.replace(/-/g, ' ') })
    }
  }
  return items
}

function buildLibrary () {
  const lib = $('library')
  if (!lib) return
  const q = ($('lib-search').value || '').toLowerCase()
  const list = $('lib-list')
  list.innerHTML = ''
  let group = null; let box = null
  const open = libPrefs().open || {}
  for (const it of libraryItems()) {
    if (q && !(it.title.toLowerCase().includes(q) || it.value.toLowerCase().includes(q) || it.group.toLowerCase().includes(q))) continue
    if (it.group !== group) {
      group = it.group
      // A group folds away; a search shows what it finds in every group.
      const shown = q ? true : (group in open ? open[group] : group === 'Flowchart')
      const h = document.createElement('button'); h.className = 'lib-head' + (shown ? ' open' : '')
      h.textContent = group; h.dataset.group = group; h.setAttribute('aria-expanded', String(shown))
      list.appendChild(h)
      box = document.createElement('div'); box.className = 'lib-grid'; box.hidden = !shown
      const g = group; const b0 = box
      h.addEventListener('click', () => {
        const now = b0.hidden
        b0.hidden = !now; h.classList.toggle('open', now); h.setAttribute('aria-expanded', String(now))
        if (!q) { const p = libPrefs(); p.open = Object.assign(p.open || {}, { [g]: now }); saveLibPrefs(p) }
      })
      list.appendChild(box)
    }
    const b = document.createElement('button')
    b.className = 'lib-item'; b.title = it.title + ' — click to add, Shift+click to change the selected boxes'
    b.draggable = true; b.dataset.kind = it.kind; b.dataset.value = it.value
    const sv = el('svg', { viewBox: '0 0 52 40' }, b)
    if (it.kind === 'shape') shapeInto(sv, it.value, 4, 6, 44, 28)
    else iconInto(sv, it.value, 10, 4, 32)
    const cap = document.createElement('span'); cap.textContent = it.title
    b.appendChild(cap)
    b.addEventListener('dragstart', e => { e.dataTransfer.setData('text/x-' + it.kind, it.value) })
    b.addEventListener('click', e => {
      const groups = [...S.sel].filter(isGroup)
      if (e.shiftKey && it.kind === 'icon' && groups.length && !selNodes().length) {
        op({ type: 'look', ids: groups, props: { icon: it.value } })
      } else if (e.shiftKey && selNodes().length) {
        const ops = selNodes().map(id => it.kind === 'shape' ? { type: 'shape', id, shape: it.value } : { type: 'icon', id, icon: it.value })
        op(ops)
      } else if (it.kind === 'shape') addAtView(it.value)
      else addIconAtView(it.value, it.title)
    })
    box.appendChild(b)
  }
}

// What this browser keeps of the library: the groups open, and whether
// it is folded away. It works the same when nothing can be kept.
function libPrefs () {
  try { return JSON.parse(localStorage.getItem('diagram-library') || '{}') || {} } catch (_) { return {} }
}
function saveLibPrefs (p) {
  try { localStorage.setItem('diagram-library', JSON.stringify(p)) } catch (_) {}
}
function foldLibrary (folded) {
  const lib = $('library')
  lib.classList.toggle('folded', folded)
  $('lib-fold').textContent = folded ? '›' : '‹'
  $('lib-fold').title = folded ? 'Show the library' : 'Fold the library away'
  const p = libPrefs(); p.folded = folded; saveLibPrefs(p)
}

// An SVG file as an icon: its plain shape elements, attributes and the
// properties of their style that an icon may use, in a group carrying
// what the file's root says (its fill, stroke…) and moving its view box
// to 0,0. Anything else (text, images, links, scripts) is left out.
function svgIcon (text) {
  const doc = new DOMParser().parseFromString(text, 'image/svg+xml')
  const root = doc.documentElement
  if (!root || root.localName !== 'svg') return null
  const num = v => { const n = parseFloat(v); return isFinite(n) && n > 0 ? n : 0 }
  let [x0, y0, w, h] = (root.getAttribute('viewBox') || '').split(/[\s,]+/).map(Number)
  if (!(w > 0 && h > 0)) { x0 = 0; y0 = 0; w = num(root.getAttribute('width')) || 24; h = num(root.getAttribute('height')) || 24 }
  const esc = v => String(v).replace(/"/g, '&quot;')
  const attrsOf = n => {
    const out = []
    const style = {}
    for (const d of (n.getAttribute('style') || '').split(';')) {
      const i = d.indexOf(':')
      if (i > 0) style[d.slice(0, i).trim()] = d.slice(i + 1).trim()
    }
    const seen = new Set()
    for (const a of n.attributes) {
      if (ICON_ATTRS.has(a.name) && !/url\(|javascript:|expression|[&<"]/i.test(a.value)) { out.push(a.name + '="' + a.value + '"'); seen.add(a.name) }
    }
    for (const [k, v] of Object.entries(style)) {
      if (ICON_ATTRS.has(k) && !seen.has(k) && !/url\(|javascript:|expression|[&<"]/i.test(v)) out.push(k + '="' + esc(v) + '"')
    }
    return out
  }
  const ser = n => {
    let s = ''
    for (const c of n.childNodes) {
      if (c.nodeType !== 1 || !ICON_TAGS.has(c.localName)) continue
      const a = attrsOf(c)
      const inner = ser(c)
      s += '<' + c.localName + (a.length ? ' ' + a.join(' ') : '') + (inner ? '>' + inner + '</' + c.localName + '>' : '/>')
    }
    return s
  }
  const inner = ser(root)
  if (!inner) return null
  const ra = attrsOf(root).filter(a => !/^(x|y|width|height)=/.test(a))
  if (x0 || y0) ra.push('transform="translate(' + (-x0) + ',' + (-y0) + ')"')
  return { body: '<g' + (ra.length ? ' ' + ra.join(' ') : '') + '>' + inner + '</g>', width: Math.round(w), height: Math.round(h) }
}

// A name for an icon from its file name, as the server takes it.
function iconFileName (f) {
  return f.replace(/\.svg$/i, '').toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/^-+|-+$/g, '').slice(0, 64) || 'icon'
}

// Add symbols from files: SVGs join the pack `prefix`, a JSON file is a
// whole pack (its own prefix). The server keeps them for everyone.
async function addSymbolFiles (files, prefix) {
  const icons = {}
  const said = []
  for (const f of files) {
    const text = await f.text()
    if (/\.json$/i.test(f.name) || f.type === 'application/json') {
      let pack = null
      try { pack = JSON.parse(text) } catch (_) {}
      if (!pack || !pack.icons) { said.push(f.name + ': not a pack'); continue }
      const r = await api('api/icons', { pack })
      said.push(r.status === 200 ? 'pack ' + r.json.prefix + ': ' + r.json.icons + ' icons' : f.name + ': ' + (r.json.error || r.status))
    } else {
      const ic = svgIcon(text)
      if (ic) icons[iconFileName(f.name)] = ic
      else said.push(f.name + ': no shapes in it')
    }
  }
  if (Object.keys(icons).length) {
    const r = await api('api/icons', { prefix, icons })
    said.push(r.status === 200 ? prefix + ': ' + Object.keys(icons).length + ' added' : (r.json.error || 'not added (' + r.status + ')'))
  }
  await loadIcons()
  const p = libPrefs(); p.open = Object.assign(p.open || {}, { [prefix]: true }); saveLibPrefs(p)
  buildLibrary()
  setStatus(said.join('; '))
  return said.join('; ')
}

function addIconAtView (icon, title) {
  const w = $('wrap')
  addIcon(icon, title, (w.scrollLeft + w.clientWidth / 2) / S.zoom - 40, (w.scrollTop + w.clientHeight / 2) / S.zoom - 40, null)
}

async function addIcon (icon, title, x, y, group) {
  const id = await op({ type: 'add', icon, label: title.charAt(0).toUpperCase() + title.slice(1), x: snapV(x), y: snapV(y), group: group || undefined })
  if (!id) return
  clearSel(); S.sel.add(id)
  render()
}

// Text at x, y: `anchor` is start, middle or end; `valign` says whether y is
// the first line (top), the middle of all of them, or the last (bottom).
function textInto (parent, label, cx, cy, cls, anchor, valign) {
  const lines = String(label).split('\n')
  const span = (lines.length - 1) * 17
  const y0 = valign === 'top' ? cy : valign === 'bottom' ? cy - span : cy - span / 2
  const t = el('text', { x: cx, y: y0, 'text-anchor': anchor || 'middle', 'dominant-baseline': 'middle', class: cls || '' }, parent)
  lines.forEach((l, i) => {
    const s = el('tspan', { x: cx, dy: i ? 17 : 0 }, t)
    s.textContent = l
  })
  return t
}

// Where a node's text sits across, from its `text-align` (left and right
// edges given); an icon's text only moves across.
function textPlace (n, left, right) {
  const h = (n.style || {})['text-align']
  if (h === 'left') return { x: left, anchor: 'start' }
  if (h === 'right') return { x: right, anchor: 'end' }
  return { x: (left + right) / 2, anchor: 'middle' }
}

function boxOf (id) {
  const sc = S.scene
  return sc.nodes.find(n => n.id === id) || sc.groups.find(g => g.id === id)
}

// The group boxes, computed again around what they hold (as the server
// does), leaving out boxes being dragged so a group does not follow them.
function groupBoxes (skip) {
  const sc = S.scene
  const out = new Map()
  for (const g of sc.groups.slice().reverse()) {
    const kids = sc.nodes.filter(n => n.parent === g.id && !skip.has(n.id))
      .concat(sc.groups.filter(c => c.parent === g.id && !skip.has(c.id)).map(c => out.get(c.id)))
    const f = g.frame
    if (!kids.length) { out.set(g.id, f ? { x: f.x, y: f.y, w: f.w, h: f.h } : { x: g.x, y: g.y, w: g.w, h: g.h }); continue }
    const x0 = Math.min(...kids.map(b => b.x)); const y0 = Math.min(...kids.map(b => b.y))
    const x1 = Math.max(...kids.map(b => b.x + b.w)); const y1 = Math.max(...kids.map(b => b.y + b.h))
    // A folded group is one box where its contents start.
    if (g.folded) { out.set(g.id, { x: x0 - 20, y: y0 - 40, w: Math.max(180, g.title.length * 8 + 60), h: 60 }); continue }
    const b = { x: x0 - 20, y: y0 - 40, w: x1 - x0 + 40, h: y1 - y0 + 60 }
    // A frame drawn by hand, grown to hold what is in it.
    if (f) {
      const l = Math.min(b.x, f.x); const t = Math.min(b.y, f.y)
      out.set(g.id, { x: l, y: t, w: Math.max(b.x + b.w, f.x + f.w) - l, h: Math.max(b.y + b.h, f.y + f.h) - t })
    } else out.set(g.id, b)
  }
  return out
}

// ── Routing ──
//
// Every end of a link sits on a side of its box (T, R, B, L): the side the
// link is glued to (`%% @port`), or the side facing the other end. Ends on
// one side are spread along it, ordered by where their other ends are, so
// parallel links do not lie on top of each other. An elbow link leaves and
// enters at right angles and goes around the other boxes; it passes
// through its waypoints (`%% @via`). A horizontal segment jumps over the
// vertical segments of links drawn before it.

const SIDES = ['T', 'R', 'B', 'L']
const DIR = { T: [0, -1], R: [1, 0], B: [0, 1], L: [-1, 0] }
const STUB = 16

function center (b) { return [b.x + b.w / 2, b.y + b.h / 2] }

// The sides of a and b that face each other.
function facing (a, b) {
  const [ax, ay] = center(a); const [bx, by] = center(b)
  const dx = bx - ax; const dy = by - ay
  const apart = (lo1, hi1, lo2, hi2) => hi1 < lo2 || hi2 < lo1
  const horiz = apart(a.x, a.x + a.w, b.x, b.x + b.w) &&
    (Math.abs(dx) * (a.h + b.h) >= Math.abs(dy) * (a.w + b.w) || !apart(a.y, a.y + a.h, b.y, b.y + b.h))
  if (horiz) return dx > 0 ? ['R', 'L'] : ['L', 'R']
  return dy > 0 ? ['B', 'T'] : ['T', 'B']
}

// The square an icon is drawn in, inside its node.
function iconBox (n) {
  const size = Math.min(48, n.w - 16, n.h - 28)
  return { x: n.x + (n.w - size) / 2, y: n.y + 4, size }
}

// A node's turn (degrees, clockwise) and flip (`h`, `v` or none).
function lookOf (n) {
  const l = (n && n.look) || {}
  return { turn: +(l.turn || 0), flip: l.flip || '', z: +(l.z || 0), shadow: l.shadow === 'on' }
}

// p flipped, then turned, about (cx, cy), as the picture is drawn.
function turnPoint (p, cx, cy, lk) {
  let dx = p[0] - cx; let dy = p[1] - cy
  if (lk.flip === 'h') dx = -dx
  if (lk.flip === 'v') dy = -dy
  for (let k = 0; k < lk.turn / 90; k++) [dx, dy] = [-dy, dx]
  return [cx + dx, cy + dy]
}

function turnSide (side, lk) {
  const [x, y] = turnPoint(DIR[side], 0, 0, lk)
  return SIDES.find(s => DIR[s][0] === Math.round(x) && DIR[s][1] === Math.round(y))
}

// The SVG transform that flips, then turns, about (cx, cy).
function lookTransform (cx, cy, lk) {
  if (!lk.turn && !lk.flip) return null
  const sx = lk.flip === 'h' ? -1 : 1; const sy = lk.flip === 'v' ? -1 : 1
  return `rotate(${lk.turn} ${cx} ${cy}) translate(${cx} ${cy}) scale(${sx} ${sy}) translate(${-cx} ${-cy})`
}

// The pins of an icon node, where they are drawn: [{ x, y, side }], in
// the order its pack lists them (p0, p1, …).
function pinsOf (n) {
  if (!n || !n.icon) return []
  const [pfx, name] = n.icon.split(':')
  const pack = S.icons[pfx]; const icon = pack && pack.icons && pack.icons[name]
  if (!icon || !Array.isArray(icon.pins)) return []
  const w = icon.width || pack.width || 24; const h = icon.height || pack.height || 24
  const b = iconBox(n); const sc = b.size / Math.max(w, h)
  const ox = b.x + (b.size - w * sc) / 2; const oy = b.y + (b.size - h * sc) / 2
  const lk = lookOf(n); const cx = b.x + b.size / 2; const cy = b.y + b.size / 2
  return icon.pins.filter(q => Array.isArray(q) && DIR[q[2]]).map(([px, py, side]) => {
    const [x, y] = turnPoint([ox + px * sc, oy + py * sc], cx, cy, lk)
    return { x, y, side: turnSide(side, lk) }
  })
}

const pinIndex = s => /^p\d+$/.test(s || '') ? +s.slice(1) : -1

// The pin of n nearest to p, within reach: `pN`, or null.
function nearPin (n, p, reach) {
  let best = null; let bd = reach
  pinsOf(n).forEach((q, k) => {
    const d = Math.hypot(p[0] - q.x, p[1] - q.y)
    if (d <= bd) { bd = d; best = 'p' + k }
  })
  return best
}

// Where a link glued to `end` (a side or a pin) of n starts.
function endPoint (n, end) {
  const pin = pinsOf(n)[pinIndex(end)]
  return pin ? [pin.x, pin.y] : sidePoint(n, DIR[end] ? end : 'R', 0.5)
}

function sidePoint (b, side, f) {
  switch (side) {
    case 'T': return [b.x + b.w * f, b.y]
    case 'B': return [b.x + b.w * f, b.y + b.h]
    case 'L': return [b.x, b.y + b.h * f]
    default: return [b.x + b.w, b.y + b.h * f]
  }
}

// The side of b nearest to p, if p is within `reach` of its middle.
function nearSide (b, p, reach) {
  let best = null; let bd = reach
  for (const s of SIDES) {
    const [x, y] = sidePoint(b, s, 0.5)
    const d = Math.hypot(p[0] - x, p[1] - y)
    if (d <= bd) { bd = d; best = s }
  }
  return best
}

// Where the segment from a box's centre towards p leaves the box.
function border (b, p) {
  const [cx, cy] = center(b)
  const dx = p[0] - cx; const dy = p[1] - cy
  if (!dx && !dy) return [cx, cy]
  const t = Math.min(dx ? (b.w / 2) / Math.abs(dx) : Infinity, dy ? (b.h / 2) / Math.abs(dy) : Infinity)
  return [cx + dx * t, cy + dy * t]
}

// Does the axis-aligned segment p–q pass through box b (shrunk a little)?
function hits (p, q, b) {
  const x0 = Math.min(p[0], q[0]); const x1 = Math.max(p[0], q[0])
  const y0 = Math.min(p[1], q[1]); const y1 = Math.max(p[1], q[1])
  return x1 > b.x + 2 && x0 < b.x + b.w - 2 && y1 > b.y + 2 && y0 < b.y + b.h - 2
}

function crossings (pts, obstacles) {
  let n = 0
  for (let i = 0; i + 1 < pts.length; i++) for (const b of obstacles) if (hits(pts[i], pts[i + 1], b)) n++
  return n
}

function plen (pts) {
  let l = 0
  for (let i = 0; i + 1 < pts.length; i++) l += Math.abs(pts[i + 1][0] - pts[i][0]) + Math.abs(pts[i + 1][1] - pts[i][1])
  return l
}

// Drop repeated points and points in the middle of a straight run (not
// where the line turns back: a waypoint there is kept).
function simplify (pts) {
  const between = (a, b, c) => (b - a) * (c - b) >= 0
  const out = []
  for (const p of pts) {
    const q = out[out.length - 1]
    if (q && q[0] === p[0] && q[1] === p[1]) continue
    out.push(p)
    while (out.length >= 3) {
      const [a, b, c] = out.slice(-3)
      if ((a[0] === b[0] && b[0] === c[0] && between(a[1], b[1], c[1])) ||
          (a[1] === b[1] && b[1] === c[1] && between(a[0], b[0], c[0]))) out.splice(out.length - 2, 1)
      else break
    }
  }
  return out
}

// The best orthogonal way from s to t (both just outside their boxes):
// the fewest boxes crossed, then the shortest, then the fewest bends.
function orth (s, t, obstacles, firstHoriz, prev) {
  const cands = [
    [s, [t[0], s[1]], t], [s, [s[0], t[1]], t],
    [s, [(s[0] + t[0]) / 2, s[1]], [(s[0] + t[0]) / 2, t[1]], t],
    [s, [s[0], (s[1] + t[1]) / 2], [t[0], (s[1] + t[1]) / 2], t]
  ]
  for (const b of obstacles) {
    for (const x of [b.x - 20, b.x + b.w + 20]) cands.push([s, [x, s[1]], [x, t[1]], t])
    for (const y of [b.y - 20, b.y + b.h + 20]) cands.push([s, [s[0], y], [t[0], y], t])
  }
  let best = null; let bs = Infinity
  for (const c of cands) {
    const pts = simplify(c.map(p => [Math.round(p[0]), Math.round(p[1])]))
    let score = crossings(pts, obstacles) * 10000 + plen(pts) + (pts.length - 2) * 30
    if (firstHoriz !== undefined && pts.length > 1) {
      const horiz = pts[0][1] === pts[1][1]
      if (horiz !== firstHoriz) score += 15
    }
    // Turning straight back where the last part came from.
    if (prev && pts.length > 1) {
      const dx = Math.sign(pts[1][0] - pts[0][0]); const dy = Math.sign(pts[1][1] - pts[0][1])
      if (dx === -prev[0] && dy === -prev[1] && (dx || dy)) score += 60
    }
    if (score < bs) { bs = score; best = pts }
  }
  return best
}

// Points through which a link is drawn, and its kind of curve.
function linkPoints (ed, a, b, ends, obstacles) { // eslint-disable-line prefer-const
  if (a === b) {
    const x = a.x + a.w; const y = a.y + a.h / 2
    return { pts: [[x, y - 10], [x + 26, y - 10], [x + 26, y + 10], [x, y + 10]], smooth: false }
  }
  const [so, si] = ends
  const glued = ed.out !== 'auto' || ed.in !== 'auto'
  const via = (ed.via || []).map(p => [p.x, p.y])
  if (ed.route === 'straight' && !glued) {
    const p1 = border(a, via[0] || center(b)); const p2 = border(b, via[via.length - 1] || center(a))
    return { pts: [p1, ...via, p2], smooth: false }
  }
  const p1 = so.point; const p2 = si.point
  const d1 = DIR[so.side]; const d2 = DIR[si.side]
  // Just outside the box, straight out from the end (a pin may sit inside).
  const out = (box, p, side) => side === 'L' ? [box.x - STUB, p[1]] : side === 'R' ? [box.x + box.w + STUB, p[1]]
    : side === 'T' ? [p[0], box.y - STUB] : [p[0], box.y + box.h + STUB]
  const s1 = out(a, p1, so.side)
  const s2 = out(b, p2, si.side)
  if (ed.route === 'straight') return { pts: [p1, ...via, p2], smooth: false }
  if (ed.route === 'curved') {
    if (!via.length) {
      const L = Math.max(30, Math.hypot(p2[0] - p1[0], p2[1] - p1[1]) / 2.5)
      return { pts: [p1, p2], ctrl: [[p1[0] + d1[0] * L, p1[1] + d1[1] * L], [p2[0] + d2[0] * L, p2[1] + d2[1] * L]], smooth: true }
    }
    return { pts: [p1, s1, ...via, s2, p2], smooth: true }
  }
  // Elbow: through each waypoint in turn, never back through its own boxes.
  obstacles = obstacles.concat([a, b])
  const stops = [s1, ...via, s2]
  let pts = [p1]
  for (let i = 0; i + 1 < stops.length; i++) {
    const firstHoriz = i === 0 ? d1[1] === 0 : undefined
    const last = pts.length >= 2 ? pts[pts.length - 1] : null; const before = pts.length >= 2 ? pts[pts.length - 2] : null
    const prev = i === 0 ? d1 : (last && before ? [Math.sign(last[0] - before[0]), Math.sign(last[1] - before[1])] : null)
    const seg = orth(stops[i], stops[i + 1], obstacles, firstHoriz, prev)
    pts = pts.concat(i === 0 ? seg : seg.slice(1))
  }
  pts.push(p2)
  return { pts: simplify(pts), smooth: false }
}

// The point halfway along a polyline.
function halfway (pts) {
  const total = plen(pts) || 1
  let left = total / 2
  for (let i = 0; i + 1 < pts.length; i++) {
    const [a, b] = [pts[i], pts[i + 1]]
    const l = Math.abs(b[0] - a[0]) + Math.abs(b[1] - a[1]) || Math.hypot(b[0] - a[0], b[1] - a[1])
    if (l >= left) { const t = l ? left / l : 0; return [a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t] }
    left -= l
  }
  return pts[0]
}

// SVG path data: straight runs with jumps where a horizontal run crosses
// a vertical run drawn before (`under`), or a smooth curve.
function pathData (r, under) {
  const P = p => p[0].toFixed(1) + ',' + p[1].toFixed(1)
  if (r.smooth) {
    if (r.ctrl) return `M${P(r.pts[0])} C${P(r.ctrl[0])} ${P(r.ctrl[1])} ${P(r.pts[1])}`
    const ps = r.pts
    let d = 'M' + P(ps[0])
    for (let i = 0; i + 1 < ps.length; i++) {
      const p0 = ps[i - 1] || ps[i]; const p1 = ps[i]; const p2 = ps[i + 1]; const p3 = ps[i + 2] || p2
      const c1 = [p1[0] + (p2[0] - p0[0]) / 6, p1[1] + (p2[1] - p0[1]) / 6]
      const c2 = [p2[0] - (p3[0] - p1[0]) / 6, p2[1] - (p3[1] - p1[1]) / 6]
      d += ` C${P(c1)} ${P(c2)} ${P(p2)}`
    }
    return d
  }
  const ps = r.pts
  let d = 'M' + P(ps[0])
  for (let i = 0; i + 1 < ps.length; i++) {
    const a = ps[i]; const b = ps[i + 1]
    if (a[1] === b[1] && a[0] !== b[0]) {
      const dir = Math.sign(b[0] - a[0])
      const xs = under.filter(v => v.x > Math.min(a[0], b[0]) + 6 && v.x < Math.max(a[0], b[0]) - 6 &&
        a[1] > v.y0 + 1 && a[1] < v.y1 - 1).map(v => v.x).sort((p, q) => (p - q) * dir)
      for (const x of xs) {
        d += ` L${P([x - 5 * dir, a[1]])} A5,5 0 0 ${dir > 0 ? 1 : 0} ${P([x + 5 * dir, a[1]])}`
      }
    }
    d += ' L' + P(b)
  }
  return d
}

// All links laid out: ends spread on their sides, points, path data.
function routeAll (sc, boxes) {
  const plans = []
  const bySide = new Map()
  for (const ed of sc.edges) {
    const a = boxes.get(ed.src); const b = boxes.get(ed.dst)
    if (!a || !b) continue
    const [fo, fi] = facing(a, b)
    const plan = { ed, a, b, ends: [{}, {}] }
    plans.push(plan)
    for (const [k, box, node, glued, dflt, other] of [[0, ed.src, a, ed.out, fo, b], [1, ed.dst, b, ed.in, fi, a]]) {
      // On a pin: there, leaving the way the pin points.
      const pin = pinsOf(node)[pinIndex(glued)]
      if (pin) { plan.ends[k] = { side: pin.side, point: [pin.x, pin.y] }; continue }
      const side = glued && DIR[glued] ? glued : dflt
      plan.ends[k] = { side }
      const key = box + '|' + side
      if (!bySide.has(key)) bySide.set(key, [])
      bySide.get(key).push({ plan, k, other })
    }
  }
  for (const [key, list] of bySide) {
    const side = key.split('|').pop()
    const along = o => (side === 'T' || side === 'B') ? center(o)[0] : center(o)[1]
    list.sort((p, q) => along(p.other) - along(q.other))
    list.forEach((e, idx) => {
      const box = e.k === 0 ? e.plan.a : e.plan.b
      e.plan.ends[e.k].point = sidePoint(box, side, (idx + 1) / (list.length + 1))
    })
  }
  const nodes = sc.nodes.map(n => boxes.get(n.id))
  const verticals = []
  for (const p of plans) {
    const obstacles = nodes.filter(n => n !== p.a && n !== p.b && !(p.a.x <= n.x && p.a.y <= n.y && n.x + n.w <= p.a.x + p.a.w && n.y + n.h <= p.a.y + p.a.h) && !(p.b.x <= n.x && p.b.y <= n.y && n.x + n.w <= p.b.x + p.b.w && n.y + n.h <= p.b.y + p.b.h))
    p.r = linkPoints(p.ed, p.a, p.b, p.ends, obstacles)
    p.d = pathData(p.r, verticals)
    p.mid = p.r.smooth && p.r.ctrl ? [(p.r.pts[0][0] + p.r.pts[1][0] + p.r.ctrl[0][0] + p.r.ctrl[1][0]) / 4, (p.r.pts[0][1] + p.r.pts[1][1] + p.r.ctrl[0][1] + p.r.ctrl[1][1]) / 4] : halfway(p.r.pts)
    if (!p.r.smooth) {
      for (let i = 0; i + 1 < p.r.pts.length; i++) {
        const [a, b] = [p.r.pts[i], p.r.pts[i + 1]]
        if (a[0] === b[0] && a[1] !== b[1]) verticals.push({ x: a[0], y0: Math.min(a[1], b[1]), y1: Math.max(a[1], b[1]) })
      }
    }
  }
  return plans
}

function defs (svg) {
  const d = el('defs', {}, svg)
  const p = el('pattern', { id: 'grid', width: 100, height: 100, patternUnits: 'userSpaceOnUse' }, d)
  for (let i = 0; i < 100; i += GRID) {
    el('line', { x1: i, y1: 0, x2: i, y2: 100, stroke: i ? 'var(--grid-minor)' : 'var(--grid-major)' }, p)
    el('line', { x1: 0, y1: i, x2: 100, y2: i, stroke: i ? 'var(--grid-minor)' : 'var(--grid-major)' }, p)
  }
  const marker = (id, build, start) => {
    const m = el('marker', { id, viewBox: '0 0 10 10', refX: start ? 1 : 9, refY: 5, markerWidth: 9, markerHeight: 9, orient: 'auto-start-reverse', markerUnits: 'userSpaceOnUse' }, d)
    build(m)
  }
  marker('m-arrow', m => el('path', { d: 'M0,0 L10,5 L0,10 z', fill: 'context-stroke' }, m))
  marker('m-circle', m => el('circle', { cx: 5, cy: 5, r: 4, fill: '#fff', stroke: 'context-stroke', 'stroke-width': 1.5 }, m))
  marker('m-cross', m => el('path', { d: 'M1,1 L9,9 M9,1 L1,9', stroke: 'context-stroke', 'stroke-width': 1.6 }, m))
}

function render () {
  showProposals()
  const svg = $('svg')
  svg.innerHTML = ''
  const sc = S.scene
  const notice = $('notice')
  if (!sc || !sc.flowchart) {
    svg.setAttribute('width', 0); svg.setAttribute('height', 0)
    notice.hidden = false
    notice.textContent = sc ? 'Only flowcharts are drawn here; this diagram is edited as text.' : ''
    updateButtons()
    return
  }
  notice.hidden = true
  const drag = S.drag && S.drag.kind === 'move' ? S.drag : null
  const moving = drag ? drag.moving : new Set()
  const gb = groupBoxes(moving)
  const all = sc.nodes.map(n => ({ x: n.x, y: n.y, w: n.w, h: n.h })).concat([...gb.values()])
  const maxX = Math.max(800, ...all.map(b => b.x + b.w)) + 400
  const maxY = Math.max(600, ...all.map(b => b.y + b.h)) + 400
  svg.setAttribute('width', maxX * S.zoom)
  svg.setAttribute('height', maxY * S.zoom)
  svg.setAttribute('viewBox', `0 0 ${maxX} ${maxY}`)
  defs(svg)
  el('rect', { x: 0, y: 0, width: maxX, height: maxY, fill: 'url(#grid)', class: 'bg' }, svg)

  // What folded groups hide, and which box stands for it.
  const hidden = new Set(); const standIn = new Map()
  for (const g of sc.groups) {
    if (!g.folded || hidden.has(g.id)) continue
    for (const x of inside(g.id)) { hidden.add(x); if (!standIn.has(x)) standIn.set(x, g.id) }
  }
  const layerG = el('g', {}, svg)
  for (const g of sc.groups) {
    if (hidden.has(g.id)) continue
    const b = gb.get(g.id)
    const cls = 'group' + (S.sel.has(g.id) ? ' sel' : '') + (drag && drag.target === g.id ? ' target' : '')
    const e = el('g', { class: cls, 'data-id': g.id }, layerG)
    fade(e, g.style)
    paint(el('rect', { class: 'box', x: b.x, y: b.y, width: b.w, height: b.h, rx: 6 }, e), g.style)
    el('rect', { class: 'band', x: b.x, y: b.y, width: b.w, height: 28, 'data-band': g.id }, e)
    const icon = g.look && g.look.icon
    if (icon) iconInto(el('g', { class: 'title-icon' }, e), icon, b.x + 8, b.y + 5, 18)
    const t = el('text', { class: 'title', x: b.x + (icon ? 32 : 10), y: b.y + 18 }, e)
    paintText(t, g.style)
    t.textContent = g.title
    if (g.folded) {
      const n = inside(g.id).filter(x => !isGroup(x)).length
      const c = el('text', { class: 'fold-count', x: b.x + 10, y: b.y + 44 }, e)
      c.textContent = n + (n === 1 ? ' box' : ' boxes') + ' inside'
    }
  }
  const boxes = new Map(sc.nodes.map(n => [n.id, n]))
  for (const [k, v] of gb) boxes.set(k, v)
  const layerE = el('g', {}, svg)
  // Links to what a folded group hides go to the group's box.
  const seen = new Set()
  const view = { nodes: sc.nodes.filter(n => !hidden.has(n.id)), groups: sc.groups, edges: [] }
  for (const ed of sc.edges) {
    const src = standIn.get(ed.src) || ed.src; const dst = standIn.get(ed.dst) || ed.dst
    if (src === dst) continue
    const moved = src !== ed.src || dst !== ed.dst
    if (moved) { const k = src + '>' + dst; if (seen.has(k)) continue; seen.add(k) }
    view.edges.push(moved ? Object.assign({}, ed, { src, dst, out: 'auto', in: 'auto', via: [] }) : ed)
  }
  S.plans = routeAll(view, boxes)
  for (const p of S.plans) {
    const ed = p.ed
    const d = p.d
    const k = ed.kind
    const cls = 'edge' + (k.includes('=') ? ' thick' : '') + (k.includes('.') ? ' dotted' : '') + (S.selEdges.has(ed.i) ? ' sel' : '')
    const e = el('g', { class: cls, 'data-edge': ed.i }, layerE)
    fade(e, ed.style)
    const line = el('path', { class: 'line', d }, e)
    paint(line, ed.style, true)
    // Text moved along the link sits there (thousandths of its length).
    let mid = p.mid
    if (ed.labelAt !== null && ed.labelAt !== undefined && ed.label) {
      const L = line.getTotalLength()
      const q = line.getPointAtLength(L * ed.labelAt / 1000)
      mid = [q.x, q.y]
    }
    const end = k[k.length - 1]
    if (end === '>') line.setAttribute('marker-end', 'url(#m-arrow)')
    else if (end === 'o') line.setAttribute('marker-end', 'url(#m-circle)')
    else if (end === 'x') line.setAttribute('marker-end', 'url(#m-cross)')
    if (k[0] === '<') line.setAttribute('marker-start', 'url(#m-arrow)')
    el('path', { class: 'hit', d, 'data-edge': ed.i }, e)
    if (ed.label) {
      const lg = el('g', { class: 'elabel', 'data-edge': ed.i, 'data-label': ed.i }, e)
      const w = Math.max(24, ed.label.length * 7 + 12)
      el('rect', { x: mid[0] - w / 2, y: mid[1] - 10, width: w, height: 20, rx: 3, 'data-edge': ed.i, 'data-label': ed.i }, lg)
      paintText(textInto(lg, ed.label, mid[0], mid[1]), ed.style)
    }
  }
  const layerN = el('g', {}, svg)
  // Higher z over lower; the order written among equals.
  for (const n of sc.nodes.slice().sort((p, q) => lookOf(p).z - lookOf(q).z)) {
    if (hidden.has(n.id)) continue
    const lk = lookOf(n)
    const cls = 'node' + (S.sel.has(n.id) ? ' sel' : '') + (S.hoverTarget === n.id ? ' hover-target' : '')
    const e = el('g', { class: cls, 'data-id': n.id }, layerN)
    fade(e, n.style)
    if (lk.shadow) e.style.filter = SHADOW
    if (n.icon || n.img) {
      // The picture above, the text under it; a form behind the picture.
      const size = Math.min(48, n.w - 16, n.h - 28)
      const ix = n.x + (n.w - size) / 2; const iy = n.y + 4
      el('rect', { x: n.x, y: n.y, width: n.w, height: n.h, class: 'hitbox' }, e)
      if (n.form === 'square' || n.form === 'rounded') el('rect', { x: ix - 4, y: iy - 4, width: size + 8, height: size + 8, rx: n.form === 'rounded' ? 8 : 0, class: 'body' }, e)
      if (n.form === 'circle') el('circle', { cx: ix + size / 2, cy: iy + size / 2, r: size / 2 + 6, class: 'body' }, e)
      if (n.icon) {
        const tr = lookTransform(ix + size / 2, iy + size / 2, lk)
        iconInto(tr ? el('g', { transform: tr }, e) : e, n.icon, ix, iy, size)
      }
      else if (/^(https?:|data:image\/)/.test(n.img)) {
        const tr = lookTransform(ix + size / 2, iy + size / 2, lk)
        el('image', Object.assign({ href: n.img, x: ix, y: iy, width: size, height: size }, tr ? { transform: tr } : {}), e)
      }
      for (const b of e.querySelectorAll('.body')) paint(b, n.style)
      const p = textPlace(n, n.x + 8, n.x + n.w - 8)
      paintText(textInto(e, n.label, p.x, iy + size + 4 + 9 * n.label.split('\n').length, '', p.anchor), n.style)
    } else {
      // Turned a quarter, the shape is drawn in the box on its side.
      const tr = lookTransform(n.x + n.w / 2, n.y + n.h / 2, lk)
      const sg = tr ? el('g', { transform: tr }, e) : e
      if (lk.turn % 180) shapeInto(sg, n.shape, n.x + (n.w - n.h) / 2, n.y + (n.h - n.w) / 2, n.h, n.w)
      else shapeInto(sg, n.shape, n.x, n.y, n.w, n.h)
      for (const b of e.querySelectorAll('.body')) paint(b, n.style)
      const p = textPlace(n, n.x + 10, n.x + n.w - 10)
      const v = (n.style || {})['vertical-align']
      const y = v === 'top' ? n.y + 16 : v === 'bottom' ? n.y + n.h - 16 : n.y + n.h / 2
      paintText(textInto(e, n.label, p.x, y, '', p.anchor, v), n.style)
    }
    if (S.sel.has(n.id)) el('rect', { class: 'outline', x: n.x - 4, y: n.y - 4, width: n.w + 8, height: n.h + 8 }, e)
  }
  const layerL = el('g', {}, svg)
  for (const l of sc.lines || []) {
    const d = 'M' + l.points.map(q => q.x + ',' + q.y).join(' L')
    const e = el('g', { class: 'fline' + (S.selLines.has(l.id) ? ' sel' : ''), 'data-line': l.id }, layerL)
    fade(e, l.style)
    const st = l.style || {}
    const line = el('path', { class: 'line', d }, e)
    if (st.stroke) line.style.stroke = st.stroke
    if (st['stroke-width']) line.style.strokeWidth = parseFloat(st['stroke-width'])
    if (st['stroke-dasharray']) line.style.strokeDasharray = st['stroke-dasharray'].replace(/,/g, ' ')
    el('path', { class: 'hit', d, 'data-line': l.id }, e)
  }
  const over = el('g', { id: 'overlay' }, svg)
  // The points of selected lines, to drag.
  for (const l of sc.lines || []) {
    if (!S.selLines.has(l.id) || (S.drag && S.drag.kind === 'move')) continue
    l.points.forEach((q, k) => el('rect', { class: 'lvert', x: q.x - 4, y: q.y - 4, width: 8, height: 8, 'data-line': l.id, 'data-vert': k }, over))
  }
  // The line being drawn, to where the pointer is.
  if (S.pen) {
    const pts = S.pen.pts.concat(S.pen.at ? [S.pen.at] : [])
    el('path', { class: 'rubber', d: 'M' + pts.map(q => q[0] + ',' + q[1]).join(' L') }, over)
  }
  // Fold buttons above everything, so a box never covers one.
  for (const g of sc.groups) {
    if (hidden.has(g.id)) continue
    const b = gb.get(g.id)
    const tg = el('g', { class: 'fold-toggle', 'data-fold': g.id }, over)
    el('rect', { x: b.x + b.w - 22, y: b.y + 6, width: 16, height: 16, rx: 3, 'data-fold': g.id }, tg)
    el('path', { d: `M${b.x + b.w - 18},${b.y + 14} h8` + (g.folded ? ` M${b.x + b.w - 14},${b.y + 10} v8` : ''), 'data-fold': g.id }, tg)
  }
  const one = selNodes()
  if (one.length === 1 && !S.drag) {
    const n = boxes.get(one[0])
    el('rect', { class: 'resize', x: n.x + n.w - 4, y: n.y + n.h - 4, width: 9, height: 9, 'data-resize': n.id }, over)
  }
  // A selected group is drawn bigger by its corner (a frame, `%% @pos`).
  const oneGroup = S.sel.size === 1 && !S.drag ? [...S.sel].find(isGroup) : null
  if (oneGroup && gb.get(oneGroup) && !sc.groups.find(g => g.id === oneGroup).folded) {
    const b = gb.get(oneGroup)
    el('rect', { class: 'resize', x: b.x + b.w - 4, y: b.y + b.h - 4, width: 9, height: 9, 'data-resize': oneGroup }, over)
  }
  if (S.hover && !S.drag) {
    const n = boxes.get(S.hover)
    if (n) {
      const pins = pinsOf(n)
      if (pins.length) pins.forEach((q, k) => el('circle', { class: 'handle pin', cx: q.x, cy: q.y, r: 4, 'data-link': n.id, 'data-side': 'p' + k }, over))
      else {
        for (const side of SIDES) {
          const [x, y] = sidePoint(n, side, 0.5)
          el('circle', { class: 'handle', cx: x, cy: y, r: 5, 'data-link': n.id, 'data-side': side }, over)
        }
      }
    }
  }
  if (S.drag && S.drag.kind === 'move' && S.drag.guides) {
    for (const l of S.drag.guides) el('line', Object.assign({ class: 'guide' }, l), over)
  }
  if (S.drag && S.drag.kind === 'marquee') {
    const m = S.drag
    el('rect', { class: 'marquee', x: Math.min(m.x0, m.x1), y: Math.min(m.y0, m.y1), width: Math.abs(m.x1 - m.x0), height: Math.abs(m.y1 - m.y0) }, over)
  }
  if (S.drag && (S.drag.kind === 'link' || S.drag.kind === 'reend')) {
    const from = S.drag.from || center(boxes.get(S.drag.src))
    el('path', { class: 'rubber', d: `M${from[0]},${from[1]} L${S.drag.x},${S.drag.y}` }, over)
    const t = S.hoverTarget && boxes.get(S.hoverTarget)
    if (t) {
      const pins = pinsOf(t)
      if (pins.length) {
        const near = nearPin(t, [S.drag.x, S.drag.y], 14)
        pins.forEach((q, k) => el('circle', { class: 'handle pin' + (near === 'p' + k ? ' glue' : ''), cx: q.x, cy: q.y, r: 4 }, over))
      } else {
        for (const side of SIDES) {
          const [x, y] = sidePoint(t, side, 0.5)
          el('circle', { class: 'handle' + (nearSide(t, [S.drag.x, S.drag.y], 14) === side ? ' glue' : ''), cx: x, cy: y, r: 5 }, over)
        }
      }
    }
  }
  const selE = S.selEdges.size === 1 && !S.drag ? S.plans.find(p => p.ed.i === [...S.selEdges][0]) : null
  if (selE) {
    const pts = selE.r.pts
    const ends = [selE.ends[0].point || pts[0], selE.ends[1].point || pts[pts.length - 1]]
    el('circle', { class: 'end', cx: pts[0][0], cy: pts[0][1], r: 6, 'data-end': 'src', 'data-edge': selE.ed.i }, over)
    el('circle', { class: 'end', cx: pts[pts.length - 1][0], cy: pts[pts.length - 1][1], r: 6, 'data-end': 'dst', 'data-edge': selE.ed.i }, over)
    void ends
    const via = selE.ed.via || []
    via.forEach((v, k) => el('rect', { class: 'bend', x: v.x - 5, y: v.y - 5, width: 10, height: 10, 'data-bend': k, 'data-edge': selE.ed.i }, over))
    // A dot on each part of the link between waypoints adds one there.
    const stops = [pts[0], ...via.map(v => [v.x, v.y]), pts[pts.length - 1]]
    for (let k = 0; k + 1 < stops.length; k++) {
      const m = [(stops[k][0] + stops[k + 1][0]) / 2, (stops[k][1] + stops[k + 1][1]) / 2]
      el('circle', { class: 'addbend', cx: m[0], cy: m[1], r: 4, 'data-addbend': k, 'data-edge': selE.ed.i }, over)
    }
  }
  updateButtons()
  drawChrome()
}

// ── View: fit, rulers, mini-map ──

// The selection with everything the selected groups hold.
function selWithInside () {
  const all = new Set(S.sel)
  for (const id of S.sel) if (S.scene.groups.some(g => g.id === id)) for (const x of inside(id)) all.add(x)
  return all
}

function contentBox (onlySel) {
  const sc = S.scene
  if (!sc || !sc.flowchart) return null
  const sel = onlySel ? selWithInside() : null
  let bs = sc.nodes.filter(n => !onlySel || sel.has(n.id))
  const gb = groupBoxes(new Set())
  const gs = sc.groups.filter(g => !onlySel || sel.has(g.id)).map(g => gb.get(g.id))
  bs = bs.concat(gs)
  // Lines on their own count too, by the box around their points.
  for (const l of sc.lines || []) {
    if (onlySel && !S.selLines.has(l.id)) continue
    const xs = l.points.map(q => q.x); const ys = l.points.map(q => q.y)
    const x = Math.min(...xs); const y = Math.min(...ys)
    bs.push({ x, y, w: Math.max(...xs) - x, h: Math.max(...ys) - y })
  }
  if (!bs.length) return null
  const x0 = Math.min(...bs.map(b => b.x)); const y0 = Math.min(...bs.map(b => b.y))
  const x1 = Math.max(...bs.map(b => b.x + b.w)); const y1 = Math.max(...bs.map(b => b.y + b.h))
  return { x: x0, y: y0, w: x1 - x0, h: y1 - y0 }
}

function fit () {
  const b = contentBox(S.sel.size > 0 || S.selLines.size > 0) || contentBox(false)
  if (!b) return
  const w = $('wrap')
  S.zoom = Math.max(0.3, Math.min(3, Math.min((w.clientWidth - 60) / (b.w + 40), (w.clientHeight - 60) / (b.h + 40))))
  render()
  w.scrollLeft = (b.x - 20) * S.zoom - 20
  w.scrollTop = (b.y - 20) * S.zoom - 20
}

function drawChrome () {
  const w = $('wrap'); const rx = $('ruler-x'); const ry = $('ruler-y')
  if (!w || !rx) return
  const dark = document.documentElement.dataset.theme === 'dark'
  const fg = dark ? '#9aa0a6' : '#5f6368'; const bg = dark ? '#26282b' : '#f6f7f9'
  const dpr = window.devicePixelRatio || 1
  const W = w.clientWidth; const H = w.clientHeight
  const svgR = $('svg').getBoundingClientRect(); const wr = w.getBoundingClientRect()
  const ox = svgR.left - wr.left; const oy = svgR.top - wr.top
  const ruler = (cv, len, horiz) => {
    cv.width = len * dpr; cv.height = 18 * dpr
    if (!horiz) { cv.width = 18 * dpr; cv.height = len * dpr }
    cv.style.width = (horiz ? len : 18) + 'px'; cv.style.height = (horiz ? 18 : len) + 'px'
    const c = cv.getContext('2d'); c.scale(dpr, dpr)
    c.fillStyle = bg; c.fillRect(0, 0, horiz ? len : 18, horiz ? 18 : len)
    c.strokeStyle = fg; c.fillStyle = fg; c.font = '9px system-ui'; c.lineWidth = 1
    const step = S.zoom < 0.6 ? 100 : 20
    const off = horiz ? ox : oy
    const first = Math.floor(-off / S.zoom / step) * step
    for (let v = first; v * S.zoom + off < len; v += step) {
      const p = Math.round(v * S.zoom + off) + 0.5
      const major = v % 100 === 0
      c.beginPath()
      if (horiz) { c.moveTo(p, major ? 4 : 12); c.lineTo(p, 18) } else { c.moveTo(major ? 4 : 12, p); c.lineTo(18, p) }
      c.stroke()
      if (major) {
        if (horiz) c.fillText(String(v), p + 2, 9)
        else { c.save(); c.translate(9, p + 2); c.rotate(Math.PI / 2); c.fillText(String(v), 0, 0); c.restore() }
      }
    }
  }
  ruler(rx, W, true); ruler(ry, H, false)
  rx.style.transform = `translate(${w.scrollLeft}px, ${w.scrollTop}px)`
  ry.style.transform = `translate(${w.scrollLeft}px, ${w.scrollTop}px)`
  // Mini-map: every box, and the part of the diagram in view.
  const mm = $('minimap')
  const sc = S.scene
  mm.innerHTML = ''
  const all = contentBox(false)
  mm.style.transform = `translate(${w.scrollLeft}px, ${w.scrollTop}px)`
  if (!all || !sc) { mm.style.display = 'none'; return }
  mm.style.display = ''
  const pad = 40
  const vb = { x: Math.min(all.x, 0) - pad, y: Math.min(all.y, 0) - pad, w: all.w + Math.max(all.x, 0) + pad * 2, h: all.h + Math.max(all.y, 0) + pad * 2 }
  mm.setAttribute('viewBox', `${vb.x} ${vb.y} ${vb.w} ${vb.h}`)
  const gb = groupBoxes(new Set())
  for (const g of sc.groups) { const b = gb.get(g.id); el('rect', { x: b.x, y: b.y, width: b.w, height: b.h, class: 'mm-group' }, mm) }
  for (const n of sc.nodes) el('rect', { x: n.x, y: n.y, width: n.w, height: n.h, class: 'mm-node' }, mm)
  el('rect', { x: w.scrollLeft / S.zoom - (ox - (svgR.left - wr.left)), y: w.scrollTop / S.zoom, width: W / S.zoom, height: H / S.zoom, class: 'mm-view' }, mm)
  mm.onpointerdown = e => {
    const r = mm.getBoundingClientRect()
    const scale = Math.max(vb.w / r.width, vb.h / r.height)
    const cx = vb.x + (e.clientX - r.left) * scale - (r.width * scale - vb.w) / 2
    const cy = vb.y + (e.clientY - r.top) * scale - (r.height * scale - vb.h) / 2
    w.scrollLeft = cx * S.zoom - W / 2; w.scrollTop = cy * S.zoom - H / 2
    e.stopPropagation()
  }
}

// ── Output ──

const PAINT_PROPS = ['fill', 'stroke', 'stroke-width', 'stroke-dasharray', 'stroke-linecap', 'stroke-linejoin',
  'opacity', 'fill-opacity', 'font-size', 'font-family', 'font-weight', 'font-style', 'text-decoration', 'color', 'filter', 'rx', 'ry']

// The picture as a standalone SVG: styles written onto the elements, no
// grid, no handles; the whole diagram or the selection.
function standaloneSvg (onlySel) {
  const b = contentBox(onlySel)
  if (!b) return null
  const src = $('svg')
  const copy = src.cloneNode(true)
  const pad = 20
  copy.setAttribute('xmlns', SVGNS)
  copy.setAttribute('viewBox', `${b.x - pad} ${b.y - pad} ${b.w + pad * 2} ${b.h + pad * 2}`)
  copy.setAttribute('width', b.w + pad * 2); copy.setAttribute('height', b.h + pad * 2)
  // The styles as drawn without selection or hover marks, which are not
  // part of the picture: those classes are off while they are read.
  const marks = ['sel', 'hover-target', 'target']
  const marked = [...src.querySelectorAll(marks.map(c => '.' + c).join(', '))]
    .map(e => [e, marks.filter(c => e.classList.contains(c))])
  marked.forEach(([e, cs]) => e.classList.remove(...cs))
  const from = src.querySelectorAll('*'); const to = copy.querySelectorAll('*')
  for (let i = 0; i < from.length; i++) {
    if (to[i].tagName === 'marker' || to[i].closest('marker') || to[i].closest('pattern')) continue
    const cs = getComputedStyle(from[i])
    for (const p of PAINT_PROPS) {
      const v = cs.getPropertyValue(p)
      if (v) to[i].style.setProperty(p, v)
    }
  }
  marked.forEach(([e, cs]) => e.classList.add(...cs))
  copy.querySelectorAll('#overlay, .bg, path.hit, .band, .hitbox').forEach(e => e.remove())
  copy.querySelectorAll('marker path, marker circle').forEach(m => {
    if (m.getAttribute('fill') === 'context-stroke') m.setAttribute('fill', '#3c4043')
    if (m.getAttribute('stroke') === 'context-stroke') m.setAttribute('stroke', '#3c4043')
  })
  if (onlySel) {
    const sel = selWithInside()
    copy.querySelectorAll('.node').forEach(n => { if (!sel.has(n.dataset.id)) n.remove() })
    copy.querySelectorAll('.group').forEach(n => { if (!sel.has(n.dataset.id)) n.remove() })
    copy.querySelectorAll('.fline').forEach(n => { if (!S.selLines.has(n.dataset.line)) n.remove() })
    copy.querySelectorAll('.edge').forEach(n => {
      const ed = S.scene.edges[+n.dataset.edge]
      if (!ed || !sel.has(ed.src) || !sel.has(ed.dst)) n.remove()
    })
  }
  copy.querySelectorAll('.sel').forEach(n => n.classList.remove('sel'))
  copy.querySelectorAll('.outline').forEach(n => n.remove())
  const bg = el('rect', { x: b.x - pad, y: b.y - pad, width: b.w + pad * 2, height: b.h + pad * 2, fill: '#ffffff' })
  copy.insertBefore(bg, copy.firstChild.nextSibling)
  // The whole diagram carries its text, so the picture can be opened
  // again (Open SVG…) wherever it was put: viewers of the image ignore it.
  if (!onlySel) {
    const md = document.createElementNS(SVGNS, 'metadata')
    const d = document.createElementNS(EMBED_NS, 'ltd:diagram')
    d.setAttribute('name', S.name); d.setAttribute('version', '1')
    d.textContent = S.source
    md.appendChild(d)
    copy.insertBefore(md, copy.firstChild)
  }
  return { text: new XMLSerializer().serializeToString(copy), w: b.w + pad * 2, h: b.h + pad * 2 }
}

function download (name, blob) {
  const a = document.createElement('a')
  a.href = URL.createObjectURL(blob); a.download = name
  document.body.appendChild(a); a.click(); a.remove()
  setTimeout(() => URL.revokeObjectURL(a.href), 1000)
}

async function output (how) {
  if (how === 'copy') {
    try { await navigator.clipboard.writeText(S.source); setStatus('Mermaid text copied') } catch (_) { $('code').select(); setStatus('Press Ctrl+C to copy') }
    return
  }
  if (how === 'print') { window.print(); return }
  const onlySel = how.endsWith('-sel')
  if (onlySel && !S.sel.size && !S.selLines.size) { setStatus('Select what to export first'); return }
  const out = standaloneSvg(onlySel)
  if (!out) { setStatus('Nothing to export'); return }
  if (how.startsWith('svg')) {
    download(S.name + '.svg', new Blob([out.text], { type: 'image/svg+xml' }))
    return
  }
  const png = await pngOf(out)
  download(S.name + '.png', png.blob)
}

// A standalone SVG drawn at twice its size.
function pngOf (out) {
  return new Promise((resolve, reject) => {
    const img = new Image()
    img.onload = () => {
      const c = document.createElement('canvas'); const k = 2
      c.width = out.w * k; c.height = out.h * k
      const g = c.getContext('2d'); g.scale(k, k); g.drawImage(img, 0, 0)
      c.toBlob(blob => resolve({ blob, w: c.width, h: c.height }), 'image/png')
    }
    img.onerror = reject
    img.src = 'data:image/svg+xml;charset=utf-8,' + encodeURIComponent(out.text)
  })
}

// ── History ──

async function toggleHistory () {
  const p = $('history-panel')
  p.hidden = !p.hidden
  if (p.hidden) return
  $('history-close').onclick = () => { p.hidden = true }
  const name = S.name; const opened = S.opened
  const r = await api('api/history?name=' + encodeURIComponent(name))
  if (S.opened !== opened) return
  const list = $('history-list')
  list.innerHTML = ''
  for (const h of (r.json.revisions || []).slice().reverse()) {
    const row = document.createElement('div'); row.className = 'history-row'
    const t = document.createElement('span')
    t.textContent = new Date(h.at).toLocaleString() + ' · ' + (h.by || '') + (h.rev === S.rev ? ' (now)' : '')
    const b = document.createElement('button'); b.textContent = 'Restore'; b.disabled = h.rev === S.rev
    b.onclick = async () => {
      // A revision of the diagram the list was made for, restored only
      // while that diagram is still the one open.
      if (S.opened !== opened) return
      const g = await api('api/history?name=' + encodeURIComponent(name) + '&rev=' + h.rev)
      if (S.opened !== opened) { setStatus('Not restored: another diagram was opened'); return }
      if (typeof g.json.source === 'string') { setSource(g.json.source, null); setStatus('Restored; saving as a new revision') }
    }
    row.appendChild(t); row.appendChild(b); list.appendChild(row)
  }
  if (!list.children.length) list.textContent = 'No earlier revisions yet.'
}

function updateButtons () {
  const flow = S.scene && S.scene.flowchart
  $('group').disabled = !flow || S.sel.size === 0
  $('ungroup').disabled = !flow || ![...S.sel].some(id => isGroup(id))
  $('delete').disabled = !flow || (S.sel.size === 0 && S.selEdges.size === 0 && S.selLines.size === 0)
  $('shape').disabled = !flow || selNodes().length === 0
  $('arrange').disabled = !flow || selNodes().length < 2
  for (const b of ['rotate', 'flip-h', 'flip-v', 'front', 'back']) $(b).disabled = !flow || selNodes().length === 0
  $('tool-line').disabled = !flow
  $('frame').disabled = !flow
  const anySel = !!flow && (S.sel.size > 0 || S.selEdges.size > 0 || S.selLines.size > 0)
  for (const c of $('format').querySelectorAll('input, select, button')) c.disabled = !anySel
  $('undo').disabled = !S.undo.length
  $('redo').disabled = !S.redo.length
  $('tidy').disabled = !flow
  $('line').disabled = !flow
  const one = S.selEdges.size === 1 && S.scene && S.scene.edges[[...S.selEdges][0]]
  if (one) $('line').value = one.route
}

// Mermaid style properties onto SVG.
function paint (node, st, line) {
  if (!st) return
  if (st.fill && !line) node.style.fill = st.fill
  if (st.stroke) node.style.stroke = st.stroke
  if (st['stroke-width']) node.style.strokeWidth = parseFloat(st['stroke-width'])
  if (st['stroke-dasharray']) node.style.strokeDasharray = st['stroke-dasharray']
  if (st.rx && !line && node.localName === 'rect') { node.style.rx = st.rx; node.style.ry = st.rx }
}

const SHADOW = 'drop-shadow(2px 3px 3px rgba(0, 0, 0, 0.3))'

// Opacity on a whole box, group or link: its shape, picture and text.
function fade (g, st) {
  if (st && st.opacity) g.style.opacity = st.opacity
}

function paintText (t, st) {
  if (!st || !t) return
  if (st.color) t.style.fill = st.color
  if (st['font-size']) t.style.fontSize = st['font-size']
  if (st['font-weight']) t.style.fontWeight = st['font-weight']
  if (st['font-style']) t.style.fontStyle = st['font-style']
  if (st['font-family']) t.style.fontFamily = st['font-family']
  if (st['text-decoration']) t.style.textDecoration = st['text-decoration']
}

// ── Selection and the mouse ──

const isGroup = id => !!(S.scene && S.scene.groups.some(g => g.id === id))
const selNodes = () => [...S.sel].filter(id => S.scene && S.scene.nodes.some(n => n.id === id))

function toDiagram (e) {
  const r = $('svg').getBoundingClientRect()
  return { x: (e.clientX - r.left) / S.zoom, y: (e.clientY - r.top) / S.zoom }
}

// Everything inside a group, at any depth.
function inside (gid) {
  const sc = S.scene
  const out = []
  for (const n of sc.nodes) if (n.parent === gid) out.push(n.id)
  for (const g of sc.groups) if (g.parent === gid) { out.push(g.id); out.push(...inside(g.id)) }
  return out
}

// The innermost group whose box holds point p, leaving out `skip`.
function groupAt (p, skip) {
  const gb = groupBoxes(skip)
  let best = null
  for (const g of S.scene.groups) {
    if (skip.has(g.id)) continue
    const b = gb.get(g.id)
    if (p.x >= b.x && p.x <= b.x + b.w && p.y >= b.y && p.y <= b.y + b.h) best = g.id
  }
  return best
}

function setHover (id) {
  if (S.hover === id) return
  S.hover = id
  render()
}

function onDown (e) {
  if (e.button !== 0 || !S.scene || !S.scene.flowchart || S.preview) return
  $('wrap').focus({ preventScroll: true })
  const p = toDiagram(e)
  const t = e.target
  // The second press of a double click starts nothing here: the double
  // click handler takes it (except on a bend, which it removes).
  if (e.detail >= 2 && t.dataset.bend === undefined) return
  if (S.tool === 'line') { penPoint(p, e.shiftKey); return }
  if (t.dataset.fold) {
    const g = S.scene.groups.find(x => x.id === t.dataset.fold)
    if (g) op({ type: 'fold', id: g.id, folded: !g.folded })
    return
  }
  if (t.dataset.resize) {
    const n = boxOf(t.dataset.resize)
    // A group's box as drawn: grown around what it holds.
    if (isGroup(n.id)) Object.assign(n, groupBoxes(new Set()).get(n.id))
    S.drag = { kind: 'resize', id: n.id, x0: p.x, y0: p.y, w0: n.w, h0: n.h }
  } else if (t.dataset.link) {
    const b = boxOf(t.dataset.link)
    S.drag = { kind: 'link', src: t.dataset.link, side: t.dataset.side, from: endPoint(b, t.dataset.side), x: p.x, y: p.y }
  } else if (t.dataset.end) {
    const plan = S.plans.find(q => q.ed.i === +t.dataset.edge)
    const pts = plan.r.pts
    const fixed = t.dataset.end === 'src' ? pts[pts.length - 1] : pts[0]
    S.drag = { kind: 'reend', i: plan.ed.i, which: t.dataset.end, from: fixed, x: p.x, y: p.y }
  } else if (t.dataset.bend !== undefined || t.dataset.addbend !== undefined) {
    const ed = S.scene.edges[+t.dataset.edge]
    const via = (ed.via || []).map(v => ({ x: v.x, y: v.y }))
    let k = +(t.dataset.bend !== undefined ? t.dataset.bend : t.dataset.addbend)
    if (t.dataset.addbend !== undefined) { via.splice(k, 0, { x: snapV(p.x), y: snapV(p.y) }) } else if (e.detail === 2) {
      via.splice(k, 1)
      op({ type: 'via', index: ed.i, points: via })
      return
    }
    S.drag = { kind: 'bend', i: ed.i, k, via, moved: t.dataset.addbend !== undefined }
    ed.via = via
  } else if (t.dataset.vert !== undefined) {
    const l = lineOf(t.dataset.line)
    S.drag = { kind: 'lvert', id: l.id, k: +t.dataset.vert, pts: l.points.map(q => ({ x: q.x, y: q.y })), moved: false }
  } else if (t.closest('[data-line]')) {
    const id = t.closest('[data-line]').dataset.line
    if (!S.selLines.has(id)) {
      if (!e.shiftKey) clearSel()
      S.selLines.add(id)
    } else if (e.shiftKey) { S.selLines.delete(id); render(); return }
    startMove(p)
  } else if (t.dataset.label !== undefined && e.detail < 2) {
    const i = +t.dataset.label
    if (!e.shiftKey) { clearSel() }
    S.selEdges.add(i)
    S.drag = { kind: 'label', i, moved: false }
  } else if (t.closest('[data-edge]') && !t.closest('.node')) {
    const i = +t.closest('[data-edge]').dataset.edge
    if (!e.shiftKey) { clearSel() }
    S.selEdges.add(i)
    render()
    return
  } else if (t.closest('.node') || t.dataset.band) {
    const id = t.dataset.band || t.closest('.node').dataset.id
    if (!S.sel.has(id)) {
      if (!e.shiftKey) { clearSel() }
      S.sel.add(id)
    } else if (e.shiftKey) { S.sel.delete(id); render(); return }
    startMove(p)
  } else if (t.closest('.group')) {
    // Inside a group but not on a box: select the group, or draw a
    // selection box with Shift.
    const id = t.closest('.group').dataset.id
    if (e.shiftKey) S.drag = { kind: 'marquee', x0: p.x, y0: p.y, x1: p.x, y1: p.y, add: true }
    else {
      if (!S.sel.has(id)) { clearSel(); S.sel.add(id) }
      startMove(p)
    }
  } else {
    if (!e.shiftKey) { clearSel() }
    S.drag = { kind: 'marquee', x0: p.x, y0: p.y, x1: p.x, y1: p.y, add: e.shiftKey }
  }
  $('svg').setPointerCapture(e.pointerId)
  render()
}

function startMove (p) {
  const moving = new Set()
  for (const id of S.sel) { moving.add(id); if (isGroup(id)) inside(id).forEach(x => moving.add(x)) }
  const start = new Map()
  for (const n of S.scene.nodes) if (moving.has(n.id)) start.set(n.id, [n.x, n.y])
  const lines = new Map()
  for (const l of S.scene.lines || []) if (S.selLines.has(l.id)) lines.set(l.id, l.points.map(q => ({ x: q.x, y: q.y })))
  const frames = new Map()
  for (const g of S.scene.groups) if (moving.has(g.id) && g.frame) frames.set(g.id, Object.assign({}, g.frame))
  S.drag = { kind: 'move', x0: p.x, y0: p.y, moving, start, lines, frames, moved: false, target: undefined }
}

function onMove (e) {
  const p = toDiagram(e)
  if (S.pen) { S.pen.at = penAt(p, e.shiftKey); render(); return }
  const d = S.drag
  if (!d) {
    const n = e.target.closest && e.target.closest('.node')
    if (n) setHover(n.dataset.id)
    else if (!(e.target.dataset && e.target.dataset.link)) setHover(null)
    return
  }
  if (d.kind === 'move') {
    let dx = p.x - d.x0; let dy = p.y - d.y0
    if (!d.moved && Math.abs(dx) < 3 && Math.abs(dy) < 3) return
    d.moved = true
    // Snap the first box's corner to the grid; the rest keep their offsets.
    const firstLine = d.lines.size ? d.lines.values().next().value[0] : null
    const firstFrame = d.frames.size ? d.frames.values().next().value : null
    const [fx, fy] = d.start.values().next().value || (firstLine ? [firstLine.x, firstLine.y] : firstFrame ? [firstFrame.x, firstFrame.y] : [0, 0])
    dx = snapV(fx + dx) - fx; dy = snapV(fy + dy) - fy
    // Smart guides: line up an edge or the centre of what moves with
    // another box, or space it as its neighbours are spaced.
    // Alt moves on the grid only.
    const g = e.altKey || !d.start.size ? { dx: null, dy: null, lines: [] } : guides(d, p.x - d.x0, p.y - d.y0)
    if (g.dx !== null) dx = g.dx
    if (g.dy !== null) dy = g.dy
    d.guides = g.lines
    for (const n of S.scene.nodes) {
      const s = d.start.get(n.id)
      if (s) { n.x = s[0] + dx; n.y = s[1] + dy }
    }
    for (const [id, pts] of d.lines) { const l = lineOf(id); if (l) l.points = pts.map(q => ({ x: q.x + dx, y: q.y + dy })) }
    for (const [id, f] of d.frames) { const g = boxOf(id); if (g) g.frame = { x: f.x + dx, y: f.y + dy, w: f.w, h: f.h } }
    d.dx = dx; d.dy = dy
    d.target = groupAt(p, d.moving)
    render()
  } else if (d.kind === 'marquee') {
    d.x1 = p.x; d.y1 = p.y
    const x0 = Math.min(d.x0, d.x1); const x1 = Math.max(d.x0, d.x1)
    const y0 = Math.min(d.y0, d.y1); const y1 = Math.max(d.y0, d.y1)
    if (!d.add) S.sel.clear()
    if (!d.add) S.selLines.clear()
    for (const n of S.scene.nodes) {
      if (n.x >= x0 && n.y >= y0 && n.x + n.w <= x1 && n.y + n.h <= y1) S.sel.add(n.id)
    }
    for (const l of S.scene.lines || []) {
      if (l.points.every(q => q.x >= x0 && q.y >= y0 && q.x <= x1 && q.y <= y1)) S.selLines.add(l.id)
    }
    render()
  } else if (d.kind === 'label') {
    // The nearest place along the link.
    const path = $('svg').querySelector('.edge[data-edge="' + d.i + '"] path.line')
    if (!path) return
    const L = path.getTotalLength()
    let best = 0; let bd = Infinity
    for (let k = 0; k <= 200; k++) {
      const q = path.getPointAtLength(L * k / 200)
      const dd = (q.x - p.x) ** 2 + (q.y - p.y) ** 2
      if (dd < bd) { bd = dd; best = k * 5 }
    }
    S.scene.edges[d.i].labelAt = best
    d.at = best; d.moved = true
    render()
  } else if (d.kind === 'lvert') {
    d.pts[d.k] = { x: snapV(p.x), y: snapV(p.y) }
    const l = lineOf(d.id); if (l) l.points = d.pts.slice()
    d.moved = true
    render()
  } else if (d.kind === 'bend') {
    d.via[d.k] = { x: snapV(p.x), y: snapV(p.y) }
    S.scene.edges[d.i].via = d.via
    d.moved = true
    render()
  } else if (d.kind === 'link' || d.kind === 'reend') {
    d.x = p.x; d.y = p.y
    const over = document.elementsFromPoint(e.clientX, e.clientY)
      .map(x => x.closest && x.closest('.node, .group')).find(x => x)
    S.hoverTarget = over ? over.dataset.id : null
    render()
  } else if (d.kind === 'resize') {
    const n = boxOf(d.id)
    n.w = Math.max(40, snapV(d.w0 + p.x - d.x0))
    n.h = Math.max(20, snapV(d.h0 + p.y - d.y0))
    // Shift keeps the proportions.
    if (e.shiftKey) n.h = Math.max(20, Math.round(n.w * d.h0 / d.w0))
    if (isGroup(n.id)) n.frame = { x: n.x, y: n.y, w: n.w, h: n.h }
    d.moved = true
    render()
  }
}

async function onUp (e) {
  const d = S.drag
  if (!d) return
  S.drag = null
  const p = toDiagram(e)
  if (d.kind === 'move') {
    if (!d.moved) { render(); return }
    const moves = []
    for (const n of S.scene.nodes) if (d.start.has(n.id)) moves.push({ id: n.id, x: n.x, y: n.y })
    for (const id of d.frames.keys()) { const f = boxOf(id).frame; moves.push({ id, x: f.x, y: f.y }) }
    const top = [...S.sel]
    const parentOf = id => (boxOf(id) || {}).parent || null
    const target = d.target || null
    render()
    const going = top.filter(id => parentOf(id) !== target && !(target && inside(id).includes(target)) && id !== target)
    const ops = moves.length ? [{ type: 'move', moves }] : []
    if (going.length) ops.push({ type: 'moveTo', ids: going, group: target || undefined })
    for (const id of d.lines.keys()) { const l = lineOf(id); if (l) ops.push({ type: 'line', id, points: l.points }) }
    if (ops.length) await op(ops)
  } else if (d.kind === 'marquee') {
    render()
  } else if (d.kind === 'link') {
    const dst = S.hoverTarget
    S.hoverTarget = null
    render()
    if (!dst) return
    // Glue the new link to the dot it started from, and to the side it
    // was dropped next to.
    const inSide = nearPin(boxOf(dst), [p.x, p.y], 14) || nearSide(boxOf(dst), [p.x, p.y], 14) || 'auto'
    { await op({ type: 'connect', src: d.src, dst, kind: S.arrow })
      const last = S.scene.edges.filter(x => x.src === d.src && x.dst === dst).pop()
      if (last && (d.side || inSide !== 'auto')) await op({ type: 'ports', index: last.i, out: d.side || 'auto', in: inSide })
    }
  } else if (d.kind === 'reend') {
    const target = S.hoverTarget
    S.hoverTarget = null
    render()
    if (!target) return
    const ed = S.scene.edges[d.i]
    const src = d.which === 'src' ? target : ed.src
    const dst = d.which === 'dst' ? target : ed.dst
    const side = nearPin(boxOf(target), [p.x, p.y], 14) || nearSide(boxOf(target), [p.x, p.y], 14) || 'auto'
    await op({ type: 'reconnect', index: d.i, src, dst })
    const now = S.scene.edges.filter(x => x.src === src && x.dst === dst).pop()
    if (now) {
      const out = d.which === 'src' ? side : (now.out || 'auto')
      const inn = d.which === 'dst' ? side : (now.in || 'auto')
      if (out !== (now.out || 'auto') || inn !== (now.in || 'auto')) await op({ type: 'ports', index: now.i, out, in: inn })
      S.selEdges = new Set([now.i])
      render()
    }
  } else if (d.kind === 'lvert') {
    if (d.moved) await op({ type: 'line', id: d.id, points: d.pts })
    else render()
  } else if (d.kind === 'bend') {
    if (d.moved) await op({ type: 'via', index: d.i, points: d.via })
    else render()
  } else if (d.kind === 'label') {
    if (d.moved) await op({ type: 'labelAt', index: d.i, at: d.at })
    else render()
  } else if (d.kind === 'resize') {
    const n = boxOf(d.id)
    render()
    if (d.moved) await op({ type: 'resize', id: n.id, x: n.x, y: n.y, w: n.w, h: n.h })
  }
  void p
}

function onDouble (e) {
  if (!S.scene || !S.scene.flowchart) return
  if (S.tool === 'line') { finishPen(); return }
  // The first press captured the pointer for a drag, so the event may be
  // aimed at the canvas: look at what is under the pointer instead.
  const t = document.elementFromPoint(e.clientX, e.clientY) || e.target
  if (t.dataset.bend !== undefined || t.dataset.end) return
  const p = toDiagram(e)
  const nodeEl = t.closest('.node')
  let edgeEl = t.closest('[data-edge]')
  // A double click on a link, even where a handle of the selected link
  // lies on it, edits the link's text.
  if (!nodeEl && (!edgeEl || t.dataset.addbend !== undefined)) {
    const pt = new DOMPoint(p.x, p.y)
    edgeEl = [...$('svg').querySelectorAll('.edge path.hit')].find(h => h.isPointInStroke(pt)) || null
  }
  if (nodeEl) {
    const n = boxOf(nodeEl.dataset.id)
    editText(n.label, n, text => op({ type: 'label', id: n.id, label: text }))
  } else if (edgeEl) {
    const ed = S.scene.edges[+edgeEl.dataset.edge]
    const plan = (S.plans || []).find(q => q.ed.i === ed.i)
    const mid = plan ? plan.mid : center(boxOf(ed.src))
    editText(ed.label || '', { x: mid[0] - 60, y: mid[1] - 14, w: 120, h: 28 },
      text => op({ type: 'edge', index: ed.i, kind: ed.kind, label: text || undefined }))
  } else if (t.dataset.band || (t.closest('.group') && t.classList.contains('title'))) {
    const g = S.scene.groups.find(x => x.id === (t.dataset.band || t.closest('.group').dataset.id))
    const b = groupBoxes(new Set()).get(g.id)
    editText(g.title, { x: b.x, y: b.y, w: Math.max(160, b.w), h: 28 }, text => op({ type: 'label', id: g.id, label: text }))
  } else {
    addNode('rect', p.x - 50, p.y - 20, groupAt(p, new Set()), true)
  }
}

async function addNode (shape, x, y, group, edit) {
  const id = await op({ type: 'add', label: 'New', shape, x: snapV(x), y: snapV(y), group: group || undefined })
  if (!id) return
  clearSel(); S.sel.add(id)
  render()
  const n = boxOf(id)
  if (edit !== false && n) editText(n.label, n, text => op({ type: 'label', id, label: text }))
}

function addAtView (shape) {
  const w = $('wrap')
  addNode(shape, (w.scrollLeft + w.clientWidth / 2) / S.zoom - 50, (w.scrollTop + w.clientHeight / 2) / S.zoom - 20, null)
}

// A text field over a box; Enter keeps the text, Shift+Enter starts a new
// line, Escape leaves it as it was.
function editText (value, box, done) {
  closeEditor()
  const wrap = $('wrap')
  const svgR = $('svg').getBoundingClientRect(); const wr = wrap.getBoundingClientRect()
  const ta = document.createElement('textarea')
  ta.className = 'inline-edit'
  ta.value = value
  ta.style.left = (svgR.left - wr.left + wrap.scrollLeft + box.x * S.zoom) + 'px'
  ta.style.top = (svgR.top - wr.top + wrap.scrollTop + box.y * S.zoom) + 'px'
  ta.style.width = Math.max(100, box.w * S.zoom) + 'px'
  ta.style.height = Math.max(28, box.h * S.zoom) + 'px'
  const ta_ = (box.style || {})['text-align']
  if (ta_ === 'left' || ta_ === 'right') ta.style.textAlign = ta_
  wrap.appendChild(ta)
  S.editing = { ta, done, value }
  ta.focus(); ta.select()
  ta.addEventListener('keydown', e => {
    e.stopPropagation()
    if (e.key === 'Enter' && !e.shiftKey) { e.preventDefault(); closeEditor(true) }
    if (e.key === 'Escape') { e.preventDefault(); closeEditor(false) }
  })
  ta.addEventListener('blur', () => closeEditor(true))
}

function closeEditor (keep) {
  const ed = S.editing
  if (!ed) return
  S.editing = null
  ed.ta.remove()
  const text = ed.ta.value.trim()
  $('wrap').focus({ preventScroll: true })
  if (keep && text !== ed.value) ed.done(text)
}

// ── Commands ──

async function groupSel () {
  const ids = [...S.sel]
  if (!ids.length) return
  const id = await op({ type: 'group', ids, title: 'Group' })
  if (!id) return
  S.sel.clear(); S.sel.add(id)
  render()
  const b = groupBoxes(new Set()).get(id)
  if (b) editText('Group', { x: b.x, y: b.y, w: Math.max(160, b.w), h: 28 }, text => op({ type: 'label', id, label: text }))
}

async function ungroupSel () {
  for (const id of [...S.sel].filter(isGroup)) await op({ type: 'ungroup', id })
  S.sel.clear()
  render()
}

async function deleteSel () {
  if (!S.sel.size && !S.selEdges.size && !S.selLines.size) return
  const ids = [...S.sel, ...S.selLines]; const edges = [...S.selEdges]
  clearSel()
  await op({ type: 'delete', ids, edges })
}

function nudge (dx, dy) {
  const moving = new Set()
  for (const id of S.sel) { moving.add(id); if (isGroup(id)) inside(id).forEach(x => moving.add(x)) }
  const moves = S.scene.nodes.filter(n => moving.has(n.id)).map(n => ({ id: n.id, x: n.x + dx, y: n.y + dy }))
  if (moves.length) op({ type: 'move', moves })
}

function onKey (e) {
  if (S.editing || e.target.tagName === 'TEXTAREA') return
  if (S.preview) { if (e.key === 'Escape') endPreview(); return }
  if (S.tool === 'line' && (e.key === 'Escape' || e.key === 'Enter')) {
    e.preventDefault()
    if (e.key === 'Enter') finishPen(); else setTool(null)
    return
  }
  const mod = e.ctrlKey || e.metaKey
  const k = e.key
  if (k === 'Delete' || k === 'Backspace') { e.preventDefault(); deleteSel() } else if (mod && (k === 'z' || k === 'Z')) { e.preventDefault(); e.shiftKey ? redo() : undo() } else if (mod && (k === 'y' || k === 'Y')) { e.preventDefault(); redo() } else if (mod && (k === 'g' || k === 'G')) { e.preventDefault(); e.shiftKey ? ungroupSel() : groupSel() } else if (mod && (k === 'a' || k === 'A')) {
    e.preventDefault()
    S.sel = new Set(S.scene.nodes.map(n => n.id))
    render()
  } else if (k === 'Escape') { clearSel(); render() } else if (k.startsWith('Arrow') && S.sel.size) {
    e.preventDefault()
    const step = e.shiftKey ? 1 : GRID
    nudge(k === 'ArrowLeft' ? -step : k === 'ArrowRight' ? step : 0, k === 'ArrowUp' ? -step : k === 'ArrowDown' ? step : 0)
  } else if (mod && (k === 'c' || k === 'C')) { e.preventDefault(); copySel() } else if (mod && (k === 'x' || k === 'X')) { e.preventDefault(); copySel(); deleteSel() } else if (mod && (k === 'v' || k === 'V')) { e.preventDefault(); paste() } else if (mod && (k === 'd' || k === 'D')) { e.preventDefault(); copySel(); paste() } else if (k.length === 1 && !mod && !e.altKey && k !== ' ' && selNodes().length === 1) {
    // Typing on a selected box replaces its text.
    e.preventDefault()
    const n = boxOf(selNodes()[0])
    editText(n.label, n, text => op({ type: 'label', id: n.id, label: text }))
    S.editing.ta.value = k
    S.editing.ta.setSelectionRange(1, 1)
  } else if (k === 'F2' && selNodes().length === 1) {
    const n = boxOf(selNodes()[0])
    editText(n.label, n, text => op({ type: 'label', id: n.id, label: text }))
  }
}

// ── Arranging ──

const GUIDE_REACH = 6

// Where the boxes being moved (start places shifted by rx, ry) line up
// with the others: the shift that makes them line up, and the lines to
// show. Equal spacing counts too: a box between two others in a row or
// column, with the same gap on both sides.
function guides (d, rx, ry) {
  const moving = S.scene.nodes.filter(n => d.start.has(n.id))
  const others = S.scene.nodes.filter(n => !d.moving.has(n.id))
  if (!moving.length || !others.length) return { dx: null, dy: null, lines: [] }
  const xs0 = moving.map(n => d.start.get(n.id)[0]); const ys0 = moving.map(n => d.start.get(n.id)[1])
  const bx = Math.min(...xs0) + rx; const by = Math.min(...ys0) + ry
  const bw = Math.max(...moving.map(n => d.start.get(n.id)[0] + n.w)) - Math.min(...xs0)
  const bh = Math.max(...moving.map(n => d.start.get(n.id)[1] + n.h)) - Math.min(...ys0)
  const mine = { x: [bx, bx + bw / 2, bx + bw], y: [by, by + bh / 2, by + bh] }
  let best = { x: null, y: null }
  for (const o of others) {
    const theirs = { x: [o.x, o.x + o.w / 2, o.x + o.w], y: [o.y, o.y + o.h / 2, o.y + o.h] }
    for (const ax of ['x', 'y']) {
      for (const m of mine[ax]) {
        for (const t of theirs[ax]) {
          const off = t - m
          if (Math.abs(off) <= GUIDE_REACH && (!best[ax] || Math.abs(off) < Math.abs(best[ax].off))) best[ax] = { off, at: t, o }
        }
      }
    }
  }
  // Equal gaps in a row (or column): neighbours on both sides.
  const row = others.filter(o => o.y < by + bh && o.y + o.h > by)
  const left = row.filter(o => o.x + o.w <= bx).sort((p, q) => (q.x + q.w) - (p.x + p.w))[0]
  const right = row.filter(o => o.x >= bx + bw).sort((p, q) => p.x - q.x)[0]
  let spaceX = null
  if (left && right) {
    const want = (right.x - (left.x + left.w) - bw) / 2
    const off = left.x + left.w + want - bx
    if (Math.abs(off) <= GUIDE_REACH && (!best.x || Math.abs(off) < Math.abs(best.x.off))) { best.x = null; spaceX = { off, left, right } }
  }
  const col = others.filter(o => o.x < bx + bw && o.x + o.w > bx)
  const above = col.filter(o => o.y + o.h <= by).sort((p, q) => (q.y + q.h) - (p.y + p.h))[0]
  const below = col.filter(o => o.y >= by + bh).sort((p, q) => p.y - q.y)[0]
  let spaceY = null
  if (above && below) {
    const want = (below.y - (above.y + above.h) - bh) / 2
    const off = above.y + above.h + want - by
    if (Math.abs(off) <= GUIDE_REACH && (!best.y || Math.abs(off) < Math.abs(best.y.off))) { best.y = null; spaceY = { off, above, below } }
  }
  const lines = []
  let dx = null; let dy = null
  const fx = Math.min(...xs0); const fy = Math.min(...ys0)
  if (best.x) {
    dx = Math.round(bx + best.x.off - fx)
    const o = best.x.o
    lines.push({ x1: best.x.at, y1: Math.min(o.y, by + (dy || 0)) - 10, x2: best.x.at, y2: Math.max(o.y + o.h, by + bh) + 10 })
  } else if (spaceX) {
    dx = Math.round(bx + spaceX.off - fx)
    const y = by + bh / 2
    lines.push({ x1: spaceX.left.x + spaceX.left.w, y1: y, x2: bx + spaceX.off, y2: y })
    lines.push({ x1: bx + spaceX.off + bw, y1: y, x2: spaceX.right.x, y2: y })
  }
  if (best.y) {
    dy = Math.round(by + best.y.off - fy)
    const o = best.y.o
    lines.push({ x1: Math.min(o.x, bx) - 10, y1: best.y.at, x2: Math.max(o.x + o.w, bx + bw) + 10, y2: best.y.at })
  } else if (spaceY) {
    dy = Math.round(by + spaceY.off - fy)
    const x = bx + bw / 2
    lines.push({ x1: x, y1: spaceY.above.y + spaceY.above.h, x2: x, y2: by + spaceY.off })
    lines.push({ x1: x, y1: by + spaceY.off + bh, x2: x, y2: spaceY.below.y })
  }
  return { dx, dy, lines }
}

// Align, distribute or size the selected boxes, as one change.
function arrange (how) {
  const ns = selNodes().map(boxOf)
  if (ns.length < 2) return
  const minX = Math.min(...ns.map(n => n.x)); const maxX = Math.max(...ns.map(n => n.x + n.w))
  const minY = Math.min(...ns.map(n => n.y)); const maxY = Math.max(...ns.map(n => n.y + n.h))
  const first = ns[0]
  const at = (n, x, y) => ({ id: n.id, x: Math.round(x), y: Math.round(y) })
  let moves = []; const ops = []
  switch (how) {
    case 'left': moves = ns.map(n => at(n, minX, n.y)); break
    case 'right': moves = ns.map(n => at(n, maxX - n.w, n.y)); break
    case 'center': moves = ns.map(n => at(n, (minX + maxX) / 2 - n.w / 2, n.y)); break
    case 'top': moves = ns.map(n => at(n, n.x, minY)); break
    case 'bottom': moves = ns.map(n => at(n, n.x, maxY - n.h)); break
    case 'middle': moves = ns.map(n => at(n, n.x, (minY + maxY) / 2 - n.h / 2)); break
    case 'hspace': case 'vspace': {
      const h = how === 'hspace'
      const sorted = ns.slice().sort((p, q) => h ? p.x - q.x : p.y - q.y)
      const total = sorted.reduce((a, n) => a + (h ? n.w : n.h), 0)
      const gap = ((h ? maxX - minX : maxY - minY) - total) / (sorted.length - 1)
      let c = h ? minX : minY
      for (const n of sorted) { moves.push(h ? at(n, c, n.y) : at(n, n.x, c)); c += (h ? n.w : n.h) + gap }
      break
    }
    case 'width': case 'height': case 'size':
      for (const n of ns) {
        const w = how === 'height' ? n.w : first.w; const hh = how === 'width' ? n.h : first.h
        if (w !== n.w || hh !== n.h) ops.push({ type: 'resize', id: n.id, x: n.x, y: n.y, w, h: hh })
      }
      break
  }
  if (moves.length) ops.unshift({ type: 'move', moves })
  if (ops.length) op(ops)
}

// A box as Mermaid writes it: its icon, image or shape with its text.
function nodeText (n) {
  const q = v => '"' + String(v).replace(/"/g, '#quot;') + '"'
  const label = q(n.label)
  if (n.icon) return n.id + '@{ icon: ' + q(n.icon) + (n.form ? ', form: ' + n.form : '') + ', label: ' + label + ' }'
  if (n.img) return n.id + '@{ img: ' + q(n.img) + ', label: ' + label + ' }'
  if (!n.shape || n.shape === 'rect') return n.id + '[' + label + ']'
  return n.id + '@{ shape: ' + (n.shape === 'round' ? 'rounded' : n.shape) + ', label: ' + label + ' }'
}

// The look of a copied box that its copy takes: what the server
// accepts of its style (its own and its class's) and of its look.
const STYLE_CHOICES = { 'text-align': ['left', 'center', 'right'], 'vertical-align': ['top', 'middle', 'bottom'],
  'text-decoration': ['underline', 'line-through', 'none'], 'font-style': ['italic', 'normal'], rx: ['0px', '4px', '8px', '16px'] }
function clipStyle (st) {
  const out = {}
  for (const [k, v] of Object.entries(st || {})) {
    const s = String(v)
    if (!STYLE_KEYS.includes(k) && k !== 'rx') continue
    if (!s || /[,;\n]/.test(s) || (STYLE_CHOICES[k] && !STYLE_CHOICES[k].includes(s))) continue
    out[k] = s
  }
  return out
}
function clipLook (l) {
  const out = {}
  for (const k of ['turn', 'flip', 'z', 'shadow']) if (l && l[k]) out[k] = String(l[k])
  return out
}

// Copy: the boxes and the links among them, as Mermaid text on the
// clipboard (and kept here, for pasting with their places).
function copySel () {
  const ids = new Set(selNodes())
  for (const id of S.sel) if (isGroup(id)) for (const x of inside(id)) if (!isGroup(x)) ids.add(x)
  if (!ids.size) return
  const nodes = S.scene.nodes.filter(n => ids.has(n.id))
  const edges = S.scene.edges.filter(e => ids.has(e.src) && ids.has(e.dst))
  S.clip = { nodes: nodes.map(n => ({ id: n.id, label: n.label, shape: n.shape, icon: n.icon, form: n.form, img: n.img, x: n.x, y: n.y, w: n.w, h: n.h, style: clipStyle(n.style), look: clipLook(n.look) })), edges: edges.map(e => ({ src: e.src, dst: e.dst, kind: e.kind, label: e.label })) }
  try { localStorage.setItem('diagram-clip', JSON.stringify(S.clip)) } catch (_) {}
  const text = 'flowchart ' + (S.scene.dir || 'TB') + '\n' +
    nodes.map(n => '  ' + nodeText(n)).join('\n') + '\n' +
    edges.map(e => '  ' + e.src + ' ' + e.kind + (e.label ? '|' + e.label + '|' : '') + ' ' + e.dst).join('\n') + '\n'
  if (navigator.clipboard) navigator.clipboard.writeText(text).catch(() => {})
  setStatus('Copied ' + nodes.length + (nodes.length === 1 ? ' box' : ' boxes'))
}

// Paste what was copied, shifted, with new ids; the copies are selected.
async function paste () {
  let clip = S.clip
  if (!clip) { try { clip = JSON.parse(localStorage.getItem('diagram-clip') || 'null') } catch (_) {} }
  if (!clip || !clip.nodes.length) return
  const shift = GRID * 2
  const ops = []; const index = new Map()
  for (const n of clip.nodes) {
    index.set(n.id, ops.length)
    const a = { type: 'add', label: n.label, x: n.x + shift, y: n.y + shift }
    if (n.icon) { a.icon = n.icon; if (n.form) a.form = n.form } else a.shape = n.shape
    if (n.img) a.img = n.img
    ops.push(a)
  }
  for (const n of clip.nodes) {
    ops.push({ type: 'resize', id: '$' + index.get(n.id), x: n.x + shift, y: n.y + shift, w: n.w, h: n.h })
  }
  clip.nodes.forEach(n => {
    const id = '$' + index.get(n.id)
    if (n.style && Object.keys(n.style).length) ops.push({ type: 'style', ids: [id], edges: [], props: n.style })
    if (n.look && Object.keys(n.look).length) ops.push({ type: 'look', ids: [id], props: n.look })
  })
  for (const e of clip.edges) {
    ops.push({ type: 'connect', src: '$' + index.get(e.src), dst: '$' + index.get(e.dst), kind: e.kind, label: e.label || undefined })
  }
  const made = await op(ops)
  if (!made) return
  S.sel = new Set(made.map(m => m.id)); S.selEdges.clear()
  // Paste again further along.
  clip.nodes.forEach(n => { n.x += shift; n.y += shift })
  render()
}

// For tests and for a page that hosts the editor: nothing is on its way.
// For tests: add a pack, draw an icon.
window.__nodeText = nodeText
window.__exportSvg = onlySel => (standaloneSvg(onlySel) || {}).text || ''
window.__exportPngSize = async onlySel => { const o = standaloneSvg(onlySel); if (!o) return ''; const p = await pngOf(o); return p.w + 'x' + p.h }
window.__iconTest = (pfx, pack) => { S.icons[pfx] = pack }
window.__drawIcon = (g, ref) => iconInto(g, ref, 0, 0, 24)

window.diagramState = () => ({ sel: [...S.sel], selEdges: [...S.selEdges], selLines: [...S.selLines], status: $('status').textContent, name: S.name, rev: S.rev, unsaved: S.source !== S.saved, saving: !!S.saving, conflict: !!S.conflict, drag: !!S.drag, editing: !!S.editing })
window.diagramIdle = () => !S.saving && S.source === S.saved && !S.drag && !S.conflict

window.addEventListener('beforeunload', e => {
  if (S.source !== S.saved && S.source.trim()) { e.preventDefault(); e.returnValue = '' }
})

// A link to another diagram (#name) opens it.
window.addEventListener('hashchange', () => {
  const name = decodeURIComponent(location.hash.slice(1)) || 'main'
  if (name !== S.name) open(name)
})

build()
loadIcons()
open(decodeURIComponent(location.hash.slice(1)) || 'main')
