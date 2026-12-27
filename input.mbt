///|
/// Re-export frame input and indexing through the root package.
pub using @frames {
  type AuditError,
  type Rate,
  type Format,
  type Header,
  type Track,
  type IndexView,
  type Reader,
  parse_header,
  read_y4m,
  read_index,
  COLS,
  ROWS,
  CELLS,
  INDEX_LIMIT,
}
