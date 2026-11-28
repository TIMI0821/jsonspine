///|
/// Writing: the canonical form, the pretty form, and the promise that a
/// document read and written back is the document that came in.
test "compact output drops only whitespace" {
  let doc = @core.Doc::parse_string(" { \"a\" : [ 1 , 2 ] , \"b\" : null } ")
  assert_eq(doc.to_string(), "{\"a\":[1,2],\"b\":null}")
}

///|
test "number spelling survives the writer" {
  let doc = @core.Doc::parse_string("[1.250, 1E3, -0, 12345678901234567890]")
  assert_eq(doc.to_string(), "[1.250,1E3,-0,12345678901234567890]")
}

///|
test "string spelling survives the writer" {
  let doc = @core.Doc::parse_string("\"a\\u00e9\\n\\\"b\\\"\"")
  assert_eq(doc.to_string(), "\"a\\u00e9\\n\\\"b\\\"\"")
}

///|
test "pretty output is two spaces by default" {
  let doc = @core.Doc::parse_string("{\"a\":[1,{\"b\":2}],\"c\":{}}")
  let expected = "{\n  \"a\": [\n    1,\n    {\n      \"b\": 2\n    }\n  ],\n  \"c\": {}\n}"
  assert_eq(doc.to_pretty_string(), expected)
}

///|
test "pretty output takes a width" {
  let doc = @core.Doc::parse_string("{\"a\":[1]}")
  assert_eq(
    doc.to_pretty_string(indent=4),
    "{\n    \"a\": [\n        1\n    ]\n}",
  )
}

///|
test "a scalar document prints as one token" {
  assert_eq(@core.Doc::parse_string(" true ").to_string(), "true")
  assert_eq(@core.Doc::parse_string(" 1.0 ").to_string(), "1.0")
  assert_eq(@core.Doc::parse_string(" \"x\" ").to_string(), "\"x\"")
}

///|
test "empty containers print without a line break" {
  assert_eq(@core.Doc::parse_string("{}").to_pretty_string(), "{}")
  assert_eq(@core.Doc::parse_string("[]").to_pretty_string(), "[]")
}

///|
test "the written form parses to the same document" {
  let texts = [
    "{\"a\":1,\"b\":[true,false,null],\"c\":{\"d\":\"e\"}}", "[1,[2,[3,[4]]]]", "{\"n\":-1.5e-9}",
    "\"\\u0041\\u00df\"", "[]", "{}",
  ]
  for text in texts {
    let once = @core.Doc::parse_string(text)
    let twice = @core.Doc::parse_string(once.to_string())
    assert_eq(once.to_string(), twice.to_string())
  }
}

///|
test "is_verbatim agrees with the document" {
  assert_eq(@core.Doc::parse_string("{\"a\":1}").is_verbatim(), true)
  assert_eq(@core.Doc::parse_string("  { \"a\" : 1 }  ").is_verbatim(), false)
  assert_eq(@core.Doc::parse_string("[1,2,3]").is_verbatim(), true)
}
