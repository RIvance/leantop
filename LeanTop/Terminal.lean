import Std

namespace LeanTop.Terminal

structure Size where
  columns : Nat
  rows : Nat
  deriving BEq, Inhabited

inductive Key where
  | character (value : Char)
  | up | down | pageUp | pageDown | home | last
  | enter | backspace | escape | eraseLine
  | timeout | unknown | close | suspend
  deriving BEq, Repr

private inductive Input where
  | byte (value : UInt8)
  | timeout | closed | suspend

@[extern "leantop_input_mode"] private opaque withInputMode (action : Unit → IO α) : IO α
@[extern "leantop_input"] private opaque pollInput (timeoutMs : UInt32) : IO Input
@[extern "leantop_size"] opaque size : IO Size
@[extern "leantop_suspend"] opaque suspend : IO Unit

private def esc : String := "\x1b["

/-- Restores the display before the native scope restores input flags and signal dispositions. -/
def withScreen (action : IO α) : IO α :=
  withInputMode fun () => do
    let out ← IO.getStdout
    try
      out.putStr (esc ++ "?1049h" ++ esc ++ "?25l" ++ esc ++ "?7l")
      out.flush
      action
    finally
      out.putStr (esc ++ "0m" ++ esc ++ "?7h" ++ esc ++ "?25h" ++ esc ++ "?1049l")
      out.flush

private def sequenceKey (sequence : String) : Key :=
  match sequence with
  | "A" => .up
  | "B" => .down
  | "H" | "1~" | "7~" => .home
  | "F" | "4~" | "8~" => .last
  | "5~" => .pageUp
  | "6~" => .pageDown
  | _ => .unknown

private def escapeSequence : StateT (Option UInt8) IO Key := do
  match ← pollInput 40 with
  | .timeout => return .escape
  | .closed => return .close
  | .suspend => return .suspend
  | .byte first =>
    if first != 91 && first != 79 then
      set (some first)
      return .escape
    let mut sequence := ""
    for _ in [:32] do
      match ← pollInput 40 with
      | .timeout => return .unknown
      | .closed => return .close
      | .suspend => return .suspend
      | .byte byte =>
        sequence := sequence.push (Char.ofNat byte.toNat)
        if byte ≥ 64 && byte ≤ 126 then return sequenceKey sequence
    return .unknown

/-- One byte of lookahead preserves the next key after a bare Escape or an incomplete UTF-8 character. -/
def readKey (timeoutMs : Nat) : StateT (Option UInt8) IO Key := do
  let pending : Option UInt8 ← get
  set (none : Option UInt8)
  let input ← match pending with
    | some byte => pure (Input.byte byte)
    | none => pollInput timeoutMs.toUInt32
  match input with
  | .timeout => return .timeout
  | .closed => return .close
  | .suspend => return .suspend
  | .byte byte =>
    match byte.toNat with
    | 3 | 4 => return .close
    | 8 | 127 => return .backspace
    | 10 | 13 => return .enter
    | 21 => return .eraseLine
    | 27 => escapeSequence
    | n =>
      if n < 32 then return .unknown
      if n < 128 then return .character (Char.ofNat n)
      if n < 194 || n > 244 then return .unknown
      let extra := if n < 224 then 1 else if n < 240 then 2 else 3
      let mut bytes := ByteArray.empty.push byte
      for _ in [:extra] do
        match ← pollInput 40 with
        | .timeout => return .unknown
        | .closed => return .close
        | .suspend => return .suspend
        | .byte part =>
          if part < 128 || part ≥ 192 then
            set (some part)
            return .unknown
          bytes := bytes.push part
      let some text := String.fromUTF8? bytes | return .unknown
      return .character text.toList.head!

end LeanTop.Terminal
