///|
/// Byte-level scanning. Everything here works on `Bytes`, never on `String`:
/// the document stays exactly as it was read, and no code unit is ever
/// widened to UTF-16 on the way in. That is what makes a span enough to name
/// a string, and what makes a round trip byte-identical.
const C_TAB : Int32 = 0x09

///|
const C_LF : Int32 = 0x0A

///|
const C_CR : Int32 = 0x0D

///|
const C_SPACE : Int32 = 0x20

///|
const C_QUOTE : Int32 = 0x22

///|
const C_PLUS : Int32 = 0x2B

///|
const C_MINUS : Int32 = 0x2D

///|
const C_DOT : Int32 = 0x2E

///|
const C_0 : Int32 = 0x30

///|
const C_9 : Int32 = 0x39

///|
const C_COLON : Int32 = 0x3A

///|
const C_SLASH : Int32 = 0x2F

///|
const C_UPPER_E : Int32 = 0x45

///|
const C_LBRACKET : Int32 = 0x5B

///|
const C_BACKSLASH : Int32 = 0x5C

///|
const C_LOWER_E : Int32 = 0x65

///|
const C_LBRACE : Int32 = 0x7B

///|
const C_RBRACE : Int32 = 0x7D

///|
fn byte_at(src : Bytes, i : Int32) -> Int32 {
  src[i].to_int()
}

///|
fn is_ws(c : Int32) -> Bool {
  c == C_SPACE || c == C_TAB || c == C_LF || c == C_CR
}

///|
fn is_digit(c : Int32) -> Bool {
  c >= C_0 && c <= C_9
}

///|
fn is_hex(c : Int32) -> Bool {
  is_digit(c) || (c >= 0x41 && c <= 0x46) || (c >= 0x61 && c <= 0x66)
}

///|
/// Build an error located at `offset`. The line and column are counted here,
/// once, only on the failure path, so the happy path pays nothing for them.
fn make_error(src : Bytes, kind : ErrorKind, offset : Int32) -> ParseError {
  let n = src.length()
  let limit = if offset < n { offset } else { n }
  let mut line = 1
  let mut column = 1
  let mut i = 0
  while i < limit {
    if byte_at(src, i) == C_LF {
      line = line + 1
      column = 1
    } else {
      column = column + 1
    }
    i = i + 1
  }
  ParseError(kind~, offset~, line~, column~)
}

///|
fn skip_ws(src : Bytes, start : Int32) -> Int32 {
  let n = src.length()
  let mut i = start
  while i < n && is_ws(byte_at(src, i)) {
    i = i + 1
  }
  i
}

///|
/// True when `src[j]` is a continuation byte inside `[lo, hi]`.
fn cont(src : Bytes, j : Int32, n : Int32, lo : Int32, hi : Int32) -> Bool {
  if j >= n {
    return false
  }
  let b = byte_at(src, j)
  b >= lo && b <= hi
}

///|
/// Length in bytes of the well-formed UTF-8 sequence starting at `i`.
/// The ranges are the ones RFC 3629 allows: no overlong forms, no surrogates
/// encoded as three bytes, nothing above U+10FFFF.
fn utf8_sequence_len(
  src : Bytes,
  i : Int32,
  n : Int32,
) -> Int32 raise ParseError {
  let c = byte_at(src, i)
  if c >= 0xC2 && c <= 0xDF {
    if !cont(src, i + 1, n, 0x80, 0xBF) {
      raise make_error(src, InvalidUtf8, i)
    }
    2
  } else if c == 0xE0 {
    if !cont(src, i + 1, n, 0xA0, 0xBF) || !cont(src, i + 2, n, 0x80, 0xBF) {
      raise make_error(src, InvalidUtf8, i)
    }
    3
  } else if c >= 0xE1 && c <= 0xEC {
    if !cont(src, i + 1, n, 0x80, 0xBF) || !cont(src, i + 2, n, 0x80, 0xBF) {
      raise make_error(src, InvalidUtf8, i)
    }
    3
  } else if c == 0xED {
    if !cont(src, i + 1, n, 0x80, 0x9F) || !cont(src, i + 2, n, 0x80, 0xBF) {
      raise make_error(src, InvalidUtf8, i)
    }
    3
  } else if c >= 0xEE && c <= 0xEF {
    if !cont(src, i + 1, n, 0x80, 0xBF) || !cont(src, i + 2, n, 0x80, 0xBF) {
      raise make_error(src, InvalidUtf8, i)
    }
    3
  } else if c == 0xF0 {
    if !cont(src, i + 1, n, 0x90, 0xBF) ||
      !cont(src, i + 2, n, 0x80, 0xBF) ||
      !cont(src, i + 3, n, 0x80, 0xBF) {
      raise make_error(src, InvalidUtf8, i)
    }
    4
  } else if c >= 0xF1 && c <= 0xF3 {
    if !cont(src, i + 1, n, 0x80, 0xBF) ||
      !cont(src, i + 2, n, 0x80, 0xBF) ||
      !cont(src, i + 3, n, 0x80, 0xBF) {
      raise make_error(src, InvalidUtf8, i)
    }
    4
  } else if c == 0xF4 {
    if !cont(src, i + 1, n, 0x80, 0x8F) ||
      !cont(src, i + 2, n, 0x80, 0xBF) ||
      !cont(src, i + 3, n, 0x80, 0xBF) {
      raise make_error(src, InvalidUtf8, i)
    }
    4
  } else {
    raise make_error(src, InvalidUtf8, i)
  }
}

///|
/// Scan a string literal. `start` is the opening quote.
/// Returns `(next, content_start, content_end, has_escape)`.
fn scan_string(
  src : Bytes,
  start : Int32,
  validate_utf8 : Bool,
) -> (Int32, Int32, Int32, Bool) raise ParseError {
  let n = src.length()
  let content_start = start + 1
  let mut i = content_start
  let mut has_escape = false
  while true {
    if i >= n {
      raise make_error(src, UnterminatedString, start)
    }
    let c = byte_at(src, i)
    if c == C_QUOTE {
      return (i + 1, content_start, i, has_escape)
    } else if c == C_BACKSLASH {
      has_escape = true
      if i + 1 >= n {
        raise make_error(src, UnterminatedString, start)
      }
      let e = byte_at(src, i + 1)
      if e == 0x75 {
        // `u`
        if i + 5 >= n {
          raise make_error(src, InvalidUnicodeEscape, i)
        }
        let mut k = 1
        while k <= 4 {
          if !is_hex(byte_at(src, i + 1 + k)) {
            raise make_error(src, InvalidUnicodeEscape, i)
          }
          k = k + 1
        }
        i = i + 6
      } else if e == C_QUOTE ||
        e == C_BACKSLASH ||
        e == 0x2F ||
        e == 0x62 ||
        e == 0x66 ||
        e == 0x6E ||
        e == 0x72 ||
        e == 0x74 {
        i = i + 2
      } else {
        raise make_error(src, InvalidEscape, i)
      }
    } else if c < 0x20 {
      raise make_error(src, ControlByteInString, i)
    } else if c < 0x80 {
      i = i + 1
    } else if validate_utf8 {
      i = i + utf8_sequence_len(src, i, n)
    } else {
      // Not validating: step over the continuation bytes without looking.
      i = i + 1
      while i < n && byte_at(src, i) >= 0x80 && byte_at(src, i) <= 0xBF {
        i = i + 1
      }
    }
  }
  abort("unreachable")
}

///|
/// Scan a number literal against the grammar of RFC 8259 §6.
/// Returns `(next, end)`; the digits themselves are never converted here.
fn scan_number(src : Bytes, start : Int32) -> (Int32, Int32) raise ParseError {
  let n = src.length()
  let mut i = start
  if i < n && byte_at(src, i) == C_MINUS {
    i = i + 1
  }
  if i >= n {
    raise make_error(src, InvalidNumber, start)
  }
  let c = byte_at(src, i)
  if c == C_0 {
    i = i + 1
  } else if c >= 0x31 && c <= C_9 {
    while i < n && is_digit(byte_at(src, i)) {
      i = i + 1
    }
  } else {
    raise make_error(src, InvalidNumber, start)
  }
  // A digit may not follow a complete integer part. `01` is one token and it is
  // not a number; saying so here keeps the reader from reporting it as
  // "trailing content", which sends a caller looking for a structural problem
  // that is not there. The offset is the offending digit, not the start of the
  // literal, because that byte is the one to delete.
  if i < n && is_digit(byte_at(src, i)) {
    raise make_error(src, InvalidNumber, i)
  }
  if i < n && byte_at(src, i) == C_DOT {
    i = i + 1
    if i >= n || !is_digit(byte_at(src, i)) {
      raise make_error(src, InvalidNumber, start)
    }
    while i < n && is_digit(byte_at(src, i)) {
      i = i + 1
    }
  }
  if i < n && (byte_at(src, i) == C_LOWER_E || byte_at(src, i) == C_UPPER_E) {
    i = i + 1
    if i < n && (byte_at(src, i) == C_PLUS || byte_at(src, i) == C_MINUS) {
      i = i + 1
    }
    if i >= n || !is_digit(byte_at(src, i)) {
      raise make_error(src, InvalidNumber, start)
    }
    while i < n && is_digit(byte_at(src, i)) {
      i = i + 1
    }
  }
  (i, i)
}

///|
/// Require `src[i]` to be `c`; used for the three literals and for `:`, `,`.
fn expect(
  src : Bytes,
  i : Int32,
  c : Int32,
  kind : ErrorKind,
  at : Int32,
) -> Unit raise ParseError {
  if i >= src.length() || byte_at(src, i) != c {
    raise make_error(src, kind, if i >= src.length() { at } else { i })
  }
}
