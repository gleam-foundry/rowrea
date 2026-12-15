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
//// pub type Chapter {
////   Chapter(id: Int, title: String, note: Option(String))
//// }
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
//// sqlight.query(sql, on: db, with: [], expecting: rowrea.decoder(chapter()))
//// ```
////
//// A row is a tuple on Erlang and an array on JavaScript, which is what
//// drivers such as sqlight return. Rowrea depends only on `gleam_stdlib`
//// and works with any driver that takes a `Decoder`.
////
//// One rule: the steps of a reader must not change with the values read.
//// Rowrea learns the column list by running the steps once with stand-in
//// values, so a column that is only read in one `case` branch would be
//// missed. Read every column, then decide.

import gleam/dynamic.{type Dynamic}
import gleam/dynamic/decode.{type DecodeError, type Decoder}
import gleam/int
import gleam/list
import gleam/option.{type Option, None}
import gleam/result
import gleam/string

/// Reads one row into a value of type `a`.
pub opaque type Reader(a) {
  Reader(
    columns: List(String),
    // A value of the right type, built from stand-ins, used only to learn
    // the columns of the steps that follow.
    zero: a,
    decoder: fn(Int) -> Decoder(a),
  )
}

/// A column that could not be read: its name, what was expected and what
/// was found. `column` is empty when the row itself had the wrong shape.
pub type ColumnError {
  ColumnError(column: String, expected: String, found: String)
}

/// Ends a reader with the value built from the columns read before it.
pub fn done(value: a) -> Reader(a) {
  Reader(columns: [], zero: value, decoder: fn(_) { decode.success(value) })
}

/// Reads a column with any decoder. `zero` is a stand-in value of the right
/// type, used only to learn the column list; it never reaches your code
/// when a row is read.
///
/// ```gleam
/// use created <- rowrea.column("created_at", timestamp_decoder(), zero: epoch)
/// ```
pub fn column(
  name: String,
  of inner: Decoder(t),
  zero zero: t,
  then next: fn(t) -> Reader(b),
) -> Reader(b) {
  let rest = next(zero)
  Reader(columns: [name, ..rest.columns], zero: rest.zero, decoder: fn(index) {
    use value <- decode.field(index, inner)
    next(value).decoder(index + 1)
  })
}

pub fn int(name: String, then next: fn(Int) -> Reader(b)) -> Reader(b) {
  column(name, decode.int, 0, next)
}

pub fn float(name: String, then next: fn(Float) -> Reader(b)) -> Reader(b) {
  column(name, decode.float, 0.0, next)
}

pub fn string(name: String, then next: fn(String) -> Reader(b)) -> Reader(b) {
  column(name, decode.string, "", next)
}

/// Reads a true or false column. SQLite keeps these as 1 and 0, so Rowrea
/// takes either a Bool or the integers 0 and 1.
pub fn bool(name: String, then next: fn(Bool) -> Reader(b)) -> Reader(b) {
  column(name, bool_decoder(), False, next)
}

/// Reads a column that may be NULL. NULL becomes `None`.
pub fn optional(
  name: String,
  of inner: Decoder(t),
  then next: fn(Option(t)) -> Reader(b),
) -> Reader(b) {
  column(name, decode.optional(inner), None, next)
}

pub fn optional_int(
  name: String,
  then next: fn(Option(Int)) -> Reader(b),
) -> Reader(b) {
  optional(name, decode.int, next)
}

pub fn optional_float(
  name: String,
  then next: fn(Option(Float)) -> Reader(b),
) -> Reader(b) {
  optional(name, decode.float, next)
}

pub fn optional_string(
  name: String,
  then next: fn(Option(String)) -> Reader(b),
) -> Reader(b) {
  optional(name, decode.string, next)
}

pub fn optional_bool(
  name: String,
  then next: fn(Option(Bool)) -> Reader(b),
) -> Reader(b) {
  optional(name, bool_decoder(), next)
}

/// Changes the value a reader makes, keeping its columns.
pub fn map(reader: Reader(a), with transform: fn(a) -> b) -> Reader(b) {
  Reader(
    columns: reader.columns,
    zero: transform(reader.zero),
    decoder: fn(index) { decode.map(reader.decoder(index), transform) },
  )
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
  let width = list.length(part.columns)
  let rest = next(part.zero)
  Reader(
    columns: list.append(part.columns, rest.columns),
    zero: rest.zero,
    decoder: fn(index) {
      use value <- decode.then(part.decoder(index))
      next(value).decoder(index + width)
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

/// A decoder for one row, to hand to your database driver. Its errors name
/// the column, not its position.
pub fn decoder(reader: Reader(a)) -> Decoder(a) {
  let names = reader.columns
  reader.decoder(0)
  |> decode.map_errors(fn(errors) { list.map(errors, name_path(_, names)) })
}

/// Reads one row that you already have as a `Dynamic` value.
pub fn read(
  row: Dynamic,
  with reader: Reader(a),
) -> Result(a, List(ColumnError)) {
  decode.run(row, decoder(reader))
  |> result.map_error(list.map(_, to_column_error))
}

fn bool_decoder() -> Decoder(Bool) {
  decode.one_of(decode.bool, or: [
    {
      use number <- decode.then(decode.int)
      case number {
        0 -> decode.success(False)
        1 -> decode.success(True)
        _ -> decode.failure(False, "Bool")
      }
    },
  ])
}

fn name_path(error: DecodeError, names: List(String)) -> DecodeError {
  case error.path {
    [position, ..rest] ->
      case int.parse(position) {
        Ok(index) ->
          case list.drop(names, index) {
            [name, ..] -> decode.DecodeError(..error, path: [name, ..rest])
            [] -> error
          }
        Error(_) -> error
      }
    [] -> error
  }
}

fn to_column_error(error: DecodeError) -> ColumnError {
  ColumnError(
    column: string.join(error.path, "."),
    expected: error.expected,
    found: error.found,
  )
}
