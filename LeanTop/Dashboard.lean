import LeanTop.Linux
import LeanTop.Browser
import LeanTop.Screen

namespace LeanTop.Dashboard
open Screen

structure Snapshot where
  host : Linux.Host
  current : Sample
  reading : Reading
  history : List Point
  clock : String

private def decimal (tenths : Nat) : String := s!"{tenths / 10}.{tenths % 10}"

private def percent (usage : Option Nat) : String :=
  (usage.map (fun n => decimal n ++ "%")).getD "—"

private def bytes (n : Nat) : String := Id.run do
  for (scale, unit) in [(1024 ^ 4, "TiB"), (1024 ^ 3, "GiB"), (1024 ^ 2, "MiB"), (1024, "KiB")] do
    if n ≥ scale then return decimal ((n * 10 + scale / 2) / scale) ++ " " ++ unit
  return s!"{n} B"

private def rate (value : Option Nat) : String :=
  (value.map (fun n => bytes n ++ "/s")).getD "—"

private def uptime (seconds : Nat) : String :=
  let days := seconds / 86400
  let hours := seconds / 3600 % 24
  let minutes := seconds / 60 % 60
  (if days > 0 then s!"{days}d " else "") ++ s!"{hours}h {minutes}m"

def interval (ms : Nat) : String :=
  if ms % 100 == 0 then decimal (ms / 100) ++ "s" else s!"{ms}ms"

private def gauge (ink : Ink) (n : Nat) (share : Option Nat) : Line :=
  let used := (min 1000 (share.getD 0) * n + 999) / 1000
  [⟨ink, fill used '▰'⟩, ⟨.edge, fill (n - used) '─'⟩]

private def block (level : Nat) : Char :=
  #[' ', '▁', '▂', '▃', '▄', '▅', '▆', '▇', '█'][min level 8]!

/-- Each observed sample occupies one cell. Leading space is time before the monitor started. -/
private def spark (ink : Ink) (n : Nat) (values : List (Option Nat)) (scale : Nat) : Line :=
  let points := (values.take n).reverse
  let glyphs := points.map fun value =>
    match value with
    | none => '·'
    | some 0 => '▁'
    | some v => block (max 1 ((v * 8 + scale - 1) / max 1 scale))
  let grid := (List.range (n - points.length)).map fun i => if i % 4 == 0 then '·' else ' '
  [⟨.edge, String.ofList grid⟩, ⟨ink, String.ofList glyphs⟩]

private def loadText (load : LoadAverage) : String :=
  let showLoad (v : Nat) := s!"{v / 100}.{v / 10 % 10}{v % 10}"
  "  ".intercalate ([load.one, load.five, load.fifteen].map showLoad)

private def cpuPanel (s : Snapshot) (n height : Nat) : Frame := Id.run do
  let w := n - 4
  let cores := s.reading.cores.map Prod.snd
  let intro := spread [⟨.mint, percent s.reading.cpu⟩, ⟨.muted, " busy"⟩]
    [⟨.body, s!"{cores.length} logical CPUs"⟩] w
  -- Each column represents a contiguous group of CPUs, showing its busiest member.
  let source := cores.toArray
  let chartHeight := if height ≥ 6 then height - 4 else height - 3
  let peak := (cores.filterMap id).max?
  let scale := max 100 (((peak.getD 0 + 99) / 100) * 100)
  let column (x : Nat) :=
    let first := x * cores.length / w
    let stop := max (first + 1) ((x + 1) * cores.length / w)
    (source.extract first stop |>.toList.filterMap id).max?
  let columns := (List.range w).map column
  let chart := (List.range chartHeight).reverse.map fun y =>
    let cells := columns.map fun value =>
      match value with
      | none => '·'
      | some v =>
        let level := (v * chartHeight * 8 + scale - 1) / scale
        if level ≤ y * 8 then (if y == 0 then '▁' else ' ') else block (level - y * 8)
    [⟨.mint, String.ofList cells⟩]
  let summary := spread [⟨.muted, s!"Cores · 0–{scale / 10}%"⟩] [⟨.muted, "peak "⟩, ⟨.mint, percent peak⟩] w
  let history := [⟨.muted, "History  "⟩] ++ spark .mint (w - 9) (s.history.map (·.cpu)) 1000
  let load : Line := [⟨.muted, "Load avg "⟩, ⟨.body, loadText s.current.load⟩]
  return panel n .mint "CPU" "" ([intro] ++ chart ++ [summary, history] ++ (if height ≥ 6 then [load] else []))

private def memoryPanel (s : Snapshot) (n height : Nat) : Frame := Id.run do
  let w := n - 4
  let m := s.current.memory
  let pair (label value : String) := spread [⟨.muted, label⟩] [⟨.body, value⟩] w
  let total := " / " ++ bytes m.ram.total
  let headline := spread [⟨.violet, bytes m.ram.used⟩, ⟨.muted, total⟩] [⟨.violet, percent m.ram.share⟩] w
  let swap := if m.swap.total = 0 then "off" else bytes m.swap.used ++ " / " ++ bytes m.swap.total
  let rows := [headline, gauge .violet w m.ram.share, pair "Available" (bytes (m.ram.total - m.ram.used))]
  let rows := if height ≥ 5 then rows ++ [pair "Page cache" (bytes m.cached)] else rows
  let rows := rows ++ [pair "Swap" swap]
  return panel n .violet "MEMORY" "" (rows ++ (if height ≥ 6 then [gauge .violet w m.swap.share] else []))

private def networkPanel (s : Snapshot) (n height : Nat) : Frame := Id.run do
  let w := n - 4
  let rateRow (label : String) (f : Traffic → Nat) (ink : Ink) :=
    let values := s.history.map fun point => point.network.map f
    let amount := rate (s.reading.network.map f)
    let lhs : Line := [⟨ink, label⟩, ⟨.title, alignRight amount 14⟩, ⟨.body, "  "⟩]
    let graphWidth := w - lhs.cells
    let scale := ((values.take graphWidth).filterMap id).foldl max 1
    lhs ++ spark ink graphWidth values scale
  let rates := [rateRow "↓ RX" Traffic.input .blue, rateRow "↑ TX" Traffic.output .mint]
  let total := s.current.network.map fun devices =>
    devices.fold (init := Traffic.mk 0 0) fun sum _ v => ⟨sum.input + v.input, sum.output + v.output⟩
  let totals : Line := [
    ⟨.muted, "Total  "⟩, ⟨.body, (total.map (bytes ·.input)).getD "—"⟩,
    ⟨.muted, " in  /  "⟩, ⟨.body, (total.map (bytes ·.output)).getD "—"⟩, ⟨.muted, " out"⟩
  ]
  let note := (s.current.network.map (fun d => s!"{d.size} links")).getD "unavailable"
  let links := s.current.network.map fun devices => ", ".intercalate (devices.keys.mergeSort)
  let interfaces : Line := [⟨.muted, "Links  "⟩, ⟨.body, printable (links.getD "unavailable")⟩]
  return panel n .blue "NETWORK" note (rates ++ (if height ≥ 3 then [totals] else []) ++
    (if height ≥ 4 then [interfaces] else []))

private def storagePanel (s : Snapshot) (n height : Nat) : Frame := Id.run do
  let w := n - 4
  let capacity := s.current.root
  let share := capacity.bind Capacity.share
  let occupied := capacity.map (fun disk => bytes disk.used ++ " / " ++ bytes disk.total)
  let usage := spread [⟨.title, occupied.getD "Unavailable"⟩] [⟨.gold, percent share⟩] w
  let transfer (label : String) (value : Option Nat) : Line := [⟨.muted, label⟩, ⟨.gold, rate value⟩]
  let read := s.reading.disk.map Traffic.input
  let write := s.reading.disk.map Traffic.output
  let activity := spread (transfer "R " read) (transfer "W " write) w
  let history := s.history.map fun p => p.disk.map (fun v => v.input + v.output)
  let graphWidth := w - 8
  let scale := ((history.take graphWidth).filterMap id).foldl max 1
  let trace := [⟨.muted, "I/O     "⟩] ++ spark .gold graphWidth history scale
  return panel n .gold "STORAGE" "/" ([usage] ++ (if height ≥ 3 then [gauge .gold w share] else []) ++
    [activity] ++ (if height ≥ 4 then [trace] else []))

private def processState : Char → String
  | 'R' => "running"
  | 'S' => "sleep"
  | 'D' => "waiting"
  | 'I' => "idle"
  | 'T' | 't' => "stopped"
  | 'Z' => "zombie"
  | 'X' | 'x' => "dead"
  | c => printable (String.singleton c)

private def table
  (b : Browser) (rows : List ProcessRow) (total hidden n count : Nat) (interactive : Bool) : Frame
:= Id.run do
  let w := n - 4
  let extra := w ≥ 69
  let bars := if w ≥ 80 then 10 else 0
  let selected := b.index rows
  let start := selected / max 1 count * count
  let nameWidth := w - (2 + 8 + 8 + 10 + 2 + bars + (if extra then 17 else 0))
  let fields (mark pid name state threads cpu rss : String) (meter : Line) (ink : Ink) :=
    [Span.mk ink mark, ⟨ink, alignRight pid 7 ++ " "⟩] ++
    Line.fit [⟨ink, name⟩] nameWidth ink ++
    (if extra then Line.fit [⟨ink, "  " ++ state⟩] 11 ink ++ [⟨ink, alignRight threads 5 ++ " "⟩] else []) ++
    [⟨ink, alignRight cpu 8 ++ " "⟩] ++ meter ++ [⟨ink, alignRight rss 10 ++ " "⟩]
  let head := fields "  " "PID" "PROCESS" "STATE" "THR" "CPU %" "RSS" [⟨.column, fill bars⟩] .column
  let lines := ((rows.drop start).take count).zipIdx.map fun (p, offset) =>
    let focus := interactive && start + offset == selected
    let ink := if focus then Ink.focus else Ink.body
    let meter := if bars == 0 then [] else gauge .mint (bars - 1) p.cpu ++ [⟨ink, " "⟩]
    let row := fields (if focus then "▸ " else "  ") (toString p.id.pid) (printable p.name) (processState p.state)
      (toString p.threads) (percent p.cpu) (bytes p.resident) meter ink
    if focus then row.map (fun span => { span with ink := .focus }) else row
  let lines := if rows.isEmpty && count > 0 then [[⟨.muted, "No matching processes"⟩]] else lines
  let suffix := if b.query.isEmpty then toString total else s!"{rows.length}/{total}"
  let missing := if hidden > 0 then s!" · {hidden} unreadable" else ""
  let order := if b.descending then "↓" else "↑"
  let note := s!"{suffix}{missing} · {b.sort.label} {order}"
  let padding := if interactive then List.replicate (count - lines.length) [] else []
  return panel n .title "PROCESSES" note ([head] ++ lines ++ padding)

private def shortcuts : List (String × String) := [
  ("↑ ↓ or j k", "Select    Enter  Inspect"), ("PgUp / PgDn", "Page    g/G  First / last"),
  ("/", "Filter   Esc  Cancel/clear"), ("s / r", "Cycle sort / reverse order"),
  ("p", "Toggle full process list"), ("Space", "Pause / resume sampling"),
  ("+ / -", "Faster / slower sampling"), ("? / q", "Keyboard help / quit")
]

private def detail (s : Snapshot) (id : ProcessId) (n : Nat) : Frame := Id.run do
  let some p := s.reading.processes.find? (fun p => p.id == id)
    | return panel n .mint "PROCESS DETAIL" (toString id.pid) [[⟨.muted, "Process exited or became unreadable."⟩]]
  let values := [
    ("Name", printable p.name), ("State", processState p.state), ("Parent PID", toString p.parent),
    ("Threads", toString p.threads), ("CPU", percent p.cpu), ("Resident memory", bytes p.resident),
    ("Virtual memory", bytes p.virtualBytes), ("CPU time", s!"{p.cpuTicks / s.host.units.ticksPerSecond}s")
  ]
  return panel n .mint "PROCESS DETAIL" (s!"PID {id.pid}") (values.map fun (k, v) =>
    (Line.fit [⟨.muted, k⟩] 18) ++ [⟨.title, v⟩])

private def compact (s : Snapshot) (n : Nat) : Frame :=
  let row (k v : String) (ink : Ink) : Line := [⟨ink, k⟩, ⟨.body, v⟩]
  let net := rate (s.reading.network.map Traffic.input) ++ " ↓"
  [
    spread (row "CPU  " (percent s.reading.cpu) .mint) (row "RAM  " (bytes s.current.memory.ram.used) .violet) n,
    spread (row "NET  " net .blue) (row "DISK  " (percent (s.current.root.bind Capacity.share)) .gold) n
  ]

private def resourcePanels (s : Snapshot) (size : Terminal.Size) (n : Nat) : Frame :=
  if size.columns < 76 || size.rows < 21 then compact s n else Id.run do
    let left := (n - 1) * 53 / 100
    let right := n - left - 1
    let tall := size.rows ≥ 31
    let upper := if tall then 6 else 4
    let lower := if tall then 4 else if size.rows ≥ 24 then 3 else 2
    return beside (cpuPanel s left upper) (memoryPanel s right upper) ++
      beside (networkPanel s left lower) (storagePanel s right lower)

structure View where
  frame : Frame
  pageSize : Nat

def render
  (s : Snapshot) (b : Browser) (rows : List ProcessRow) (size : Terminal.Size) (interactive : Bool) : View
:= Id.run do
  let n := size.columns - 2
  if size.columns < 46 || size.rows < 12 then
    return ⟨([[⟨.mint, "LeanTop"⟩], [⟨.body, "Resize to 46 × 12 or larger."⟩],
      [⟨.muted, "Ctrl-C  quit"⟩]] : Frame).take size.rows |>.map (·.clip size.columns), 1⟩
  let status := if !interactive then "SNAPSHOT" else if b.paused then "Ⅱ PAUSED" else "● LIVE"
  let mark : Line := [⟨.brand, " ▟▛  LEANTOP "⟩, ⟨.muted, "  /  "⟩, ⟨.title, printable s.host.name⟩]
  let signal : Line := [⟨if b.paused then .gold else .mint, status⟩, ⟨.muted, "   " ++ s.clock⟩]
  let header := spread mark signal n
  let model : Line := [⟨.muted, printable (s.host.processor.getD "Linux")⟩]
  let machine := spread model [⟨.muted, "up " ++ uptime s.current.uptime⟩] n
  let chrome := if size.rows ≥ 24 then [header, machine] else [header]
  let resources := if b.expanded then [] else resourcePanels s size n
  let page := size.rows - chrome.length - resources.length - 3 - (if interactive then 1 else 0)
  let navigation := match b.mode with
    | .find _ =>
      let keys : Line := [⟨.muted, "  ↵ apply · Esc cancel"⟩]
      let query := fieldTail (printable b.query) (n - keys.cells - 4)
      spread [⟨.blue, " / "⟩, ⟨.title, query ++ "▏"⟩] keys n
    | .help | .inspect _ => [⟨.mint, " Esc "⟩, ⟨.body, "back"⟩, ⟨.muted, "    q quit"⟩]
    | .browse =>
      let hints : Line := if b.query.isEmpty then
        [⟨.mint, " / "⟩, ⟨.body, "filter"⟩, ⟨.mint, "   s "⟩, ⟨.body, "sort"⟩, ⟨.mint, "   ↵ "⟩, ⟨.body, "inspect"⟩]
        else [⟨.blue, " / " ++ printable b.query⟩, ⟨.muted, "  Esc clear"⟩]
      spread hints [⟨.muted, interval b.intervalMs⟩, ⟨.mint, "   ? "⟩, ⟨.body, "help"⟩,
        ⟨.mint, "   q "⟩, ⟨.body, "quit"⟩] n
  let content := match b.mode with
    | .help =>
      panel n .mint "KEYBOARD" "" (shortcuts.map fun (k, v) => Line.fit [⟨.mint, k⟩] 12 ++ [Span.mk .body v])
    | .inspect id => detail s id n
    | _ => resources ++ table b rows s.current.processes.size s.current.unreadable n page interactive
  let available := size.rows - chrome.length - (if interactive then 1 else 0)
  let footer := if interactive then List.replicate (available - content.length) [] ++ [navigation] else []
  let body := chrome ++ content.take available ++ footer
  return ⟨body.map (fun row => [⟨.body, " "⟩] ++ row.fit n ++ [⟨.body, " "⟩]), max 1 page⟩

end LeanTop.Dashboard
