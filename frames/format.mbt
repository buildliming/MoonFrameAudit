///|
/// All errors caused by an input or a configurable limit are recoverable.
pub(all) suberror AuditError {
  InvalidFormat(String)
  InvalidPlane(String)
  InvalidSetting(String)
  LimitExceeded(String)
  InvalidState(String)
  Incompatible(String)
}

///|
pub extend AuditError with Show::{to_string, output}

///|
pub impl Show for AuditError with fn output(self, logger) {
  let (category, reason) = match self {
    InvalidFormat(reason) => ("Y4M", reason)
    InvalidPlane(reason) => ("frame", reason)
    InvalidSetting(reason) => ("option", reason)
    LimitExceeded(reason) => ("limit", reason)
    InvalidState(reason) => ("state", reason)
    Incompatible(reason) => ("comparison", reason)
  }
  logger.write_string("\{category}: \{reason}")
}

///|
/// Constant frame rate, normalized so that equivalent time bases compare equal.
#derive(Eq)
pub struct Rate {
  numerator : Int32
  denominator : Int32
}

///|
pub extend Rate with Eq::{equal, not_equal}

///|
pub fn Rate::new(
  numerator : Int32,
  denominator : Int32,
) -> Rate raise AuditError {
  if numerator <= 0 ||
    denominator <= 0 ||
    numerator > 1000000 ||
    denominator > 1000000 {
    raise InvalidSetting("frame rate terms must be in 1..1000000")
  }
  let mut a = numerator
  let mut b = denominator
  while b != 0 {
    let rem = a % b
    a = b
    b = rem
  }
  { numerator: numerator / a, denominator: denominator / a, }
}

///|
/// Convert a boundary to milliseconds, rounded once. No per-frame drift.
/// The product fits Int64 even for the largest nonnegative Int frame.
pub fn Rate::milliseconds(self : Rate, frame : Int32) -> Int64 raise AuditError {
  if frame < 0 {
    raise InvalidSetting("negative frame index")
  }
  let ticks = frame.to_int64() * self.denominator.to_int64() * 1000L
  (ticks + self.numerator.to_int64() / 2L) / self.numerator.to_int64()
}

///|
/// Input geometry for contiguous or strided 8-bit luma frames.
pub struct Format {
  width : Int32
  height : Int32
  rate : Rate
}

///|
pub fn Format::new(
  width : Int32,
  height : Int32,
  rate : Rate,
) -> Format raise AuditError {
  if width < COLS || height < ROWS {
    raise InvalidPlane("need at least 16 x 12 pixels for the analysis grid")
  }
  if width > 16384 || height > 16384 || width * height > 33554432 {
    raise LimitExceeded("maximum 16384 per side and 33554432 pixels")
  }
  { width, height, rate, }
}

///|
/// Parsed byte layout. Chroma is skipped in the stream, never interpreted as luma.
pub struct Header {
  format : Format
  chroma : String
  luma_bytes : Int32
  frame_bytes : Int32
}

///|
fn decimal(text : StringView) -> Int32 raise AuditError {
  if text.is_empty() {
    raise InvalidFormat("empty numeric field")
  }
  let mut value = 0
  for ch in text {
    if ch < '0' || ch > '9' {
      raise InvalidFormat("expected a positive decimal integer")
    }
    value = value * 10 + (ch.to_int() - 48)
    if value > 1000000 {
      raise LimitExceeded("header field above 1000000")
    }
  }
  value
}

///|
fn parse_rate(text : StringView) -> Rate raise AuditError {
  guard text.split_once(":") is Some((num, den)) else {
    raise InvalidFormat("expected Fnum:den")
  }
  Rate::new(decimal(num), decimal(den))
}

///|
fn chroma_size(
  width : Int32,
  height : Int32,
  mode : String,
) -> Int32 raise AuditError {
  let half_width = (width + 1) / 2
  let half_height = (height + 1) / 2
  match mode {
    "mono" => 0
    "420" | "420jpeg" | "420mpeg2" | "420paldv" => 2 * half_width * half_height
    "422" => 2 * half_width * height
    "444" => 2 * width * height
    _ => raise InvalidFormat("unsupported chroma or bit depth C\{mode}")
  }
}

///|
fn check_line(line : BytesView) -> Unit raise AuditError {
  if line.length() > 4096 {
    raise LimitExceeded("header exceeds 4096 bytes")
  }
  for byte in line {
    if byte < 32 || byte > 126 {
      raise InvalidFormat("expected printable ASCII in header")
    }
  }
}

///|
/// Parse a single YUV4MPEG2 stream header, without the line terminator.
/// Width, height and a nonzero frame rate are mandatory for timed reports.
pub fn parse_header(line : BytesView) -> Header raise AuditError {
  check_line(line)
  let text = @utf8.decode_lossy(line)
  guard text.has_prefix("YUV4MPEG2 ") else {
    raise InvalidFormat("missing YUV4MPEG2 signature")
  }
  let mut width = None
  let mut height = None
  let mut rate = None
  let mut chroma = None
  let mut interlace = false
  for field in text[10:].split(" ") {
    if field.is_empty() {
      continue
    }
    let value = field[1:]
    match field[0] {
      'W' if width is None => width = Some(decimal(value))
      'H' if height is None => height = Some(decimal(value))
      'F' if rate is None => rate = Some(parse_rate(value))
      'C' if chroma is None => chroma = Some(value.to_owned())
      'I' if !interlace => {
        interlace = true
        if value != "p" && value != "?" {
          raise InvalidFormat(
            "only progressive or unspecified scan is supported",
          )
        }
      }
      'W' | 'H' | 'F' | 'C' | 'I' =>
        raise InvalidFormat("duplicate field \{field}")
      'A' | 'X' => ()
      _ => raise InvalidFormat("unknown field \{field}")
    }
  }
  guard (width, height, rate) is (Some(w), Some(h), Some(fps)) else {
    raise InvalidFormat("need W, H and F fields")
  }
  let format = Format::new(w, h, fps)
  let chroma = chroma.unwrap_or("420jpeg")
  let luma_bytes = w * h
  {
    format,
    chroma,
    luma_bytes,
    frame_bytes: luma_bytes + chroma_size(w, h, chroma),
  }
}
