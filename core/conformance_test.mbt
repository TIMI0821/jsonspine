///|
/// A conformance table. Half of these are documents any reader must accept,
/// half are documents any reader must refuse; a reader that gets one wrong is
/// wrong in a way a caller will eventually hit, which is why they are here as
/// data rather than as prose in a README.
fn accepted() -> Array[String] {
  [
    "0", "-0", "1", "-1", "1e1", "1E+1", "1e-1", "0.5", "-0.0", "1234567890", "9223372036854775807",
    "12345678901234567890", "1e400", "\"\"", "\"a\"", "\"\\\"\"", "\"\\\\\"", "\"\\/\"",
    "\"\\b\\f\\n\\r\\t\"", "\"\\u0000\"", "\"\\uD834\\uDD1E\"", "\"\\\\u0041\"",
    "\"日本語\"", "\"\u{10FFFF}\"", "true", "false", "null", "[]", "{}", "[[]]",
    "[{}]", "{\"a\":{}}", "[1,2,3]", "{\"a\":1,\"b\":2}", "{\"a\":1,\"a\":2}", "{\"\":0}",
    "[[[[[[[[[[1]]]]]]]]]]", "  {  }  ", "\n[\n]\n", "\t{\"a\"\t:\t1\t}", "[true,false,null]",
    "{\"a\":[{\"b\":[{\"c\":0}]}]}",
  ]
}

///|
fn rejected() -> Array[String] {
  [
    "", " ", "\t\n", "]", "}", ",", ":", "'a'", "\"a", "{\"a\"}", "{\"a\":}", "{\"a\":1,}",
    "[1,]", "[,1]", "[1,,2]", "{,}", "{\"a\" 1}", "{\"a\":1 \"b\":2}", "{\"a\":1}}",
    "01", "1.", ".1", "+1", "1e", "1e+", "0x1", "NaN", "Infinity", "-", "--1", "\"a\tb\"",
    "\"a\nb\"", "\"\\x\"", "\"\\u12\"", "\"\\uZZZZ\"", "tru", "nulll", "true1", "{} {}",
    "1 1", "[1] extra", "undefined", "[1,2", "{\"a\":1", "{\"a\":1,\"b\"}", "[\"a\":1]",
    "{\"a\"::1}",
  ]
}

///|
test "documents that must be accepted" {
  for text in accepted() {
    let parsed = try {
      let doc = @core.Doc::parse_string(text)
      doc.to_bytes().length() > 0
    } catch {
      _ => false
    }
    assert_eq(parsed, true)
  }
}

///|
test "documents that must be refused" {
  for text in rejected() {
    let refused = try {
      @core.Doc::parse_string(text) |> ignore
      false
    } catch {
      _ => true
    }
    assert_eq(refused, true)
  }
}

///|
test "every accepted document survives a write and a re-read" {
  for text in accepted() {
    let doc = @core.Doc::parse_string(text)
    let printed = doc.to_string()
    let again = @core.Doc::parse_string(printed)
    assert_eq(again.to_string(), printed)
  }
}

///|
test "every accepted document parses the same under the core JSON reader" {
  for text in accepted() {
    let doc = @core.Doc::parse_string(text)
    // Compare values, not spellings: our own output is re-read by @json and
    // must be the same value the original text denoted.
    let ours = @json.parse(doc.to_string())
    let theirs = @json.parse(text)
    assert_eq(ours, theirs)
  }
}
