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

rowrea.read_all(rows, chapter())
// Ok([Chapter(..), ..])  or  Error(#(row_number, [ColumnError(..)]))
```

- You name each column once. The same names make the `SELECT` list and
  read the row, so adding a column never shifts the others.
- Errors name the column: `Column "draft" should be Bool (0 or 1), but it
  was Int 2.` A row with too many or too few values is an error too.
- `include` reuses the reader for a part, such as an address; `column`
  takes your own parser; `map` changes the result.

Rows are lists of `rowrea.Value` (`Null`, `Int`, `Float`, `Text`, `Blob`).
Map your driver's values onto them with one small function, for example:

```gleam
fn to_rowrea(value: glust_sqlite.Value) -> rowrea.Value {
  case value {
    glust_sqlite.Null -> rowrea.Null
    glust_sqlite.Int(n) -> rowrea.Int(n)
    glust_sqlite.Float(f) -> rowrea.Float(f)
    glust_sqlite.Text(t) -> rowrea.Text(t)
    glust_sqlite.Blob(b) -> rowrea.Blob(b)
  }
}
```

One rule: read every column before you branch on a value. Rowrea learns the
column list by running the steps once with stand-in values.

Depends only on `gleam_stdlib`, tested on Erlang and JavaScript:

```sh
gleam test --target erlang
gleam test --target javascript
```

The toolchain versions are in `.tool-versions` (asdf).

## License

MIT License - Copyright (c) 2026 Antonio Ognio

Made with ❤ from 🇵🇪. El Perú es clave 🔑.
