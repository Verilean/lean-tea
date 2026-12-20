# Diagram editor — specification

A diagram editor for teams, of the kind long used for flowcharts,
network and cloud architecture drawings and schematics, built on Mermaid
text. The text is the document: it is what is stored, diffed, reviewed
and shared, and it still draws anywhere Mermaid does. The picture is a
second way to edit the same text, and it gives the same control over
layout, connectors and styling that a drawing tool gives.

Status of each item: **done** (in `main` or the open PR), **next** (being
built), **planned**.

## 1. The document

| | Item | Status |
|---|---|---|
| 1.1 | Mermaid text is the only stored form. Everything the picture adds is kept in `%%` comments, which Mermaid ignores, so the text still draws elsewhere. | done |
| 1.2 | Editing on the picture rewrites only the lines that change, at the file's own indentation; comments, `classDef`, `style`, `click` and unknown lines are kept. | done |
| 1.3 | Places and sizes: `%% @pos ID X Y [W H]`. | done |
| 1.4 | Connector style per link or for all: `%% @route SRC DST elbow\|straight\|curved` (`* *` for all). | done |
| 1.5 | Connector waypoints: `%% @via SRC DST X,Y X,Y …`; connection points: `%% @port SRC DST SIDE SIDE` (`T`, `R`, `B`, `L`, or `auto`). | done |
| 1.6 | Text that does not parse as a flowchart is kept and edited as text; the picture says why. | done |
| 1.7 | Diagram kinds edited on the picture: `flowchart`/`graph`; `architecture-beta` (cloud and network architecture: groups, services with icons, junctions, links between sides, arrows). | done |
| 1.8 | Node syntax of Mermaid 11: `id@{ shape: …, label: …, icon: …, img: … }`, read, written and edited; every Mermaid 11 shape name is drawn. | done |
| 1.9 | Styling through Mermaid itself: fill (or none), stroke (or none), stroke width, dash, opacity, rounded corners (`rx`), text colour, size, typeface, weight, italic and underline, and where the text sits in its box (`text-align`, `vertical-align`), as `style ID …` (read through `classDef`, `class` and `:::` too); link styles as `linkStyle N …`, renumbered when links before them change. | done |
| 1.10 | How a node is drawn beyond what Mermaid says: `%% @look ID turn:90 flip:h z:2 shadow:on` (quarter turns, flips, which box is drawn over which, a shadow). | done |
| 1.11 | Lines joining no boxes (a waveform, a mark): `%% @line ID x,y x,y … stroke:#c00 stroke-width:2px stroke-dasharray:6,4`. Mermaid does not draw them. | done |

## 2. Drawing surface

| | Item | Status |
|---|---|---|
| 2.1 | Grid background (minor 20 px, major 100 px); snap to grid on move, resize and add, with a toggle. | done |
| 2.2 | Zoom (buttons, Ctrl+wheel), scroll to pan; zoom to fit (the selection, or everything); 100 %. | done |
| 2.3 | Smart guides: while moving, lines show when an edge or centre lines up with another box, and the move snaps to them; equal spacing between neighbours too. Alt moves on the grid only. | done |
| 2.4 | Rulers along the top and left, following the zoom and the scroll. | done |
| 2.5 | Mini-map of the whole diagram, with the part in view; click to go there. | done |
| 2.6 | Light and dark appearance (remembered per browser). | done |

## 3. Shapes

| | Item | Status |
|---|---|---|
| 3.1 | All Mermaid flowchart shapes: box, rounded, pill, decision, circle, double circle, database, hexagon, subroutine, input/output (both slants), trapezoids, flag. | done |
| 3.2 | Shape palette: click to add in view, drag to place; double-click on empty canvas adds a box and edits its text. | done |
| 3.3 | Shape libraries with search: general (flowchart), infrastructure (server, database, storage, queue, function, container, load balancer, CDN, gateway, firewall, user, internet, mobile, cache, monitor), electrical (resistor, capacitor, inductor, diode, LED, transistors, ground, source, battery, switch, op-amp, IC, connector), digital logic (AND, OR, NOT, buffer, tri-state buffer, NAND, NOR, XOR, XNOR, D, JK and T flip-flops, SR and D latches, multiplexer, demultiplexer, clock, input and output pins, pull-up). Drawn in this project; no third-party logos are shipped. Click to add, drag to place, Shift+click to change the selected boxes. | done |
| 3.4 | Icon packs: a team can register its own icon set (Iconify JSON) on the server; nodes use them as `icon: "pack:name"`, which Mermaid draws the same way once the pack is registered there (`diagram_serve --icons DIR`). Icons are drawn from plain shape elements only, so a pack cannot run script. | done |
| 3.5 | Resize with a handle; Shift keeps the proportions; minimum size. | done |
| 3.6 | Text: multi-line (`Shift+Enter`), edited in place (double-click, F2, or start typing on a selected box). | done |
| 3.7 | Text placement in a box: left, centre or right, and top, middle or bottom, from the format bar; an icon's text moves across only. | done |
| 3.8 | Format bar: fill colour or no fill (see-through, still picked by a click inside), line colour or no line, width, pattern, opacity, rounded corners, shadow, text colour, size, typeface, bold, italic, underline; Clear removes them all. | done |
| 3.9 | Turn a quarter clockwise, flip across or down; the picture, a shape and its pins turn with it. Front and back. | done |
| 3.10 | Line tool: click each point (on the grid, straight across or down; Shift for any angle), double-click or Enter to end, Esc to stop. A line is selected, moved, its points dragged, styled from the format bar and deleted like a box. | done |
| 3.11 | Cloud symbols in no provider's style (`cloud:`): region, zone, network, subnet and account (also as a frame's title icon), compute, autoscaling, containers, cluster, functions, batch, object, block and file storage, managed and NoSQL databases, data warehouse and lake, cache, queue, topic, event bus, workflow, API gateway, load balancer, CDN, DNS, NAT gateway, VPN, private link, firewall, identity, keys, secrets, certificates, monitoring, logging, alerting, machine learning and a registry. | done |
| 3.12 | The library folds: each group opens and closes by its header (only the flowchart shapes are open at first), and the whole library folds to a strip; this browser remembers both. A search shows what it finds in every group. | done |
| 3.13 | Symbols added from the page: "Add symbols…" takes SVG files (they join the pack named beside it, `custom` unless changed, each named by its file) or a pack in Iconify JSON. Only plain shapes are kept (the page strips the rest, and the server refuses anything else); the pack is kept in `DIR/.icons` with `--data` and shows for everyone, on pages already open too (they wait on the packs' stamp). Each icon keeps its own size (its own, else its pack's), so adding to a pack never changes the icons there. A provider's official icon set is not shipped: download it yourself under its terms, then add its SVG files here, or convert it to Iconify JSON and add that here or put it in the `--icons` directory. | done |

## 4. Connectors

| | Item | Status |
|---|---|---|
| 4.1 | Link by dragging from a connection dot on a hovered box to another box or group. | done |
| 4.2 | Arrow kinds: arrow, line, dotted, thick, circle end, cross end, both ways. | done |
| 4.3 | Line style: elbow (orthogonal), straight, curved; per link or as the default. | done |
| 4.4 | Glue to a side: a link dropped on a connection dot stays on that side (`@port`); dropped on the box, it picks the side. | done |
| 4.10 | Pins: an icon pack may list where its links attach (`pins: [[x, y, side], …]`); the logic and electrical symbols have them. A link dragged from a pin to a pin is glued to both (`@port SRC DST p2 p0`) and drawn from them, turned and flipped with the symbol. | done |
| 4.5 | Elbow routing that goes around boxes instead of through them; parallel links are spread apart. | done |
| 4.6 | Waypoints: drag the dot on a part of a selected link to add a bend, drag a bend to move it, double-click a bend to remove it. | done |
| 4.7 | Reconnect: drag either end of a selected link to another box (and side). | done |
| 4.8 | Link text edited in place; the text sits on the link and can be dragged along it (`%% @label SRC DST N`). | done |
| 4.9 | Jump-overs where links cross. | done |

## 5. Groups (containers)

| | Item | Status |
|---|---|---|
| 5.1 | Group the selection (Ctrl+G), ungroup (Ctrl+Shift+G); groups nest. | done |
| 5.2 | A group's box surrounds what it holds; moving the group moves everything in it. | done |
| 5.3 | Drop boxes into a group, or out of all groups, by dragging; the target group is highlighted. | done |
| 5.4 | Rename a group by double-clicking its title. | done |
| 5.5 | Fold a group into one box and open it again (`%% @fold`); links to what it holds go to its box. | done |
| 5.6 | Links to and from a group, drawn and made by dragging. | done |
| 5.7 | Frames for regions and zones: Frame adds an empty group; a selected group is drawn bigger by dragging its corner (`%% @pos GID X Y W H`), and still grows to hold what is in it; boxes dropped inside go into it. | done |
| 5.8 | An icon by a group's title (`%% @look GID icon:pack:name`): Shift+click an icon in the library with the group selected. | done |

## 6. Arranging

| | Item | Status |
|---|---|---|
| 6.1 | Select by click, Shift+click, drag a selection box, Ctrl+A. | done |
| 6.2 | Move with the mouse or arrow keys (grid step; Shift for 1 px). | done |
| 6.3 | Align left, centre, right, top, middle, bottom; distribute horizontally and vertically; same width / height / size; each as one change. | done |
| 6.4 | Copy, cut, paste, duplicate (Ctrl+C, X, V, D), across diagrams and as Mermaid text on the clipboard. | done |
| 6.5 | Tidy: lay out every box again along the diagram's direction; with two or more boxes selected, only those. | done |
| 6.6 | Undo and redo of every change, including typing. | done |

## 7. Working together

| | Item | Status |
|---|---|---|
| 7.1 | Named diagrams with revisions; a change is made from the revision its author read and is never written over another change. | done |
| 7.2 | Changes made elsewhere (another page, the AI) show at once; when the person has unsaved work, a bar offers to keep theirs or take the other. | done |
| 7.3 | MCP for an AI: list, read, write the text; every picture edit (add, connect, move, group, route, tidy) through `diagram_edit`; the AI's change shows in open pages. | done |
| 7.4 | Diagrams on disk as `NAME.mmd`, readable by any tool. | done |
| 7.5 | Embedding in the desktop's diagram window. The page asks for its script, styles, icons and API by paths relative to where it is served, so a host can serve it under a path prefix (for example `/apps/NAME/KEY/`, with the trailing slash). | next |
| 7.6 | Revision history (the last 100, kept on disk with `--data`), each restorable as a new change. | done |
| 7.7 | Who made each change: `page` or `mcp`, or `page:NAME` / `mcp:NAME` when the host that embeds the editor names the person or the AI with `X-Diagram-Author`; shown in the history, the status line and the conflict bar. | done |
| 7.8 | Proposals: with `LEANTEA_MCP_MODE=propose`, an AI's writes are held instead of saved; the page shows a bar, the proposed picture on Show, and Accept (a save from the revision it was made on, refused if the diagram moved meanwhile) or Reject. Removing a diagram is left to a person. | done |
| 7.9 | What became of each proposal is kept: accepted (as which revision), rejected or dropped (past 20 waiting), who proposed it, who decided and when, the latest 50 a diagram. A host reads it from `/api/proposals` after `/api/wait?props=` returns (`props` only goes up), and an AI from `diagram_get` and `diagram_proposals`, so it does not propose again what is waiting or was rejected. With `--data`, proposals and decisions are kept in `.proposals/NAME.json` across restarts: a change to them is written there before it is made (when it cannot be, it is refused and nothing changes), and after a restart a proposal whose diagram still has the text it was made from can still be accepted, while one whose diagram changed meanwhile can only be rejected. | done |
| 7.10 | Proposals on other diagrams show on every page, in a bar under the proposal bar and in the diagram picker: a name an AI proposed a new diagram under is listed though nothing is saved yet. Picking it opens that diagram (empty, for a new one) with its proposal in the bar, to Show, Accept (which makes a new diagram) or Reject. The page learns of them as they come, by waiting on every diagram's proposals (`/api/wait?all=`). | done |
| 7.11 | `/api/list` also gives `proposalNames`: every name with proposals or decisions kept, saved or not, with how many wait, how many were decided and its proposals' stamp. A host that keeps an audit of decisions finds one made on a name that was never saved (a new diagram an AI proposed, then rejected while the host was away). | done |
| 7.12 | Every name's `decidedTotal` (in `proposalNames` and `/api/proposals`) counts all decisions ever made, the ones past the 50 kept included, so a host can tell it missed some; `decidedTotalExact` is false (and `decidedTotal` the fewest there were) for a name whose 50 decisions were saved full before they were counted. A name not in `proposalNames` has no proposal waiting and no decision kept. With `--data`, `props` and `allProps` never go back across a restart either. | done |

## 8. Output

| | Item | Status |
|---|---|---|
| 8.1 | Export SVG (styles written in, no grid or handles) and PNG (2×) of the whole diagram or the selection. | done |
| 8.2 | Copy the Mermaid text. | done |
| 8.3 | Print: the picture alone. | done |
| 8.4 | Export SVG of the whole diagram writes its text into the file (`<metadata>`, namespace `urn:lean-tea:diagram`); **Open SVG…** opens such a file as a diagram again, under a name asked for (the one it was exported from at first). A name already taken is replaced only when that is confirmed, as a new revision, so what was there stays in History. A selection's SVG carries no text. A file that holds no diagram is refused, and the text taken from it goes through the same parsing as text typed in. | done |

### Putting a diagram in a README or a wiki page

Pages that show documents (a repository's README, a wiki page) run no
scripts, so the editor itself cannot be shown there; a picture can.
Export SVG gives a picture that is also the diagram:

1. Draw the diagram, then **Output… → Export SVG**. The file draws the
   picture and carries the diagram's text.
2. Put the file next to the document and show it as an image, for
   example `![Architecture](docs/architecture.svg)` in Markdown, or
   attach it to the wiki page as an image.
3. To change it later, **Open SVG…** in the editor and choose the file:
   it opens as the diagram it was. Export SVG again and replace the
   file; a review of the change shows the text that changed in the file.

Icons from a pack added on one server (Add symbols…) are drawn into the
picture, but opening the file on a server without that pack shows those
boxes without their icon until the pack is added there too.

## 9. Quality bar

* Every edit operation has a test of the exact text it leaves (`diagram_spec`).
* The page is tested in a real browser with real mouse and key events
  (`diagram_browser_spec`): drawing, linking, grouping, dragging into
  groups, editing text, undo, and two pages editing at once.
* The server refuses requests that change something unless they are
  `application/json`, answers only its own host names on loopback, and
  stores files owner-readable only.
* With `LEANTEA_API_TOKEN` set, the server answers the page, its files
  and its API only to requests carrying `Authorization: Bearer TOKEN`
  (401 otherwise); the page never sees the token, the host that embeds
  the editor adds it to each request it forwards.
