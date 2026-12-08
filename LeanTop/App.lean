import LeanTop.Dashboard
import Std.Time

namespace LeanTop.App
open Dashboard

inductive ColorMode where
  | auto | enabled | disabled

structure Options where
  once : Bool := false
  color : ColorMode := .auto
  browser : Browser := {}

private def collect (host : Linux.Host) (previous : Option Snapshot) : IO Snapshot := do
  let current ← Linux.sample host.units
  let reading := measure (previous.map (·.current)) current host.units.ticksPerSecond
  let timestamp ← Std.Time.Timestamp.now
  let zone ← Std.Time.Database.defaultGetLocalZoneRules.toBaseIO
  let time := Std.Time.DateTime.ofTimestamp timestamp (zone.toOption.getD .UTC)
  let clock := time.toPlainTime.toTime24Hour ++ (if zone.isOk then "" else " UTC")
  return ⟨host, current, reading, reading.remember ((previous.map (·.history)).getD []), clock⟩

private def dimensions : IO Terminal.Size := do
  let size ← Terminal.size
  return ⟨if size.columns = 0 then 80 else size.columns, if size.rows = 0 then 24 else size.rows⟩

private def draw (frame : Screen.Frame) (color clear : Bool) : IO Unit := do
  let out ← IO.getStdout
  let reset := if clear then "\x1b[0m\x1b[2J" else ""
  out.putStr (reset ++ "\x1b[H" ++ "\r\n".intercalate (frame.map (·.encode color)) ++ "\x1b[0m")
  out.flush

private structure Session where
  snapshot : Snapshot
  browser : Browser

/-- A suspended session returns to the outer scope with the display and terminal modes restored. -/
private def monitor (session : Session) (color : Bool) : IO (Option Session) := do
  let mut snapshot := session.snapshot
  let mut browser := session.browser
  let mut size ← dimensions
  let mut rows := browser.rows snapshot.reading.processes
  let mut pendingByte := none
  let mut pageSize := 1
  let mut deadline := snapshot.current.timeMs + browser.intervalMs
  let mut redraw := true
  let mut clear := true
  repeat
    if redraw then
      let view := render snapshot browser rows size true
      pageSize := view.pageSize
      draw view.frame color clear
      redraw := false
      clear := false
    let now ← IO.monoMsNow
    let timeout := if browser.paused then 150 else min 150 (deadline - now)
    let (key, nextByte) ← (Terminal.readKey timeout).run pendingByte
    pendingByte := nextByte
    if key == .suspend then return some ⟨snapshot, browser⟩
    if key != .timeout then
      let some next := browser.input key rows pageSize | return none
      redraw := next != browser
      if browser.paused && !next.paused then
        snapshot ← collect snapshot.host none
        rows := next.rows snapshot.reading.processes
        deadline := snapshot.current.timeMs + next.intervalMs
      else if next.intervalMs != browser.intervalMs then deadline := now + next.intervalMs
      if next.query != browser.query || next.sort != browser.sort || next.reversed != browser.reversed then
        rows := next.rows snapshot.reading.processes
      browser := next
    if !browser.paused && (← IO.monoMsNow) ≥ deadline then
      snapshot ← collect snapshot.host (some snapshot)
      rows := browser.rows snapshot.reading.processes
      deadline := snapshot.current.timeMs + browser.intervalMs
      redraw := true
    let nextSize ← dimensions
    if nextSize != size then
      size := nextSize
      clear := true
      redraw := true
  return none

def run (options : Options) : IO Unit := do
  let terminal ← (← IO.getStdout).isTty
  let interactive := !options.once && terminal && (← (← IO.getStdin).isTty) && (← IO.getEnv "TERM") != some "dumb"
  let host ← Linux.host
  let initial ← collect host none
  IO.sleep (if interactive then 180 else options.browser.intervalMs.toUInt32)
  let snapshot ← collect host (some initial)
  if !interactive then
    let size ← if terminal then dimensions else pure ⟨106, 30⟩
    let size : Terminal.Size := ⟨max 46 size.columns, max 12 size.rows⟩
    let rows := options.browser.rows snapshot.reading.processes
    let view := render snapshot options.browser rows size false
    IO.println view.frame.plain
    return
  let color ← match options.color with
    | .auto => pure ((← IO.getEnv "NO_COLOR").getD "").isEmpty
    | .enabled => pure true
    | .disabled => pure false
  let mut session := Session.mk snapshot options.browser
  repeat
    let some saved ← Terminal.withScreen (monitor session color) | return
    Terminal.suspend
    let snapshot ← if saved.browser.paused then pure saved.snapshot else collect saved.snapshot.host none
    session := { saved with snapshot }

end LeanTop.App
