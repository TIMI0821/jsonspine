///|
/// Editing in place: the point is not the new value, it is everything that was
/// left alone.
test "setting a value keeps every other byte" {
  let text = "{\n  \"a\": 1,\n  \"b\": [1, 2],\n  \"c\": 1.250\n}\n"
  let doc = @core.Doc::parse_string(text)
  let edited = doc.set_pointer("/a", b"42")
  assert_eq(
    @utf8.decode_lossy(edited),
    "{\n  \"a\": 42,\n  \"b\": [1, 2],\n  \"c\": 1.250\n}\n",
  )
}

///|
test "setting an array element" {
  let doc = @core.Doc::parse_string("[1,   2,\t3]")
  let edited = doc.set_pointer("/1", b"20")
  assert_eq(@utf8.decode_lossy(edited), "[1,   20,\t3]")
}

///|
test "setting a container" {
  let doc = @core.Doc::parse_string("{\"a\":1,\"b\":2}")
  let edited = doc.set_pointer("/b", b"{\"x\": [true]}")
  assert_eq(@utf8.decode_lossy(edited), "{\"a\":1,\"b\":{\"x\": [true]}}")
  // And the result is a document, not just text.
  assert_eq(
    @core.Doc::parse(edited).get_pointer("/b/x/0").unwrap().as_bool(),
    Some(true),
  )
}

///|
test "setting the root replaces the whole document" {
  let doc = @core.Doc::parse_string("  {\"a\":1}  ")
  let edited = doc.set_pointer("", b"[2]")
  assert_eq(@utf8.decode_lossy(edited), "  [2]  ")
}

///|
test "a replacement that is not JSON is refused" {
  let doc = @core.Doc::parse_string("{\"a\":1}")
  let refused = try {
    let _ = doc.set_pointer("/a", b"{oops}")
    false
  } catch {
    _ => true
  }
  assert_eq(refused, true)
}

///|
test "setting a path that does not exist is refused" {
  let doc = @core.Doc::parse_string("{\"a\":1}")
  let refused = try {
    let _ = doc.set_pointer("/b", b"1")
    false
  } catch {
    _ => true
  }
  assert_eq(refused, true)
}

///|
test "a string value can be written from a MoonBit string" {
  let doc = @core.Doc::parse_string("{\"a\":1}")
  let edited = doc.set_pointer_string("/a", "\"拼音：值\"")
  assert_eq(@utf8.decode_lossy(edited), "{\"a\":\"拼音：值\"}")
}

///|
test "removing a member keeps the document valid" {
  let doc = @core.Doc::parse_string("{\"a\":1,\"b\":2,\"c\":3}")
  let after_b = @core.Doc::parse(doc.remove_pointer("/b"))
  assert_eq(after_b.root().len(), 2)
  assert_eq(after_b.root().get("a").unwrap().as_int(), Some(1))
  assert_eq(after_b.root().get("c").unwrap().as_int(), Some(3))
  assert_eq(after_b.has_pointer("/b"), false)
}

///|
test "removing the last member leaves no trailing comma" {
  let doc = @core.Doc::parse_string("[1, 2, 3]")
  let edited = doc.remove_pointer("/2")
  assert_eq(@utf8.decode_lossy(edited), "[1, 2]")
  assert_eq(@core.Doc::parse(edited).root().len(), 2)
}

///|
test "removing the first member leaves no leading comma" {
  let doc = @core.Doc::parse_string("[1, 2, 3]")
  let edited = doc.remove_pointer("/0")
  assert_eq(@utf8.decode_lossy(edited), "[2, 3]")
  assert_eq(@core.Doc::parse(edited).root().len(), 2)
}

///|
test "removing the only member empties the container" {
  let doc = @core.Doc::parse_string("{\"a\":1}")
  assert_eq(@utf8.decode_lossy(doc.remove_pointer("/a")), "{}")
}

///|
test "an edit leaves the source document untouched" {
  let text = "{\"a\":1}"
  let doc = @core.Doc::parse_string(text)
  let _ = doc.set_pointer("/a", b"2")
  assert_eq(@utf8.decode_lossy(doc.to_bytes()), text)
  assert_eq(doc.get_pointer("/a").unwrap().as_int(), Some(1))
}
