module

public import Std.Data.HashMap

public section

/-! # LeanTea.Metrics.Prometheus — the text exposition format

Helpers to serve `GET /metrics` in Prometheus' text format (version
0.0.4) without a client library. Keep the counters as plain values (in
an `IO.Ref`, changed with a pure update), and render them at scrape
time:

```
def render (s : Stats) : IO String := do
  return String.join [
    counter "app_requests_total" "HTTP requests answered." s.requests,
    family "counter" "app_responses_total" "Responses by status code."
      [([("code", "200")], s.ok), ([("code", "404")], s.notFound)],
    histogram "app_request_duration_seconds" "Time to answer a request." s.latency,
    ← processMetrics ]
-- served with `content-type: Prometheus.contentType`
```

Times are kept as whole microseconds and histograms have fixed buckets,
so recording a sample is a few additions and the text never depends on
how a `Float` prints: `fmtMicros 1500 = "0.0015"`.

Label values are escaped; metric and label names are not checked, so
pass constants. Keep label values bounded (a route from a fixed list, a
status code): every distinct value is a new series. -/

namespace LeanTea.Metrics.Prometheus

/-- The `content-type` of the text exposition format. -/
def contentType : String := "text/plain; version=0.0.4; charset=utf-8"

/-- Microseconds as decimal seconds, exactly: `1500` → `"0.0015"`,
    `2000000` → `"2"`. -/
def fmtMicros (us : Nat) : String :=
  let s := us / 1000000
  let f := us % 1000000
  if f == 0 then toString s
  else
    let digits := (toString f).toList
    let padded := List.replicate (6 - digits.length) '0' ++ digits
    s!"{s}." ++ String.ofList (padded.reverse.dropWhile (· == '0')).reverse

/-! ## Histograms with fixed buckets -/

structure Hist where
  /-- Upper bounds in microseconds, ascending. -/
  bounds : Array Nat
  /-- Samples per bucket (not cumulative); one more than `bounds`: the
      last holds the samples above every bound. -/
  counts : Array Nat
  sumUs : Nat := 0
  count : Nat := 0
  deriving Repr, Inhabited

/-- An empty histogram with these upper bounds (microseconds, ascending). -/
def Hist.new (bounds : Array Nat) : Hist :=
  { bounds, counts := Array.replicate (bounds.size + 1) 0 }

/-- Record one sample of `us` microseconds. -/
def Hist.observe (h : Hist) (us : Nat) : Hist :=
  let i := (h.bounds.findIdx? (us ≤ ·)).getD h.bounds.size
  { h with counts := h.counts.modify i (· + 1), sumUs := h.sumUs + us, count := h.count + 1 }

/-- Bounds for request and command times: 0.1 ms to 1 s. -/
def latencyBuckets : Array Nat :=
  #[100, 250, 500, 1000, 2000, 4000, 8000, 16000, 32000, 64000, 128000, 256000, 512000, 1000000]

/-! ## Text rendering -/

/-- A label value: `\`, `"` and newlines escaped. -/
def escLabel (s : String) : String :=
  s.foldl (fun acc c => acc ++ match c with
    | '\\' => "\\\\" | '"' => "\\\"" | '\n' => "\\n" | c => c.toString) ""

/-- A `# HELP` text: `\` and newlines escaped. -/
def escHelp (s : String) : String :=
  s.foldl (fun acc c => acc ++ match c with
    | '\\' => "\\\\" | '\n' => "\\n" | c => c.toString) ""

abbrev Labels := List (String × String)

/-- `{k="v",…}`, or nothing for no labels. -/
def labels (ls : Labels) : String :=
  if ls.isEmpty then ""
  else "{" ++ ",".intercalate (ls.map fun (k, v) => k ++ "=\"" ++ escLabel v ++ "\"") ++ "}"

/-- The `# HELP` and `# TYPE` lines of a metric family. -/
def header (name help kind : String) : String :=
  s!"# HELP {name} {escHelp help}\n# TYPE {name} {kind}\n"

/-- A metric family of `kind` (`counter` or `gauge`), one line per sample. -/
def family (kind name help : String) (samples : List (Labels × Nat)) : String :=
  header name help kind ++ String.join (samples.map fun (ls, v) => s!"{name}{labels ls} {v}\n")

/-- A counter with one sample and no labels. -/
def counter (name help : String) (v : Nat) : String := family "counter" name help [([], v)]

/-- A gauge with one sample and no labels. -/
def gauge (name help : String) (v : Nat) : String := family "gauge" name help [([], v)]

/-- A counter of seconds, kept in microseconds. -/
def secondsCounter (name help : String) (us : Nat) : String :=
  header name help "counter" ++ s!"{name} {fmtMicros us}\n"

/-- A histogram: cumulative `_bucket` lines (`le` in seconds, then
    `+Inf`), `_sum` in seconds and `_count`, each with `ls`. -/
def histogram (name help : String) (h : Hist) (ls : Labels := []) : String := Id.run do
  let mut out := header name help "histogram"
  let mut run := 0
  for i in [0:h.bounds.size] do
    run := run + h.counts.getD i 0
    out := out ++ s!"{name}_bucket{labels (ls ++ [("le", fmtMicros (h.bounds.getD i 0))])} {run}\n"
  out := out ++ s!"{name}_bucket{labels (ls ++ [("le", "+Inf")])} {h.count}\n"
  out := out ++ s!"{name}_sum{labels ls} {fmtMicros h.sumUs}\n{name}_count{labels ls} {h.count}\n"
  return out

/-- Entries of a counter map in a stable order, for `family`. -/
def sorted (m : Std.HashMap String Nat) : List (String × Nat) :=
  (m.toArray.qsort fun a b => a.1 < b.1).toList

/-! ## The process (Linux `/proc`; 0 elsewhere) -/

/-- `VmRSS:  1234 kB` in `/proc/<pid>/status`, in bytes (0 when missing). -/
def parseVmRss (status : String) : Nat := Id.run do
  for line in status.splitOn "\n" do
    if line.startsWith "VmRSS:" then
      let rest := String.ofList (line.toList.drop 6)
      let ws := (rest.splitOn " ").filter (!·.isEmpty) |>.map (·.trimAscii.toString)
      let ws := ws.filter (!·.isEmpty)
      return (ws.headD "0").toNat?.getD 0 * 1024
  return 0

/-- This process's resident memory in bytes (0 when it cannot be read). -/
def rssBytes : IO Nat := do
  try pure (parseVmRss (← IO.FS.readFile "/proc/self/status")) catch _ => pure 0

/-- `utime + stime` from `/proc/<pid>/stat`, in microseconds (0 when it
    cannot be read). The fields count clock ticks of `USER_HZ`, which
    Linux fixes at 100 for user space. The name in parentheses may hold
    spaces, so the fields are counted after its last `)`. -/
def parseCpuMicros (stat : String) : Nat :=
  match stat.splitOn ")" |>.getLast? with
  | none => 0
  | some rest =>
    let ws := (rest.splitOn " ").filter (!·.isEmpty)
    -- after `)`: state (field 3) … utime (14), stime (15)
    ((ws.getD 11 "0").toNat?.getD 0 + (ws.getD 12 "0").toNat?.getD 0) * 10000

/-- This process's CPU time (user + system) so far, in microseconds. -/
def cpuMicros : IO Nat := do
  try pure (parseCpuMicros (← IO.FS.readFile "/proc/self/stat")) catch _ => pure 0

/-- `process_resident_memory_bytes` and `process_cpu_seconds_total`, the
    names the official client libraries use. -/
def processMetrics : IO String := do
  return gauge "process_resident_memory_bytes" "Resident memory size in bytes." (← rssBytes) ++
    secondsCounter "process_cpu_seconds_total" "Total user and system CPU time spent in seconds." (← cpuMicros)

end LeanTea.Metrics.Prometheus
