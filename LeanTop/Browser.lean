import LeanTop.Metrics
import LeanTop.Terminal

namespace LeanTop

inductive SortKey where
  | cpu | memory | pid | name
  deriving BEq, Repr

def SortKey.next : SortKey → SortKey
  | .cpu => .memory
  | .memory => .pid
  | .pid => .name
  | .name => .cpu

def SortKey.label : SortKey → String
  | .cpu => "CPU"
  | .memory => "RSS"
  | .pid => "PID"
  | .name => "Name"

def SortKey.descending : SortKey → Bool
  | .cpu | .memory => true
  | .pid | .name => false

inductive Mode where
  | browse
  | find (original : String)
  | help
  | inspect (id : ProcessId)
  deriving BEq

structure Browser where
  sort : SortKey := .cpu
  reversed : Bool := false
  query : String := ""
  selected : Option ProcessId := none
  mode : Mode := .browse
  expanded : Bool := false
  paused : Bool := false
  intervalMs : Nat := 1000
  deriving BEq

def Browser.descending (browser : Browser) : Bool := browser.sort.descending != browser.reversed

def Browser.rows (browser : Browser) (all : List ProcessRow) : List ProcessRow :=
  let needle := browser.query.toLower
  let pid := needle.toNat?
  let matching := if needle.isEmpty then all else
    match pid with
    | some id => all.filter (fun p => p.id.pid == id)
    | none => all.filter (fun p => p.name.toLower.contains needle)
  let ordered (a b : ProcessRow) := Id.run do
    if browser.sort == .cpu && a.cpu.isSome != b.cpu.isSome then return a.cpu.isSome
    let order := match browser.sort with
      | .cpu => compare a.cpu b.cpu
      | .memory => compare a.resident b.resident
      | .pid => compare a.id.pid b.id.pid
      | .name => compare a.name b.name
    if order == .eq then return a.id.pid ≤ b.id.pid
    return if browser.descending then order == .gt else order == .lt
  matching.mergeSort ordered

def Browser.index (browser : Browser) (rows : List ProcessRow) : Nat :=
  (browser.selected.bind fun id => rows.findIdx? (fun p => p.id == id)).getD 0

private def Browser.choose (b : Browser) (rows : List ProcessRow) (index : Nat) : Browser :=
  { b with selected := (rows[min index (rows.length - 1)]?).map (·.id) }

/-- Input is interpreted in the current mode. Search edits update the list immediately and Escape reverts them. -/
def Browser.input (b : Browser) (key : Terminal.Key) (rows : List ProcessRow) (page : Nat) : Option Browser := do
  if key == .close then none else
  match b.mode with
  | .find original =>
    match key with
    | .escape => return { b with mode := .browse, query := original, selected := none }
    | .enter => return { b with mode := .browse }
    | .backspace => return { b with query := (b.query.dropEnd 1).copy, selected := none }
    | .eraseLine => return { b with query := "", selected := none }
    | .character c => return { b with query := b.query.push c, selected := none }
    | _ => return b
  | .help | .inspect _ =>
    match key with
    | .character 'q' => none
    | .escape | .character '?' | .enter => return { b with mode := .browse }
    | _ => return b
  | .browse =>
    let index := b.index rows
    match key with
    | .character 'q' => none
    | .character '?' | .character 'h' => return { b with mode := .help }
    | .character '/' => return { b with mode := .find b.query }
    | .escape => return { b with query := "", selected := none }
    | .character 's' => return { b with sort := b.sort.next, reversed := false, selected := none }
    | .character 'r' => return { b with reversed := !b.reversed, selected := none }
    | .character ' ' => return { b with paused := !b.paused }
    | .character 'p' => return { b with expanded := !b.expanded }
    | .character '+' | .character '=' => return { b with intervalMs := max 250 (b.intervalMs / 2) }
    | .character '-' => return { b with intervalMs := min 10000 (b.intervalMs * 2) }
    | .up | .character 'k' => return b.choose rows (index - 1)
    | .down | .character 'j' => return b.choose rows (index + 1)
    | .pageUp => return b.choose rows (index - page)
    | .pageDown => return b.choose rows (index + page)
    | .home | .character 'g' => return b.choose rows 0
    | .last | .character 'G' => return b.choose rows rows.length
    | .enter =>
      if let some p := rows[index]? then return { b with mode := .inspect p.id, selected := some p.id }
      return b
    | _ => return b

end LeanTop
