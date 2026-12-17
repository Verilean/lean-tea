import LeanTea.Mcp
import Diagram.Store

/-! # Diagram.Mcp — the diagrams, for an AI over MCP

The same store the editor page uses, as MCP tools, so an AI and the
people in the page work on one diagram and each sees the other's change
at once:

* `diagram_list`, `diagram_get` (the text, its revision, and the
  picture: every box with its id, text, shape, group and place; every
  group; every link with its number);
* `diagram_set`: write the whole text, from the revision read;
* `diagram_edit`: one or more picture edits (add, connect, move,
  resize, label, shape, edge, route, delete, group, ungroup, moveTo),
  made in order on the text and saved as one revision — only the lines
  they change are rewritten, so a person's formatting stays;
* `diagram_layout`: place every box again;
* `diagram_remove`;
* `diagram_proposals`: the proposals waiting on a diagram (with their
  text) and what became of the latest others — accepted (as which
  revision), rejected or dropped, by whom and when — so an AI sees what
  a person did with what it proposed.

`diagram_list` also gives how many proposals wait on each diagram, and
`diagram_get` the waiting ones and the latest decisions (without text).

Every change names the revision it was made from (`baseRev`); once the
diagram has moved on, it is refused with the revision there now, so the
AI never writes over a change it has not read. Changes are recorded as
made by `mcp`. -/

namespace Diagram.McpTools

open Lean (Json)
open LeanTea.Mcp

private def editHelp : String :=
  "Each op is an object with \"type\": " ++
  "move {moves:[{id,x,y}]}; resize {id,x,y,w,h}; add {label, shape?, x?, y?, group?} (answers the new id); " ++
  "connect {src, dst, kind? (\"-->\", \"---\", \"-.->\", \"-.-\", \"==>\", \"===\", \"--o\", \"--x\", \"<-->\"), label?}; " ++
  "label {id, label} (a box's text or a group's title); shape {id, shape}; " ++
  "edge {index, kind, label?}; route {edges?:[index], style: elbow|straight|curved}; " ++
  "via {index, points:[{x,y}]} (bends a link passes through; [] removes them); " ++
  "ports {index, out?, in?} (sides T|R|B|L|auto a link leaves and enters by, or an icon's pin p0, p1, … as its pack lists them); " ++
  "reconnect {index, src, dst}; " ++
  "fold {id, folded} (show a group as one box, or open it); icon {id, icon, form?}; " ++
  "style {ids?, edges?, props:{fill, stroke, stroke-width, stroke-dasharray, opacity, rx: 0px|4px|8px|16px (rounded corners), color, font-size, font-family, font-weight, font-style, text-decoration, text-align: left|center|right, vertical-align: top|middle|bottom}} (Mermaid style/linkStyle lines; fill \"transparent\" or stroke \"none\" for none; \"\" removes a property); " ++
  "frame {title?, x, y, w, h} (an empty group drawn as a frame, e.g. a region to put boxes in; answers its id; a group is drawn at least as big as its %% @pos and grows to hold what is in it); " ++
  "look {ids, props:{turn: 0|90|180|270, flip: h|v, z: whole number (higher is drawn over lower), shadow: on, icon: pack:name (by a group's title)}} (%% @look lines; \"\" removes a property); " ++
  "line {id?, points?:[{x,y}], props?:{stroke, stroke-width, stroke-dasharray (e.g. 6,4), opacity}} (a line on its own, joining no nodes, e.g. a waveform; no id makes one and answers its id; delete removes it by id); " ++
  "delete {ids?:[...], edges?:[index]}; group {ids, title} (answers the new group id); " ++
  "ungroup {id}; moveTo {ids, group?} (no group: out of every group). " ++
  "An op may name what an earlier op of the same list made as \"$k\" (k: that op's number), e.g. add then connect {src:\"A\", dst:\"$0\"}. " ++
  "Shapes: " ++ ", ".intercalate (Shape.all.map Shape.name) ++ ". " ++
  "Places are on a 20 px grid; x grows to the right, y downwards. " ++
  "Ids and link numbers are those diagram_get gives; a link's number can change after an edit."

def toolsList : Json := Json.mkObj [("tools", Json.arr #[
  toolDef "diagram_list" "The diagrams, by name, with their revisions and how many proposals wait on each; a name with proposals but no diagram yet (a new one proposed) has revision 0." #[] #[],
  toolDef "diagram_get"
    "A diagram's Mermaid text, its revision (baseRev for a change), and its picture: boxes (id, label, shape, group, x, y, w, h, placed by hand or not), groups, and links (number, src, dst, kind, label, route). Also the proposals waiting on it (id, baseRev, by, at) and what became of the latest others (decided: id, by, outcome accepted|rejected|dropped, decidedBy, decidedAt, rev when accepted)."
    #[strArg "name" "Diagram name"] #["name"],
  toolDef "diagram_set"
    "Write a diagram's whole Mermaid text, made from revision baseRev (0 for a new diagram). Refused if the diagram changed since; read it again then."
    #[strArg "name" "Diagram name (letters, digits, - _ ., at most 64)",
      strArg "source" "The Mermaid text", intArg "baseRev" "The revision the text was made from"]
    #["name", "source", "baseRev"],
  toolDef "diagram_edit"
    ("Edit a flowchart as on the picture: the ops are made in order and saved as one revision. " ++ editHelp)
    #[strArg "name" "Diagram name", intArg "baseRev" "The revision the ops were made from",
      ("ops", Json.mkObj [("type", "array"), ("items", Json.mkObj [("type", "object")]),
        ("description", "The edits, in order")])]
    #["name", "baseRev", "ops"],
  toolDef "diagram_layout"
    "Place every box of a flowchart again, in ranks along its direction (fresh), or only the boxes not placed by hand."
    #[strArg "name" "Diagram name", intArg "baseRev" "The revision read",
      boolArg "fresh" "Lay out every box again (default true)"]
    #["name", "baseRev"],
  toolDef "diagram_remove" "Remove a diagram, if it is still at baseRev."
    #[strArg "name" "Diagram name", intArg "baseRev" "The revision read"] #["name", "baseRev"],
  toolDef "diagram_proposals"
    "The proposals waiting on a diagram for a person to accept or reject (id, baseRev, by, at, source), and what became of the latest others (decided: id, baseRev, by, at, outcome accepted|rejected|dropped, decidedBy, decidedAt, rev when accepted). Read it before proposing again, so as not to repeat a proposal still waiting or one a person rejected."
    #[strArg "name" "Diagram name"] #["name"]
])]

/-- A waiting proposal, without its text. -/
private def pendingJson (p : Proposal) : Json :=
  Json.mkObj [("id", p.id), ("baseRev", p.baseRev), ("by", p.by_), ("at", p.at_)]

private def pictureJson (src : String) : Json := scene src

private def answer (r : SaveResult) (extra : List (String × Json)) : Json :=
  match r with
  | .saved rev => jsonContent (Json.mkObj ((("rev", (rev : Json)) :: extra)))
  | .conflict (some e) => errContent s!"the diagram changed since the revision you read: at revision {e.rev} now (by {e.by_}); read it again with diagram_get"
  | .conflict none => errContent "the diagram does not exist (or was removed); read the list again"
  | .refused why => errContent why

/-- Save `source` as made by `by_`, or with `propose`, hold it as a
    proposal for a person to accept or reject in the page. -/
private def saveOrPropose (store : Store) (by_ : String) (propose : Bool) (name source : String) (base : Nat)
    (extra : List (String × Json)) : IO Json := do
  if propose then
    match ← store.propose name source base by_ with
    | .ok id => return jsonContent (Json.mkObj ([("proposed", (id : Json)),
        ("note", "held as a proposal: a person accepts or rejects it in the page; the diagram is unchanged until then. diagram_proposals shows whether it is still waiting, accepted or rejected")] ++ extra))
    | .error r => return answer r []
  else return answer (← store.save name source base by_) extra

/-- `by_` is who the changes are kept as made by (`mcp`, or `mcp:NAME`).
    With `propose`, writes are held as proposals instead of saved, and a
    diagram is not removed. -/
def callTool (store : Store) (by_ : String) (propose : Bool) (name : String) (args : Json) : IO Json := do
  let str (k : String) := argStr args k
  let base := argNat args "baseRev"
  match name with
  | "diagram_list" =>
    let ds ← store.listAll
    return jsonContent (Json.mkObj [("diagrams", Json.arr (ds.map fun (n, r, c) =>
      Json.mkObj [("name", n), ("rev", r), ("proposals", c)]))])
  | "diagram_get" =>
    match ← store.get? (str "name") with
    | some e =>
      let ps ← store.proposalsOf (str "name")
      return jsonContent (Json.mkObj [("name", str "name"), ("rev", e.rev), ("by", e.by_),
        ("source", e.source), ("picture", pictureJson e.source),
        ("proposals", Json.arr (ps.pending.map pendingJson)), ("decided", Json.arr (ps.decided.map decisionJson))])
    | none => return errContent s!"no diagram {str "name"}; diagram_set with baseRev 0 makes one"
  | "diagram_proposals" =>
    let ps ← store.proposalsOf (str "name")
    return jsonContent (Json.mkObj [("name", str "name"), ("proposals", Json.arr (ps.pending.map proposalJson)),
      ("decided", Json.arr (ps.decided.map decisionJson))])
  | "diagram_set" =>
    match argStr? args "source" with
    | .error e => return errContent e
    | .ok source => saveOrPropose store by_ propose (str "name") source base []
  | "diagram_edit" =>
    let some e ← store.get? (str "name") | return errContent s!"no diagram {str "name"}"
    if e.rev != base then
      return errContent s!"the diagram is at revision {e.rev} (by {e.by_}), not {base}; read it again with diagram_get"
    let .ok (.arr ops) := args.getObjVal? "ops" | return errContent "'ops' must be a list"
    let (src, ids) ← match applyOps e.source ops with
      | .ok r => pure r
      | .error err => return errContent s!"{err} (nothing was saved)"
    let made := ids.map fun (i, id) => Json.mkObj [("op", i), ("id", id)]
    saveOrPropose store by_ propose (str "name") src base [("made", Json.arr made), ("source", src)]
  | "diagram_layout" =>
    let some e ← store.get? (str "name") | return errContent s!"no diagram {str "name"}"
    let fresh := argBool args "fresh" true
    match layoutAll e.source fresh with
    | .ok src => saveOrPropose store by_ propose (str "name") src base []
    | .error err => return errContent err
  | "diagram_remove" =>
    if propose then return errContent "removing a diagram is left to a person here"
    match ← store.remove (str "name") base with
    | .saved _ => return jsonContent (Json.mkObj [("removed", true)])
    | r => return answer r []
  | _ => return errContent s!"unknown tool {name}"

def handler (store : Store) (by_ : String := "mcp") (propose : Bool := false) : Handler :=
  { initializeResult := defaultInitializeResult "diagram", toolsList, callTool := callTool store by_ propose }

end Diagram.McpTools
