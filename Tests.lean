import LeanTop.Dashboard

open LeanTop

private def expect (condition : Bool) (message : String) : IO Unit :=
  unless condition do throw (IO.userError message)

private def parseFixtures : IO Process := do
  let stat := "42 (a ) (b\n c)) R 7 2 3 4 5 6 7 8 9 10 17 3 13 14 15 16 2 18 123 999 5\n"
  let some p := Linux.processStat stat 4096 | throw (IO.userError "stat should parse")
  expect (p.name == "a ) (b\n c)" && p.id == ⟨42, 123⟩ && p.parent == 7) "comm or PID boundaries"
  expect (p.threads == 2 && p.cpuTicks == 20 && p.resident == 20480 && p.virtualBytes == 999) "stat fields"
  expect ((Linux.processStat "42 (broken) R" 4096).isNone) "short process stat"
  let some (cpu, cores) := Linux.processorStats "cpu  11 2 3 40 5 6 7 8 9 1\ncpu7 1 0 2 3\nintr 10"
    | throw (IO.userError "CPU stat should parse")
  expect (cpu.busy == 37 && cpu.idle == 45 && cores.map Prod.fst == [7]) "guest time, wait time or core ID"
  let mem := "MemTotal: 100 kB\nMemAvailable: 30 kB\nCached: 18 kB\nSwapTotal: 0 kB\nSwapFree: 0 kB\n"
  let some memory := Linux.memoryStats mem | throw (IO.userError "meminfo should parse")
  expect (memory.ram == ⟨71680, 102400⟩ && memory.swap.share == none && memory.cached == 18432) "RAM accounting"
  let link (name : String) := s!" {name}: 101 2 3 4 5 6 7 8 91 10 11 12 13 14 15 16"
  let some network := Linux.networkStats ("a\nb\n" ++ link "lo" ++ "\n" ++ link "eth0")
    | throw (IO.userError "net/dev should parse")
  expect (network.size == 1 && network["eth0"]? == some ⟨101, 91⟩) "loopback and traffic field selection"
  return p

private def fixture (p : Process) : Sample := {
  timeMs := 1000, uptime := 3607, load := ⟨103, 22, 40⟩
  cpu := ⟨100, 500⟩, cores := [(7, ⟨30, 60⟩)]
  memory := ⟨⟨300, 1000⟩, ⟨0, 0⟩, 5⟩
  network := none, disks := none, root := none, processes := #[p], unreadable := 0
}

private def sampling (p : Process) : IO Dashboard.Snapshot := do
  let old := fixture p
  let fresh := { p with name := "界\x1b[2J", id := ⟨17, 324⟩ }
  let next := { old with
    timeMs := 1500, cpu := ⟨105, 515⟩, cores := [(1, ⟨10, 20⟩), (7, ⟨40, 60⟩)]
    processes := #[{ p with cpuTicks := p.cpuTicks + 75 }, fresh]
  }
  let reading := measure (some old) next 100
  expect (reading.cpu == some 250 && reading.cores == [(1, none), (7, some 1000)]) "CPU deltas across hotplug"
  expect (reading.processes.map (·.cpu) == [some 1500, none]) "one-core CPU convention"
  let recycled := { p with id.startTicks := p.id.startTicks + 80 }
  let reused := measure (some old) { next with processes := #[recycled] } 100
  expect (reused.processes.map (·.cpu) == [none]) "PID reuse must break the interval"
  expect ((measure none old 100).cpu.isNone && (measure (some old) old 100).cpu.isNone) "no CPU interval"
  let devices (v : Traffic) : Devices := Std.HashMap.ofList [("eth0", v)]
  let a := devices ⟨0, 10⟩
  let b := devices ⟨2000, 3010⟩
  expect (trafficRate a b 500 == some ⟨4000, 6000⟩) "bytes per second"
  expect ((trafficRate b a 500).isNone && (trafficRate a b 0).isNone) "reset and zero duration"
  expect ((trafficRate a (b.insert "eth2" ⟨20, 20⟩) 500).isNone) "changed device set"
  return ⟨⟨"host", some "processor", ⟨4096, 100⟩⟩, next, reading, reading.remember [], "12:00:00"⟩

private def browserAndDisplay (snapshot : Dashboard.Snapshot) : IO Unit := do
  let b : Browser := {}
  let rows := b.rows snapshot.reading.processes
  let some first := rows[0]? | throw (IO.userError "missing first row")
  let some second := rows[1]? | throw (IO.userError "missing second row")
  expect (first.cpu.isSome && (Browser.rows { b with reversed := true } rows)[0]?.map (·.id) == some first.id)
    "unmeasured CPU must sort last in either direction"
  let some selected := b.input .down rows 1 | throw (IO.userError "selection quit")
  expect (selected.selected == some second.id && b.selected.isNone) "selection and retained state"
  let edit := { selected with mode := Mode.find "", query := "界" }
  expect ((edit.rows rows).map (·.id) == [second.id]) "name filter"
  let some cancel := edit.input .escape rows 1 | throw (IO.userError "escape quit")
  expect (cancel.query.isEmpty && cancel.mode == .browse) "cancel live filter"
  for size in [Terminal.Size.mk 1 2, ⟨46, 12⟩, ⟨75, 23⟩, ⟨80, 24⟩, ⟨118, 35⟩] do
    for mode in [Mode.browse, .help, .inspect second.id, .find ""] do
      let view := Dashboard.render snapshot { b with mode } rows size true
      expect (view.frame.length ≤ size.rows && view.frame.all (fun row => row.cells ≤ size.columns)) "frame overflow"
      expect (!view.frame.plain.contains '\x1b') "kernel text injected a terminal command"
  let snapshotText := (Dashboard.render snapshot b rows ⟨106, 30⟩ false).frame.plain
  expect (snapshotText.contains "SNAPSHOT" && snapshotText.contains "150.0%") "snapshot lost measured data"

def main (args : List String) : IO Unit := do
  let [terminalSuite] := args | throw (IO.userError "Run the test suite with lake test")
  let p ← parseFixtures
  browserAndDisplay (← sampling p)
  let binary := (← IO.appDir) / "leantop"
  let status ← (← IO.Process.spawn { cmd := "python3", args := #[terminalSuite, binary.toString] }).wait
  unless status == 0 do throw (IO.userError "terminal integration tests failed")
  IO.println "Sampling, process browsing, rendering, and terminal tests passed."
