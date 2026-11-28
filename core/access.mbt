///|
/// A value is a node index plus the document it belongs to. Copying one is
/// copying two words: no value ever owns bytes, they all point into the source.
pub(all) struct Value {
  doc : Doc
  index : Int32
}

///|
fn utf8_encode_into(buffer : Buffer, cp : Int32) -> Unit {
  if cp < 0x80 {
    buffer.write_byte(cp.to_byte())
  } else if cp < 0x800 {
    buffer.write_byte((0xC0 | (cp >> 6)).to_byte())
    buffer.write_byte((0x80 | (cp & 0x3F)).to_byte())
  } else if cp < 0x10000 {
    buffer.write_byte((0xE0 | (cp >> 12)).to_byte())
    buffer.write_byte((0x80 | ((cp >> 6) & 0x3F)).to_byte())
    buffer.write_byte((0x80 | (cp & 0x3F)).to_byte())
  } else {
    buffer.write_byte((0xF0 | (cp >> 18)).to_byte())
    buffer.write_byte((0x80 | ((cp >> 12) & 0x3F)).to_byte())
    buffer.write_byte((0x80 | ((cp >> 6) & 0x3F)).to_byte())
    buffer.write_byte((0x80 | (cp & 0x3F)).to_byte())
  }
}

///|
fn hex_value(c : Int32) -> Int32 {
  if c >= 0x30 && c <= 0x39 {
    c - 0x30
  } else if c >= 0x41 && c <= 0x46 {
    c - 0x41 + 10
  } else {
    c - 0x61 + 10
  }
}

///|
/// Decode the content of a string literal, escapes included. `start` and `end`
/// are the content bounds, without the quotes.
fn decode_string(src : Bytes, start : Int32, end : Int32) -> String {
  let buffer = Buffer::Buffer()
  let mut i = start
  while i < end {
    let c = byte_at(src, i)
    if c != C_BACKSLASH {
      buffer.write_byte(c.to_byte())
      i = i + 1
      continue
    }
    let e = byte_at(src, i + 1)
    if e == 0x75 {
      // `u`
      let mut unit = 0
      let mut k = 1
      while k <= 4 {
        unit = (unit << 4) | hex_value(byte_at(src, i + 1 + k))
        k = k + 1
      }
      let mut next_i = i + 6
      let mut cp = unit
      if unit >= 0xD800 && unit <= 0xDBFF && next_i + 5 < end {
        // try a trailing surrogate
        if byte_at(src, next_i) == C_BACKSLASH &&
          byte_at(src, next_i + 1) == 0x75 {
          let mut low = 0
          let mut j = 1
          while j <= 4 {
            low = (low << 4) | hex_value(byte_at(src, next_i + 1 + j))
            j = j + 1
          }
          if low >= 0xDC00 && low <= 0xDFFF {
            cp = 0x10000 + ((unit - 0xD800) << 10) + (low - 0xDC00)
            next_i = next_i + 6
          }
        }
      }
      if cp >= 0xD800 && cp <= 0xDFFF {
        // A lone surrogate is not Unicode text; U+FFFD is what a decoder
        // that refuses to invent a code point can honestly produce.
        utf8_encode_into(buffer, 0xFFFD)
      } else {
        utf8_encode_into(buffer, cp)
      }
      i = next_i
    } else {
      let out = if e == 0x62 {
        0x08
      } else if e == 0x66 {
        0x0C
      } else if e == 0x6E {
        0x0A
      } else if e == 0x72 {
        0x0D
      } else if e == 0x74 {
        0x09
      } else {
        e
      }
      buffer.write_byte(out.to_byte())
      i = i + 2
    }
  }
  @utf8.decode_lossy(buffer.to_bytes())
}

///|
/// Parse the digits of a number literal into an `Int64`, refusing anything that
/// does not fit. No `Double` is involved, so 12345678901234567890 keeps its
/// twenty digits instead of rounding to 12345678901234567168.
fn parse_i64(src : Bytes, start : Int32, end : Int32) -> Int64? {
  let mut i = start
  let mut negative = false
  if i < end && byte_at(src, i) == C_MINUS {
    negative = true
    i = i + 1
  }
  let mut acc : UInt64 = 0
  let limit : UInt64 = if negative {
    9223372036854775808UL
  } else {
    9223372036854775807UL
  }
  while i < end {
    let c = byte_at(src, i)
    if c < C_0 || c > C_9 {
      return None // fractions and exponents do not fit an integer
    }
    let d : UInt64 = (c - C_0).to_uint64()
    if acc > (limit - d) / 10UL {
      return None
    }
    acc = acc * 10UL + d
    i = i + 1
  }
  if negative {
    if acc == 0UL {
      Some(0L)
    } else {
      Some(-acc.reinterpret_as_int64())
    }
  } else {
    Some(acc.reinterpret_as_int64())
  }
}

///|
pub fn Value::kind(self : Value) -> ValueKind {
  match lane(self.doc.nodes, self.index, F_KIND) {
    k if k == K_ARRAY => Array
    k if k == K_OBJECT => Object
    k if k == K_NUMBER => Number
    k if k == K_STRING => String
    k if k == K_TRUE || k == K_FALSE => Boolean
    _ => Null
  }
}

///|
pub fn Value::is_object(self : Value) -> Bool {
  self.kind() == ValueKind::Object
}

///|
pub fn Value::is_array(self : Value) -> Bool {
  self.kind() == ValueKind::Array
}

///|
pub fn Value::is_string(self : Value) -> Bool {
  self.kind() == ValueKind::String
}

///|
pub fn Value::is_number(self : Value) -> Bool {
  self.kind() == ValueKind::Number
}

///|
pub fn Value::is_null(self : Value) -> Bool {
  lane(self.doc.nodes, self.index, F_KIND) == K_NULL
}

///|
pub fn Value::as_bool(self : Value) -> Bool? {
  match lane(self.doc.nodes, self.index, F_KIND) {
    k if k == K_TRUE => Some(true)
    k if k == K_FALSE => Some(false)
    _ => None
  }
}

///|
/// The byte range of the value as written: quotes and escapes for a string,
/// the literal for a number, the brackets for a container.
pub fn Value::span(self : Value) -> Span {
  {
    start: lane(self.doc.nodes, self.index, F_START),
    end: lane(self.doc.nodes, self.index, F_END),
  }
}

///|
/// The raw bytes of the value, exactly as they appear in the source.
pub fn Value::raw(self : Value) -> BytesView {
  let span = self.span()
  self.doc.src.unsafe_view(start=span.start, end=span.end)
}

///|
/// The content bytes of a string value, without its quotes and without
/// decoding: escapes are still there. Zero copies.
pub fn Value::string_bytes(self : Value) -> BytesView? {
  if self.kind() != ValueKind::String {
    return None
  }
  let span = self.span()
  Some(self.doc.src.unsafe_view(start=span.start + 1, end=span.end - 1))
}

///|
pub fn Value::as_string(self : Value) -> String? {
  if self.kind() != ValueKind::String {
    return None
  }
  let span = self.span()
  Some(decode_string(self.doc.src, span.start + 1, span.end - 1))
}

///|
/// The number literal as text, never rounded through a `Double`.
pub fn Value::number_text(self : Value) -> String? {
  if self.kind() != Number {
    return None
  }
  let span = self.span()
  Some(
    @utf8.decode_lossy(self.doc.src.unsafe_view(start=span.start, end=span.end)),
  )
}

///|
pub fn Value::as_double(self : Value) -> Double? {
  match self.number_text() {
    Some(text) => Some(@string.parse_double(text)) catch { _ => None }
    None => None
  }
}

///|
/// Exact integer reading; `None` when the literal is fractional, has an
/// exponent, or does not fit in 64 bits. Use `number_text` for the ones that
/// do not fit.
pub fn Value::as_int64(self : Value) -> Int64? {
  if self.kind() != Number {
    return None
  }
  let span = self.span()
  parse_i64(self.doc.src, span.start, span.end)
}

///|
pub fn Value::as_int(self : Value) -> Int32? {
  match self.as_int64() {
    Some(v) => {
      let widened : Int64 = v
      if widened > 2147483647L || widened < -2147483648L {
        None
      } else {
        Some(widened.to_int())
      }
    }
    None => None
  }
}

///|
pub fn Value::len(self : Value) -> Int32 {
  lane(self.doc.nodes, self.index, F_COUNT)
}

///|
pub fn Value::at(self : Value, position : Int32) -> Value? {
  if self.kind() != Array && self.kind() != Object {
    return None
  }
  let mut child = lane(self.doc.nodes, self.index, F_FIRST)
  let mut k = 0
  while child != -1 {
    if k == position {
      return Some({ doc: self.doc, index: child, })
    }
    child = lane(self.doc.nodes, child, F_NEXT)
    k = k + 1
  }
  None
}

///|
/// The key of an object member, decoded.
pub fn Value::key(self : Value) -> String? {
  let start = lane(self.doc.nodes, self.index, F_KEY_START)
  let end = lane(self.doc.nodes, self.index, F_KEY_END)
  if start < 0 {
    return None
  }
  Some(decode_string(self.doc.src, start, end))
}

///|
/// The key of an object member as it was written, escapes included, no copies.
pub fn Value::key_bytes(self : Value) -> BytesView? {
  let start = lane(self.doc.nodes, self.index, F_KEY_START)
  let end = lane(self.doc.nodes, self.index, F_KEY_END)
  if start < 0 {
    return None
  }
  Some(self.doc.src.unsafe_view(start~, end~))
}

///|
/// The byte range of a member's key, without the quotes. `None` for a value
/// that is not a member of an object.
pub fn Value::key_span(self : Value) -> Span? {
  let start = lane(self.doc.nodes, self.index, F_KEY_START)
  if start < 0 {
    return None
  }
  Some({ start, end: lane(self.doc.nodes, self.index, F_KEY_END), })
}

///|
/// Look a member up by key. The last member with that key wins, which is what
/// most readers of a duplicate-key document expect.
pub fn Value::get(self : Value, key : String) -> Value? {
  if self.kind() != Object {
    return None
  }
  let target = @utf8.encode(key)
  let mut found : Value? = None
  let mut child = lane(self.doc.nodes, self.index, F_FIRST)
  while child != -1 {
    let ks = lane(self.doc.nodes, child, F_KEY_START)
    if ks >= 0 {
      let candidate = { doc: self.doc, index: child, }
      let matches = match candidate.key_bytes() {
        Some(view) =>
          view.equal_to_bytes(target) || candidate.key() == Some(key)
        None => false
      }
      if matches {
        found = Some(candidate)
      }
    }
    child = lane(self.doc.nodes, child, F_NEXT)
  }
  found
}

///|
/// Every member of an array or object, in document order.
pub fn Value::children(self : Value) -> Array[Value] {
  let out : Array[Value] = []
  let mut child = lane(self.doc.nodes, self.index, F_FIRST)
  while child != -1 {
    out.push({ doc: self.doc, index: child, })
    child = lane(self.doc.nodes, child, F_NEXT)
  }
  out
}

///|
pub fn Doc::root(self : Doc) -> Value {
  { doc: self, index: self.root, }
}

///|
pub fn Doc::node_count(self : Doc) -> Int32 {
  self.count
}

///|
pub fn Doc::max_depth(self : Doc) -> Int32 {
  self.depth
}

///|
pub fn Doc::bytes(self : Doc) -> Int32 {
  self.src.length()
}

///|
/// The document exactly as it arrived, byte for byte.
pub fn Doc::to_bytes(self : Doc) -> Bytes {
  self.src
}

///|
pub impl Show for Value with fn output(self, logger) {
  logger.write_string(
    match self.kind() {
      Null => "null"
      Boolean => if self.as_bool() == Some(true) { "true" } else { "false" }
      Number => self.number_text().unwrap_or("?")
      String => "\"" + self.as_string().unwrap_or("") + "\""
      Array => "array(\{self.len()})"
      Object => "object(\{self.len()})"
    },
  )
}
