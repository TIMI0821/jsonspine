///|
/// Writing a document back out. There are two modes and they answer different
/// questions: `to_bytes` returns the input untouched (the shortest possible
/// writer), and `to_string` walks the arena and prints a canonical form, which
/// is what a caller wants when the value, not the file, is the point.
///
/// The walk is iterative for the same reason the parse is: a document that
/// nests 200 000 deep must not print with 200 000 frames of stack.

///|
fn write_open(buffer : Buffer, nodes : Array[Int32], index : Int32) -> Unit {
  let kind = lane(nodes, index, F_KIND)
  if kind == K_ARRAY {
    buffer.write_byte(b'[')
  } else if kind == K_OBJECT {
    buffer.write_byte(b'{')
  } else if kind == K_TRUE {
    buffer.write_bytesview(b"true")
  } else if kind == K_FALSE {
    buffer.write_bytesview(b"false")
  } else if kind == K_NULL {
    buffer.write_bytesview(b"null")
  }
}

///|
fn write_close(buffer : Buffer, nodes : Array[Int32], index : Int32) -> Unit {
  let kind = lane(nodes, index, F_KIND)
  if kind == K_ARRAY {
    buffer.write_byte(b']')
  } else if kind == K_OBJECT {
    buffer.write_byte(b'}')
  }
}

///|
fn write_raw(buffer : Buffer, src : Bytes, start : Int32, end : Int32) -> Unit {
  buffer.write_bytesview(src.unsafe_view(start~, end~))
}

///|
fn write_indent(buffer : Buffer, level : Int32, width : Int32) -> Unit {
  buffer.write_byte(b'\n')
  let mut k = 0
  let total = level * width
  while k < total {
    buffer.write_byte(b' ')
    k = k + 1
  }
}

///|
/// Print the visible form of one node: its key if it is a member, then the
/// value itself. Scalars are copied from the source, never re-rendered.
fn write_node(buffer : Buffer, doc : Doc, index : Int32, pretty : Bool) -> Unit {
  let nodes = doc.nodes
  let key_start = lane(nodes, index, F_KEY_START)
  if key_start >= 0 {
    buffer.write_byte(b'"')
    write_raw(buffer, doc.src, key_start, lane(nodes, index, F_KEY_END))
    buffer.write_byte(b'"')
    buffer.write_byte(b':')
    if pretty {
      buffer.write_byte(b' ')
    }
  }
  let kind = lane(nodes, index, F_KIND)
  if kind == K_STRING {
    buffer.write_byte(b'"')
    write_raw(
      buffer,
      doc.src,
      lane(nodes, index, F_START) + 1,
      lane(nodes, index, F_END) - 1,
    )
    buffer.write_byte(b'"')
  } else if kind == K_NUMBER {
    write_raw(
      buffer,
      doc.src,
      lane(nodes, index, F_START),
      lane(nodes, index, F_END),
    )
  } else {
    write_open(buffer, nodes, index)
  }
}

///|
fn emit(buffer : Buffer, doc : Doc, pretty : Bool, width : Int32) -> Unit {
  let nodes = doc.nodes
  let stack_nodes : Array[Int32] = []
  let stack_cursor : Array[Int32] = []
  let mut cur = doc.root
  write_node(buffer, doc, cur, pretty)
  // `descend` says whether `cur` has just been printed and may have children
  // to visit. After a container closes we must not descend into it again — it
  // is finished, and the next step is its own next sibling.
  let mut descend = true
  while true {
    if descend {
      let first = lane(nodes, cur, F_FIRST)
      if first != -1 {
        stack_nodes.push(cur)
        stack_cursor.push(first)
        if pretty {
          write_indent(buffer, stack_nodes.length(), width)
        }
        cur = first
        write_node(buffer, doc, cur, pretty)
        continue
      }
      // A container with no members closes here; a scalar has nothing to close.
      write_close(buffer, nodes, cur)
      descend = false
    }
    if stack_nodes.length() == 0 {
      break
    }
    let top = stack_nodes.length() - 1
    let parent = stack_nodes[top]
    let next = lane(nodes, stack_cursor[top], F_NEXT)
    if next != -1 {
      buffer.write_byte(b',')
      if pretty {
        write_indent(buffer, stack_nodes.length(), width)
      }
      stack_cursor[top] = next
      cur = next
      write_node(buffer, doc, cur, pretty)
      descend = true
      continue
    }
    stack_nodes.pop() |> ignore
    stack_cursor.pop() |> ignore
    if pretty && lane(nodes, parent, F_FIRST) != -1 {
      write_indent(buffer, stack_nodes.length(), width)
    }
    write_close(buffer, nodes, parent)
    cur = parent
    descend = false
  }
}

///|
/// The document in canonical compact JSON. Number literals are copied from the
/// source, never re-rendered, so no digit and no exponent is lost.
pub fn Doc::to_string(self : Doc) -> String {
  let buffer = Buffer::Buffer()
  emit(buffer, self, false, 0)
  @utf8.decode_lossy(buffer.to_bytes())
}

///|
/// The document with two-space indentation.
pub fn Doc::to_pretty_string(self : Doc, indent? : Int32) -> String {
  let width = indent.unwrap_or(2)
  let buffer = Buffer::Buffer()
  emit(buffer, self, true, width)
  @utf8.decode_lossy(buffer.to_bytes())
}

///|
/// True when the document prints itself without any rewriting: every byte
/// between the first and the last non-space byte is reproduced as it was, and
/// only surrounding whitespace differs. This is the check the round-trip tests
/// assert, and the reason `to_bytes` exists.
pub fn Doc::is_verbatim(self : Doc) -> Bool {
  let src = self.src
  let n = src.length()
  let mut i = 0
  while i < n && is_ws(byte_at(src, i)) {
    i = i + 1
  }
  let mut j = n
  while j > i && is_ws(byte_at(src, j - 1)) {
    j = j - 1
  }
  let canonical = self.to_string()
  canonical == @utf8.decode_lossy(src.unsafe_view(start=i, end=j))
}
