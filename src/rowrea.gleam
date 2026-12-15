//// Rowrea reads database rows into your own types by column name.
////
//// Most SQL drivers hand back a row as values in order, with no names. So
//// code ends up reading "the seventh value", and adding one column shifts
//// every number after it. With Rowrea you name each column once. The same
//// names make the column list for your query and read the row, so the two
//// cannot drift apart.
////
//// ```gleam
//// import rowrea
////
//// pub fn chapter() -> rowrea.Reader(Chapter) {
////   use id <- rowrea.int("id")
////   use title <- rowrea.string("title")
////   use note <- rowrea.optional_string("note")
////   rowrea.done(Chapter(id:, title:, note:))
//// }
////
//// let sql = "SELECT " <> rowrea.column_list(chapter()) <> " FROM chapters"
//// // SELECT id, title, note FROM chapters
////
//// rowrea.read_all(rows, chapter())
//// ```
////
//// Rows are lists of `rowrea.Value`, the five kinds of value SQL has. Your
//// driver's values map onto them with one small function, so Rowrea works
//// with any driver and needs nothing but `gleam_stdlib`.
////
//// One rule: the steps of a reader must not change with the values read.
//// Rowrea learns the column list by running the steps once with stand-in
//// values, so a column that is only read in one `case` branch would be
//// missed. Read every column, then decide.

import gleam/bit_array
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string

/// One value of a row, as SQL has it.
pub type Value {
  Null
  Int(Int)
  Float(Float)
  Text(String)
  Blob(BitArray)
}

/// Reads one row into a value of type `a`.
pub opaque type Reader(a) {
  Reader(
    columns: List(String),
    // A value of the right type, built from stand-ins, used only to learn
    // the columns of the steps that follow.
    zero: a,
    // Reads its columns from the front of the row and gives back the rest.
    read: fn(List(Value)) -> #(a, List(Value), List(ColumnError)),
  )
}

/// A column that could not be read: its name, what was expected and what
/// was found. `column` is empty when the row had the wrong number of values.
pub type ColumnError {
  ColumnError(column: String, expected: String, found: String)
}

/// Ends a reader with the value built from the columns read before it.
pub fn done(value: a) -> Reader(a) {
  Reader(columns: [], zero: value, read: fn(row) { #(value, row, []) })
}

/// Reads a column with your own parser, which gets the column's value and
/// returns what it expected when the value does not fit. `zero` is a
/// stand-in value of the right type, used only to learn the column list.
///
/// ```gleam
/// use words <- rowrea.column("words", parse: fn(value) {
///   case value {
///     rowrea.Text(text) -> Ok(string.split(text, " "))
///     _ -> Error("Text")
///   }
/// }, zero: [])
/// ```
pub fn column(
  name: String,
  parse parse: fn(Value) -> Result(t, String),
  zero zero: t,
  then next: fn(t) -> Reader(b),
) -> Reader(b) {
  let rest = next(zero)
  Reader(columns: [name, ..rest.columns], zero: rest.zero, read: fn(row) {
    let #(value, row) = case row {
      [value, ..row] -> #(Ok(value), row)
      [] -> #(Error(Nil), [])
    }
    case value {
      Ok(value) ->
        case parse(value) {
          Ok(parsed) -> next(parsed).read(row)
          Error(expected) ->
            failed(next(zero), row, ColumnError(name, expected, kind(value)))
        }
      Error(Nil) ->
        failed(next(zero), row, ColumnError(name, "a value", "nothing"))
    }
  })
}

fn failed(
  next: Reader(b),
  row: List(Value),
  error: ColumnError,
) -> #(b, List(Value), List(ColumnError)) {
  let #(value, row, errors) = next.read(row)
  #(value, row, [error, ..errors])
}

pub fn int(name: String, then next: fn(Int) -> Reader(b)) -> Reader(b) {
  column(name, parse_int, 0, next)
}

/// Reads a number. A whole number is accepted too, since SQLite may store
/// `2.0` as `2`.
pub fn float(name: String, then next: fn(Float) -> Reader(b)) -> Reader(b) {
  column(name, parse_float, 0.0, next)
}

pub fn string(name: String, then next: fn(String) -> Reader(b)) -> Reader(b) {
  column(name, parse_string, "", next)
}

/// Reads a true or false column, kept as 1 and 0 as SQLite does.
pub fn bool(name: String, then next: fn(Bool) -> Reader(b)) -> Reader(b) {
  column(name, parse_bool, False, next)
}

pub fn blob(name: String, then next: fn(BitArray) -> Reader(b)) -> Reader(b) {
  column(name, parse_blob, <<>>, next)
}

/// Reads a column that may be NULL with any parser. NULL becomes `None`.
pub fn optional(
  name: String,
  parse parse: fn(Value) -> Result(t, String),
  then next: fn(Option(t)) -> Reader(b),
) -> Reader(b) {
  let parse_optional = fn(value) {
    case value {
      Null -> Ok(None)
      _ ->
        case parse(value) {
          Ok(parsed) -> Ok(Some(parsed))
          Error(expected) -> Error(expected <> " or NULL")
        }
    }
  }
  column(name, parse_optional, None, next)
}

pub fn optional_int(
  name: String,
  then next: fn(Option(Int)) -> Reader(b),
) -> Reader(b) {
  optional(name, parse_int, next)
}

pub fn optional_float(
  name: String,
  then next: fn(Option(Float)) -> Reader(b),
) -> Reader(b) {
  optional(name, parse_float, next)
}

pub fn optional_string(
  name: String,
  then next: fn(Option(String)) -> Reader(b),
) -> Reader(b) {
  optional(name, parse_string, next)
}

pub fn optional_bool(
  name: String,
  then next: fn(Option(Bool)) -> Reader(b),
) -> Reader(b) {
  optional(name, parse_bool, next)
}

/// Changes the value a reader makes, keeping its columns.
pub fn map(reader: Reader(a), with transform: fn(a) -> b) -> Reader(b) {
  Reader(columns: reader.columns, zero: transform(reader.zero), read: fn(row) {
    let #(value, row, errors) = reader.read(row)
    #(transform(value), row, errors)
  })
}

/// Reads the columns of another reader in place. Use it to share the
/// reader for a part, such as an address, across several kinds of row.
///
/// ```gleam
/// use name <- rowrea.string("name")
/// use address <- rowrea.include(address())
/// rowrea.done(Person(name:, address:))
/// ```
pub fn include(part: Reader(t), then next: fn(t) -> Reader(b)) -> Reader(b) {
  let rest = next(part.zero)
  Reader(
    columns: list.append(part.columns, rest.columns),
    zero: rest.zero,
    read: fn(row) {
      let #(value, row, errors) = part.read(row)
      let #(result, row, more) = next(value).read(row)
      #(result, row, list.append(errors, more))
    },
  )
}

/// The column names, in the order they are read.
pub fn columns(reader: Reader(a)) -> List(String) {
  reader.columns
}

/// The column names joined with commas, ready to follow `SELECT`.
///
/// The names are used as written, so they should come from your code and
/// never from user input.
pub fn column_list(reader: Reader(a)) -> String {
  string.join(reader.columns, ", ")
}

/// The column names with a table or alias in front, such as `c.id, c.title`,
/// for a query that joins tables.
pub fn qualified_column_list(reader: Reader(a), table: String) -> String {
  reader.columns
  |> list.map(fn(name) { table <> "." <> name })
  |> string.join(", ")
}

/// Reads one row. A row with more or fewer values than the reader has
/// columns is an error, since it means the query and the reader differ.
pub fn read(
  row: List(Value),
  with reader: Reader(a),
) -> Result(a, List(ColumnError)) {
  let wanted = list.length(reader.columns)
  let got = list.length(row)
  case wanted == got {
    False ->
      Error([
        ColumnError(column: "", expected: count(wanted), found: count(got)),
      ])
    True ->
      case reader.read(row) {
        #(value, _, []) -> Ok(value)
        #(_, _, errors) -> Error(errors)
      }
  }
}

/// Reads every row. Stops at the first row that fails and gives its
/// position, counted from 0, with its errors.
pub fn read_all(
  rows: List(List(Value)),
  with reader: Reader(a),
) -> Result(List(a), #(Int, List(ColumnError))) {
  read_all_loop(rows, reader, 0, [])
}

fn read_all_loop(
  rows: List(List(Value)),
  reader: Reader(a),
  index: Int,
  out: List(a),
) -> Result(List(a), #(Int, List(ColumnError))) {
  case rows {
    [] -> Ok(list.reverse(out))
    [row, ..rest] ->
      case read(row, reader) {
        Ok(value) -> read_all_loop(rest, reader, index + 1, [value, ..out])
        Error(errors) -> Error(#(index, errors))
      }
  }
}

/// A sentence for a log or an error page, such as
/// `Column "draft" should be Bool (0 or 1), but it was Int 2.`
pub fn describe(error: ColumnError) -> String {
  case error.column {
    "" ->
      "The row should have "
      <> error.expected
      <> ", but it had "
      <> error.found
      <> "."
    name ->
      "Column \""
      <> name
      <> "\" should be "
      <> error.expected
      <> ", but it was "
      <> error.found
      <> "."
  }
}

fn count(amount: Int) -> String {
  case amount {
    1 -> "1 value"
    _ -> int.to_string(amount) <> " values"
  }
}

fn kind(value: Value) -> String {
  case value {
    Null -> "NULL"
    Int(number) -> "Int " <> int.to_string(number)
    Float(_) -> "Float"
    Text(_) -> "Text"
    Blob(bytes) ->
      "Blob of " <> int.to_string(bit_array.byte_size(bytes)) <> " bytes"
  }
}

fn parse_int(value: Value) -> Result(Int, String) {
  case value {
    Int(number) -> Ok(number)
    _ -> Error("Int")
  }
}

fn parse_float(value: Value) -> Result(Float, String) {
  case value {
    Float(number) -> Ok(number)
    Int(number) -> Ok(int.to_float(number))
    _ -> Error("Float")
  }
}

fn parse_string(value: Value) -> Result(String, String) {
  case value {
    Text(text) -> Ok(text)
    _ -> Error("Text")
  }
}

fn parse_bool(value: Value) -> Result(Bool, String) {
  case value {
    Int(0) -> Ok(False)
    Int(1) -> Ok(True)
    _ -> Error("Bool (0 or 1)")
  }
}

fn parse_blob(value: Value) -> Result(BitArray, String) {
  case value {
    Blob(bytes) -> Ok(bytes)
    _ -> Error("Blob")
  }
}
