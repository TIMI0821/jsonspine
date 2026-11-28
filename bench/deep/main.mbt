///|
/// The nesting measurement, isolated in its own process because the comparison
/// ends in a trap: a reader that recurses dies with a stack overflow, and a
/// dead process cannot report its own death.
///
///   moon run bench/deep -- 100000 spine   # prints the time, exit 0
///   moon run bench/deep -- 100000 core    # aborts, non-zero exit
fn main {
  let args = @env.args()
  if args.length() < 3 {
    println("usage: moon run bench/deep -- <depth> <spine|core>")
    return
  }
  let depth = try! @string.parse_int(args[1])
  let which = args[2]
  let text = "[".repeat(depth) + "]".repeat(depth)
  let bytes = @utf8.encode(text)
  if which == "spine" {
    let start = @env.now()
    let doc = try! @core.Doc::parse_with(
      bytes,
      @core.Options::new(max_depth=depth + 1),
    )
    let elapsed = @env.now() - start
    println(
      "jsonspine: depth \{doc.max_depth()}, \{doc.node_count()} nodes, " +
      "\{elapsed} ms, printed back to \{doc.to_string().length()} bytes",
    )
  } else {
    let start = @env.now()
    let value = try! @json.parse(text, max_nesting_depth=depth + 1)
    let elapsed = @env.now() - start
    println(
      "core json: read in \{elapsed} ms (\{value.stringify().length()} bytes)",
    )
  }
}
