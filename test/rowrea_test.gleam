import gleam/option.{type Option, None, Some}
import gleam/string
import gleeunit
import rowrea.{ColumnError, Int, Null, Text}

pub fn main() -> Nil {
  gleeunit.main()
}

pub type Chapter {
  Chapter(id: Int, title: String, note: Option(String), draft: Bool)
}

fn chapter() -> rowrea.Reader(Chapter) {
  use id <- rowrea.int("id")
  use title <- rowrea.string("title")
  use note <- rowrea.optional_string("note")
  use draft <- rowrea.bool("draft")
  rowrea.done(Chapter(id:, title:, note:, draft:))
}

pub fn columns_follow_the_steps_test() {
  assert rowrea.columns(chapter()) == ["id", "title", "note", "draft"]
  assert rowrea.column_list(chapter()) == "id, title, note, draft"
  assert rowrea.qualified_column_list(chapter(), "c")
    == "c.id, c.title, c.note, c.draft"
}

pub fn reads_a_row_test() {
  let row = [Int(7), Text("Sea & Sky"), Text("check dates"), Int(1)]
  assert rowrea.read(row, chapter())
    == Ok(Chapter(7, "Sea & Sky", Some("check dates"), True))
}

pub fn null_becomes_none_test() {
  assert rowrea.read([Int(1), Text("A"), Null, Int(0)], chapter())
    == Ok(Chapter(1, "A", None, False))
}

pub fn errors_name_every_bad_column_test() {
  assert rowrea.read([Text("seven"), Text("A"), Int(5), Int(2)], chapter())
    == Error([
      ColumnError("id", "Int", "Text"),
      ColumnError("note", "Text or NULL", "Int 5"),
      ColumnError("draft", "Bool (0 or 1)", "Int 2"),
    ])
}

pub fn a_row_of_the_wrong_length_is_an_error_test() {
  assert rowrea.read([Int(1), Text("A"), Null], chapter())
    == Error([ColumnError("", "4 values", "3 values")])
  assert rowrea.read([Int(1), Text("A"), Null, Int(0), Int(9)], chapter())
    == Error([ColumnError("", "4 values", "5 values")])
}

pub fn read_all_test() {
  let rows = [
    [Int(1), Text("A"), Null, Int(0)],
    [Int(2), Text("B"), Text("n"), Int(1)],
  ]
  assert rowrea.read_all(rows, chapter())
    == Ok([Chapter(1, "A", None, False), Chapter(2, "B", Some("n"), True)])
  let bad = [[Int(1), Text("A"), Null, Int(0)], [Null, Text("B"), Null, Int(0)]]
  assert rowrea.read_all(bad, chapter())
    == Error(#(1, [ColumnError("id", "Int", "NULL")]))
}

pub type Place {
  Place(city: String, country: String)
}

pub type Person {
  Person(name: String, home: Place, age: Option(Int))
}

fn place() -> rowrea.Reader(Place) {
  use city <- rowrea.string("city")
  use country <- rowrea.string("country")
  rowrea.done(Place(city:, country:))
}

fn person() -> rowrea.Reader(Person) {
  use name <- rowrea.string("name")
  use home <- rowrea.include(place())
  use age <- rowrea.optional_int("age")
  rowrea.done(Person(name:, home:, age:))
}

pub fn include_reads_a_part_in_place_test() {
  assert rowrea.columns(person()) == ["name", "city", "country", "age"]
  assert rowrea.read(
      [Text("Ana"), Text("Lima"), Text("Peru"), Int(40)],
      person(),
    )
    == Ok(Person("Ana", Place("Lima", "Peru"), Some(40)))
}

pub fn errors_inside_an_included_part_test() {
  assert rowrea.read([Text("Ana"), Text("Lima"), Int(3), Text("x")], person())
    == Error([
      ColumnError("country", "Text", "Int 3"),
      ColumnError("age", "Int or NULL", "Text"),
    ])
}

pub fn map_keeps_the_columns_test() {
  let titles = rowrea.map(chapter(), fn(chapter) { chapter.title })
  assert rowrea.columns(titles) == ["id", "title", "note", "draft"]
  assert rowrea.read([Int(1), Text("A"), Null, Int(0)], titles) == Ok("A")
}

pub fn float_blob_and_custom_column_test() {
  let reader = {
    use score <- rowrea.float("score")
    use data <- rowrea.blob("data")
    use words <- rowrea.column(
      "words",
      parse: fn(value) {
        case value {
          Text(text) -> Ok(string.split(text, " "))
          _ -> Error("Text")
        }
      },
      zero: [],
    )
    rowrea.done(#(score, data, words))
  }
  assert rowrea.read([Int(2), rowrea.Blob(<<1, 2>>), Text("a b")], reader)
    == Ok(#(2.0, <<1, 2>>, ["a", "b"]))
  assert rowrea.read([rowrea.Float(0.5), rowrea.Blob(<<>>), Text("")], reader)
    == Ok(#(0.5, <<>>, [""]))
}

pub fn describe_test() {
  assert rowrea.describe(ColumnError("draft", "Bool (0 or 1)", "Int 2"))
    == "Column \"draft\" should be Bool (0 or 1), but it was Int 2."
  assert rowrea.describe(ColumnError("", "4 values", "3 values"))
    == "The row should have 4 values, but it had 3 values."
}
