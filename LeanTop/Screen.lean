import Std

/-! Cell-aware styled lines shared by the interactive display and printable snapshot. -/

namespace LeanTop.Screen

@[extern "leantop_char_width"] private opaque charWidth (value : Char) : UInt32

/-- Display kernel and user text as printable cells. Neutralize control and zero-width characters. -/
def printable (text : String) : String :=
  text.map fun c => if charWidth c == 0 || (0x202a ≤ c.toNat && c.toNat ≤ 0x202e) then '�' else c

def width (text : String) : Nat := text.foldl (fun n c => n + (charWidth c).toNat) 0

def fill (n : Nat) (c : Char := ' ') : String := String.ofList (List.replicate n c)

private def prefixCells (text : String) (cells : Nat) : String := Id.run do
  let mut used := 0
  let mut result := ""
  for c in text.toList do
    used := used + (charWidth c).toNat
    if used > cells then break
    result := result.push c
  return result

/-- Keep the insertion point visible when a text field scrolls horizontally. -/
def fieldTail (text : String) (n : Nat) : String :=
  if n == 0 then "" else if width text ≤ n then text else
    let tail := prefixCells (String.ofList text.toList.reverse) (n - 1)
    "…" ++ String.ofList tail.toList.reverse

inductive Ink where
  | body | muted | edge | title | mint | violet | blue | gold | brand | focus | column
  deriving BEq, Inhabited

structure Span where
  ink : Ink
  text : String
  deriving Inhabited

abbrev Line := List Span
abbrev Frame := List Line

def Line.cells (line : Line) : Nat := line.foldl (fun n span => n + width span.text) 0

def Line.clip : Line → Nat → Line
  | [], _ | _, 0 => []
  | span :: rest, n =>
    let used := width span.text
    if used ≤ n then span :: Line.clip rest (n - used)
    else [⟨span.ink, prefixCells span.text n⟩]

def Line.fit (line : Line) (n : Nat) (ink : Ink := .body) : Line :=
  let clipped := line.clip n
  clipped ++ [⟨ink, fill (n - clipped.cells)⟩]

def spread (left right : Line) (n : Nat) : Line :=
  (left.fit (n - right.cells)) ++ right.clip n

def alignRight (text : String) (n : Nat) : String := fill (n - width text) ++ text

def panel (n : Nat) (ink : Ink) (title note : String) (body : Frame) : Frame :=
  let head : Line := [⟨.edge, "╭─ "⟩, ⟨ink, title⟩, ⟨.edge, " "⟩]
  let tailText := if note.isEmpty then "─╮" else " " ++ note ++ " ─╮"
  let tail := if width tailText + head.cells ≤ n then tailText else "─╮"
  let top := head ++ [⟨.edge, fill (n - head.cells - width tail) '─'⟩, ⟨.muted, tail⟩]
  let rows := body.map fun row => [⟨.edge, "│ "⟩] ++ row.fit (n - 4) ++ [⟨.edge, " │"⟩]
  top :: rows ++ [[⟨.edge, "╰" ++ fill (n - 2) '─' ++ "╯"⟩]]

def beside (left right : Frame) : Frame :=
  List.zipWith (fun a b => a ++ [⟨.body, " "⟩] ++ b) left right

private def Ink.sgr : Ink → String
  | .body => "0;38;2;200;214;222;48;2;13;22;30"
  | .muted => "0;38;2;143;164;179;48;2;13;22;30"
  | .edge => "0;38;2;65;87;102;48;2;13;22;30"
  | .title => "1;38;2;235;244;247;48;2;13;22;30"
  | .mint => "1;38;2;103;228;188;48;2;13;22;30"
  | .violet => "1;38;2;197;167;255;48;2;13;22;30"
  | .blue => "1;38;2;106;196;255;48;2;13;22;30"
  | .gold => "1;38;2;249;195;113;48;2;13;22;30"
  | .brand => "1;38;2;10;38;33;48;2;103;228;188"
  | .focus => "1;38;2;182;249;229;48;2;30;61;62"
  | .column => "1;38;2;163;189;204;48;2;25;39;50"

def Line.encode (line : Line) (color : Bool) : String :=
  if !color then String.join (line.map (·.text)) else Id.run do
    let (text, _) := line.foldl (init := (("", none) : String × Option Ink)) fun (acc, last) span =>
      if span.text.isEmpty then (acc, last)
      else
        let style := if last == some span.ink then "" else "\x1b[" ++ span.ink.sgr ++ "m"
        (acc ++ style ++ span.text, some span.ink)
    return text

def Frame.plain (frame : Frame) : String :=
  "\n".intercalate (frame.map (fun line => (line.encode false).trimAsciiEnd.copy))

end LeanTop.Screen
