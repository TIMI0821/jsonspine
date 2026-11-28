///|
/// Editing without reprinting. Every other JSON library here answers "what is
/// this document worth"; this one also answers "change one value, keep the
/// file": the result is the original bytes with the target's span replaced.
/// A large config edited this way differs from the original in exactly the
/// bytes that were asked to change — key order, indentation, number spelling
/// and string escapes all survive, because they were never parsed into
/// anything and never rebuilt.

///|
/// Replace the value at `pointer` with `value`, which must itself be a JSON
/// document. Raises `ParseError` if the pointer names nothing or the
/// replacement is not JSON.
pub fn Doc::set_pointer(
  self : Doc,
  pointer : String,
  value : Bytes,
) -> Bytes raise ParseError {
  let target = match self.get_pointer(pointer) {
    Some(found) => found
    None => raise pointer_error(0)
  }
  // Refuse a replacement that would produce a document nobody can read.
  let _ = Doc::parse_with(value, Options::new(validate_utf8=true))
  let span = target.span()
  let n = self.src.length()
  let buffer = Buffer::Buffer()
  buffer.write_bytesview(self.src.unsafe_view(start=0, end=span.start))
  buffer.write_bytesview(value.unsafe_view(start=0, end=value.length()))
  buffer.write_bytesview(self.src.unsafe_view(start=span.end, end=n))
  buffer.to_bytes()
}

///|
pub fn Doc::set_pointer_string(
  self : Doc,
  pointer : String,
  value : String,
) -> Bytes raise ParseError {
  self.set_pointer(pointer, @utf8.encode(value))
}

///|
/// Remove the value at `pointer` from the container that holds it, with the
/// comma that separated it. Returns the new document bytes.
pub fn Doc::remove_pointer(
  self : Doc,
  pointer : String,
) -> Bytes raise ParseError {
  let target = match self.get_pointer(pointer) {
    Some(found) => found
    None => raise pointer_error(0)
  }
  let segments = pointer_segments(pointer)
  if segments.length() == 0 {
    raise pointer_error(0)
  }
  let parent_pointer = parent_of(segments)
  let parent = match self.get_pointer(parent_pointer) {
    Some(found) => found
    None => raise pointer_error(0)
  }
  let members = parent.children()
  let mut index = -1
  let mut probe = 0
  while probe < members.length() {
    if members[probe].index == target.index {
      index = probe
    }
    probe = probe + 1
  }
  if index < 0 {
    raise pointer_error(0)
  }
  let is_object = parent.is_object()
  let member_start = if is_object {
    match members[index].key_span() {
      Some(key) => key.start - 1
      None => members[index].span().start
    }
  } else {
    members[index].span().start
  }
  let member_end = members[index].span().end
  let (cut_start, cut_end) = if index + 1 < members.length() {
    // Cut up to the next member: the comma and any space between them go too.
    let next_start = if is_object {
      match members[index + 1].key_span() {
        Some(key) => key.start - 1
        None => members[index + 1].span().start
      }
    } else {
      members[index + 1].span().start
    }
    (member_start, next_start)
  } else if index > 0 {
    // Last member: reach back over the comma that preceded it instead.
    (members[index - 1].span().end, member_end)
  } else {
    (member_start, member_end)
  }
  let n = self.src.length()
  let buffer = Buffer::Buffer()
  buffer.write_bytesview(self.src.unsafe_view(start=0, end=cut_start))
  buffer.write_bytesview(self.src.unsafe_view(start=cut_end, end=n))
  buffer.to_bytes()
}

///|
fn parent_of(segments : Array[String]) -> String {
  let buffer = Buffer::Buffer()
  let mut k = 0
  while k < segments.length() - 1 {
    buffer.write_byte(b'/')
    buffer.write_bytesview(escape_segment(segments[k]))
    k = k + 1
  }
  @utf8.decode_lossy(buffer.to_bytes())
}

///|
fn escape_segment(segment : String) -> Bytes {
  let buffer = Buffer::Buffer()
  let bytes = @utf8.encode(segment)
  let mut i = 0
  while i < bytes.length() {
    let c = byte_at(bytes, i)
    if c == C_TILDE {
      buffer.write_bytesview(b"~0")
    } else if c == C_SLASH {
      buffer.write_bytesview(b"~1")
    } else {
      buffer.write_byte(c.to_byte())
    }
    i = i + 1
  }
  buffer.to_bytes()
}
