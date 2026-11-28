///|
/// The claim this library makes about nesting is not "a bigger number than the
/// next library"; it is that the number is a policy, not the stack. The parse
/// keeps its open containers in an array, so depth costs heap, and a reader
/// that never recurses cannot overflow.
test "one hundred thousand levels of array" {
  let depth = 100_000
  let text = "[".repeat(depth) + "]".repeat(depth)
  let doc = @core.Doc::parse_with(
    @utf8.encode(text),
    @core.Options::new(max_depth=depth + 1),
  )
  assert_eq(doc.max_depth(), depth)
  assert_eq(doc.node_count(), depth)
  // Writing it back is iterative too: same document, same length.
  assert_eq(doc.to_string().length(), text.length())
}

///|
test "one hundred thousand levels of object" {
  let depth = 100_000
  let builder = StringBuilder()
  let mut k = 0
  while k < depth {
    builder.write_string("{\"a\":")
    k = k + 1
  }
  builder.write_string("1")
  k = 0
  while k < depth {
    builder.write_string("}")
    k = k + 1
  }
  let text = builder.to_string()
  let doc = @core.Doc::parse_with(
    @utf8.encode(text),
    @core.Options::new(max_depth=depth + 1),
  )
  assert_eq(doc.max_depth(), depth)
  assert_eq(doc.to_string().length(), text.length())
}

///|
test "the default limit is 512 and says so" {
  let deep = "[".repeat(600) + "]".repeat(600)
  let reported = try {
    @core.Doc::parse_string(deep) |> ignore
    ""
  } catch {
    e => e.message()
  }
  assert_eq(contains(reported, "nesting deeper"), true)
  let at_limit = "[".repeat(512) + "]".repeat(512)
  assert_eq(@core.Doc::parse_string(at_limit).max_depth(), 512)
}
