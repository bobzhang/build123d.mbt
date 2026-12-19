///|
/// What a piece of MoonBit source is, for colouring.
#derive(Eq, Debug)
pub(all) enum Token {
  Comment
  Str
  Package
  Number
  Keyword
  TypeName
  Plain
}

///|
let keywords : Array[String] = [
  "fn", "let", "mut", "if", "else", "match", "for", "in", "return", "raise", "guard",
  "is", "try", "catch", "while", "pub", "struct", "enum", "true", "false",
]

///|
fn is_word(c : UInt16) -> Bool {
  (c >= 'a' && c <= 'z') ||
  (c >= 'A' && c <= 'Z') ||
  (c >= '0' && c <= '9') ||
  c == '_'
}

///|
fn is_digit(c : UInt16) -> Bool {
  c >= '0' && c <= '9'
}

///|
/// MoonBit source cut into coloured pieces: comments, strings, @packages,
/// numbers, keywords and type names; everything else is plain. Joined
/// back together, the pieces are the source.
pub fn highlight(src : String) -> Array[(Token, String)] {
  let out : Array[(Token, String)] = []
  let n = src.length()
  let at = (i : Int32) => if i < n { src.code_unit_at(i) } else { 0 }
  let piece = (kind : Token, start : Int32, end : Int32) => {
    let text = src.exact_view(start~, end~).to_owned()
    // runs of plain text join up
    match out.last() {
      Some((Plain, before)) if kind == Plain =>
        out[out.length() - 1] = (Plain, before + text)
      _ => out.push((kind, text))
    }
  }
  let mut i = 0
  while i < n {
    let c = at(i)
    if c == '/' && at(i + 1) == '/' {
      let mut j = i
      while j < n && at(j) != '\n' {
        j += 1
      }
      piece(Comment, i, j)
      i = j
    } else if c == '"' {
      // a string runs to the next unescaped quote on any line
      let mut j = i + 1
      while j < n && at(j) != '"' {
        j += if at(j) == '\\' && j + 1 < n { 2 } else { 1 }
      }
      if j < n {
        piece(Str, i, j + 1)
        i = j + 1
      } else {
        piece(Plain, i, i + 1)
        i += 1
      }
    } else if c == '@' &&
      ((at(i + 1) >= 'a' && at(i + 1) <= 'z') || at(i + 1) == '_') {
      let mut j = i + 1
      while (at(j) >= 'a' && at(j) <= 'z') || at(j) == '_' {
        j += 1
      }
      // and one .name after it
      if at(j) == '.' {
        let mut k = j + 1
        while (at(k) >= 'a' && at(k) <= 'z') ||
              (at(k) >= 'A' && at(k) <= 'Z') ||
              at(k) == '_' {
          k += 1
        }
        if k > j + 1 {
          j = k
        }
      }
      piece(Package, i, j)
      i = j
    } else if is_digit(c) {
      let mut j = i
      while is_digit(at(j)) {
        j += 1
      }
      if at(j) == '.' && is_digit(at(j + 1)) {
        j += 1
        while is_digit(at(j)) {
          j += 1
        }
      }
      if at(j) == 'e' &&
        (is_digit(at(j + 1)) || (at(j + 1) == '-' && is_digit(at(j + 2)))) {
        j += 2
        while is_digit(at(j)) {
          j += 1
        }
      }
      if is_word(at(j)) {
        // not a number on its own (0x1F, 2u): a plain character
        piece(Plain, i, i + 1)
        i += 1
      } else {
        piece(Number, i, j)
        i = j
      }
    } else if is_word(c) {
      let mut j = i
      while is_word(at(j)) {
        j += 1
      }
      let word = src.exact_view(start=i, end=j).to_owned()
      let kind = if keywords.contains(word) {
        Keyword
      } else if c >= 'A' && c <= 'Z' {
        TypeName
      } else {
        Plain
      }
      piece(kind, i, j)
      i = j
    } else {
      piece(Plain, i, i + 1)
      i += 1
    }
  }
  out
}
