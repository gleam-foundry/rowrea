import gleam/dynamic.{type Dynamic}
import gleam/dynamic/decode
import gleam/option.{type Option, None, Some}
import gleeunit
import rowrea.{ColumnError}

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

/// A row as a driver returns it: a tuple on Erlang, an array on JavaScript.
fn row(values: List(Dynamic)) -> Dynamic {
  dynamic.array(values)
}

pub fn columns_follow_the_steps_test() {
  assert rowrea.columns(chapter()) == ["id", "title", "note", "draft"]
  assert rowrea.column_list(chapter()) == "id, title, note, draft"
  assert rowrea.qualified_column_list(chapter(), "c")
    == "c.id, c.title, c.note, c.draft"
}

pub fn reads_a_row_test() {
  let data =
    row([
      dynamic.int(7),
      dynamic.string("Sea & Sky"),
      dynamic.string("check dates"),
      dynamic.int(1),
    ])
  assert rowrea.read(data, chapter())
    == Ok(Chapter(7, "Sea & Sky", Some("check dates"), True))
}

pub fn null_becomes_none_test() {
  let data =
    row([dynamic.int(1), dynamic.string("A"), dynamic.nil(), dynamic.int(0)])
  assert rowrea.read(data, chapter()) == Ok(Chapter(1, "A", None, False))
}

pub fn bool_accepts_a_real_bool_test() {
  let data =
    row([dynamic.int(1), dynamic.string("A"), dynamic.nil(), dynamic.bool(True)])
  assert rowrea.read(data, chapter()) == Ok(Chapter(1, "A", None, True))
}

pub fn bool_rejects_other_numbers_test() {
  let data =
    row([dynamic.int(1), dynamic.string("A"), dynamic.nil(), dynamic.int(2)])
  let assert Error([ColumnError(column: "draft", expected: "Bool", found: _)]) =
    rowrea.read(data, chapter())
}

pub fn errors_name_every_bad_column_test() {
  let data =
    row([
      dynamic.string("seven"),
      dynamic.string("A"),
      dynamic.int(5),
      dynamic.int(0),
    ])
  let assert Error([
    ColumnError(column: "id", expected: "Int", found: _),
    ColumnError(column: "note", expected: "String", found: _),
  ]) = rowrea.read(data, chapter())
}

pub fn a_short_row_names_the_missing_column_test() {
  let data = row([dynamic.int(1), dynamic.string("A"), dynamic.nil()])
  let assert Error([ColumnError(column: "draft", ..)]) =
    rowrea.read(data, chapter())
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
  let data =
    row([
      dynamic.string("Ana"),
      dynamic.string("Lima"),
      dynamic.string("Peru"),
      dynamic.int(40),
    ])
  assert rowrea.read(data, person())
    == Ok(Person("Ana", Place("Lima", "Peru"), Some(40)))
}

pub fn errors_inside_an_included_part_use_its_names_test() {
  let data =
    row([
      dynamic.string("Ana"),
      dynamic.string("Lima"),
      dynamic.int(3),
      dynamic.nil(),
    ])
  let assert Error([ColumnError(column: "country", ..)]) =
    rowrea.read(data, person())
}

pub fn map_keeps_the_columns_test() {
  let titles = rowrea.map(chapter(), fn(chapter) { chapter.title })
  assert rowrea.columns(titles) == ["id", "title", "note", "draft"]
  let data =
    row([dynamic.int(1), dynamic.string("A"), dynamic.nil(), dynamic.int(0)])
  assert rowrea.read(data, titles) == Ok("A")
}

pub fn column_takes_any_decoder_test() {
  let tags = {
    use tags <- rowrea.column("tags", decode.list(decode.string), zero: [])
    rowrea.done(tags)
  }
  let data = row([dynamic.list([dynamic.string("a"), dynamic.string("b")])])
  assert rowrea.read(data, tags) == Ok(["a", "b"])
}

pub fn decoder_works_with_decode_run_test() {
  let data =
    row([dynamic.int(2), dynamic.string("B"), dynamic.nil(), dynamic.int(1)])
  assert decode.run(data, rowrea.decoder(chapter()))
    == Ok(Chapter(2, "B", None, True))
}
