import Sheet.App

/-! # Sheet.Store — the sheet on disk, so it outlives the server.

`sheet_serve --data DIR` keeps the sheet in `DIR/sheet.model`: a
version line, then the model in the same one-line encoding the page
carries in `X-Model` (`Sheet.encodeModel`).

  * A write goes to `sheet.model.tmp` first and is renamed over the
    file, so a crash leaves the old sheet or the new one, never half
    of one. The file is readable by its owner only (0600), as is a
    directory created here (0700).
  * A file that does not decode is not overwritten: `load` moves it
    aside to `sheet.model.bad-<n>` and starts from an empty sheet. -/

namespace Sheet.Store

def fileName : String := "sheet.model"

/-- First line of the file; a later format would change the number. -/
def header : String := "leantea-sheet 1"

def path (dir : System.FilePath) : System.FilePath := dir / fileName

private def ownerOnly (exec : Bool) : IO.FileRight :=
  { user := { read := true, write := true, execution := exec } }

def render (m : Model) : String := s!"{header}\n{encodeModel m}\n"

/-- The model in a file `render` wrote, or `none`. Stricter than the
    header codec: `decodeModel` skips a cell it cannot read, so a file
    cut short (`A1/A1:42,B2`) would load without B2 and the next save
    would make that loss permanent. Here the line must be exactly what
    `encodeModel` writes for the model it decodes to, so a broken cell
    or escape rejects the whole file and `load` moves it aside. -/
def parse (s : String) : Option Model :=
  match s.splitOn "\n" with
  | h :: line :: rest =>
    if h == header && rest.all String.isEmpty then
      match decodeModel line with
      | some m => if encodeModel m == line then some m else none
      | none => none
    else none
  | _ => none

/-- Write `m` to `dir`, creating `dir` if needed. -/
def save (dir : System.FilePath) (m : Model) : IO Unit := do
  unless ← dir.pathExists do
    IO.FS.createDirAll dir
    IO.setAccessRights dir (ownerOnly true)
  let tmp : System.FilePath := (path dir).toString ++ ".tmp"
  -- Restrict the file before it holds anything.
  IO.FS.writeFile tmp ""
  IO.setAccessRights tmp (ownerOnly false)
  IO.FS.withFile tmp .write fun h => do
    h.putStr (render m)
    h.flush
  IO.FS.rename tmp (path dir)

/-- The saved sheet, or `none` when there is none yet. A file that does
    not decode is moved aside (the message says where) rather than lost
    to the next save. -/
def load (dir : System.FilePath) : IO (Option Model × Option String) := do
  let p := path dir
  unless ← p.pathExists do return (none, none)
  match parse (← IO.FS.readFile p) with
  | some m => return (some m, none)
  | none =>
    let stamp ← IO.monoMsNow
    let mut aside : System.FilePath := s!"{p}.bad-{stamp}"
    let mut n := 1
    while ← aside.pathExists do
      aside := s!"{p}.bad-{stamp}-{n}"
      n := n + 1
    IO.FS.rename p aside
    return (none, some s!"{p} did not decode; moved to {aside}, starting empty")

end Sheet.Store
