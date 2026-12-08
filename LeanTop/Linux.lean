import LeanTop.Metrics

namespace LeanTop.Linux

private def words (s : String) : List String := (s.splitToList Char.isWhitespace).filter (!·.isEmpty)

private def numberAt (fields : Array String) (index : Nat) : Option Nat := fields[index]?.bind String.toNat?

/-- The kernel encloses comm in parentheses. The name itself may contain either delimiter or newlines. -/
def processStat (text : String) (pageSize : Nat) : Option Process := do
  let pidText :: nameAndFields := text.splitOn "(" | none
  let tail :: reversedName := ("(".intercalate nameAndFields |>.splitOn ")").reverse | none
  guard (!reversedName.isEmpty)
  let fields := (words tail).toArray
  let pid ← pidText.trimAscii.toNat?
  let start ← numberAt fields 19
  let state ← fields[0]?.bind (·.toList.head?)
  return {
    id := ⟨pid, start⟩
    name := ")".intercalate reversedName.reverse
    state
    parent := ← numberAt fields 1
    threads := ← numberAt fields 17
    cpuTicks := (← numberAt fields 11) + (← numberAt fields 12)
    resident := (← numberAt fields 21) * pageSize
    virtualBytes := ← numberAt fields 20
  }

private def cpuTime (values : List String) : Option CpuTime := do
  let counts ← (values.take 8).mapM String.toNat?
  let user :: nice :: system :: idle :: rest := counts | none
  -- Guest times are included in user/nice. Linux lists them after the first eight counters.
  let wait := rest.head?.getD 0
  return ⟨user + nice + system + (rest.drop 1).sum, idle + wait⟩

def processorStats (text : String) : Option (CpuTime × List (Nat × CpuTime)) := do
  let first :: cores := (text.splitOn "\n").takeWhile (·.startsWith "cpu") | none
  let "cpu" :: totals := words first | none
  let perCore ← cores.mapM fun line => do
    let label :: values := words line | none
    let id ← (label.drop 3).toNat?
    return (id, ← cpuTime values)
  return (← cpuTime totals, perCore)

def memoryStats (text : String) : Option Memory := do
  let fields := Std.HashMap.ofList <| (text.splitOn "\n").filterMap fun line => do
    let [name, raw, "kB"] := words line | none
    return (name, (← raw.toNat?) * 1024)
  let ram ← fields["MemTotal:"]?
  let available ← fields["MemAvailable:"]?
  let swap ← fields["SwapTotal:"]?
  let freeSwap ← fields["SwapFree:"]?
  guard (ram > 0 && available ≤ ram && freeSwap ≤ swap)
  return ⟨⟨ram - available, ram⟩, ⟨swap - freeSwap, swap⟩, ← fields["Cached:"]?⟩

def networkStats (text : String) : Option Devices := do
  let lines := ((text.splitOn "\n").drop 2).filter (!·.trimAscii.isEmpty)
  let entries ← lines.mapM fun line => do
    let fields :: reversedName := (line.splitOn ":").reverse | none
    guard (!reversedName.isEmpty)
    let values := (words fields).toArray
    let name := (":".intercalate reversedName.reverse).trimAscii.copy
    return (name, Traffic.mk (← numberAt values 0) (← numberAt values 8))
  return Std.HashMap.ofList (entries.filter (fun (name, _) => name != "lo"))

/-- System-wide units used by Linux process accounting. -/
structure Units where
  pageSize : Nat
  ticksPerSecond : Nat

@[extern "leantop_units"] opaque readUnits : IO Units
@[extern "leantop_root_space"] private opaque rootSpace : IO Capacity

structure Host where
  name : String
  processor : Option String
  units : Units

private def readText (path : System.FilePath) : IO String :=
  IO.FS.withFile path .read fun file => return String.fromUTF8Lossy (← file.readBinToEnd)

def host : IO Host := do
  let name := (← readText "/proc/sys/kernel/hostname").trimAscii.copy
  let info ← (readText "/proc/cpuinfo").toBaseIO
  let processor := info.toOption.bind fun text =>
    (text.splitOn "\n").findSome? fun line => do
      let [key, value] := line.splitOn ":" | none
      guard (["model name", "Hardware", "Processor"].contains key.trimAscii.copy)
      return value.trimAscii.copy
  return ⟨name, processor, ← readUnits⟩

private def required (path : String) (parse : String → Option α) : IO α := do
  let some value := parse (← readText path) | throw (IO.userError s!"Malformed kernel data in {path}")
  return value

private def physicalDisks : IO Devices := do
  let devices ← System.FilePath.readDir "/sys/block"
  let entries ← devices.filterMapM fun entry => do
    if !(← (entry.path / "device").pathExists) then return none
    let counts := (words (← readText (entry.path / "stat"))).toArray
    let some read := numberAt counts 2 | throw (IO.userError s!"Missing read count for {entry.fileName}")
    let some written := numberAt counts 6 | throw (IO.userError s!"Missing write count for {entry.fileName}")
    return some (entry.fileName, Traffic.mk (read * 512) (written * 512))
  return Std.HashMap.ofList entries.toList

private def processes (pageSize : Nat) : IO (Array Process × Nat) := do
  let mut rows := #[]
  let mut unreadable := 0
  for entry in ← System.FilePath.readDir "/proc" do
    if entry.fileName.toNat?.isSome then
      match ← (readText (entry.path / "stat")).toBaseIO with
      | .ok text =>
        if let some row := processStat text pageSize then rows := rows.push row
        else unreadable := unreadable + 1
      | .error (.noFileOrDirectory ..) | .error (.noSuchThing ..) => pure ()
      | .error (.permissionDenied ..) => unreadable := unreadable + 1
      | .error error => throw error
  return (rows, unreadable)

def sample (units : Units) : IO Sample := do
  let timeMs ← IO.monoMsNow
  let (cpu, cores) ← required "/proc/stat" processorStats
  let uptime ← required "/proc/uptime" fun text => do
    let seconds ← (words text).head?
    (seconds.splitOn ".").head?.bind String.toNat?
  let load ← required "/proc/loadavg" fun text => do
    let one :: five :: fifteen :: _ := words text | none
    let hundredths (value : String) := do
      let [whole, fraction] := value.splitOn "." | none
      guard (fraction.length == 2)
      return (← whole.toNat?) * 100 + (← fraction.toNat?)
    return LoadAverage.mk (← hundredths one) (← hundredths five) (← hundredths fifteen)
  let memory ← required "/proc/meminfo" memoryStats
  let network ← (required "/proc/net/dev" networkStats).toBaseIO
  let disks ← physicalDisks.toBaseIO
  let root ← rootSpace.toBaseIO
  let (rows, unreadable) ← processes units.pageSize
  return {
    timeMs, uptime, load, cpu, cores, memory, unreadable
    network := network.toOption
    disks := disks.toOption
    root := root.toOption
    processes := rows
  }

end LeanTop.Linux
