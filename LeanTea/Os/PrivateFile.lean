module

public section

/-! # LeanTea.Os.PrivateFile — files only their owner can read (0600)

For tokens, credentials, session stores and anything else other users on
the machine must not read. `IO.FS.writeFile` creates the file with mode
`0666 & ~umask` and follows a symlink at the path; calling
`IO.setAccessRights` afterwards leaves a window in which another user who
can reach the directory opens the file and keeps the descriptor.

These pass the mode to `open(2)` (`c/leantea_files.c`), so the file is
0600 from the moment it exists, and check what they opened before
writing. Refused, with an `IO` error naming the path:

* a symlink at the path (it is not followed);
* a FIFO, a directory or anything else that is not a regular file;
* a file with more than one hard link (a link to another file of ours,
  which truncating would clobber);
* a file another user owns.

An existing file of ours is set to 0600 before it is written.

```
createPrivateFile (dir / "token") secret.toUTF8   -- fails if anything is there
writePrivateFile tmp bytes; IO.FS.rename tmp final -- replace atomically
appendPrivateFile (dir / "audit.log") line.toUTF8
``` -/

namespace LeanTea.Os

/-- `how`: 0 a new file only, 1 new or truncated (ours), 2 appended to
    (ours, created if missing). -/
@[extern "leantea_file_write_private"]
opaque writePrivateRaw (path : @& String) (bytes : @& ByteArray) (how : UInt8) : IO Unit

/-- Write `bytes` to a new file `path` (mode 0600); fails if anything is
    there, a symlink included. -/
def createPrivateFile (path : System.FilePath) (bytes : ByteArray) : IO Unit :=
  writePrivateRaw path.toString bytes 0

/-- Write `bytes` to `path` (mode 0600), creating it or replacing the
    contents of a file this user owns. -/
def writePrivateFile (path : System.FilePath) (bytes : ByteArray) : IO Unit :=
  writePrivateRaw path.toString bytes 1

/-- Append `bytes` to `path` (mode 0600), a file this user owns; created
    if missing. -/
def appendPrivateFile (path : System.FilePath) (bytes : ByteArray) : IO Unit :=
  writePrivateRaw path.toString bytes 2

end LeanTea.Os
