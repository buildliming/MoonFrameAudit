///|
pub using @frames {type Rate, type AuditError}

///|
/// Rounding is mathematical floor, ceiling, or nearest with ties
/// away from zero. Negative timestamps are allowed for pre-roll.
pub(all) enum Rounding {
  Down
  Up
  Nearest
}

///|
const MAX_TICK : Int64 = 9223372036854775807L

///|
const MIN_TICK : Int64 = -9223372036854775807L - 1L

///|
/// Rescale signed timestamps between integer tick rates up to 1 GHz.
/// Quotient and remainder are scaled separately to avoid overflowing
/// when the final result fits even though ticks * to_hz would not.
pub fn rescale(
  ticks : Int64,
  from_hz : Int32,
  to_hz : Int32,
  rounding~ : Rounding = Nearest,
) -> Int64 raise AuditError {
  if from_hz < 1 || to_hz < 1 || from_hz > 1000000000 || to_hz > 1000000000 {
    raise InvalidSetting("clock rates must be between 1 and 1000000000")
  }
  let source = from_hz.to_int64()
  let target = to_hz.to_int64()
  let whole = ticks / source
  if whole > MAX_TICK / target || whole < MIN_TICK / target {
    raise LimitExceeded("clock conversion overflows Int64")
  }
  let base = whole * target
  let part = ticks % source * target
  let fraction = part % source
  let adjust = match rounding {
    Down if fraction < 0L => -1L
    Up if fraction > 0L => 1L
    Nearest if fraction.abs() * 2L >= source => if part < 0L { -1L } else { 1L }
    _ => 0L
  }
  let rest = part / source + adjust
  if (rest > 0L && base > MAX_TICK - rest) ||
    (rest < 0L && base < MIN_TICK - rest) {
    raise LimitExceeded("rounded timestamp overflows Int64")
  }
  base + rest
}

///|
/// Map a nonnegative elapsed time to a frame boundary. Down returns
/// the containing frame. Up returns the next boundary if inside a frame.
pub fn frame_at_ms(
  rate : Rate,
  ms : Int64,
  rounding~ : Rounding = Down,
) -> Int32 raise AuditError {
  if ms < 0L {
    raise InvalidSetting("frame time cannot be negative")
  }
  let frame = rescale(ms, 1000 * rate.denominator, rate.numerator, rounding~)
  if frame > 2147483647L {
    raise LimitExceeded("frame index exceeds Int32")
  }
  frame.to_int()
}

///|
/// Convert a boundary without incrementally adding rounded durations.
/// Use this for FFmpeg PTS in microseconds or common audio sample clocks.
pub fn ticks_at_frame(
  rate : Rate,
  frame : Int32,
  hz~ : Int32 = 1000000,
  rounding~ : Rounding = Nearest,
) -> Int64 raise AuditError {
  if frame < 0 {
    raise InvalidSetting("frame index cannot be negative")
  }
  let units = frame.to_int64() * rate.denominator.to_int64()
  rescale(units, rate.numerator, hz, rounding~)
}

///|
/// Lower bound on a monotone sequence of rounded millisecond boundaries.
/// Unlike rounding the inverse rate, this exactly recovers times emitted
/// by Rate::milliseconds when each boundary has a distinct label.
pub fn boundary(
  rate : Rate,
  ms : Int64,
  frames : Int32,
  rounding~ : Rounding = Nearest,
) -> Int32 raise AuditError {
  if frames < 0 || ms < 0L || ms > rate.milliseconds(frames) {
    raise InvalidSetting("timestamp outside timeline")
  }
  let mut lo = 0
  let mut hi = frames
  while lo < hi {
    let mid = lo + (hi - lo) / 2
    if rate.milliseconds(mid) < ms {
      lo = mid + 1
    } else {
      hi = mid
    }
  }
  let after = rate.milliseconds(lo)
  if after == ms || lo == 0 {
    return lo
  }
  match rounding {
    Up => lo
    Down => lo - 1
    Nearest => {
      let before = rate.milliseconds(lo - 1)
      if ms - before < after - ms {
        lo - 1
      } else {
        lo
      }
    }
  }
}
