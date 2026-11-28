///|
/// The document is a flat arena of `Int` lanes, not a tree of objects: eight
/// lanes per node, in one `Array[Int]`. Nothing in here allocates per node and
/// nothing recurses, so a document 200 000 levels deep costs the same stack as
/// a document one level deep.
///
/// lane 0 kind, 1 start, 2 end, 3 key start, 4 key end, 5 first child,
/// 6 next sibling, 7 child count.
const STRIDE : Int32 = 8

///|
const F_KIND : Int32 = 0

///|
const F_START : Int32 = 1

///|
const F_END : Int32 = 2

///|
const F_KEY_START : Int32 = 3

///|
const F_KEY_END : Int32 = 4

///|
const F_FIRST : Int32 = 5

///|
const F_NEXT : Int32 = 6

///|
const F_COUNT : Int32 = 7

///|
const K_NULL : Int32 = 0

///|
const K_FALSE : Int32 = 1

///|
const K_TRUE : Int32 = 2

///|
const K_NUMBER : Int32 = 3

///|
const K_STRING : Int32 = 4

///|
const K_ARRAY : Int32 = 5

///|
const K_OBJECT : Int32 = 6

///|
/// A parsed document: the bytes it was read from, and the arena that indexes
/// them. The source is held, not copied: every value is a pair of offsets into
/// it, so `to_bytes` is a byte-for-byte return of what came in.
pub struct Doc {
  priv src : Bytes
  priv nodes : Array[Int32]
  priv count : Int32
  priv root : Int32
  priv depth : Int32
}

///|
fn add_node(
  nodes : Array[Int32],
  kind : Int32,
  start : Int32,
  finish : Int32,
  key_start : Int32,
  key_end : Int32,
) -> Int32 {
  let index = nodes.length() / STRIDE
  nodes.push(kind)
  nodes.push(start)
  nodes.push(finish)
  nodes.push(key_start)
  nodes.push(key_end)
  nodes.push(-1)
  nodes.push(-1)
  nodes.push(0)
  index
}

///|
fn lane(nodes : Array[Int32], index : Int32, field : Int32) -> Int32 {
  nodes[index * STRIDE + field]
}

///|
fn set_lane(
  nodes : Array[Int32],
  index : Int32,
  field : Int32,
  value : Int32,
) -> Unit {
  nodes[index * STRIDE + field] = value
}

///|
/// Link `child` under the innermost open container, if there is one.
fn attach(
  nodes : Array[Int32],
  stack : Array[Int32],
  lasts : Array[Int32],
  child : Int32,
) -> Unit {
  let depth = stack.length()
  if depth > 0 {
    let parent = stack[depth - 1]
    if lane(nodes, parent, F_FIRST) == -1 {
      set_lane(nodes, parent, F_FIRST, child)
    } else {
      set_lane(nodes, lasts[depth - 1], F_NEXT, child)
    }
    lasts[depth - 1] = child
    set_lane(nodes, parent, F_COUNT, lane(nodes, parent, F_COUNT) + 1)
  }
}

///|
fn key_equal(nodes : Array[Int32], src : Bytes, a : Int32, b : Int32) -> Bool {
  let as_ = lane(nodes, a, F_KEY_START)
  let ae = lane(nodes, a, F_KEY_END)
  let bs = lane(nodes, b, F_KEY_START)
  let be = lane(nodes, b, F_KEY_END)
  if as_ < 0 || bs < 0 || ae - as_ != be - bs {
    return false
  }
  let len = ae - as_
  let mut k = 0
  while k < len {
    if byte_at(src, as_ + k) != byte_at(src, bs + k) {
      return false
    }
    k = k + 1
  }
  true
}

///|
pub fn Doc::parse(src : Bytes) -> Doc raise ParseError {
  Doc::parse_with(src, Options::default())
}

///|
pub fn Doc::parse_string(text : String) -> Doc raise ParseError {
  Doc::parse_with(@utf8.encode(text), Options::default())
}

///|
/// Parse `src` under `opts`. One pass, one arena, no recursion: the open
/// containers live in an explicit stack of node indices.
pub fn Doc::parse_with(src : Bytes, opts : Options) -> Doc raise ParseError {
  let n = src.length()
  let nodes : Array[Int32] = []
  let stack : Array[Int32] = []
  let lasts : Array[Int32] = []
  let mut i = skip_ws(src, 0)
  if i >= n {
    raise make_error(src, UnexpectedEnd, i)
  }
  let mut count = 0
  let mut root = -1
  let mut depth = 0
  let mut mode = 0 // 0 value, 1 after value, 2 key
  let mut key_start = -1
  let mut key_end = -1
  while true {
    if mode == 0 {
      i = skip_ws(src, i)
      if i >= n {
        raise make_error(src, UnexpectedEnd, i)
      }
      let c = byte_at(src, i)
      if c == C_LBRACE || c == C_LBRACKET {
        let kind = if c == C_LBRACE { K_OBJECT } else { K_ARRAY }
        let index = add_node(nodes, kind, i, i + 1, key_start, key_end)
        count = count + 1
        if stack.length() == 0 {
          root = index
        } else {
          attach(nodes, stack, lasts, index)
        }
        if stack.length() + 1 > opts.max_depth {
          raise make_error(src, DepthExceeded, i)
        }
        stack.push(index)
        lasts.push(-1)
        if stack.length() > depth {
          depth = stack.length()
        }
        key_start = -1
        key_end = -1
        let j = skip_ws(src, i + 1)
        if j >= n {
          raise make_error(src, UnexpectedEnd, j)
        }
        let closing = if kind == K_OBJECT { C_RBRACE } else { 0x5D }
        if byte_at(src, j) == closing {
          set_lane(nodes, index, F_END, j + 1)
          i = j + 1
          stack.pop() |> ignore
          lasts.pop() |> ignore
          mode = 1
        } else {
          i = j
          mode = if kind == K_OBJECT { 2 } else { 0 }
        }
      } else if c == C_QUOTE {
        let (after, _cs, _ce, _esc) = scan_string(src, i, opts.validate_utf8)
        let index = add_node(nodes, K_STRING, i, after, key_start, key_end)
        count = count + 1
        i = after
        key_start = -1
        key_end = -1
        if stack.length() == 0 {
          root = index
        } else {
          attach(nodes, stack, lasts, index)
        }
        mode = 1
      } else if c == C_MINUS || is_digit(c) {
        let (after, _end) = scan_number(src, i)
        let index = add_node(nodes, K_NUMBER, i, after, key_start, key_end)
        count = count + 1
        i = after
        key_start = -1
        key_end = -1
        if stack.length() == 0 {
          root = index
        } else {
          attach(nodes, stack, lasts, index)
        }
        mode = 1
      } else if c == 0x74 || c == 0x66 || c == 0x6E {
        let (kind, lit_end) = if c == 0x74 {
          expect(src, i + 1, 0x72, ExpectedValue, i)
          expect(src, i + 2, 0x75, ExpectedValue, i)
          expect(src, i + 3, 0x65, ExpectedValue, i)
          (K_TRUE, i + 4)
        } else if c == 0x66 {
          expect(src, i + 1, 0x61, ExpectedValue, i)
          expect(src, i + 2, 0x6C, ExpectedValue, i)
          expect(src, i + 3, 0x73, ExpectedValue, i)
          expect(src, i + 4, 0x65, ExpectedValue, i)
          (K_FALSE, i + 5)
        } else {
          expect(src, i + 1, 0x75, ExpectedValue, i)
          expect(src, i + 2, 0x6C, ExpectedValue, i)
          expect(src, i + 3, 0x6C, ExpectedValue, i)
          (K_NULL, i + 4)
        }
        let index = add_node(nodes, kind, i, lit_end, key_start, key_end)
        count = count + 1
        i = lit_end
        key_start = -1
        key_end = -1
        if stack.length() == 0 {
          root = index
        } else {
          attach(nodes, stack, lasts, index)
        }
        mode = 1
      } else {
        raise make_error(src, ExpectedValue, i)
      }
    } else if mode == 2 {
      i = skip_ws(src, i)
      if i >= n {
        raise make_error(src, UnexpectedEnd, i)
      }
      if byte_at(src, i) != C_QUOTE {
        raise make_error(src, ExpectedKey, i)
      }
      let (after, cs, ce, _esc) = scan_string(src, i, opts.validate_utf8)
      key_start = cs
      key_end = ce
      i = skip_ws(src, after)
      if i >= n {
        raise make_error(src, UnexpectedEnd, i)
      }
      expect(src, i, C_COLON, ExpectedColon, i)
      i = i + 1
      mode = 0
    } else {
      i = skip_ws(src, i)
      let open = stack.length()
      if open == 0 {
        if i < n {
          raise make_error(src, TrailingContent, i)
        }
        break
      }
      if i >= n {
        raise make_error(src, UnexpectedEnd, i)
      }
      let parent = stack[open - 1]
      let is_object = lane(nodes, parent, F_KIND) == K_OBJECT
      let c = byte_at(src, i)
      if c == 0x2C {
        i = i + 1
        mode = if is_object { 2 } else { 0 }
      } else if (is_object && c == C_RBRACE) || (!is_object && c == 0x5D) {
        set_lane(nodes, parent, F_END, i + 1)
        i = i + 1
        stack.pop() |> ignore
        lasts.pop() |> ignore
        mode = 1
      } else {
        raise make_error(src, ExpectedCommaOrEnd, i)
      }
    }
  }
  if opts.reject_duplicate_keys {
    check_duplicates(nodes, src, root)
  }
  { src, nodes, count, root, depth, }
}

///|
/// Refuse any object that carries the same key twice, at the offset of the
/// second spelling. Run only when the caller asked: it walks every sibling
/// against every earlier one.
fn check_duplicates(
  nodes : Array[Int32],
  src : Bytes,
  root : Int32,
) -> Unit raise ParseError {
  let pending : Array[Int32] = [root]
  let mut k = 1
  while k > 0 {
    k = k - 1
    let index = pending[k]
    pending.pop() |> ignore
    let kind = lane(nodes, index, F_KIND)
    if kind == K_OBJECT {
      let mut child = lane(nodes, index, F_FIRST)
      while child != -1 {
        let mut earlier = lane(nodes, index, F_FIRST)
        while earlier != child {
          if key_equal(nodes, src, earlier, child) {
            raise make_error(src, DuplicateKey, lane(nodes, child, F_KEY_START))
          }
          earlier = lane(nodes, earlier, F_NEXT)
        }
        child = lane(nodes, child, F_NEXT)
      }
    }
    if kind == K_OBJECT || kind == K_ARRAY {
      let mut child = lane(nodes, index, F_FIRST)
      while child != -1 {
        pending.push(child)
        k = k + 1
        child = lane(nodes, child, F_NEXT)
      }
    }
  }
}
