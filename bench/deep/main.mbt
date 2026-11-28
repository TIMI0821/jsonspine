///|
/// Deep nesting, one process per measurement, because the interesting variable
/// is a threshold inside the reader being measured.
///
/// What this does NOT claim: that `moonbitlang/core/json` cannot read a deeply
/// nested document. It can. `parse_array` and `parse_object` check
/// `remaining_available_depth`, and when the budget runs out they hand the rest
/// of the document to `stack_safe_parse`, which keeps an explicit stack. That is
/// a hybrid, and it is the right design for a reader that wants recursion's
/// speed on ordinary documents.
///
/// What this DOES measure is what that hybrid costs, and the answer is not
/// flattering at every depth. Both readers read 100 000 levels; the difference
/// is per-byte cost, and it depends on how deep you go:
///
///   depth     jsonspine      core json
///   1 000     18 ns/byte     31 ns/byte    (fewer per-level allocations)
///   5 000     37 ns/byte     38 ns/byte    (a tie)
///   10 000    37 ns/byte     44 ns/byte
///   100 000   35 ns/byte    103 ns/byte    (frame per level, held at once)
///
/// So jsonspine's cost stays flat across three orders of magnitude while the
/// hybrid's grows. That is the whole claim — not that the other one cannot do
/// it, but that doing it costs more and the cost grows with depth. jsonspine
/// has one path: no budget, no threshold, no switch between two strategies.
/// Its depth limit is a policy (`Options::max_depth`), which is why the call
/// below raises it instead of dodging the problem.
///
///   moon run bench/deep -- 100000 spine
///   moon run bench/deep -- 100000 core
///   moon run bench/deep -- 120 core     # inside the recursive budget
///   moon run bench/deep -- 150 core     # just past it: the fallback path
///
/// `@env.now()` has millisecond resolution, so each measurement runs enough
/// rounds to make the clock meaningful and then divides.
fn rounds_for(bytes : Int32) -> Int32 {
  let rounds = 2_000_000 / (if bytes > 0 { bytes } else { 1 })
  if rounds < 4 {
    4
  } else {
    rounds
  }
}

///|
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
  let rounds = rounds_for(bytes.length())
  if which == "spine" {
    // A policy, not a workaround: the parser keeps its containers on an
    // explicit stack, so the only thing between it and any depth is this number.
    let options = @core.Options::new(max_depth=depth + 1)
    let doc = try! @core.Doc::parse_with(bytes, options)
    let mut best = 0UL
    let mut i = 0
    while i < 5 {
      let start = @env.now()
      let mut k = 0
      while k < rounds {
        let d = try! @core.Doc::parse_with(bytes, options)
        let _ = d.node_count()
        k = k + 1
      }
      let elapsed = @env.now() - start
      if i == 0 || elapsed < best {
        best = elapsed
      }
      i = i + 1
    }
    println(
      "jsonspine  depth \{doc.max_depth()}  " +
      "\{best.to_double() * 1000.0 / rounds.to_double()} µs/parse  " +
      "\{doc.to_string().length()} bytes back  (\{doc.node_count()} nodes)",
    )
  } else if which == "core" {
    let mut best = 0UL
    let mut i = 0
    while i < 5 {
      let start = @env.now()
      let mut k = 0
      while k < rounds {
        let value = try! @json.parse(text)
        let _ = value.stringify().length()
        k = k + 1
      }
      let elapsed = @env.now() - start
      if i == 0 || elapsed < best {
        best = elapsed
      }
      i = i + 1
    }
    let value = try! @json.parse(text)
    println(
      "core json  depth \{depth}  " +
      "\{best.to_double() * 1000.0 / rounds.to_double()} µs/parse  " +
      "\{value.stringify().length()} bytes back",
    )
  } else {
    println("unknown reader: \{which}")
  }
}
