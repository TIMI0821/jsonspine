///|
/// Every way a document can be refused, one test per kind. A caller that wants
/// to repair a file needs the reason to be specific, so each of these asserts
/// on the text `Show` produces.
test "an empty document" {
  assert_eq(contains(error_of(""), "unexpected end of input"), true)
}

///|
test "a document of nothing but space" {
  assert_eq(contains(error_of("   \n\t "), "unexpected end of input"), true)
}

///|
test "a byte that cannot start a value" {
  assert_eq(contains(error_of("]"), "expected a value"), true)
  assert_eq(contains(error_of("'a'"), "expected a value"), true)
  assert_eq(contains(error_of("{'a':1}"), "expected a string key"), true)
}

///|
test "a number that is not one" {
  for
    bad in [
      "01", "-", "1.", ".5", "+1", "1e", "1e+", "0x10", "Infinity", "NaN", "--1",
    ] {
    assert_eq(error_of(bad) != "", true)
  }
}

///|
test "a missing colon" {
  assert_eq(contains(error_of("{\"a\" 1}"), "expected ':' after a key"), true)
}

///|
test "a missing comma" {
  assert_eq(
    contains(
      error_of("{\"a\":1 \"b\":2}"),
      "expected ',' or the end of the container",
    ),
    true,
  )
  assert_eq(
    contains(error_of("[1 2]"), "expected ',' or the end of the container"),
    true,
  )
}

///|
test "trailing commas are not values" {
  assert_eq(contains(error_of("[1,]"), "expected a value"), true)
  assert_eq(contains(error_of("{\"a\":1,}"), "expected a string key"), true)
}

///|
test "content after the document" {
  assert_eq(contains(error_of("1 2"), "trailing content"), true)
  assert_eq(contains(error_of("{} {}"), "trailing content"), true)
}

///|
test "a document that ends inside a container" {
  assert_eq(contains(error_of("["), "unexpected end of input"), true)
  assert_eq(contains(error_of("{\"a\":1"), "unexpected end of input"), true)
  assert_eq(contains(error_of("{\"a\""), "unexpected end of input"), true)
}

///|
test "escape sequences" {
  assert_eq(contains(error_of("\"a\\qb\""), "unknown escape sequence"), true)
  assert_eq(contains(error_of("\"a\\u12\""), "malformed"), true)
  assert_eq(contains(error_of("\"a\\u12G4\""), "malformed"), true)
}

///|
test "an unescaped control byte" {
  assert_eq(
    contains(error_of("\"a\u{0001}b\""), "unescaped control byte"),
    true,
  )
  assert_eq(contains(error_of("\"a\nb\""), "unescaped control byte"), true)
}

///|
test "an unterminated string" {
  assert_eq(contains(error_of("\"abc"), "unterminated string"), true)
  assert_eq(contains(error_of("\"abc\\"), "unterminated string"), true)
}

///|
test "invalid UTF-8 is refused" {
  let raw = Bytes::from_array([b'"', b'\xFF', b'"'])
  let reported = try {
    @core.Doc::parse(raw) |> ignore
    ""
  } catch {
    e => e.message()
  }
  assert_eq(contains(reported, "invalid UTF-8"), true)
  // A truncated multi-byte sequence is invalid as well.
  let short = Bytes::from_array([b'"', b'\xE4', b'\xB8', b'"'])
  let reported_short = try {
    @core.Doc::parse(short) |> ignore
    ""
  } catch {
    e => e.message()
  }
  assert_eq(contains(reported_short, "invalid UTF-8"), true)
}

///|
test "UTF-8 can be waved through when the caller vouches for it" {
  let doc = @core.Doc::parse_with(
    b"\"ok\"",
    @core.Options::new(validate_utf8=false),
  )
  assert_eq(doc.root().as_string(), Some("ok"))
}

///|
test "duplicate keys" {
  let reported = error_of_with(
    "{\"a\":1,\"a\":2}",
    @core.Options::new(reject_duplicate_keys=true),
  )
  assert_eq(contains(reported, "duplicate object key"), true)
}

///|
test "the depth limit is a limit, not the stack" {
  let deep = "[[[[[]]]]]"
  assert_eq(
    contains(
      error_of_with(deep, @core.Options::new(max_depth=3)),
      "nesting deeper",
    ),
    true,
  )
  assert_eq(error_of_with(deep, @core.Options::new(max_depth=5)), "")
}

///|
/// A malformed number has to be reported as one. `01` is the case that used to
/// slip through: the `0` scanned as a complete number and the `1` was reported
/// as trailing content, which sends a caller looking for a structural problem
/// that is not there.
test "a malformed number says so, not something else" {
  assert_eq(contains(error_of("1."), "malformed number"), true)
  assert_eq(contains(error_of("1e"), "malformed number"), true)
  assert_eq(contains(error_of(".5"), "expected a value"), true)
  assert_eq(contains(error_of("01"), "malformed number"), true)
  // The offset is the offending digit, not the start of the literal.
  assert_eq(contains(error_of("01"), "byte 1"), true)
  assert_eq(contains(error_of("007"), "malformed number"), true)
}

///|
/// A pointer that is not one is its own kind of refusal, distinct from "the
/// document is bad": a caller repairing a request needs to tell them apart.
test "a pointer that is not a pointer" {
  let no_leading_slash = try {
    @core.pointer_segments("a/b") |> ignore
    ""
  } catch {
    e => e.message()
  }
  assert_eq(contains(no_leading_slash, "not a JSON Pointer"), true)
  let bad_escape = try {
    @core.pointer_segments("/a/~2") |> ignore
    ""
  } catch {
    e => e.message()
  }
  assert_eq(contains(bad_escape, "not a JSON Pointer"), true)
}

///|
test "errors carry a line and a column" {
  let reported = error_of("{\n  \"a\": 1,\n  \"b\": ,\n}")
  assert_eq(contains(reported, "3:8"), true)
}

///|
test "the offset points at the byte that was wrong" {
  let reported = error_of("{\"a\" 1}")
  // The space after the key is at byte 4, so the reader reports byte 5.
  assert_eq(contains(reported, "byte 5"), true)
}
