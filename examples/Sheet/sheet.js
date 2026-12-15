// Spreadsheet behaviour on top of the TEA runtime: keyboard, editing in
// the cell, dragging a range, pointing at cells while writing a
// formula, the function list, copy and paste. Every change to the sheet
// is still a message to the server (window.leanTeaStep); this file only
// decides which message to send.
(function(){
'use strict'
let queue = Promise.resolve()
// Messages go one at a time, in order; `reveal` scrolls the active cell
// into view once this message's page is in.
let pending = 0
function send(msg, reveal){
  pending++
  queue = queue.then(() => window.leanTeaStep(msg))
    .then(() => { if (reveal) revealCell(activeTd()) })
    .finally(() => { pending--; if (pending === 0) replay() })
}

// Every user action goes through `act`, in the order it happened. A key,
// or anything else that reads the page ({ fn }), needs the page as the
// messages already sent leave it, so while one is on its way it waits in
// `held`; a plain message ({ msg }) may go at once, but not ahead of an
// action already waiting. `replay` runs the held actions in order on the
// page that comes back, and stops again at the next message it sends.
const held = []
function act(a){
  if (held.length || (!a.msg && pending > 0)) held.push(a)
  else run(a)
}
function run(a){
  if (a.msg) { if (editing) commit(null); send(a.msg, a.reveal) }
  else if (a.fn) a.fn()
  else applyKey(a)
}
function replay(){
  while (held.length && pending === 0) run(held.shift())
}
function busy(){ return pending > 0 || held.length > 0 }
// For browser tests: true once every action has run and its page is in.
window.sheetIdle = () => !busy()

const $ = id => document.getElementById(id)
const fxInput = () => $('fx-input')
const wrap = () => $('grid-wrap')
const menu = () => $('fn-menu')
const tdOf = ref => document.querySelector('.grid td[data-r="' + ref + '"]')
const activeTd = () => document.querySelector('.grid td.active')
const activeRef = () => { const td = activeTd(); return td ? td.dataset.r : 'A1' }
const enc = encodeURIComponent

function colName(c){ return String.fromCharCode(65 + c) }
function posOf(ref){
  const m = /^([A-Z])(\d+)$/.exec(ref || '')
  return m ? [m[1].charCodeAt(0) - 65, parseInt(m[2], 10) - 1] : [0, 0]
}
function refOf(c, r){ return colName(c) + (r + 1) }
function rangeText(a, b){
  const [c0, r0] = posOf(a), [c1, r1] = posOf(b)
  const lo = refOf(Math.min(c0, c1), Math.min(r0, r1))
  const hi = refOf(Math.max(c0, c1), Math.max(r0, r1))
  return lo === hi ? lo : lo + ':' + hi
}

// ── Scroll position survives the re-render of #app ──
let scroll = { top: 0, left: 0 }
document.addEventListener('scroll', e => {
  if (e.target && e.target.id === 'grid-wrap') scroll = { top: e.target.scrollTop, left: e.target.scrollLeft }
}, true)
function revealCell(td){
  const w = wrap(); if (!w || !td) return
  const head = w.querySelector('thead th'), side = w.querySelector('th.rowh')
  const top = head ? head.offsetHeight : 0, left = side ? side.offsetWidth : 0
  const wr = w.getBoundingClientRect(), r = td.getBoundingClientRect()
  // clientHeight / clientWidth leave out the scrollbars.
  const bottom = wr.top + w.clientHeight, right = wr.left + w.clientWidth
  if (r.top < wr.top + top) w.scrollTop -= wr.top + top - r.top
  else if (r.bottom > bottom) w.scrollTop += r.bottom - bottom
  if (r.left < wr.left + left) w.scrollLeft -= wr.left + left - r.left
  else if (r.right > right) w.scrollLeft += r.right - right
  scroll = { top: w.scrollTop, left: w.scrollLeft }
}
document.addEventListener('leantea:render', () => {
  editing = null
  hideMenu()
  const w = wrap(); if (w) { w.scrollTop = scroll.top; w.scrollLeft = scroll.left }
})

// ── Editing ──
// editing = { ref, original, input, inCell, pick: {start, end, anchor} | null }
let editing = null

function startEdit(initial){
  const td = activeTd(), fx = fxInput(), w = wrap()
  if (!td || !fx || !w) return
  const original = fx.value
  const input = document.createElement('input')
  input.className = 'cell-editor'
  input.spellcheck = false
  const wr = w.getBoundingClientRect(), r = td.getBoundingClientRect()
  input.style.left = (r.left - wr.left + w.scrollLeft) + 'px'
  input.style.top = (r.top - wr.top + w.scrollTop) + 'px'
  input.style.minWidth = r.width + 'px'
  input.style.height = r.height + 'px'
  input.style.width = r.width + 'px'
  w.appendChild(input)
  input.value = initial == null ? original : initial
  fx.value = input.value
  editing = { ref: td.dataset.r, original, input, inCell: true, pick: null }
  fit()
  input.focus()
  input.setSelectionRange(input.value.length, input.value.length)
  suggest()
}

function startBarEdit(){
  const fx = fxInput()
  editing = { ref: activeRef(), original: fx.value, input: fx, inCell: false, pick: null }
}

function fit(){
  if (!editing || !editing.inCell) return
  const i = editing.input
  i.style.width = '0px'
  i.style.width = Math.max(parseFloat(i.style.minWidth) || 0, i.scrollWidth + 8) + 'px'
}

function endEdit(){
  if (!editing) return
  const e = editing
  editing = null
  hideMenu()
  clearPicks()
  if (e.inCell) e.input.remove()
  else e.input.blur()
}

function commit(dir){
  if (!editing) return
  const { ref, original, input } = editing
  const v = input.value
  endEdit()
  if (v === original) { if (dir) send('move:' + dir, true); return }
  send('set:ref=' + enc(ref) + '&formula=' + enc(v) + (dir ? '&move=' + dir : ''), !!dir)
}

function cancel(){
  if (!editing) return
  const fx = fxInput()
  if (fx) fx.value = editing.original
  endEdit()
}

// The caret sits where a reference may go: after `=`, an operator, `(` or `,`.
function pointable(input){
  if (!input.value.startsWith('=')) return false
  const before = input.value.slice(0, input.selectionStart).replace(/\s+$/, '')
  return /[=(,;+\-*/^&<>:]$/.test(before)
}

function clearPicks(){ document.querySelectorAll('.grid td.ref-pick').forEach(td => td.classList.remove('ref-pick')) }

function paintPick(a, b){
  clearPicks()
  const [c0, r0] = posOf(a), [c1, r1] = posOf(b)
  for (let r = Math.min(r0, r1); r <= Math.max(r0, r1); r++)
    for (let c = Math.min(c0, c1); c <= Math.max(c0, c1); c++) {
      const td = tdOf(refOf(c, r)); if (td) td.classList.add('ref-pick')
    }
}

function placePick(text){
  const i = editing.input, p = editing.pick
  i.value = i.value.slice(0, p.start) + text + i.value.slice(p.end)
  p.end = p.start + text.length
  i.setSelectionRange(p.end, p.end)
  syncFromEditor()
}

function syncFromEditor(){
  if (!editing) return
  if (editing.inCell) { const fx = fxInput(); if (fx) fx.value = editing.input.value; fit() }
}

// ── Function list ──
let menuItems = [], menuHi = 0, menuWord = null

function showMenu(x, y, names){
  const m = menu(); if (!m) return
  menuItems = []
  m.querySelectorAll('.fn-item').forEach(a => {
    const show = !names || names.includes(a.dataset.fn)
    a.style.display = show ? '' : 'none'
    a.classList.remove('hi')
    if (show) menuItems.push(a)
  })
  if (!menuItems.length) { hideMenu(); return }
  menuHi = 0
  menuItems[0].classList.add('hi')
  m.hidden = false
  m.style.left = Math.max(4, Math.min(x, window.innerWidth - m.offsetWidth - 4)) + 'px'
  m.style.top = Math.min(y, window.innerHeight - m.offsetHeight - 4) + 'px'
}
function hideMenu(){ const m = menu(); if (m) m.hidden = true; menuItems = []; menuWord = null }
function menuOpen(){ const m = menu(); return m && !m.hidden && menuItems.length > 0 }
function moveHi(d){
  if (!menuItems.length) return
  menuItems[menuHi].classList.remove('hi')
  menuHi = (menuHi + d + menuItems.length) % menuItems.length
  menuItems[menuHi].classList.add('hi')
  menuItems[menuHi].scrollIntoView({ block: 'nearest' })
}

// A function name being typed: letters right before the caret, in a formula.
function suggest(){
  if (!editing) return
  const i = editing.input
  const before = i.value.slice(0, i.selectionStart)
  const m = /(^|[^A-Za-z0-9_$."])([A-Za-z][A-Za-z0-9]*)$/.exec(before)
  if (!i.value.startsWith('=') || !m) { hideMenu(); return }
  const word = m[2].toUpperCase()
  const names = Array.from(document.querySelectorAll('#fn-menu .fn-item'))
    .map(a => a.dataset.fn).filter(n => n.startsWith(word) && n !== word)
  if (!names.length) { hideMenu(); return }
  menuWord = { start: i.selectionStart - m[2].length, end: i.selectionStart }
  const r = i.getBoundingClientRect()
  showMenu(r.left, r.bottom + 2, names)
}

function insertFunction(name){
  if (!editing) { startEdit('=' + name + '('); return }
  const i = editing.input
  let start = i.selectionStart, end = i.selectionEnd
  if (menuWord) { start = menuWord.start; end = menuWord.end }
  let text = name + '('
  if (!i.value.startsWith('=') && start === 0) text = '=' + text
  i.value = i.value.slice(0, start) + text + i.value.slice(end)
  const at = start + text.length
  i.focus()
  i.setSelectionRange(at, at)
  hideMenu()
  syncFromEditor()
}

// ── Keyboard ──
const DIRS = { ArrowUp: 'up', ArrowDown: 'down', ArrowLeft: 'left', ArrowRight: 'right' }
const GRID_KEYS = ['Enter', 'Tab', 'F2', 'Delete', 'Backspace', 'Escape']

// A key on the grid, with no editor open.
function gridKey(k){
  if (DIRS[k.key]) { send((k.shift ? 'grow:' : 'move:') + DIRS[k.key], true); return }
  if (k.key === 'Enter') { send('move:' + (k.shift ? 'up' : 'down'), true); return }
  if (k.key === 'Tab') { send('move:' + (k.shift ? 'left' : 'right'), true); return }
  if (k.key === 'F2') { startEdit(null); return }
  if (k.key === 'Delete' || k.key === 'Backspace') { send('clear'); return }
  if (k.key === 'Escape') { hideMenu(); return }
  if (k.key === '__bar') { const fx = fxInput(); if (fx) fx.focus(); return }
  if (k.key.length === 1) startEdit(k.key)
}

// A key while an editor is open — typed, or replayed from `held`; both
// mean the same. The function list, when open, takes Tab / Enter (insert),
// the up and down arrows (choose) and Escape (close). Returns true when
// the key was handled here and its default must not happen.
function editorKey(k){
  if (menuOpen() && menuWord) {
    if (k.key === 'ArrowDown') { moveHi(1); return true }
    if (k.key === 'ArrowUp') { moveHi(-1); return true }
    if (k.key === 'Tab' || k.key === 'Enter') { insertFunction(menuItems[menuHi].dataset.fn); return true }
    if (k.key === 'Escape') { hideMenu(); return true }
  }
  if (k.key === 'Enter') { commit(k.shift ? 'up' : 'down'); return true }
  if (k.key === 'Tab') { commit(k.shift ? 'left' : 'right'); return true }
  if (k.key === 'Escape') { cancel(); return true }
  // Typed into the cell (not the formula bar) and not a formula: arrows move on.
  if (DIRS[k.key] && editing.inCell && !editing.input.value.startsWith('=')) {
    commit(DIRS[k.key]); return true
  }
  return false
}

// A held key, replayed: onto the grid, or into the open editor, doing by
// hand what the browser does for a typed key that `editorKey` leaves alone.
function applyKey(k){
  if (!editing) { gridKey(k); return }
  if (editorKey(k)) return
  const i = editing.input
  if (k.key.length === 1) {
    i.setRangeText(k.key, i.selectionStart, i.selectionEnd, 'end')
    editing.pick = null; syncFromEditor(); suggest()
  } else if (k.key === 'Backspace') {
    const at = i.selectionStart
    if (at > 0) { i.setRangeText('', at - 1, at, 'end'); editing.pick = null; syncFromEditor(); suggest() }
  } else if (k.key === 'ArrowLeft' || k.key === 'ArrowRight') {
    const at = Math.max(0, Math.min(i.value.length, i.selectionStart + (k.key === 'ArrowLeft' ? -1 : 1)))
    i.setSelectionRange(at, at); suggest()
  }
}

document.addEventListener('keydown', e => {
  if (editing && e.target === editing.input) {
    if (editorKey({ key: e.key, shift: e.shiftKey })) e.preventDefault()
    return
  }
  const t = e.target
  if (t && (t.tagName === 'INPUT' || t.tagName === 'TEXTAREA' || t.isContentEditable)) return
  if (e.ctrlKey || e.metaKey || e.altKey) return
  if (!DIRS[e.key] && !GRID_KEYS.includes(e.key) && e.key.length !== 1) return
  if (e.key !== 'Escape') e.preventDefault()
  const k = { key: e.key, shift: e.shiftKey }
  act(k)
}, true)

document.addEventListener('input', e => {
  if (!editing) return
  if (e.target === editing.input) { editing.pick = null; syncFromEditor(); suggest() }
})

// Clicking into the formula bar edits the active cell there.
document.addEventListener('focusin', e => {
  if (e.target && e.target.id === 'fx-input' && !editing) startBarEdit()
})
// Leaving the editor for anything else (a toolbar button, the page) keeps what was typed.
document.addEventListener('focusout', e => {
  if (editing && e.target === editing.input && !pointerBusy) setTimeout(() => {
    if (editing && document.activeElement !== editing.input) commit(null)
  }, 0)
})

// ── Buttons ──
// The runtime would send a data-msg click or a form submit itself; take
// them here first so they queue behind edits and moves already sent.
document.addEventListener('click', e => {
  const a = e.target.closest('#app [data-msg]')
  if (!a || a.tagName === 'FORM') return
  e.preventDefault(); e.stopPropagation()
  act({ msg: a.dataset.msg })
}, true)
document.addEventListener('submit', e => {
  if (!e.target.closest('#app form[data-msg]')) return
  e.preventDefault(); e.stopPropagation()
  if (editing) commit(null)
}, true)

// ── Mouse ──
let drag = null          // { anchor, end } while selecting a range
let pointerBusy = false  // a mousedown we handle keeps the editor's focus

function paintSelection(a, b){
  document.querySelectorAll('.grid td.active, .grid td.sel').forEach(td => td.classList.remove('active', 'sel'))
  const [c0, r0] = posOf(a), [c1, r1] = posOf(b)
  const many = c0 !== c1 || r0 !== r1
  if (many) for (let r = Math.min(r0, r1); r <= Math.max(r0, r1); r++)
    for (let c = Math.min(c0, c1); c <= Math.max(c0, c1); c++) {
      const td = tdOf(refOf(c, r)); if (td) td.classList.add('sel')
    }
  const td = tdOf(a); if (td) td.classList.add('active')
  const nb = $('name-box'); if (nb) nb.textContent = rangeText(a, b)
}

document.addEventListener('mousedown', e => {
  if (e.button !== 0) return
  // preventDefault below also stops the browser from moving the focus into
  // this frame when the page is shown inside an iframe; take it here, or the
  // keys typed next go to the outer page.
  if (!document.hasFocus()) window.focus()
  const item = e.target.closest('.fn-item')
  if (item) { e.preventDefault(); insertFunction(item.dataset.fn); return }
  const fnButton = e.target.closest('[data-fn-menu]')
  if (fnButton) {
    e.preventDefault()
    if (menuOpen() && !menuWord) { hideMenu(); return }
    const r = fnButton.getBoundingClientRect()
    menuWord = null
    showMenu(r.left, r.bottom + 2, null)
    return
  }
  if (menuOpen() && !e.target.closest('#fn-menu')) hideMenu()
  if (e.target.id === 'fx-input' && !editing && busy()) {
    e.preventDefault(); act({ key: '__bar', shift: false }); return
  }
  const td = e.target.closest('.grid td[data-r]')
  const th = e.target.closest('.grid th[data-range]')
  if (!td && !th) return
  e.preventDefault()
  if (editing && pointable(editing.input) || (editing && editing.pick)) {
    // Point at cells: write their reference into the formula.
    const ref = td ? td.dataset.r : th.dataset.range.split(':')[0]
    const i = editing.input
    if (!editing.pick || i.selectionStart !== editing.pick.end) {
      editing.pick = { start: i.selectionStart, end: i.selectionEnd, anchor: ref }
    }
    editing.pick.anchor = ref
    pointerBusy = true
    if (th) { const [a, b] = th.dataset.range.split(':'); placePick(a + ':' + b); paintPick(a, b) }
    else { placePick(ref); paintPick(ref, ref); drag = { anchor: ref, end: ref, pick: true } }
    i.focus()
    return
  }
  if (editing) commit(null)
  if (document.activeElement && document.activeElement.blur) document.activeElement.blur()
  if (th) { act({ msg: 'range:' + th.dataset.range }); return }
  const anchor = e.shiftKey ? activeRef() : td.dataset.r
  drag = { anchor, end: td.dataset.r, pick: false, shift: e.shiftKey }
  paintSelection(anchor, td.dataset.r)
})

document.addEventListener('mouseover', e => {
  if (!drag) return
  const td = e.target.closest('.grid td[data-r]')
  if (!td || td.dataset.r === drag.end) return
  drag.end = td.dataset.r
  if (drag.pick && editing && editing.pick) {
    placePick(rangeText(drag.anchor, drag.end)); paintPick(drag.anchor, drag.end)
  } else if (!drag.pick) paintSelection(drag.anchor, drag.end)
})

document.addEventListener('mouseup', () => {
  pointerBusy = false
  if (!drag) return
  const d = drag
  drag = null
  if (d.pick) return
  // Shift+click extends from the active cell as it will be when this runs.
  if (d.shift) act({ fn: () => send('range:' + activeRef() + ':' + d.end) })
  else act({ msg: d.anchor === d.end ? 'select:' + d.anchor : 'range:' + d.anchor + ':' + d.end })
})

document.addEventListener('dblclick', e => {
  const td = e.target.closest('.grid td[data-r]')
  if (!td || editing) return
  e.preventDefault()
  // After the double click's own clicks have selected the cell.
  act({ fn: () => { if (!editing) startEdit(null) } })
})

// ── Clipboard: values as tab-separated rows ──
function selectedValues(){
  const nb = $('name-box'); if (!nb) return ''
  const [a, b] = nb.textContent.split(':')
  const [c0, r0] = posOf(a), [c1, r1] = posOf(b || a)
  const rows = []
  for (let r = Math.min(r0, r1); r <= Math.max(r0, r1); r++) {
    const row = []
    for (let c = Math.min(c0, c1); c <= Math.max(c0, c1); c++) {
      const td = tdOf(refOf(c, r)); row.push(td ? td.textContent : '')
    }
    rows.push(row.join('\t'))
  }
  return rows.join('\n')
}
function inField(e){ const t = e.target; return t && (t.tagName === 'INPUT' || t.tagName === 'TEXTAREA') }
document.addEventListener('copy', e => {
  if (editing || inField(e)) return
  e.preventDefault(); e.clipboardData.setData('text/plain', selectedValues())
})
document.addEventListener('cut', e => {
  if (editing || inField(e)) return
  e.preventDefault(); e.clipboardData.setData('text/plain', selectedValues()); act({ msg: 'clear' })
})
document.addEventListener('paste', e => {
  if (editing || inField(e)) return
  const text = e.clipboardData.getData('text/plain')
  if (!text) return
  e.preventDefault(); act({ msg: 'paste:' + enc(text) })
})
})()
