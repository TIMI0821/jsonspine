///|
/// A command line over the library, small on purpose: it shows the four things
/// the kernel is for — read a document, look inside it, print it, and change
/// one value without touching the rest.
///
///   moon run cmd/main -- stats   '{"a":[1,2],"b":{"c":true}}'
///   moon run cmd/main -- get     '{"a":[1,2]}' /a/1
///   moon run cmd/main -- set     '{"a": 1, "b": 2}' /b '{"x":[true]}'
///   moon run cmd/main -- pretty  '{"a":1}'
///   moon run cmd/main -- check   '{"a":1}'
fn usage() -> Unit {
  println("usage:")
  println("  spine stats  <json>")
  println("  spine get    <json> <pointer>")
  println("  spine set    <json> <pointer> <new-json>")
  println("  spine pretty <json>")
  println("  spine check  <json>")
}

///|
fn main {
  let args = @env.args()
  if args.length() < 3 {
    usage()
    @env.exit(2)
  }
  let command = args[1]
  let text = args[2]
  let doc = @core.Doc::parse(@utf8.encode(text)) catch {
    e => {
      println("refused: \{e.message()}")
      @env.exit(1)
      abort("unreachable")
    }
  }
  if command == "check" {
    println(
      "ok: \{doc.node_count()} nodes, depth \{doc.max_depth()}, " +
      "\{doc.bytes()} bytes, verbatim=\{doc.is_verbatim()}",
    )
  } else if command == "stats" {
    let root = doc.root()
    println("kind: \{root.kind().name()}")
    println("members: \{root.len()}")
    println("nodes: \{doc.node_count()}, depth: \{doc.max_depth()}")
    if root.is_object() {
      for item in root.children() {
        let key = item.key().unwrap_or("")
        println("  " + key + ": " + item.kind().name())
      }
    }
  } else if command == "pretty" {
    println(doc.to_pretty_string())
  } else if command == "get" {
    if args.length() < 4 {
      usage()
      @env.exit(2)
    }
    let found = doc.get_pointer(args[3]) catch {
      e => {
        println("bad pointer: \{e.message()}")
        @env.exit(1)
        abort("unreachable")
      }
    }
    match found {
      Some(value) =>
        println("\{value.kind().name()}: \{@utf8.decode_lossy(value.raw())}")
      None => {
        println("nothing at \{args[3]}")
        @env.exit(1)
      }
    }
  } else if command == "set" {
    if args.length() < 5 {
      usage()
      @env.exit(2)
    }
    let edited = doc.set_pointer_string(args[3], args[4]) catch {
      e => {
        println("refused: \{e.message()}")
        @env.exit(1)
        abort("unreachable")
      }
    }
    println(@utf8.decode_lossy(edited))
  } else {
    usage()
    @env.exit(2)
  }
}
