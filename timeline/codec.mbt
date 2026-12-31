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
/// JSON syntax is validated by the parser. Work from its original decimal
/// token because Double rounds tiny fractions and values very near integers.
fn integer(value : Json?) -> Int32 raise AuditError {
  guard value is Some(Number(_, repr=Some(raw))) else {
    raise InvalidSetting("expected nonnegative bounded integer in map")
  }
  let mut mantissa = 0
  let mut zeros = 0
  let mut decimals = 0
  let mut fraction = false
  let mut exponent = 0
  let mut in_exponent = false
  let mut negative_exponent = false
  for c in raw {
    match c {
      '.' => fraction = true
      'e' | 'E' => in_exponent = true
      '-' => negative_exponent = in_exponent
      '+' => ()
      _ => {
        let digit = c.to_int() - 48
        if in_exponent {
          // No exponent larger than the input limit can cancel the scale.
          exponent = (exponent * 10 + digit).min(8000001)
          continue
        }
        if fraction {
          decimals += 1
        }
        if digit == 0 {
          if mantissa != 0 {
            zeros += 1
          }
          continue
        }
        // Keep trailing zeros as a scale, even for very long decimal tokens.
        while zeros > 0 && mantissa <= 1000000 {
          mantissa *= 10
          zeros -= 1
        }
        mantissa = mantissa * 10 + digit
        if mantissa > 1000000 {
          raise InvalidSetting("integer in map exceeds 1000000")
        }
      }
    }
  }
  if mantissa == 0 {
    return 0
  }
  let scale = zeros -
    decimals +
    (if negative_exponent { -exponent } else { exponent })
  if raw.has_prefix("-") || scale < 0 || scale > 6 {
    raise InvalidSetting("expected nonnegative bounded integer in map")
  }
  for i = 0; i < scale; i = i + 1 {
    mantissa *= 10
    if mantissa > 1000000 {
      raise InvalidSetting("integer in map exceeds 1000000")
    }
  }
  mantissa
}

///|
/// Decode a map with bounded depth and row count. Validate order and
/// ranges again, and recompute all derived totals on the receiving side.
pub fn EditMap::parse(text : StringView) -> EditMap raise AuditError {
  if text.length() > 8000000 {
    raise LimitExceeded("edit map exceeds 8000000 code units")
  }
  let value = @json.parse(
    text,
    reject_duplicate_keys=true,
    preserve_number_repr=true,
  ) catch {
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
