import Std

/-! Kernel counters and interval measurements. Sizes are bytes and CPU shares are tenths of a percent. -/

namespace LeanTop

structure Capacity where
  used : Nat
  total : Nat
  deriving Repr, BEq

def Capacity.share (capacity : Capacity) : Option Nat :=
  if capacity.total = 0 then none else some (capacity.used * 1000 / capacity.total)

structure CpuTime where
  busy : Nat
  idle : Nat
  deriving Repr

private def delta (before after : Nat) : Option Nat :=
  if before ≤ after then some (after - before) else none

def CpuTime.usage (before after : CpuTime) : Option Nat := do
  let busy ← delta before.busy after.busy
  let idle ← delta before.idle after.idle
  guard (busy + idle > 0)
  return busy * 1000 / (busy + idle)

structure Traffic where
  input : Nat
  output : Nat
  deriving BEq, Repr

abbrev Devices := Std.HashMap String Traffic

/-- A changed device set or reset counter breaks the interval for the entire aggregate. -/
def trafficRate (before after : Devices) (elapsedMs : Nat) : Option Traffic := do
  guard (elapsedMs > 0 && !after.isEmpty && before.size == after.size)
  let bytes ← after.foldM (init := Traffic.mk 0 0) fun sum name now => do
    let prev ← before[name]?
    return ⟨sum.input + (← delta prev.input now.input), sum.output + (← delta prev.output now.output)⟩
  return ⟨bytes.input * 1000 / elapsedMs, bytes.output * 1000 / elapsedMs⟩

structure ProcessId where
  pid : Nat
  /-- Kernel start time distinguishes successive owners of the same PID. -/
  startTicks : Nat
  deriving BEq, Hashable, Repr

structure Process where
  id : ProcessId
  name : String
  state : Char
  parent : Nat
  threads : Nat
  cpuTicks : Nat
  resident : Nat
  virtualBytes : Nat
  deriving Repr

structure Memory where
  ram : Capacity
  swap : Capacity
  cached : Nat
  deriving Repr

/-- Load averages over 1, 5 and 15 minutes, in hundredths of a runnable task. -/
structure LoadAverage where
  one : Nat
  five : Nat
  fifteen : Nat

structure Sample where
  timeMs : Nat
  uptime : Nat
  load : LoadAverage
  cpu : CpuTime
  cores : List (Nat × CpuTime)
  memory : Memory
  network : Option Devices
  disks : Option Devices
  root : Option Capacity
  processes : Array Process
  unreadable : Nat

structure ProcessRow extends Process where
  /-- One fully occupied logical CPU is 1000. Multithreaded usage can exceed it. -/
  cpu : Option Nat
  deriving Repr

structure Reading where
  cpu : Option Nat
  cores : List (Nat × Option Nat)
  network : Option Traffic
  disk : Option Traffic
  processes : List ProcessRow

def measure (previous : Option Sample) (now : Sample) (ticksPerSecond : Nat) : Reading := Id.run do
  let elapsed := previous.map (fun old => now.timeMs - old.timeMs)
  let previousCores := Std.HashMap.ofList ((previous.map (·.cores)).getD [])
  let previousTicks := (previous.map (·.processes)).getD #[] |>.foldl
    (fun m p => m.insert p.id p.cpuTicks) ({} : Std.HashMap ProcessId Nat)
  let cpuOf (p : Process) := do
    let ticks ← delta (← previousTicks[p.id]?) p.cpuTicks
    let duration := (← elapsed) * ticksPerSecond
    guard (duration > 0)
    return ticks * 1000000 / duration
  let rateOf (devices : Sample → Option Devices) := do
    trafficRate (← devices (← previous)) (← devices now) (← elapsed)
  return {
    cpu := previous.bind (fun old => old.cpu.usage now.cpu)
    cores := now.cores.map fun (id, time) => (id, previousCores[id]?.bind (CpuTime.usage · time))
    network := rateOf (·.network)
    disk := rateOf (·.disks)
    processes := now.processes.toList.map fun p => { p with cpu := cpuOf p }
  }

/-- Oldest points are discarded together, so all charts cover the same sampling instants. -/
structure Point where
  cpu : Option Nat
  network : Option Traffic
  disk : Option Traffic

def Reading.remember (reading : Reading) (history : List Point) : List Point :=
  ⟨reading.cpu, reading.network, reading.disk⟩ :: history.take 159

end LeanTop
