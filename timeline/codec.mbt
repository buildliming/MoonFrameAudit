///|
/// A compact, versioned edit map with no thumbnails or text. Rows
/// contain source start, target start, length and changed status.
pub fn EditMap::json(self : EditMap) -> Json {
  let rows = []
  for link in self.links {
    rows.push(
      Json::array([
        @json.to_json(link.source),
        @json.to_json(link.target),
        @json.to_json(link.length),
        Json::boolean(link.changed),
      ]),
    )
  }
  {
    "schema": "moonframeaudit/map/1",
    "source_frames": @json.to_json(self.source_frames),
    "target_frames": @json.to_json(self.target_frames),
    "rate": @json.to_json([self.rate.numerator, self.rate.denominator]),
    "links": Json::array(rows),
  }
}

///|
fn integer(value : Json?) -> Int32 raise AuditError {
  guard value is Some(Number(n, ..)) &&
    n >= 0.0 &&
    n <= 1000000.0 &&
    n == n.floor() else {
    raise InvalidSetting("expected nonnegative bounded integer in map")
  }
  n.to_int()
}

///|
/// Decode a map with bounded depth and row count. Validate order and
/// ranges again, and recompute all derived totals on the receiving side.
pub fn EditMap::parse(text : StringView) -> EditMap raise AuditError {
  if text.length() > 8000000 {
    raise LimitExceeded("edit map exceeds 8000000 code units")
  }
  let value = @json.parse(text, reject_duplicate_keys=true) catch {
    _ => raise InvalidSetting("malformed edit map JSON")
  }
  guard value is Object(fields) &&
    fields.get("schema") is Some(String("moonframeaudit/map/1")) &&
    fields.get("rate") is Some(Array([num, den])) &&
    fields.get("links") is Some(Array(rows)) else {
    raise InvalidSetting("expected moonframeaudit/map/1")
  }
  let source = integer(fields.get("source_frames"))
  let target = integer(fields.get("target_frames"))
  let rate = Rate::new(integer(Some(num)), integer(Some(den)))
  if rows.length() > 100000 {
    raise LimitExceeded("too many edit links")
  }
  let links = []
  for i, row in rows {
    guard row is Array([a, b, n, flag]) else {
      raise InvalidSetting("invalid link at \{i}")
    }
    let changed = match flag {
      True => true
      False => false
      _ => raise InvalidSetting("invalid changed flag at \{i}")
    }
    links.push(
      Link::new(integer(Some(a)), integer(Some(b)), integer(Some(n)), changed~),
    )
  }
  EditMap::new(rate, source, target, links[:])
}
