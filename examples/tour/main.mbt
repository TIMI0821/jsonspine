///|
/// A tour of the four things this kernel is for, run end to end so the output
/// can be checked by eye. Every line printed here is an assertion in disguise:
/// if a number changes, something in the kernel changed.
///
///   moon run examples/tour
fn line(label : String, value : String) -> Unit {
  println("  " + label + " " + value)
}

///|
/// `Option` values are printed by hand: interpolating them would pull in a
/// `Show` implementation that core has deprecated in favour of `Debug`.
fn opt_int(v : Int64?) -> String {
  match v {
    Some(x) => "\{x}"
    None => "None"
  }
}

///|
fn opt_double(v : Double?) -> String {
  match v {
    Some(x) => "\{x}"
    None => "None"
  }
}

///|
fn scenario_deep() -> Unit raise {
  println("[1] a document nobody wants to read recursively")
  let depth = 20_000
  let text = "[".repeat(depth) + "]".repeat(depth)
  let doc = @core.Doc::parse_with(
    @utf8.encode(text),
    @core.Options::new(max_depth=depth + 1),
  )
  line("depth:", "\{doc.max_depth()}")
  line("nodes:", "\{doc.node_count()}")
  line("bytes back:", "\{doc.to_string().length()}")
  // The same shape under the default policy: refused by the option, not by the
  // shape of the code.
  let refused = try {
    @core.Doc::parse(@utf8.encode(text)) |> ignore
    "accepted"
  } catch {
    e => "refused: " + e.message()
  }
  line("under the default limit (512):", refused)
}

///|
fn scenario_exact() -> Unit raise {
  println("[2] a number that does not fit in anything convenient")
  let doc = @core.Doc::parse_string("12345678901234567890")
  let n = doc.root()
  line("kind:", n.kind().name())
  line("as_int64:", opt_int(n.as_int64()))
  line("as_double:", opt_double(n.as_double()))
  line("number_text:", n.number_text().unwrap())
  line("raw bytes:", @utf8.decode_lossy(n.raw()))
  // A value that does fit says so.
  let small = @core.Doc::parse_string("42").root()
  line("42 as_int64:", opt_int(small.as_int64()))
  line("42 as_int:", opt_int(small.as_int64()))
}

///|
fn scenario_edit() -> Unit raise {
  println("[3] changing one value without touching the rest")
  let src = "{\n  \"name\":  \"svc\",\n  \"port\":  8080,\n  \"debug\": false\n}"
  let doc = @core.Doc::parse_string(src)
  let edited = doc.set_pointer_string("/debug", "true")
  println(@utf8.decode_lossy(edited))
  line("bytes before:", "\{doc.bytes()}")
  line("bytes after:", "\{edited.length()}")
  // Removing a member takes its comma with it.
  let trimmed = doc.remove_pointer("/port")
  println(@utf8.decode_lossy(trimmed))
}

///|
fn scenario_pointer() -> Unit raise {
  println("[4] reaching into a document without materialising it")
  let doc = @core.Doc::parse_string(
    "{\"users\":[{\"name\":\"ada\"},{\"name\":\"lin\"}],\"n\":2}",
  )
  for pointer in ["/users/1/name", "/users/0/name", "/n", "/users/9", "/nope"] {
    let found = doc.get_pointer(pointer) catch { _ => None }
    let shown = match found {
      Some(value) => "\{value.kind().name()} \{@utf8.decode_lossy(value.raw())}"
      None => "(nothing)"
    }
    line(pointer + " ->", shown)
  }
  // RFC 6901 escaping: ~1 is a slash inside a key, ~0 is a tilde.
  let odd = @core.Doc::parse_string("{\"a/b\":1,\"c~d\":2}")
  line("/a~1b ->", "\{odd.get_pointer("/a~1b").unwrap().as_int().unwrap()}")
  line("/c~0d ->", "\{odd.get_pointer("/c~0d").unwrap().as_int().unwrap()}")
}

///|
fn main {
  println("jsonspine tour")
  try! scenario_deep()
  println("")
  try! scenario_exact()
  println("")
  try! scenario_edit()
  println("")
  try! scenario_pointer()
}
