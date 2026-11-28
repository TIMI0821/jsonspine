///|
/// A benchmark with a stated method: warm up, then run the same closure ten
/// times and report the mean of the ten, in milliseconds. The corpus is
/// generated, so the numbers can be reproduced on any machine:
///
///   moon run bench/main --release
///
/// Both readers get the same text: ours is handed the UTF-8 buffer, the core
/// reader is handed the string, and neither pays for encoding inside the loop.
fn make_corpus(records : Int32) -> String {
  let builder = StringBuilder()
  builder.write_string("[")
  let mut i = 0
  while i < records {
    if i > 0 {
      builder.write_string(",")
    }
    builder.write_string(
      "{\"id\":\{i},\"name\":\"record-\{i}\",\"score\":\{i}.5," +
      "\"tags\":[\"alpha\",\"beta\",\"gamma\"]," +
      "\"at\":{\"lat\":3\{i}1.25,\"lon\":-1\{i}2.5}," +
      "\"ok\":true,\"note\":null}",
    )
    i = i + 1
  }
  builder.write_string("]")
  builder.to_string()
}

///|
fn measure_ms(action : () -> Unit, rounds : Int32) -> Double {
  // One warm pass, so the first call does not pay for cold caches.
  action()
  let start = @env.now()
  let mut k = 0
  while k < rounds {
    action()
    k = k + 1
  }
  let elapsed = @env.now() - start
  elapsed.to_double() / rounds.to_double()
}

///|
fn report(label : String, milliseconds : Double, megabytes : Double) -> Unit {
  let throughput = megabytes / (milliseconds / 1000.0)
  println("\{label} \{milliseconds} ms/run  \{throughput} MiB/s")
}

///|
fn main {
  let records = 12000
  let text = make_corpus(records)
  let megabytes = text.length().to_double() / (1024.0 * 1024.0)
  let bytes = @utf8.encode(text)
  println("corpus: \{megabytes} MiB, \{records} records")
  println("--- parse ---")
  report(
    "jsonspine",
    measure_ms(
      fn() {
        let doc = try! @core.Doc::parse(bytes)
        let _ = doc.node_count()
      },
      10,
    ),
    megabytes,
  )
  report(
    "core json",
    measure_ms(
      fn() {
        let value = try! @json.parse(text)
        let _ = value
      },
      10,
    ),
    megabytes,
  )
  println("--- write ---")
  let doc = try! @core.Doc::parse(bytes)
  report(
    "jsonspine",
    measure_ms(fn() { let _ = doc.to_string() }, 10),
    megabytes,
  )
  let value = try! @json.parse(text)
  report(
    "core json",
    measure_ms(fn() { let _ = value.stringify() }, 10),
    megabytes,
  )
  println("--- lookup ---")
  let queries = [
    "/0/name", "/5999/at/lat", "/11999/tags/2", "/1/note", "/42/ok",
  ]
  let lookup_ms = measure_ms(
    fn() {
      for query in queries {
        let _ = try! doc.get_pointer(query)
      }
    },
    200,
  )
  println("jsonspine: \{lookup_ms * 1000.0} µs for 5 pointer lookups")
  println("--- deep nesting ---")
  let deep = "[".repeat(100_000) + "]".repeat(100_000)
  let deep_bytes = @utf8.encode(deep)
  let deep_ms = measure_ms(
    fn() {
      let d = try! @core.Doc::parse_with(
        deep_bytes,
        @core.Options::new(max_depth=100_001),
      )
      let _ = d.node_count()
    },
    3,
  )
  println("jsonspine: \{deep_ms} ms for 100 000 nested arrays")
}
