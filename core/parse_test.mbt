///|
/// What a document is worth: the reading side of the kernel.
fn parse_ok(text : String) -> @core.Doc raise {
  @core.Doc::parse_string(text)
}

///|
fn error_of(text : String) -> String {
  try {
    @core.Doc::parse_string(text) |> ignore
    ""
  } catch {
    e => e.message()
  }
}

///|
test "scalars at the root" {
  assert_eq(@core.Doc::parse_string("null").root().is_null(), true)
  assert_eq(@core.Doc::parse_string("true").root().as_bool(), Some(true))
  assert_eq(@core.Doc::parse_string("false").root().as_bool(), Some(false))
  assert_eq(@core.Doc::parse_string("\"hi\"").root().as_string(), Some("hi"))
  assert_eq(@core.Doc::parse_string("42").root().as_int(), Some(42))
  assert_eq(@core.Doc::parse_string("-0").root().as_int(), Some(0))
  assert_eq(@core.Doc::parse_string("1.5").root().as_double(), Some(1.5))
}

///|
test "surrounding whitespace is not content" {
  let doc = parse_ok(" \t\r\n {\"a\" : [ 1 , 2 ] } \n ")
  assert_eq(doc.root().is_object(), true)
  assert_eq(doc.root().len(), 1)
  assert_eq(doc.root().get("a").unwrap().len(), 2)
}

///|
test "nested containers keep order and arity" {
  let doc = parse_ok("{\"xs\":[1,[2,[3]]],\"y\":{\"z\":null}}")
  let root = doc.root()
  assert_eq(root.len(), 2)
  let xs = root.get("xs").unwrap()
  assert_eq(xs.len(), 2)
  assert_eq(xs.at(0).unwrap().as_int(), Some(1))
  let inner = xs.at(1).unwrap()
  assert_eq(inner.at(1).unwrap().at(0).unwrap().as_int(), Some(3))
  assert_eq(root.get("y").unwrap().get("z").unwrap().is_null(), true)
}

///|
test "empty containers" {
  assert_eq(parse_ok("[]").root().len(), 0)
  assert_eq(parse_ok("{}").root().len(), 0)
  assert_eq(parse_ok("[[],{},[{}]]").root().at(0).unwrap().len(), 0)
}

///|
test "numbers are kept as written" {
  let doc = parse_ok("[0,-0,1e3,1E-3,1.250,-12.5e+7,1e400]")
  let root = doc.root()
  assert_eq(root.at(2).unwrap().number_text(), Some("1e3"))
  assert_eq(root.at(3).unwrap().number_text(), Some("1E-3"))
  assert_eq(root.at(4).unwrap().number_text(), Some("1.250"))
  assert_eq(root.at(5).unwrap().number_text(), Some("-12.5e+7"))
  // 1e400 overflows a double, but it is still a legal literal and is kept.
  assert_eq(root.at(6).unwrap().number_text(), Some("1e400"))
}

///|
test "integers beyond the double range stay exact" {
  let doc = parse_ok("[9223372036854775807,12345678901234567890]")
  let root = doc.root()
  assert_eq(root.at(0).unwrap().as_int64(), Some(9223372036854775807L))
  // Twenty digits: a double would end in 1680, the text ends in 7890.
  assert_eq(root.at(1).unwrap().number_text(), Some("12345678901234567890"))
  assert_eq(root.at(1).unwrap().as_int64(), None)
}

///|
test "strings decode escapes and keys keep their bytes" {
  let doc = parse_ok("{\"a\\tb\":\"line\\nbreak \\u00e9 \\ud83d\\ude00\"}")
  let root = doc.root()
  let child = root.children()[0]
  assert_eq(child.key(), Some("a\tb"))
  assert_eq(child.as_string(), Some("line\nbreak é 😀"))
}

///|
test "a byte order mark is not a value" {
  assert_eq(error_of("\u{FEFF}{}") != "", true)
}

///|
test "an apostrophe is not a quote" {
  let doc = parse_ok("{\"it's\":1}")
  assert_eq(doc.root().get("it's").unwrap().as_int(), Some(1))
}

///|
test "duplicate keys are kept, last one wins" {
  let doc = parse_ok("{\"a\":1,\"a\":2}")
  assert_eq(doc.root().len(), 2)
  assert_eq(doc.root().get("a").unwrap().as_int(), Some(2))
}

///|
test "duplicate keys can be refused" {
  let refused = error_of_with(
    "{\"a\":1,\"a\":2}",
    @core.Options::new(reject_duplicate_keys=true),
  )
  assert_eq(contains(refused, "duplicate object key"), true)
  // The same document without the option parses.
  assert_eq(parse_ok("{\"a\":1,\"a\":2}").root().len(), 2)
}

///|
fn error_of_with(text : String, options : @core.Options) -> String {
  try {
    @core.Doc::parse_with(@utf8.encode(text), options) |> ignore
    ""
  } catch {
    e => e.message()
  }
}

///|
fn contains(haystack : String, needle : String) -> Bool {
  haystack.contains(needle)
}

///|
test "keys may be empty and may repeat across objects" {
  let doc = parse_ok("{\"\":{\"\":1},\"b\":{\"a\":2}}")
  assert_eq(doc.root().get("").unwrap().get("").unwrap().as_int(), Some(1))
  assert_eq(doc.root().get("b").unwrap().get("a").unwrap().as_int(), Some(2))
}

///|
test "the document keeps how many nodes and how deep" {
  let doc = parse_ok("{\"a\":[1,{\"b\":2}]}")
  assert_eq(doc.node_count(), 5)
  assert_eq(doc.max_depth(), 3)
  assert_eq(doc.bytes(), 17)
}

///|
test "a literal document reads back byte for byte" {
  let text = "{\n  \"a\": 1,\n  \"b\": [true, null]\n}\n"
  let doc = parse_ok(text)
  assert_eq(@utf8.decode_lossy(doc.to_bytes()), text)
}

///|
test "reading a string input matches reading its bytes" {
  let text = "{\"k\":\"值\"}"
  let from_string = @core.Doc::parse_string(text)
  let from_bytes = @core.Doc::parse(@utf8.encode(text))
  assert_eq(from_string.to_string(), from_bytes.to_string())
}
