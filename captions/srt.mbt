///|
pub using @frames {type AuditError}

///|
const MAX_TEXT : Int32 = 4000000

///|
const MAX_CUES : Int32 = 20000

///|
const LAST_MS : Int64 = 359999999L

///|
/// A display interval [start_ms,end_ms). Text may contain line breaks
/// and opaque markup. Consumers must escape it before rendering HTML.
pub struct Cue {
  start_ms : Int64
  end_ms : Int64
  text : String
}

///|
fn validate_time(start : Int64, end : Int64) -> Unit raise AuditError {
  if start < 0L || end <= start || end > LAST_MS {
    raise InvalidSetting("expected a positive-length interval below 100 hours")
  }
}

///|
/// Build a cue. CRLF and CR are normalized to LF. An empty line would
/// terminate a SubRip record and is therefore not allowed in cue text.
pub fn Cue::new(
  start_ms : Int64,
  end_ms : Int64,
  text : String,
) -> Cue raise AuditError {
  validate_time(start_ms, end_ms)
  if text.length() > 65536 {
    raise LimitExceeded("caption exceeds 65536 code units")
  }
  let text = text
    .replace_all(old="\r\n", new="\n")
    .replace_all(old="\r", new="\n")
  if text.is_empty() || text.contains("\u0000") {
    raise InvalidSetting("caption is empty or contains NUL")
  }
  for line in text.split("\n") {
    if line.trim().is_empty() {
      raise InvalidSetting("caption has a blank line")
    }
  }
  { start_ms, end_ms, text, }
}

///|
fn decimal(text : StringView) -> Int32 raise AuditError {
  if text.is_empty() || text.length() > 9 {
    raise InvalidSetting("expected 1..9 decimal digits")
  }
  let mut number = 0
  for c in text {
    if c < '0' || c > '9' {
      raise InvalidSetting("unexpected character in caption timestamp or index")
    }
    number = number * 10 + (c.to_int() - 48)
  }
  number
}

///|
/// Strict SubRip timestamp in HH:MM:SS,mmm form.
pub fn parse_stamp(text : StringView) -> Int64 raise AuditError {
  if text.length() != 12 || text[2] != ':' || text[5] != ':' || text[8] != ',' {
    raise InvalidSetting("expected HH:MM:SS,mmm")
  }
  let h = decimal(text[:2])
  let m = decimal(text[3:5])
  let s = decimal(text[6:8])
  let ms = decimal(text[9:])
  if m >= 60 || s >= 60 {
    raise InvalidSetting("caption minute or second out of range")
  }
  (((h * 60 + m) * 60 + s) * 1000 + ms).to_int64()
}

///|
fn pad(value : Int32, width : Int32) -> String {
  let digits = value.to_string()
  let zeros = "000"
  zeros[0:width - digits.length()].to_owned() + digits
}

///|
/// Format a millisecond boundary, rejecting negative times and hours
/// that would overflow the selected two-digit profile.
pub fn format_stamp(ms : Int64) -> String raise AuditError {
  if ms < 0L || ms > LAST_MS {
    raise InvalidSetting("timestamp outside SubRip range")
  }
  let total = ms.to_int()
  let hours = pad(total / 3600000, 2)
  let minutes = pad(total / 60000 % 60, 2)
  let seconds = pad(total / 1000 % 60, 2)
  let fraction = pad(total % 1000, 3)
  "\{hours}:\{minutes}:\{seconds},\{fraction}"
}

///|
fn parse_block(lines : Array[String]) -> Cue raise AuditError {
  if lines.length() < 3 {
    raise InvalidSetting("expected index, timestamp and text")
  }
  let number = decimal(lines[0][:].trim())
  if number < 1 {
    raise InvalidSetting("cue index must be positive")
  }
  guard lines[1].split_once("-->") is Some((a, b)) else {
    raise InvalidSetting("missing --> timing separator")
  }
  let start = parse_stamp(a.trim())
  let end = parse_stamp(b.trim())
  let out = StringBuilder()
  for i = 2; i < lines.length(); i = i + 1 {
    if i > 2 {
      out.write_string("\n")
    }
    out.write_string(lines[i])
  }
  Cue::new(start, end, out.to_string())
}

///|
/// Parse numbered UTF-8 SubRip text after decoding. Accept LF, CRLF,
/// bare CR and a single BOM. Source order and overlapping cues are
/// preserved. Nonstandard position fields are rejected.
pub fn parse_srt(input : StringView) -> Array[Cue] raise AuditError {
  if input.length() > MAX_TEXT {
    raise LimitExceeded("caption input exceeds \{MAX_TEXT} code units")
  }
  let text = input
    .to_owned()
    .replace_all(old="\r\n", new="\n")
    .replace_all(old="\r", new="\n")
  let clean = if text.has_prefix("\uFEFF") { text[1:] } else { text[:] }
  let cues = []
  let lines : Array[String] = []
  let mut row = 0
  let mut first = 0
  fn flush() -> Unit raise AuditError {
    if lines.is_empty() {
      return
    }
    if cues.length() >= MAX_CUES {
      raise LimitExceeded("too many captions")
    }
    let cue = parse_block(lines) catch {
      e => raise InvalidSetting("caption at line \{first}: \{e}")
    }
    cues.push(cue)
    lines.clear()
  }
  for line in clean.split("\n") {
    row += 1
    if line.trim().is_empty() {
      flush()
    } else {
      if lines.is_empty() {
        first = row
      }
      if lines.length() >= 32770 {
        raise LimitExceeded("too many lines in one caption")
      }
      lines.push(line.to_owned())
    }
  }
  flush()
  cues
}

///|
/// Count the decimal ordinal, two fixed-width timestamps, separator,
/// four LF code units and text. The transfer budget uses the same profile.
fn record_size(number : Int32, text : String) -> Int32 {
  number.to_string().length() + 2 * 12 + 5 + 4 + text.length()
}

///|
/// Serialize one-based cue numbers in supplied order. Output ends
/// with a blank line after the final record. No BOM is added.
pub fn write_srt(cues : ArrayView[Cue]) -> String raise AuditError {
  if cues.length() > MAX_CUES {
    raise LimitExceeded("too many captions to serialize")
  }
  let out = StringBuilder()
  let mut length = 0
  for i, cue in cues {
    let start = format_stamp(cue.start_ms)
    let end = format_stamp(cue.end_ms)
    let header = "\{i+1}\n\{start} --> \{end}\n"
    length += record_size(i + 1, cue.text)
    if length > MAX_TEXT {
      raise LimitExceeded("caption output exceeds \{MAX_TEXT} code units")
    }
    out.write_string(header)
    out.write_string(cue.text)
    out.write_string("\n\n")
  }
  out.to_string()
}
