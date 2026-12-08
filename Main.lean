import LeanTop.App

open LeanTop

private def usage := "LeanTop · live Linux system monitor

Usage: leantop [options]

  --once           Print one measured snapshot and exit
  --interval MS    Sampling interval in milliseconds (250–10000, default 1000)
  --sort KEY       Order processes by cpu, memory, pid, or name
  --filter TEXT    Show process names containing TEXT or a matching PID
  --color          Enable the dashboard palette even when NO_COLOR is set
  --no-color       Use the terminal's own colors
  -h, --help       Show this help
  -V, --version    Print the version

Press ? in the dashboard for keyboard controls. Piped output is a plain snapshot."

private inductive Command where
  | run (options : App.Options)
  | help | version

private inductive ArgumentError where
  | missing (flag : String)
  | interval (value : String)
  | sort (value : String)
  | unknown (flag : String)

private def parse (options : App.Options) : List String → Except ArgumentError Command
  | [] => .ok (.run options)
  | "-h" :: _ | "--help" :: _ => .ok .help
  | "-V" :: _ | "--version" :: _ => .ok .version
  | "--once" :: rest => parse { options with once := true } rest
  | "--color" :: rest => parse { options with color := .enabled } rest
  | "--no-color" :: rest => parse { options with color := .disabled } rest
  | "--interval" :: value :: rest => do
    let some ms := value.toNat? | throw (.interval value)
    unless 250 ≤ ms && ms ≤ 10000 do throw (.interval value)
    parse { options with browser.intervalMs := ms } rest
  | "--sort" :: value :: rest => do
    let key ← match value with
      | "cpu" => pure SortKey.cpu
      | "memory" => pure .memory
      | "pid" => pure .pid
      | "name" => pure .name
      | _ => throw (.sort value)
    parse { options with browser.sort := key } rest
  | "--filter" :: value :: rest => parse { options with browser.query := value } rest
  | [flag] =>
    if ["--interval", "--sort", "--filter"].contains flag then .error (.missing flag) else .error (.unknown flag)
  | flag :: _ => .error (.unknown flag)

private def ArgumentError.message : ArgumentError → String
  | .missing flag => s!"{flag} requires a value"
  | .interval value => s!"invalid interval '{Screen.printable value}' (expected 250–10000 ms)"
  | .sort value => s!"unknown sort key '{Screen.printable value}' (choose cpu, memory, pid, or name)"
  | .unknown flag => s!"unknown option '{Screen.printable flag}'"

def main (args : List String) : IO UInt32 := do
  match parse {} args with
  | .error error =>
    IO.eprintln s!"leantop: {error.message}\nRun leantop --help for usage."
    return 2
  | .ok .help => IO.println usage
  | .ok .version => IO.println "leantop 0.1.0"
  | .ok (.run options) =>
    try App.run options
    catch error =>
      IO.eprintln s!"leantop: {error}"
      return 1
  return 0
