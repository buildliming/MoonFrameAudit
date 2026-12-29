///|
/// A one-day editing timecode scale. The nominal counter rate and
/// dropped label count are distinct from elapsed playback time.
pub struct Timecode {
  rate : Rate
  nominal : Int32
  dropped : Int32
  frames_per_day : Int32
}

///|
/// Integer rates up to 99 and common 1000/1001 rates are supported.
/// Drop labels are defined only for 30000/1001 and 60000/1001.
/// At 59.94 the display is full-rate, with labels 00 through 59.
pub fn Timecode::new(
  rate : Rate,
  drop~ : Bool = false,
) -> Timecode raise AuditError {
  let nominal = if rate.denominator == 1 && rate.numerator <= 99 {
    rate.numerator
  } else if rate.denominator == 1001 {
    match rate.numerator {
      24000 => 24
      30000 => 30
      48000 => 48
      60000 => 60
      _ => raise InvalidSetting("unsupported fractional timecode rate")
    }
  } else {
    raise InvalidSetting("unsupported timecode rate")
  }
  let dropped = if !drop {
    0
  } else if rate.denominator == 1001 && (nominal == 30 || nominal == 60) {
    nominal / 15
  } else {
    raise InvalidSetting("drop labels require 30000/1001 or 60000/1001")
  }
  let frames_per_day = 144 * (600 * nominal - 9 * dropped)
  { rate, nominal, dropped, frames_per_day, }
}

///|
fn pair(n : Int32) -> String {
  if n < 10 {
    "0\{n}"
  } else {
    n.to_string()
  }
}

///|
fn digits(input : StringView) -> Int32 raise AuditError {
  let mut n = 0
  for char in input {
    if char < '0' || char > '9' {
      raise InvalidSetting("expected decimal timecode field")
    }
    n = n * 10 + char.to_int() - 48
  }
  n
}

///|
/// Format a zero-based frame without silently wrapping at midnight.
/// The first minute in each ten-minute group has no omitted labels.
pub fn Timecode::format(
  self : Timecode,
  frame : Int32,
) -> String raise AuditError {
  if frame < 0 || frame >= self.frames_per_day {
    raise InvalidSetting("timecode address outside a day")
  }
  let per_ten = 600 * self.nominal - 9 * self.dropped
  let per_short = 60 * self.nominal - self.dropped
  let groups = frame / per_ten
  let within = frame % per_ten
  let short_minutes = (within - self.dropped).max(0) / per_short
  let labels = frame + (groups * 9 + short_minutes) * self.dropped
  let seconds = labels / self.nominal
  let h = pair(seconds / 3600)
  let m = pair(seconds / 60 % 60)
  let s = pair(seconds % 60)
  let f = pair(labels % self.nominal)
  let sep = if self.dropped == 0 { ":" } else { ";" }
  "\{h}:\{m}:\{s}\{sep}\{f}"
}

///|
/// Validate every field and separator, including the forbidden labels
/// at non-tenth minute boundaries. No sign or whitespace is accepted.
pub fn Timecode::parse(
  self : Timecode,
  text : StringView,
) -> Int32 raise AuditError {
  let sep : UInt16 = if self.dropped == 0 { ':' } else { ';' }
  if text.length() != 11 || text[2] != ':' || text[5] != ':' || text[8] != sep {
    raise InvalidSetting("invalid timecode layout or drop separator")
  }
  let hour = digits(text[:2])
  let minute = digits(text[3:5])
  let second = digits(text[6:8])
  let frame = digits(text[9:])
  if hour > 23 || minute > 59 || second > 59 || frame >= self.nominal {
    raise InvalidSetting("timecode field out of range")
  }
  if minute % 10 != 0 && second == 0 && frame < self.dropped {
    raise InvalidSetting("timecode uses an omitted label")
  }
  let minutes = hour * 60 + minute
  let before = self.dropped * (minutes - minutes / 10)
  (minutes * 60 + second) * self.nominal + frame - before
}

///|
/// Add a signed frame offset to a valid origin. Wrapping is opt-in.
pub fn Timecode::offset(
  self : Timecode,
  origin : StringView,
  frames : Int32,
  wrap~ : Bool = false,
) -> String raise AuditError {
  let start = self.parse(origin)
  let limit = self.frames_per_day
  if !wrap && (frames < -start || frames >= limit - start) {
    raise InvalidSetting("offset crosses the day boundary")
  }
  self.format((start + frames % limit + limit) % limit)
}
