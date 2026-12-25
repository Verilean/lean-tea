import Lake
open Lake DSL System

/-- libpq link arguments for the Postgres targets, only when
    `LEANTEA_POSTGRES=1` (read at lakefile-load time). The library is
    given by its exact path, not `-L<dir> -lpq`: a broad `-L` (on Ubuntu
    24+) would put the system glibc ahead of Lean's bundled one and break
    `__libc_csu_init` / `_fini` against Lean's `Scrt1.o`.

    The directory is `pg_config --libdir` when `pg_config` runs (Nix:
    postgresql in the shell), else Homebrew's keg-only libpq on macOS or
    Debian / Ubuntu's multiarch directory (`apt install libpq-dev`). On
    Linux the SONAME `libpq.so.5` is linked, which every libpq install
    has; a directory outside the system ones (a Nix store path) also goes
    in the RUNPATH, so the exe finds it at run time. -/
def libpqLinkArgs : Array String := run_io do
  let enabled := (← IO.getEnv "LEANTEA_POSTGRES").map (·.toLower == "1") |>.getD false
  if !enabled then return #[]
  let out ← (IO.Process.output { cmd := "pg_config", args := #["--libdir"] })
    |>.catchExceptions (fun _ => pure { exitCode := 1, stdout := "", stderr := "" })
  let found := out.stdout.trimAscii.toString
  let libdir := if out.exitCode == 0 && !found.isEmpty then some found else none
  if System.Platform.isOSX then
    return #[(libdir.getD "/opt/homebrew/opt/libpq/lib") ++ "/libpq.dylib"]
  let dir := libdir.getD "/usr/lib/x86_64-linux-gnu"
  let system := dir.startsWith "/usr/" || dir.startsWith "/lib"
  return #[dir ++ "/libpq.so.5"] ++ (if system then #[] else #["-Wl,-rpath," ++ dir])

/-- Link args for the OpenSSL TLS client (`c/leantea_tls.c`, LEANTEA_TLS=1).
    macOS: Homebrew's keg-only openssl@3 dylibs. Linux: the shared objects
    by absolute path, in pkg-config's `libdir` for openssl (Nix: openssl in
    buildInputs, pkg-config in nativeBuildInputs), else Debian / Ubuntu's
    multiarch directory.

    Not `-L<libdir> -lssl`: Lean's bundled linker links against its own
    glibc, and `-L/usr/lib/x86_64-linux-gnu` would put the system's C
    runtime ahead of it (undefined `__libc_csu_init`). `libpqLinkArgs` does
    the same for libpq. A `libdir` outside the system directories (a Nix
    store path) is also put in the RUNPATH, so the exe finds it at run time.

    `--allow-shlib-undefined`: a distribution's libcrypto refers to newer
    glibc symbol versions (GLIBC_2.34, 2.38 on Ubuntu 24.04) than the glibc
    Lean links against; the system glibc provides them when the exe runs. -/
def sslLinkArgs : Array String :=
  if System.Platform.isOSX then
    #["/opt/homebrew/opt/openssl@3/lib/libssl.dylib",
      "/opt/homebrew/opt/openssl@3/lib/libcrypto.dylib"]
  else
    let libdir : String := (run_io do
      let out ← (IO.Process.output { cmd := "pkg-config", args := #["--variable=libdir", "openssl"] }
        ).catchExceptions (fun _ => pure { exitCode := 1, stdout := "", stderr := "" })
      let d := out.stdout.trimAscii.toString
      return if out.exitCode == 0 && !d.isEmpty then some d else none
    ).getD "/usr/lib/x86_64-linux-gnu"
    let system := libdir.startsWith "/usr/" || libdir.startsWith "/lib"
    #[libdir ++ "/libssl.so", libdir ++ "/libcrypto.so", "-Wl,--allow-shlib-undefined"]
      ++ (if system then #[] else #["-Wl,-rpath," ++ libdir])

/-- OpenSSL link args, but ONLY when `LEANTEA_TLS=1` — read at lakefile
    load (configure) time. This is what makes every serving exe
    HTTPS-capable: with the flag set, all package exes link libssl/libcrypto
    (so the native `TlsClient` works); without it, this is empty and the
    portable default build never touches OpenSSL. Applied package-wide via
    `moreLinkArgs`.

    NOTE: because it's read at configure time, TOGGLING the flag on an
    existing build dir needs a reconfigure so the link args re-read:
        LEANTEA_TLS=1 lake build -R <exe>       # -R once after enabling
    A fresh checkout built with the flag from the start needs no `-R`. The
    C backend (`leantea_tls_o`) reads the same flag at build time, so keep
    them in sync via that first `-R`. -/
def tlsLinkArgs : Array String :=
  if ((run_io (IO.getEnv "LEANTEA_TLS")).map (·.toLower == "1")).getD false
  then sslLinkArgs else #[]

package «lean-tea» where
  -- Pre-compile module C output so `lean_exe` targets can link the
  -- SQLite FFI without a separate `lean -c` pass at link time.
  precompileModules := false
  -- OpenSSL for the TLS client — only when LEANTEA_TLS=1 (else empty).
  moreLinkArgs := tlsLinkArgs

/-- The page assets `LeanTea.Web` embeds with `include_str`; a change to
    one builds the library again (Lake does not see those reads). -/
input_file leantea_runtime_js where
  path := "LeanTea/assets/runtime.js"
  text := true

input_file leantea_styles_css where
  path := "LeanTea/assets/styles.css"
  text := true

input_file leantea_graphql_js where
  path := "LeanTea/assets/graphql.js"
  text := true

lean_lib LeanTea where
  roots := #[`LeanTea, `LeanTea.Tui]
  needs := #[leantea_runtime_js, leantea_styles_css, leantea_graphql_js]

/-- A small Fay-style Lean-subset → JavaScript compiler. Used by the
    LSpec tests under `examples/Tests/` that exec the emitted JS via
    `node`. Lives in its own library so apps that don't need it don't
    pay the build cost. -/
lean_lib LeanJs where
  roots := #[`LeanJs.Ast, `LeanJs.Parser, `LeanJs.Codegen,
             `LeanJs.Eval, `LeanJs.JsParser, `LeanJs.LeanEmit,
             `LeanJs.Check, `LeanJs.Includes, `LeanJs.TypeCheck, `LeanJs.Typed, `LeanJs.Embed]

lean_lib Examples where
  srcDir := "examples"
  roots := #[
    `Sheet.Formula, `Sheet.Chart, `Sheet.App, `Sheet.Store,
    `Diagram.Flowchart, `Diagram.Edit, `Diagram.Architecture, `Diagram.Layout, `Diagram.Store, `Diagram.Mcp, `Diagram.Guard, `Diagram.Icons,
    `Reversi.Game,
    `Breezehollow.Game,
    `Tools.GenSite, `Tools.StaticSite,
    `Tools.LeanJsCompile, `Tools.LeanJsInterp, `Tools.LeanJsRun,
    `Tests.PureSpec,
    `Tests.AuthSpec,
    `Tests.TuiSpec,
    `Tests.TypedRpcApi, `Tests.GraphQLClientApi,
    `AuthIdp.Serve,
    `StateMachine.Order
  ]
  /- Private examples (English Learning + game shells under
     `examples/_private/`) ship third-party content (arXiv quotes,
     various brand-licensed derivatives, NSFW
     character art). They're `.gitignore`d. To build them locally,
     append their roots here. -/

/-! ## SQLite FFI

`leantea_sqlite.c` is built as a single .o then bundled into a static
library that Lake links into every executable. We rely on the host
having `libsqlite3` available (added to `shell.nix` via `sqlite.dev`). -/

/-- SQLite amalgamation `c/sqlite3.c` is vendored in this repo so the
    Lean binary embeds sqlite directly and has no external -lsqlite3
    dependency. The amalgamation is ~9 MB but builds cleanly with cc. -/

target sqlite3_o pkg : FilePath := do
  let oFile := pkg.buildDir / "c" / "sqlite3.o"
  let srcJob ← inputTextFile <| pkg.dir / "c" / "sqlite3.c"
  let weakArgs := #["-I", (pkg.dir / "c").toString]
  let traceArgs := #["-fPIC", "-O1",
    "-DSQLITE_OMIT_LOAD_EXTENSION=1",
    "-DSQLITE_THREADSAFE=1",
    "-DSQLITE_DEFAULT_MEMSTATUS=0",
    -- On Linux, glibc's LFS macros transparently rename `fcntl` to
    -- `fcntl64` (etc.) in the emitted .o, but Lean's bundled libc
    -- doesn't ship those symbols. Disable LFS so glibc emits plain
    -- 32-bit-offset variants. Limits sqlite to 2GB DBs, which is
    -- fine for our app.
    "-D_FILE_OFFSET_BITS=32",
    "-U_LARGEFILE_SOURCE",
    "-U_LARGEFILE64_SOURCE",
    "-Wno-everything"]
  buildO oFile srcJob weakArgs traceArgs "cc"

target leantea_sqlite_o pkg : FilePath := do
  let oFile := pkg.buildDir / "c" / "leantea_sqlite.o"
  let srcJob ← inputTextFile <| pkg.dir / "c" / "leantea_sqlite.c"
  let weakArgs := #[
    "-I", (← getLeanIncludeDir).toString,
    "-I", (pkg.dir / "c").toString
  ]
  buildO oFile srcJob weakArgs #["-fPIC", "-O2"] "cc"

extern_lib libleantea_sqlite pkg := do
  let name := nameToStaticLib "leantea_sqlite"
  let wrapperO ← leantea_sqlite_o.fetch
  let sqliteO  ← sqlite3_o.fetch
  buildStaticLib (pkg.staticLibDir / name) #[wrapperO, sqliteO]

/-! ## MySQL FFI — conditional on `LEANTEA_MYSQL=1`

The wrapper always compiles so links don't fail; `-DLEANTEA_HAVE_MYSQL`
toggles between the real driver and stub-mode (every call returns
"not built in"). When enabled we shell out to `mysql_config` for the
include path + linker flags. -/

target leantea_mysql_o pkg : FilePath := do
  let oFile := pkg.buildDir / "c" / "leantea_mysql.o"
  let srcJob ← inputTextFile <| pkg.dir / "c" / "leantea_mysql.c"
  let enabled := (← IO.getEnv "LEANTEA_MYSQL").map (·.toLower == "1")
                  |>.getD false
  let mut weakArgs : Array String := #[
    "-I", (← getLeanIncludeDir).toString
  ]
  let mut traceArgs : Array String := #["-fPIC", "-O2"]
  if enabled then
    let cf ← IO.Process.output {
      cmd := "mysql_config", args := #["--cflags"] }
    if cf.exitCode == 0 then
      for tok in cf.stdout.trimAscii.toString.splitOn " " do
        if !tok.isEmpty then weakArgs := weakArgs.push tok
    traceArgs := traceArgs.push "-DLEANTEA_HAVE_MYSQL"
  buildO oFile srcJob weakArgs traceArgs "cc"

extern_lib libleantea_mysql pkg := do
  let name := nameToStaticLib "leantea_mysql"
  let wrapperO ← leantea_mysql_o.fetch
  buildStaticLib (pkg.staticLibDir / name) #[wrapperO]

/-! ## PostgreSQL FFI — conditional on `LEANTEA_POSTGRES=1`

Same opt-in shape as MySQL. The wrapper always compiles so links
don't fail; `-DLEANTEA_HAVE_POSTGRES` toggles between the real
driver and stub-mode. When enabled we shell out to `pg_config` for
include + link flags. -/

target leantea_postgres_o pkg : FilePath := do
  let oFile := pkg.buildDir / "c" / "leantea_postgres.o"
  let srcJob ← inputTextFile <| pkg.dir / "c" / "leantea_postgres.c"
  let enabled := (← IO.getEnv "LEANTEA_POSTGRES").map (·.toLower == "1")
                  |>.getD false
  let mut weakArgs : Array String := #[
    "-I", (← getLeanIncludeDir).toString
  ]
  let mut traceArgs : Array String := #["-fPIC", "-O2"]
  if enabled then
    let cf ← (IO.Process.output {
      cmd := "pg_config", args := #["--includedir"] }
        ).catchExceptions (fun _ => pure { exitCode := 1, stdout := "", stderr := "" })
    if cf.exitCode == 0 then
      let inc : String := cf.stdout.trimAscii.toString
      if !inc.isEmpty then
        weakArgs := weakArgs ++ #["-I", inc]
    traceArgs := traceArgs.push "-DLEANTEA_HAVE_POSTGRES"
  buildO oFile srcJob weakArgs traceArgs "cc"

extern_lib libleantea_postgres pkg := do
  let name := nameToStaticLib "leantea_postgres"
  let wrapperO ← leantea_postgres_o.fetch
  buildStaticLib (pkg.staticLibDir / name) #[wrapperO]

/-! ## Crypto FFI — conditional on `LEANTEA_CRYPTO=1`

OpenSSL libcrypto wrapper for SHA-256 / HMAC / PBKDF2 / RSA / ECDSA
verification. Same opt-in shape as MySQL: when enabled we look up
OpenSSL via `pkg-config --cflags openssl`; when disabled the wrapper
compiles to a stub that throws on first use, and the pure-Lean
fallbacks in `LeanTea.Crypto` keep the build green.

To use the real backend at link time, add `-lcrypto` (and `-lssl` if
needed) via `NIX_LDFLAGS` or the exe's `weakLinkArgs`. The C side
also references PEM parsing so a full libcrypto is required, not a
trimmed-down crypto-only subset. -/

target leantea_crypto_o pkg : FilePath := do
  let oFile := pkg.buildDir / "c" / "leantea_crypto.o"
  let srcJob ← inputTextFile <| pkg.dir / "c" / "leantea_crypto.c"
  let enabled := (← IO.getEnv "LEANTEA_CRYPTO").map (·.toLower == "1")
                  |>.getD false
  let mut weakArgs : Array String := #[
    "-I", (← getLeanIncludeDir).toString
  ]
  let mut traceArgs : Array String := #["-fPIC", "-O2"]
  if enabled then
    /- Find OpenSSL headers. Try pkg-config first (Linux distros +
       most Nix configs), then known Homebrew paths on macOS. -/
    let mut foundHeader := false
    let cf ← (IO.Process.output {
      cmd := "pkg-config", args := #["--cflags", "openssl"] }
        ).catchExceptions (fun _ => pure { exitCode := 1, stdout := "", stderr := "" })
    if cf.exitCode == 0 && !cf.stdout.trimAscii.toString.isEmpty then
      for tok in cf.stdout.trimAscii.toString.splitOn " " do
        if !tok.isEmpty then weakArgs := weakArgs.push tok
      foundHeader := true
    if !foundHeader then
      for guess in [
        "/opt/homebrew/opt/openssl@3/include",
        "/opt/homebrew/include",
        "/usr/local/opt/openssl@3/include",
        "/usr/local/include"] do
        if ← System.FilePath.pathExists (guess ++ "/openssl/evp.h") then
          weakArgs := weakArgs ++ #["-I", guess]
          foundHeader := true
          break
    traceArgs := traceArgs.push "-DLEANTEA_HAVE_CRYPTO"
  buildO oFile srcJob weakArgs traceArgs "cc"

extern_lib libleantea_crypto pkg := do
  let name := nameToStaticLib "leantea_crypto"
  let wrapperO ← leantea_crypto_o.fetch
  buildStaticLib (pkg.staticLibDir / name) #[wrapperO]

/-! ## Desktop (OS-level mouse + screenshot) FFI — `LEANTEA_DESKTOP=1`

Same opt-in shape as MySQL. macOS Quartz only today; flip the env
var, accept the macOS Accessibility / Screen-Recording permission
prompt the first time, and the `desktop_*` MCP tools start moving
the real mouse. Without the flag the wrapper compiles to a stub
that returns an IO error on first use, so the rest of the project
keeps building unchanged. -/

target leantea_desktop_o pkg : FilePath := do
  let oFile := pkg.buildDir / "c" / "leantea_desktop.o"
  let srcJob ← inputTextFile <| pkg.dir / "c" / "leantea_desktop.c"
  let enabled := (← IO.getEnv "LEANTEA_DESKTOP").map (·.toLower == "1")
                  |>.getD false
  let weakArgs : Array String := #[
    "-I", (← getLeanIncludeDir).toString
  ]
  let mut traceArgs : Array String := #["-fPIC", "-O2"]
  if enabled then
    traceArgs := traceArgs.push "-DLEANTEA_HAVE_DESKTOP"
  buildO oFile srcJob weakArgs traceArgs "cc"

/-! ## Fast-net (SO_REUSEPORT + blocking socket ops) FFI

Unlike the driver FFIs above this one has **no opt-in flag**: the
primitives are POSIX-standard (`socket`, `setsockopt`, `accept`,
`recv`, `send`) so the build stays portable everywhere Lean itself
builds. `LeanTea.Net.FastServer` wraps them into an N-worker
accept loop that bypasses libuv entirely — see the module doc for
the "why not `Std.Async.TCP`" trade. -/

target leantea_fastnet_o pkg : FilePath := do
  let oFile := pkg.buildDir / "c" / "leantea_fastnet.o"
  let srcJob ← inputTextFile <| pkg.dir / "c" / "leantea_fastnet.c"
  let weakArgs := #[
    "-I", (← getLeanIncludeDir).toString
  ]
  buildO oFile srcJob weakArgs #["-fPIC", "-O2"] "cc"

extern_lib libleantea_fastnet pkg := do
  let name := nameToStaticLib "leantea_fastnet"
  let wrapperO ← leantea_fastnet_o.fetch
  buildStaticLib (pkg.staticLibDir / name) #[wrapperO]

/-! ## POSIX stream sockets — `LeanTea.Net.Sock`

`Std.Async` has no Unix sockets, and its TCP sockets cannot interrupt a
send to a peer that stopped reading. `c/leantea_sock.c` has blocking
POSIX `socket`/`bind`/`accept`/`connect`/`recv`/`send`/`shutdown` for
`LeanTea.Net.Server.serveUnix`, `serveThreads` and the proxy. -/

target leantea_sock_o pkg : FilePath := do
  let oFile := pkg.buildDir / "c" / "leantea_sock.o"
  let srcJob ← inputTextFile <| pkg.dir / "c" / "leantea_sock.c"
  buildO oFile srcJob #["-I", (← getLeanIncludeDir).toString] #["-fPIC", "-O2"] "cc"

extern_lib libleantea_sock pkg := do
  let name := nameToStaticLib "leantea_sock"
  let wrapperO ← leantea_sock_o.fetch
  buildStaticLib (pkg.staticLibDir / name) #[wrapperO]

/-! ## Private files — `LeanTea.Os.PrivateFile`

`c/leantea_files.c` creates files with mode 0600 given to `open(2)`
(`O_NOFOLLOW`, refusing FIFOs, hard links and other users' files), so
there is no moment in which a token file is readable by others. POSIX
only, no flag. -/

target leantea_files_o pkg : FilePath := do
  let oFile := pkg.buildDir / "c" / "leantea_files.o"
  let srcJob ← inputTextFile <| pkg.dir / "c" / "leantea_files.c"
  buildO oFile srcJob #["-I", (← getLeanIncludeDir).toString] #["-fPIC", "-O2"] "cc"

extern_lib libleantea_files pkg := do
  let name := nameToStaticLib "leantea_files"
  let wrapperO ← leantea_files_o.fetch
  buildStaticLib (pkg.staticLibDir / name) #[wrapperO]

/-! ## TLS client (OpenSSL libssl) FFI — `LEANTEA_TLS=1`

HTTPS transport for `LeanTea.Net.TlsClient`. Opt-in like the crypto FFI:
enabled, it compiles the real OpenSSL client (which needs `-lssl -lcrypto`
at link time, added via the consuming exe's `weakLinkArgs`); disabled, it's
a stub that raises an IO error on first use, so the portable default build
stays green even where OpenSSL headers aren't installed. -/

target leantea_tls_o pkg : FilePath := do
  let oFile := pkg.buildDir / "c" / "leantea_tls.o"
  let srcJob ← inputTextFile <| pkg.dir / "c" / "leantea_tls.c"
  let enabled := (← IO.getEnv "LEANTEA_TLS").map (·.toLower == "1")
                  |>.getD false
  let mut weakArgs : Array String := #["-I", (← getLeanIncludeDir).toString]
  let mut traceArgs : Array String := #["-fPIC", "-O2"]
  if enabled then
    /- Find OpenSSL headers: pkg-config first, then known Homebrew paths. -/
    let mut foundHeader := false
    let cf ← (IO.Process.output {
      cmd := "pkg-config", args := #["--cflags", "openssl"] }
        ).catchExceptions (fun _ => pure { exitCode := 1, stdout := "", stderr := "" })
    if cf.exitCode == 0 && !cf.stdout.trimAscii.toString.isEmpty then
      for tok in cf.stdout.trimAscii.toString.splitOn " " do
        if !tok.isEmpty then weakArgs := weakArgs.push tok
      foundHeader := true
    if !foundHeader then
      for guess in [
        "/opt/homebrew/opt/openssl@3/include",
        "/opt/homebrew/include",
        "/usr/local/opt/openssl@3/include",
        "/usr/local/include"] do
        if ← System.FilePath.pathExists (guess ++ "/openssl/ssl.h") then
          weakArgs := weakArgs ++ #["-I", guess]
          foundHeader := true
          break
    traceArgs := traceArgs.push "-DLEANTEA_HAVE_TLS"
  buildO oFile srcJob weakArgs traceArgs "cc"

extern_lib libleantea_tls pkg := do
  let name := nameToStaticLib "leantea_tls"
  let wrapperO ← leantea_tls_o.fetch
  buildStaticLib (pkg.staticLibDir / name) #[wrapperO]

/-! ## Reactor (epoll/kqueue) FFI for `LeanTea.Net.ReactorServer`.

Adds the non-blocking reactor variant used for many-idle-connection
workloads. Same "no opt-in flag" story as the fast-net FFI above —
kqueue on macOS/BSD, epoll on Linux; both are stock POSIX. -/

target leantea_reactor_o pkg : FilePath := do
  let oFile := pkg.buildDir / "c" / "leantea_reactor.o"
  let srcJob ← inputTextFile <| pkg.dir / "c" / "leantea_reactor.c"
  let weakArgs := #[
    "-I", (← getLeanIncludeDir).toString
  ]
  buildO oFile srcJob weakArgs #["-fPIC", "-O2"] "cc"

extern_lib libleantea_reactor pkg := do
  let name := nameToStaticLib "leantea_reactor"
  let wrapperO ← leantea_reactor_o.fetch
  buildStaticLib (pkg.staticLibDir / name) #[wrapperO]

/-! ## Image FFI for `LeanTea.Vision.Image`.

PNG/JPEG decode + PNG encode via the vendored public-domain stb
headers (`c/stb_image.h`, `c/stb_image_write.h`), plus crop / resize.
Pure C, no system deps — always built. -/

target leantea_image_o pkg : FilePath := do
  let oFile := pkg.buildDir / "c" / "leantea_image.o"
  let srcJob ← inputTextFile <| pkg.dir / "c" / "leantea_image.c"
  let weakArgs := #[
    "-I", (← getLeanIncludeDir).toString,
    "-I", (pkg.dir / "c").toString
  ]
  buildO oFile srcJob weakArgs #["-fPIC", "-O2"] "cc"

extern_lib libleantea_image pkg := do
  let name := nameToStaticLib "leantea_image"
  let wrapperO ← leantea_image_o.fetch
  buildStaticLib (pkg.staticLibDir / name) #[wrapperO]

extern_lib libleantea_desktop pkg := do
  let name := nameToStaticLib "leantea_desktop"
  let wrapperO ← leantea_desktop_o.fetch
  let staticLib ← buildStaticLib (pkg.staticLibDir / name) #[wrapperO]
  /- On macOS with the real backend we need to pull in the system
     frameworks at link time. The `weakArgs` list above only affects
     the object compile; framework flags belong on the executable's
     link line. Lake exposes those via `lean_exe.weakLinkArgs`, so
     each `desktop_*` exe that depends on this lib must add the
     frameworks. -/
  return staticLib

@[default_target]
lean_exe counter where
  srcDir := "examples"
  root := `Counter.Main

lean_exe quiz where
  srcDir := "examples"
  root := `Quiz.Main

/-- Tetris — TUI demo with raw-mode stdin + concurrent tick
    gravity. ~400 LOC, all in `examples/Tetris/Main.lean`.
    Standard 10×20 board, 7 tetrominoes, line-clear scoring,
    level-based gravity speed.

    ```
    lake build tetris
    ./.lake/build/bin/tetris
    ```

    Unix only — uses `stty(1)` for the raw-mode handshake. If you
    Ctrl-C out and the terminal stays raw, `reset` restores it. -/
lean_exe tetris where
  srcDir := "examples"
  root := `Tetris.Main

lean_exe counter_web where
  srcDir := "examples"
  root := `CounterWeb.Main

/-! ## Subsystem smokes

The Persist-related smokes (sqlite / query / migrate / auth_proof /
safequery) are consolidated into `persist_spec` — see further below.
The construction-time security smokes (safehtml / safepath / safecmd /
safeheader / saferedirect) are consolidated into `security_spec`. -/

/-- Sheet in a real browser over CDP; needs `sheet_serve` and a
    headless Chrome (see the module doc). -/
lean_exe sheet_browser_spec where
  srcDir := "examples"
  root := `Sheet.BrowserSpec

/-- WebSpec end-to-end smoke against `counter_web`. Skipped in CI
    because it needs a live Chrome (`--remote-debugging-port=9222`)
    and a live LeanTEA app. See `examples/Smoke/WebSpec.lean` for
    the bootstrap. -/
lean_exe webspec_smoke where
  srcDir := "examples"
  root := `Smoke.WebSpec

/-- WebDAV server exposing a directory mountable by Finder /
    GNOME Files / Windows Explorer. Uses `LeanTea.Net.WebDav.handler`. -/
lean_exe webdav_serve where
  srcDir := "examples"
  root := `WebDav.Serve

/-- WebDAV round-trip smoke. Spawns webdav_serve as a subprocess
    against a tempdir, runs the 11-assertion LSpec via HttpClient,
    tears down. No external services — pure-Lean network test. -/
lean_exe webdav_smoke where
  srcDir := "examples"
  root := `Smoke.WebDav

lean_exe http_smoke where
  srcDir := "examples"
  root := `Smoke.Http

/-- S3-compatible object store in Lean (`LeanTea.Net.S3Server`):
    path-style buckets/objects, ListObjects, SigV4-verified. Replaces
    the MinIO sidecar in CI. -/
lean_exe s3_serve where
  srcDir := "examples"
  root := `S3Serve.Serve

/-- Spawns `s3_serve` and checks round-trips plus refusals (bad
    signature, tampered body, `..` keys, …). Self-contained. -/
lean_exe s3_serve_spec where
  srcDir := "examples"
  root := `Tests.S3ServeSpec

/-- S3 / object-storage round-trip. Opt-in: needs an S3-compatible
    endpoint at `S3_ENDPOINT` (or `http://127.0.0.1:9000` by default
    — MinIO). The CI workflow spins up MinIO as a service and runs
    this binary. -/
lean_exe s3_smoke where
  srcDir := "examples"
  root := `Smoke.S3

lean_exe http_client_smoke where
  srcDir := "examples"
  root := `Smoke.HttpClient

lean_exe backend_smoke where
  srcDir := "examples"
  root := `Smoke.Backend

lean_exe memcached_smoke where
  srcDir := "examples"
  root := `Smoke.Memcached

/-- Valkey / Redis round-trip. CI services block spins up
    `valkey/valkey:latest` at `127.0.0.1:6379` and runs this. -/
lean_exe valkey_smoke where
  srcDir := "examples"
  root := `Smoke.Valkey

lean_exe mysql_smoke where
  srcDir := "examples"
  root := `Smoke.Mysql

/-- PostgreSQL round-trip smoke. `weakLinkArgs` always tries to
    link `-lpq` with a few well-known search paths (Ubuntu libpq-dev,
    Homebrew libpq, Nix). On machines without libpq the **link**
    fails, but only when this exe is explicitly requested (it's not
    a default target — bare `lake build` doesn't build it).

    Stub mode: drop `LEANTEA_POSTGRES=1` from the env. The C wrapper
    compiles to a stub that returns `"PostgreSQL support not
    compiled in"` from every call. -/
lean_exe postgres_smoke where
  srcDir := "examples"
  root := `Smoke.Postgres
  weakLinkArgs := libpqLinkArgs

/-- HTTPS smoke over the OpenSSL TLS client. Build with `LEANTEA_TLS=1`
    (real backend); `weakLinkArgs` pulls in libssl/libcrypto so the link
    only happens when this exe is requested. Not a default target. -/
lean_exe https_smoke where
  srcDir := "examples"
  root := `Smoke.Https
  -- OpenSSL comes from the package `moreLinkArgs` (LEANTEA_TLS=1); nothing
  -- exe-specific needed.

/-! ## Executable documentation

Each chapter is a runnable binary so the prose in `docs/` can't
drift from working code. Adding a new chapter: drop a `Chxx_*.lean`
under `examples/Docs/`, add a `lean_exe doc_chxx` entry here, and
mirror the doc in `docs/xx-*.md`. -/

lean_exe doc_ch01 where
  srcDir := "examples"
  root := `Docs.Ch01_Hello

lean_exe doc_ch02 where
  srcDir := "examples"
  root := `Docs.Ch02_Persistence

lean_exe doc_ch03 where
  srcDir := "examples"
  root := `Docs.Ch03_JsDsl

lean_exe doc_ch04 where
  srcDir := "examples"
  root := `Docs.Ch04_TypedRpc

lean_exe doc_ch05 where
  srcDir := "examples"
  root := `Docs.Ch05_MonadicJs

lean_exe doc_ch09 where
  srcDir := "examples"
  root := `Docs.Ch09_Reversi

lean_exe leanjs_spec where
  srcDir := "examples"
  root := `Tests.LeanJsSpec

/-- End-to-end typed RPC: one `Endpoint α β` drives a typed server
    (codec dispatch) and a `.leanjs` client that is type-checked
    against the same request/response types via `LeanJs.TypeCheck`.
    Spawns `lean` for the client-side elaboration checks. -/
lean_exe typed_rpc_spec where
  srcDir := "examples"
  root := `Tests.TypedRpcSpec

/-- Pure unit tests for the `LeanTea.Tui` widget kit — layout
    primitives, combinators, elements, and the `Session` test
    harness that mirrors `App.run` without a real TTY. -/
lean_exe tui_spec where
  srcDir := "examples"
  root := `Tests.TuiSpec

/-- Mouse + resize demo for `LeanTea.Tui`: a draggable
    split, a clickable list, a scrolling log and buttons. -/
lean_exe tui_mouse where
  srcDir := "examples"
  root := `TuiMouse.Main

/-- Breezehollow — an anime-style open-world demo on three.js. The
    whole client is `examples/Breezehollow/World.leanjs`, compiled to
    an ES module at startup and served with a HUD page. -/
lean_exe breezehollow where
  srcDir := "examples"
  root := `Breezehollow.Serve

/-- Offline checks for Breezehollow: `World.leanjs` parses, passes the
    LeanJs checks, and the emitted module is valid JS (`node --check`). -/
lean_exe breezehollow_spec where
  srcDir := "examples"
  root := `Tests.BreezehollowSpec

/-- QA Studio — the page under test next to a chat with a local VLM,
    which works out a UI test by trial and error and records the steps
    that worked as a replayable `vision_qa` script. -/
lean_exe qa_studio where
  srcDir := "examples"
  root := `QaStudio.Serve

/-- Aggregated LSpec runner for the construction-time security
    primitives (SafeHtml + SafePath + SafeCmd + SafeHeader +
    SafeRedirect). One binary, one CI step, ~60 LSpec assertions. -/
lean_exe security_spec where
  srcDir := "examples"
  root := `Tests.SecuritySpec

/-- `deriving Schema`: golden GraphQL SDL and proto3 for derived types. -/
lean_exe schema_spec where
  srcDir := "examples"
  root := `Tests.SchemaSpec

/-- GraphQL: parse, validate and execute against derived schemas, and
    the `/graphql` HTTP handler. -/
lean_exe graphql_spec where
  srcDir := "examples"
  root := `Tests.GraphQLSpec

/-- GraphQL subscriptions over a WebSocket, against a server in the same
    process. -/
lean_exe graphql_ws_spec where
  srcDir := "examples"
  root := `Tests.GraphQLWsSpec

/-- The GraphQL client: operations declared once, called over HTTP and a
    WebSocket. -/
lean_exe graphql_client_spec where
  srcDir := "examples"
  root := `Tests.GraphQLClientSpec

/-- The GraphQL client for the browser, over CDP; needs a headless Chrome
    (see the module doc). -/
lean_exe graphql_browser_spec where
  srcDir := "examples"
  root := `Tests.GraphQLBrowserSpec

/-- `deriving Protobuf`: the proto3 binary format, against `protoc`'s bytes. -/
lean_exe protobuf_spec where
  srcDir := "examples"
  root := `Tests.ProtobufSpec

/-- Aggregated LSpec runner for the SQLite-backed integration tests
    (Store roundtrips + Persist.Query DSL + Migration runner +
    Auth.Proof dispatch + SafeQuery typed SQL). One binary, one CI
    step, ~32 LSpec assertions. Each group uses its own temp DB. -/
lean_exe persist_spec where
  srcDir := "examples"
  root := `Tests.PersistSpec

/-- Standalone OAuth 2.0 IdP server used by AuthSpec as a subprocess.
    Same-process `IO.asTask` deadlocks because the IdP and the SP
    share one libuv loop; running the IdP in its own process gets
    them their own schedulers. -/
lean_exe auth_idp_serve where
  srcDir := "examples"
  root := `AuthIdp.Serve

/-- Sign-in proxy (`LeanTea.Auth.Proxy`): OAuth 2.0 login in front of a
    local HTTP service, forwarding with `X-Forwarded-User`. HTTPS to the
    provider uses the OpenSSL client, so build it with TLS:
        LEANTEA_TLS=1 lake build -R auth_proxy
    That compiles `c/leantea_tls.c` for real and links libssl and libcrypto
    (`tlsLinkArgs`, package-wide). OpenSSL headers come from pkg-config or
    the usual Homebrew paths; in a Nix build put `openssl` in buildInputs,
    `pkg-config` in nativeBuildInputs and set LEANTEA_TLS=1. At run time
    OpenSSL's default trust store is used (on NixOS /etc/ssl/certs; elsewhere
    set SSL_CERT_FILE if it is not found). An app that imports
    `LeanTea.Auth.OAuth2` for its own gate builds the same way. -/
lean_exe auth_proxy where
  srcDir := "examples"
  root := `AuthProxy.Main

/-- gRPC services over gRPC-Web, and the `.proto` file of a service. -/
lean_exe grpc_spec where
  srcDir := "examples"
  root := `Tests.GrpcSpec

/-- WebSocket echo server used by `websocket_spec` (spawned as a subprocess). -/
lean_exe ws_echo_serve where
  srcDir := "examples"
  root := `Smoke.WsEcho

/-- RFC 6455: frame codec + handshake (pure) and a live `ws_echo_serve`
    driven by the `LeanTea.Net.WebSocket` client and hand-built frames.
    Needs `ws_echo_serve` built first. -/
lean_exe websocket_spec where
  srcDir := "examples"
  root := `Tests.WebSocketSpec

/-- One HTTP backend (`--backend server|concurrent|fast|reactor`) for
    `http_framing_spec` (spawned as a subprocess). -/
lean_exe http_framing_serve where
  srcDir := "examples"
  root := `Smoke.HttpFramingServe

/-- Request framing (smuggling attempts refused, pipelining and
    `Connection: close` kept) and request deadlines on all four server
    backends, driven with raw bytes. Needs `http_framing_serve` built
    first. -/
lean_exe http_framing_spec where
  srcDir := "examples"
  root := `Tests.HttpFramingSpec

/-- `LeanTea.Net.HttpClient`: responses read in pieces down to one byte,
    large header blocks, name resolution (`localhost` through the system
    resolver) and one round-trip to a server in the same process on
    127.0.0.1. Needs no network. -/
lean_exe http_client_spec where
  srcDir := "examples"
  root := `Tests.HttpClientSpec

/-- Auth integration tests. Spawns `auth_idp_serve` on
    `AUTH_TEST_PORT` (default 18765), polls until /authorize answers,
    runs the full SP-side round-trip (beginAuth → /authorize →
    exchangeCode → fetchUserInfo), plus SAML fixture parses, and
    teardown-kills the IdP child on exit. Needs `curl(1)` for the
    SP-side OAuth2 token exchange. -/
lean_exe auth_spec where
  srcDir := "examples"
  root := `Tests.AuthSpec

/-- Aggregated LSpec runner for the pure-Lean subsystems
    (Template engine + Crypto known-answer + JWT + SAML + native
    libcrypto FFI parity + Auth.Security helpers). One binary, one
    CI step, ~30 LSpec assertions.

    No `weakLinkArgs := ["-lcrypto"]` here — the default build runs
    the C wrapper in stub mode (no `LEANTEA_HAVE_CRYPTO`), so the
    binary doesn't reference any libcrypto symbols. Locally, build
    with `LEANTEA_CRYPTO=1 NIX_LDFLAGS="… -lcrypto"` to exercise
    the FFI parity assertions. -/
lean_exe pure_spec where
  srcDir := "examples"
  root := `Tests.PureSpec

/-- Mermaid flowcharts: reading and writing back, edits made on the
    picture, and layout (`Diagram`). -/
lean_exe diagram_spec where
  srcDir := "examples"
  root := `Tests.DiagramSpec

/-- The files `Diagram.Serve` embeds with `include_str`. Lake does not
    see those reads, so the editor needs them: a change to one of them
    builds the page again. -/
input_file diagram_js where
  path := "examples/Diagram/diagram.js"
  text := true

input_file diagram_css where
  path := "examples/Diagram/diagram.css"
  text := true

input_dir diagram_icons where
  path := "examples/Diagram/icons"
  filter := .extension "json"
  text := true

/-- The diagram editor: Mermaid text and picture edited together. -/
lean_exe diagram_serve where
  srcDir := "examples"
  root := `Diagram.Serve
  needs := #[diagram_js, diagram_css, diagram_icons]

/-- The diagram editor in a real browser over CDP; needs `diagram_serve`
    and a Chrome with remote debugging. -/
lean_exe diagram_browser_spec where
  srcDir := "examples"
  root := `Diagram.BrowserSpec

/-- Offline tests for `LeanTea.Vision` (parsing, frames, image FFI,
    ANSI rendering, script actions, answer-cache replay). No model. -/
lean_exe vision_spec where
  srcDir := "examples"
  root := `Tests.VisionSpec

/-- LeanJs CLI trio:
    * `leanjs_compile file.leanjs [-o out.js]` — pure compiler
      (parse + check + codegen). No execution.
    * `leanjs_interp  file.leanjs` — pure-Lean evaluator via
      `LeanJs.Eval`. No node, no FFI.
    * `leanjs_run     file.leanjs` — compile + execute via `node`.
      Full feature set including externs / async / await. -/
lean_exe leanjs_compile where
  srcDir := "examples"
  root := `Tools.LeanJsCompile

lean_exe leanjs_interp where
  srcDir := "examples"
  root := `Tools.LeanJsInterp

lean_exe leanjs_run where
  srcDir := "examples"
  root := `Tools.LeanJsRun

lean_exe jsonrpc_smoke where
  srcDir := "examples"
  root := `Smoke.JsonRpc

lean_exe jsonrpc_server_smoke where
  srcDir := "examples"
  root := `Smoke.JsonRpcServer

lean_exe jsonrpc_client_smoke where
  srcDir := "examples"
  root := `Smoke.JsonRpcClient

/-- Smoke test for the OpenAI-compatible streaming client. Expects a
    local LM Studio at http://127.0.0.1:11211/v1. Lists models, runs
    one non-streaming chat, then a streaming chat, printing each token
    as it arrives. Skip in CI — this requires a live model server. -/
lean_exe openai_smoke where
  srcDir := "examples"
  root := `Smoke.Openai

/-- Gemini API wire-up smoke. Skips quietly when `GEMINI_API_KEY` is
    unset (CI default). Otherwise runs one `ask` against
    `gemini-2.5-flash-lite` (cheapest) and one `reviewMany` over two
    repo files. Override the model via `GEMINI_SMOKE_MODEL`. -/
lean_exe gemini_smoke where
  srcDir := "examples"
  root := `Smoke.Gemini

/-- End-to-end demo: drive Chromium via Playwright, screenshot a page,
    feed it to a vision model. Requires the Node bridge under
    `tools/browser-bridge/` (`npm install` + `npx playwright install
    chromium` to set up), plus a live LM Studio with a vision model. -/
lean_exe browser_vision_smoke where
  srcDir := "examples"
  root := `Smoke.BrowserVision

/-- MCP server that exposes the Playwright-backed `LeanTea.Browser`
    tools at `POST /mcp`. Hook this into Claude / Cursor / any MCP
    client to give the model browser-driving abilities — `navigate`,
    `click`, `fill`, `screenshot`, `evaluate`, etc. -/
lean_exe browser_mcp_serve where
  srcDir := "examples"
  root := `BrowserMcp.Serve

/-- MCP server for HTML/CSS-based image composition. Speech bubbles,
    visual-novel caption bars, anything you can lay out in CSS becomes
    a one-call PNG. Reuses the Playwright bridge for rendering so
    fonts (incl. Google Fonts), kerning, and shadow effects match
    the in-game UI styling. -/
lean_exe image_mcp_serve where
  srcDir := "examples"
  root := `ImageMcp.Serve

/-- MCP server that drives a local ComfyUI install via its HTTP API.
    Tools: status, models, txt2img (one-shot), submit_workflow (raw
    graph), wait. The same `ui_*` shared map is mounted so prompts /
    seeds for verified-good game assets persist between runs. -/
lean_exe comfyui_mcp_serve where
  srcDir := "examples"
  root := `ComfyuiMcp.Serve

/-- MCP server controlling a real Chrome instance via the Chrome
    DevTools Protocol. Chrome must be launched with
    `--remote-debugging-port=9222 --user-data-dir=…` (a separate
    profile is required on modern Chrome). Tools: chrome_targets,
    chrome_navigate, chrome_evaluate, chrome_screenshot,
    chrome_click, chrome_fill. -/
lean_exe chrome_cdp_mcp_serve where
  srcDir := "examples"
  root := `ChromeCdpMcp.Serve

/-- MCP server driving `tmux(1)` for AI-orchestrated terminal multiplexing.
    Tools: list/new/kill sessions+windows+panes, send-keys, capture-pane,
    plus a `tmux_run` convenience for one-shot commands. Same stdio +
    HTTP shape as `desktop_mcp_serve`. Optional `--workspace DIR` /
    `TMUX_MCP_WORKSPACE` for diagnostic cwd hints. -/
lean_exe tmux_mcp_serve where
  srcDir := "examples"
  root := `TmuxMcp.Serve

/-- MCP server driving `zellij(1)` — the Zellij sibling of tmux_mcp_serve.
    Focus-relative pane orchestration for a target session: write / dump
    screen / new pane+tab / move focus / go-to-tab / run. -/
lean_exe zellij_mcp_serve where
  srcDir := "examples"
  root := `ZellijMcp.Serve

/-- MCP server giving code-editing agents the standard file-system +
    shell toolkit, every operation workspace-bound via
    `LeanTea.Net.SafePath`. Seven tools: `coder_read_file`,
    `coder_list_dir`, `coder_glob`, `coder_grep` (read-only — safe
    to allow globally) and `coder_write_file`, `coder_edit_file`,
    `coder_run` (mutating — best left to the policy `ask` gate).
    Pair with `llm_chat_web` + `LeanTea.Llm.Policy` for a
    Claude-Code-style approve-before-write flow. -/
lean_exe coder_mcp_serve where
  srcDir := "examples"
  root := `CoderMcp.Serve

/-- Visual control / telemetry for a `LeanTea.Agent.Conductor`. Boots
    the MCP orchestrator + a conductor loop in `IO.asTask`, exposes
    `live` / `playbooks` / `rewards` tabs with bandit stats + pause /
    resume / abort controls. Pair with `browser_mcp_serve` + a tiny
    JSON-based playbook collection to play a browser game. -/
lean_exe agent_dashboard_serve where
  srcDir := "examples"
  root := `AgentDashboard.Serve

/-- MCP server fronting the Google Gemini API. Five tools:
    `gemini_ask`, `gemini_chat`, `gemini_review_files` (long-context
    multi-file holistic review — exploits Pro's 2M-token window),
    `gemini_review_diff` (git-diff focused review), `gemini_list_models`.
    Default model `gemini-2.5-pro`, override per-call. The API key
    is read from `GEMINI_API_KEY` (see ai.google.dev for issuance).
    `--workspace DIR` scopes the file-reading tools through
    `LeanTea.Net.SafePath` so a buggy client can't read outside it. -/
lean_exe gemini_mcp_serve where
  srcDir := "examples"
  root := `GeminiMcp.Serve

/-! ## LLM chat demos — three UI shells over `LeanTea.Llm.McpOrchestrator`

All three share the same `--config FILE.json` shape and the same
orchestrator core. Use whichever fits your context:

  * `llm_chat_cli` — stdin/stdout REPL, ANSI colours, scripts cleanly.
  * `llm_chat_tui` — full-screen styled chat with ANSI repaint.
  * `llm_chat_web` — single-page browser UI; talk from any device. -/

lean_exe llm_chat_cli where
  srcDir := "examples"
  root := `LlmChatCli.Main

lean_exe llm_chat_tui where
  srcDir := "examples"
  root := `LlmChatTui.Main

lean_exe llm_chat_web where
  srcDir := "examples"
  root := `LlmChatWeb.Serve

/-- MCP server backed by OS-level mouse / screenshot (Quartz on
    macOS today). Same JSON-RPC shape as `browser_mcp_serve` but
    the tools move the real mouse and capture the whole display —
    works for canvas games, native apps, anything visible.

    ## Build modes

    **Stub** (default — what the standard `lake build` produces):
    compiles and runs, every `desktop_*` tool returns
    `"desktop support not compiled in"`. Useful for verifying the
    catalogue / wiring without touching system frameworks.

    **Real** (macOS Quartz): two steps.
    1. Tell the C wrapper to include the implementation:
       `LEANTEA_DESKTOP=1 lake build desktop_mcp_serve`
    2. Provide the linker with the macOS frameworks. On a stock
       `xcrun`-managed Mac that's just `-framework
       ApplicationServices -framework CoreGraphics -framework ImageIO
       -framework CoreServices`; on Nix you also need `-F
       $(xcrun --show-sdk-path)/System/Library/Frameworks`. Either
       hand-patch `weakLinkArgs` below or use a wrapper build script
       that sets `NIX_LDFLAGS` before `lake build`.

    The two-step dance is intentional — wiring framework paths into
    the lakefile would make `lake build` brittle on other platforms
    / shells. Keeping the real path opt-in keeps the rest of the
    project portable. -/
lean_exe desktop_mcp_serve where
  srcDir := "examples"
  root := `DesktopMcp.Serve

/-- Agent loop: user → LM Studio (Gemma 4) → MCP → browser. Spawns
    `browser_mcp_serve` as a child, exposes its tool catalogue to the
    LLM via OpenAI function-calling, dispatches tool_calls, loops.
    Use this to offload UI-testing tasks to a local model. -/
lean_exe browser_agent where
  srcDir := "examples"
  root := `BrowserAgent.Run

/-- Deterministic UI script runner: replays a JSON script of clicks +
    waits + asserts against `browser_mcp_serve`. Optional `--classify`
    sends each step's screenshot to a local LLM for screen-name
    verification. Pair with `browser_agent` (LLM-discovered → record
    once, replay many) for cheap regression tests. -/
lean_exe ui_script where
  srcDir := "examples"
  root := `UiScript.Run

/-! ## vision_bench — pick a local VLM that is accurate enough for
    pixel-precise GUI QA. `gen` renders labelled synthetic screens
    (headless Playwright), `run` scores models via LM Studio,
    `report` writes the comparison HTML. -/
lean_exe vision_bench_gen where
  srcDir := "examples"
  root := `VisionBench.Gen

lean_exe vision_bench_run where
  srcDir := "examples"
  root := `VisionBench.Run

lean_exe vision_bench_report where
  srcDir := "examples"
  root := `VisionBench.Report

/-- Vision QA runner: `ui_script`-format scripts plus VLM actions
    (`click_described`, `assert_visual`, `assert_text`, `assert_pixel`)
    against a browser, the macOS desktop, or a tmux pane. -/
lean_exe vision_qa where
  srcDir := "examples"
  root := `VisionQa.Run

/-- A vision QA test as a plain Lean program (Driver + Ground + LSpec)
    against `reversi_serve` — the code-first twin of
    `examples/VisionQa/scripts/reversi.json`. -/
lean_exe vision_qa_reversi where
  srcDir := "examples"
  root := `VisionQa.ReversiSpec

/-- MCP server exposing the local VLM as tools: `vision_locate`,
    `vision_ask`, `vision_read_text`, `vision_classify`, `vision_pixel`.
    Pair with browser/desktop MCP servers for screenshot + click. -/
lean_exe vision_qa_mcp_serve where
  srcDir := "examples"
  root := `VisionQaMcp.Serve

/-- HTML report generator: turns a ui_script manifest JSON into a
    portable single-file HTML page with the step tree, embedded
    evidence screenshots, and per-step verdict / timing. With no args
    it picks the newest manifest under `~/.cache/leantea-agent/runs/`. -/
lean_exe ui_report where
  srcDir := "examples"
  root := `UiReport.Run

/-! ## Sheet — functional spreadsheet (LeanJs formulas, TEA shell).

    Replaces the older Canvas example as the framework's worked
    full-stack app. Cell formulas are real `LeanJs` expressions
    evaluated by `LeanJs.Eval`. -/
/-- The files `Sheet.Serve` embeds with `include_str`. -/
input_file sheet_js where
  path := "examples/Sheet/sheet.js"
  text := true

input_file sheet_css where
  path := "examples/Sheet/sheet.css"
  text := true

lean_exe sheet_serve where
  srcDir := "examples"
  root := `Sheet.Serve
  needs := #[sheet_js, sheet_css]

lean_exe gpu_serve where
  srcDir := "examples"
  root := `Gpu.Serve

lean_exe reversi_serve where
  srcDir := "examples"
  root := `Reversi.Serve

/-- Minimal echo/health/json server used by the perf harness in
    bench/. Not shipped as an app — it exists to answer "how does
    LeanTea.Net.Server scale as we hand it more cores?". Vary
    `LEAN_NUM_THREADS` between runs; see bench/run.sh. -/
lean_exe bench_server where
  srcDir := "examples"
  root := `BenchServer.Main

/-- Reference bench: same three routes (/health, /json, /echo) but
    on top of Lean 4.31's stock `Std.Http.Server`. Used in
    `docs/BENCHMARKS.md` to show what a Std-only server does under
    the same wrk load. -/
lean_exe bench_std_http where
  srcDir := "examples"
  root := `BenchStdHttp.Main

/- Downstream projects previously bundled here now live in their own
   repos so lean-tea stays a library core + a compact examples set:

     * 楚漢恋歌 (Chu-Han Love Song) — a six-route narrative game
       ⟶  https://github.com/Verilean/lean-tea-chuhan

     * meta_orchestrator — Gemini/LMStudio PM watching Claude-Code
       zellij panes and nudging them on stall
       ⟶  https://github.com/Verilean/lean-tea-meta

   Both pull this repo in as a `require` from git, so the library
   changes here still ship immediately when they `lake update`. -/

/-! ## Construction-time security primitives

The five primitives below ship a single aggregated LSpec runner
(`security_spec` defined above) instead of one binary each:

  * SafeHtml     — `javascript:` / `on*` attribute reject
  * SafePath     — workspace-relative + `..` / NUL / sibling-prefix
  * SafeCmd      — `args : List String` + shell-name reject
  * SafeHeader   — Response.setHeader CRLF + defaultSecurityHeaders
  * SafeRedirect — origin allow-list + scheme reject

Source: `examples/Tests/SecuritySpec.lean`. The heavier integration
smokes (`auth_proof_smoke`, `safequery_smoke`) still have their own
binaries because they need a real SQLite. -/

/-! ## Private game targets

The following targets are intentionally absent from the public repo
because their content is third-party (various brand-licensed /
Armored Core derivatives, NSFW art) or carries quoted material from
arXiv that we keep out of the public mirror:

* `saber_serve`, `fight2d_serve`, `fight3d_serve`, `mech_serve`,
  `vn_chat_serve` — game shells under `examples/_private/`
* `english`, `english_serve` — English-learning trainer with arXiv
  quotes under `examples/_private/English/`

To enable locally, restore the dirs and append the matching `lean_exe`
entries to a local checkout — do **not** commit:

```
lean_exe english       where srcDir := "examples"; root := `English.Cli
lean_exe english_serve where srcDir := "examples"; root := `English.Serve
lean_exe saber_serve   where srcDir := "examples"; root := `Saber.Serve
lean_exe fight2d_serve where srcDir := "examples"; root := `Fight2d.Serve
lean_exe fight3d_serve where srcDir := "examples"; root := `Fight3d.Serve
lean_exe mech_serve    where srcDir := "examples"; root := `Mech.Serve
lean_exe vn_chat_serve where srcDir := "examples"; root := `VnChat.Serve
``` -/

/-- Site generator: walks docs/*.md, renders each to docs-site/*.html
    plus a single typed-CSS site.css. Used by `.github/workflows/pages.yml`
    to build GitHub Pages on every push to main. -/
lean_exe gen_site where
  srcDir := "examples"
  root := `Tools.GenSite

/-- Generic static site generator CLI over `LeanTea.Site`:
    `static_site new|build|serve <dir>`. -/
lean_exe static_site where
  srcDir := "examples"
  root := `Tools.StaticSite

/-- Builds a fixture site with `LeanTea.Site` and checks layouts,
    front matter, nav, listings, link rewriting, assets, sitemap. -/
lean_exe site_spec where
  srcDir := "examples"
  root := `Tests.SiteSpec
