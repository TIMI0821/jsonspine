///|
/// JSON Pointer, RFC 6901. A pointer is the address of a value inside a
/// document: the empty string is the root, `/a/0/b` walks a member, an element,
/// then a member. `~1` is `/` and `~0` is `~`, in that order.
const C_TILDE : Int32 = 0x7E

///|
fn pointer_error(offset : Int32) -> ParseError {
  ParseError(kind=InvalidPointer, offset~, line=1, column=offset + 1)
}

///|
/// Split a pointer into its reference tokens, unescaping as it goes.
pub fn pointer_segments(pointer : String) -> Array[String] raise ParseError {
  let bytes = @utf8.encode(pointer)
  let n = bytes.length()
  let out : Array[String] = []
  if n == 0 {
    return out
  }
  if byte_at(bytes, 0) != C_SLASH {
    raise pointer_error(0)
  }
  let buffer = Buffer::Buffer()
  let mut i = 1
  while i <= n {
    if i == n || byte_at(bytes, i) == C_SLASH {
      out.push(@utf8.decode_lossy(buffer.to_bytes()))
      buffer.reset()
      i = i + 1
      continue
    }
    let c = byte_at(bytes, i)
    if c == C_TILDE {
      if i + 1 >= n {
        raise pointer_error(i)
      }
      let e = byte_at(bytes, i + 1)
      if e == 0x30 {
        buffer.write_byte(b'~')
      } else if e == 0x31 {
        buffer.write_byte(b'/')
      } else {
        raise pointer_error(i)
      }
      i = i + 2
    } else {
      buffer.write_byte(c.to_byte())
      i = i + 1
    }
  }
  out
}

///|
/// An array token is a decimal index with no sign and no leading zero.
fn array_index(token : String) -> Int32? {
  if token.length() == 0 {
    return None
  }
  let bytes = @utf8.encode(token)
  let n = bytes.length()
  if n > 1 && byte_at(bytes, 0) == C_0 {
    return None
  }
  let mut value = 0
  let mut i = 0
  while i < n {
    let c = byte_at(bytes, i)
    if c < C_0 || c > C_9 {
      return None
    }
    value = value * 10 + (c - C_0)
    i = i + 1
  }
  Some(value)
}

///|
/// Follow a pointer from the root. `None` when a token names nothing.
pub fn Doc::get_pointer(
  self : Doc,
  pointer : String,
) -> Value? raise ParseError {
  let segments = pointer_segments(pointer)
  let mut current = self.root()
  for segment in segments {
    let kind = current.kind()
    if kind == Object {
      match current.get(segment) {
        Some(child) => current = child
        None => return None
      }
    } else if kind == Array {
      match array_index(segment) {
        Some(position) =>
          match current.at(position) {
            Some(child) => current = child
            None => return None
          }
        None => return None
      }
    } else {
      return None
    }
  }
  Some(current)
}

///|
/// True when a pointer addresses a value in this document.
pub fn Doc::has_pointer(self : Doc, pointer : String) -> Bool raise ParseError {
  match self.get_pointer(pointer) {
    Some(_) => true
    None => false
  }
}
