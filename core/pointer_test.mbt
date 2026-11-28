///|
/// JSON Pointer: turning a path into the value it names.
fn segments_of(pointer : String) -> Array[String] {
  @core.pointer_segments(pointer) catch {
    _ => []
  }
}

///|
test "tokens split on slash" {
  assert_eq(segments_of(""), [])
  assert_eq(segments_of("/a"), ["a"])
  assert_eq(segments_of("/a/b"), ["a", "b"])
  assert_eq(segments_of("/a/0/b"), ["a", "0", "b"])
}

///|
test "the empty token names the empty key" {
  assert_eq(segments_of("/"), [""])
  assert_eq(segments_of("//"), ["", ""])
  assert_eq(segments_of("/a/"), ["a", ""])
}

///|
test "escapes are unescaped once, left to right" {
  assert_eq(segments_of("/a~1b"), ["a/b"])
  assert_eq(segments_of("/a~0b"), ["a~b"])
  assert_eq(segments_of("/~01"), ["~1"])
  assert_eq(segments_of("/a~0~1b"), ["a~/b"])
}

///|
test "a pointer must start with a slash and use known escapes" {
  assert_eq(segments_of("a") == [], true)
  assert_eq(segments_of("#/a") == [], true)
  assert_eq(segments_of("/a~2b") == [], true)
  assert_eq(segments_of("/a~") == [], true)
}

///|
test "following a pointer" {
  let doc = @core.Doc::parse_string(
    "{\"a\":[10,{\"b\":true}],\"c\":{\"\":null},\"d\":\"x/y\"}",
  )
  assert_eq(doc.get_pointer("/a/0").unwrap().as_int(), Some(10))
  assert_eq(doc.get_pointer("/a/1/b").unwrap().as_bool(), Some(true))
  assert_eq(doc.get_pointer("/c/").unwrap().is_null(), true)
  assert_eq(doc.get_pointer("/d").unwrap().as_string(), Some("x/y"))
  assert_eq(doc.has_pointer("/a~1b"), false)
  assert_eq(doc.get_pointer("").unwrap().len(), 3)
}

///|
test "a pointer that names nothing" {
  let doc = @core.Doc::parse_string("{\"a\":[1]}")
  assert_eq(doc.has_pointer("/b"), false)
  assert_eq(doc.has_pointer("/a/1"), false)
  assert_eq(doc.has_pointer("/a/-"), false)
  assert_eq(doc.has_pointer("/a/01"), false)
  assert_eq(doc.has_pointer("/a/0/b"), false)
}

///|
test "has_pointer answers the same question" {
  let doc = @core.Doc::parse_string("{\"a\":1}")
  assert_eq(doc.has_pointer("/a"), true)
  assert_eq(doc.has_pointer("/b"), false)
}
