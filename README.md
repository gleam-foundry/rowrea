# Rowrea

Read database rows into your own Gleam types by column name.

```gleam
import rowrea

pub fn chapter() -> rowrea.Reader(Chapter) {
  use id <- rowrea.int("id")
  use title <- rowrea.string("title")
  use note <- rowrea.optional_string("note")
  use draft <- rowrea.bool("draft")
  rowrea.done(Chapter(id:, title:, note:, draft:))
}

let sql = "SELECT " <> rowrea.column_list(chapter()) <> " FROM chapters"
// SELECT id, title, note, draft FROM chapters

sqlight.query(sql, on: db, with: [], expecting: rowrea.decoder(chapter()))
```

- You name each column once. The same names make the `SELECT` list and
  read the row, so adding a column never shifts the others.
- Errors name the column: `ColumnError(column: "draft", expected: "Bool", ..)`.
- `rowrea.include` reuses the reader for a part, such as an address.
- `rowrea.column` takes any `Decoder` for types the helpers don't cover.
- `bool` accepts a Bool or SQLite's 0 and 1. NULL becomes `None` in the
  `optional_*` helpers.

One rule: read every column before you branch on a value. Rowrea learns the
column list by running the steps once with stand-in values.

Rowrea depends only on `gleam_stdlib` and is tested on Erlang and JavaScript
with rows built in memory:

```sh
gleam test --target erlang
gleam test --target javascript
```

Not yet tested against a real database driver. The toolchain versions are in
`.tool-versions` (asdf). Licence: not chosen yet.
