///|
/// The six kinds of value JSON defines. Booleans keep their spelling in the
/// node arena, so `true` and `false` are told apart before this enum is built.
#derive(Eq, Debug)
pub(all) enum ValueKind {
  Null
  Boolean
  Number
  String
  Array
  Object
}

///|
/// The name of the kind, as a string. `Show` uses it, and so does the CLI.
pub fn ValueKind::name(self : ValueKind) -> String {
  match self {
    Null => "null"
    Boolean => "boolean"
    Number => "number"
    String => "string"
    Array => "array"
    Object => "object"
  }
}

///|
pub impl Show for ValueKind with fn output(self, logger) {
  logger.write_string(
    match self {
      Null => "null"
      Boolean => "boolean"
      Number => "number"
      String => "string"
      Array => "array"
      Object => "object"
    },
  )
}

///|
/// Why a document was refused. Every variant is reachable from a test in
/// `error_test.mbt`, which is the point of keeping them apart: a caller that
/// wants to repair a file needs to know whether the byte was illegal, the
/// number malformed, or the document simply ended.
#derive(Eq, Debug)
pub(all) enum ErrorKind {
  UnexpectedEnd
  ExpectedValue
  ExpectedKey
  ExpectedColon
  ExpectedCommaOrEnd
  TrailingContent
  InvalidNumber
  InvalidEscape
  InvalidUnicodeEscape
  ControlByteInString
  UnterminatedString
  InvalidUtf8
  DuplicateKey
  DepthExceeded
  InvalidPointer
}

///|
pub impl Show for ErrorKind with fn output(self, logger) {
  logger.write_string(
    match self {
      UnexpectedEnd => "unexpected end of input"
      ExpectedValue => "expected a value"
      ExpectedKey => "expected a string key"
      ExpectedColon => "expected ':' after a key"
      ExpectedCommaOrEnd => "expected ',' or the end of the container"
      TrailingContent => "trailing content after the document"
      InvalidNumber => "malformed number"
      InvalidEscape => "unknown escape sequence"
      InvalidUnicodeEscape => "malformed \\u escape"
      ControlByteInString => "unescaped control byte in a string"
      UnterminatedString => "unterminated string"
      InvalidUtf8 => "invalid UTF-8"
      DuplicateKey => "duplicate object key"
      DepthExceeded => "nesting deeper than the configured limit"
      InvalidPointer => "not a JSON Pointer"
    },
  )
}

///|
/// A refused document, located in bytes and in lines. Both are kept because a
/// machine consuming the error wants the offset, and a human wants the line.
pub(all) suberror ParseError {
  ParseError(kind~ : ErrorKind, offset~ : Int32, line~ : Int32, column~ : Int32)
}

///|
pub impl Show for ParseError with fn output(self, logger) {
  match self {
    ParseError(kind~, offset~, line~, column~) =>
      logger.write_string("\{line}:\{column}: \{kind} (byte \{offset})")
  }
}

///|
/// The same text `Show` produces, as a method: `to_string` is not promoted to
/// a method for a derived trait, and a caller reporting a bad file wants one.
pub fn ParseError::message(self : ParseError) -> String {
  match self {
    ParseError(kind~, offset~, line~, column~) =>
      "\{line}:\{column}: \{kind} (byte \{offset})"
  }
}

///|
/// Limits and switches. The defaults are the strict reading of RFC 8259:
/// duplicate keys rejected is off, UTF-8 validated, depth bounded at 512.
pub(all) struct Options {
  max_depth : Int32
  reject_duplicate_keys : Bool
  validate_utf8 : Bool
}

///|
pub fn Options::default() -> Options {
  { max_depth: 512, reject_duplicate_keys: false, validate_utf8: true, }
}

///|
pub fn Options::new(
  max_depth? : Int32,
  reject_duplicate_keys? : Bool,
  validate_utf8? : Bool,
) -> Options {
  {
    max_depth: max_depth.unwrap_or(512),
    reject_duplicate_keys: reject_duplicate_keys.unwrap_or(false),
    validate_utf8: validate_utf8.unwrap_or(true),
  }
}

///|
/// A byte range of the source document. `start` is inclusive, `end` exclusive.
/// For a string this is the content between the quotes; for a container it
/// spans the brackets; for a number it is the literal exactly as written.
#derive(Eq, Debug)
pub(all) struct Span {
  start : Int32
  end : Int32
}

///|
pub fn Span::length(self : Span) -> Int32 {
  self.end - self.start
}

///|
pub impl Show for Span with fn output(self, logger) {
  logger.write_string("[\{self.start}, \{self.end})")
}
