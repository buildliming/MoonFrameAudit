///|
pub using @frames {type AuditError, type Track, type Rate}

///|
/// Thresholds refer to 8-bit means of cells on the 16 by 12 grid.
/// A freeze compares each frame against a fixed anchor so a slow ramp
/// cannot accumulate arbitrarily large changes.
pub struct Policy {
  black : Int32
  white : Int32
  coverage : Int32
  flat_range : Int32
  freeze_delta : Int32
  min_hold : Int32
  min_solid : Int32
  jump_mean : Int32
  return_mean : Int32
}

///|
/// Set the inclusive black and white levels and required percentage of
/// cells. Holds and solid frames have independent minimum durations.
pub fn Policy::new(
  black~ : Int32 = 20,
  white~ : Int32 = 235,
  coverage~ : Int32 = 98,
  flat_range~ : Int32 = 3,
  freeze_delta~ : Int32 = 0,
  min_hold~ : Int32 = 5,
  min_solid~ : Int32 = 2,
  jump_mean~ : Int32 = 48,
  return_mean~ : Int32 = 5,
) -> Policy raise AuditError {
  if black < 0 || white > 255 || black >= white {
    raise InvalidSetting("expected 0 <= black < white <= 255")
  }
  if coverage < 51 || coverage > 100 {
    raise InvalidSetting("coverage must be a strict majority, 51..100")
  }
  if flat_range < 0 ||
    flat_range > 255 ||
    freeze_delta < 0 ||
    freeze_delta > 255 {
    raise InvalidSetting("uniformity and freeze thresholds must be in 0..255")
  }
  if min_hold < 2 || min_hold > 100000 || min_solid < 1 || min_solid > 100000 {
    raise InvalidSetting("hold must be 2..100000 and solid duration 1..100000")
  }
  if return_mean < 0 || jump_mean > 255 || return_mean >= jump_mean {
    raise InvalidSetting("expected 0 <= return_mean < jump_mean <= 255")
  }
  {
    black,
    white,
    coverage,
    flat_range,
    freeze_delta,
    min_hold,
    min_solid,
    jump_mean,
    return_mean,
  }
}

///|
/// Potential issues, not editorial judgments. A freeze may overlap a
/// dark, white or flat run. A flash replaces its two adjacent jumps.
#derive(Eq)
pub(all) enum Kind {
  Black
  White
  Flat
  Freeze
  Jump
  Flash
}

///|
pub extend Kind with Eq::{equal, not_equal}

///|
pub fn Kind::label(self : Kind) -> String {
  match self {
    Black => "black"
    White => "white"
    Flat => "flat"
    Freeze => "freeze"
    Jump => "jump"
    Flash => "flash"
  }
}

///|
/// A half-open [start,end) interval. Jump denotes the new frame after
/// the boundary. Flash denotes the intervening frame.
pub struct Finding {
  kind : Kind
  start : Int32
  end : Int32
  start_ms : Int64
  end_ms : Int64
}

///|
/// Mean and temporal movement in hundredths of one code value.
pub struct Observation {
  number : Int32
  mean_x100 : Int32
  minimum : Int32
  maximum : Int32
  movement_x100 : Int32?
  solid : Kind?
}

///|
fn distance(a : Bytes, b : Bytes) -> Int32 {
  let mut total = 0
  for i = 0; i < @frames.CELLS; i = i + 1 {
    total += (a[i].to_int() - b[i].to_int()).abs()
  }
  total
}

///|
fn close(a : Bytes, b : Bytes, tolerance : Int32) -> Bool {
  for i = 0; i < @frames.CELLS; i = i + 1 {
    if (a[i].to_int() - b[i].to_int()).abs() > tolerance {
      return false
    }
  }
  true
}

///|
fn scaled(total : Int32) -> Int32 {
  (total * 100 + @frames.CELLS / 2) / @frames.CELLS
}

///|
fn observe(
  data : Bytes,
  number : Int32,
  change : Int32?,
  policy : Policy,
) -> Observation {
  let mut minimum = 255
  let mut maximum = 0
  let mut total = 0
  let mut dark = 0
  let mut light = 0
  for byte in data {
    let value = byte.to_int()
    total += value
    minimum = minimum.min(value)
    maximum = maximum.max(value)
    if value <= policy.black {
      dark += 1
    }
    if value >= policy.white {
      light += 1
    }
  }
  let target = @frames.CELLS * policy.coverage
  let solid = if dark * 100 >= target {
    Some(Black)
  } else if light * 100 >= target {
    Some(White)
  } else if maximum - minimum <= policy.flat_range {
    Some(Flat)
  } else {
    None
  }
  let movement_x100 = change.map(scaled)
  { number, mean_x100: scaled(total), minimum, maximum, movement_x100, solid, }
}

///|
/// Summary values cover all input frames, including those in a finding.
pub struct Scan {
  frames : Int32
  rate : Rate
  policy : Policy
  findings : ReadOnlyArray[Finding]
  darkest : Observation
  brightest : Observation
  largest_jump : Observation?
  mean_x100 : Int32
  flagged_frames : Int32
}

///|
/// Online detector. Only three grids and the outstanding findings need
/// to survive between frames. finish closes the detector exactly once.
struct Detector {
  policy : Policy
  rate : Rate
  results : Array[Finding]
  mut count : Int32
  mut closed : Bool
  mut previous : Bytes?
  mut penultimate : Bytes?
  mut anchor : Bytes?
  mut hold_start : Int32
  mut solid : Kind?
  mut solid_start : Int32
  mut pending_jump : Bool
  mut darkest : Observation?
  mut brightest : Observation?
  mut largest_jump : Observation?
  mut total : Int64
}

///|
pub fn Detector::new(
  rate : Rate,
  policy? : Policy,
) -> Detector raise AuditError {
  let policy = match policy {
    Some(cfg) => cfg
    None => Policy::new()
  }
  {
    rate,
    policy,
    results: [],
    count: 0,
    closed: false,
    previous: None,
    penultimate: None,
    anchor: None,
    hold_start: 0,
    solid: None,
    solid_start: 0,
    pending_jump: false,
    darkest: None,
    brightest: None,
    largest_jump: None,
    total: 0L,
  }
}

///|
fn Detector::emit(
  self : Detector,
  kind : Kind,
  start : Int32,
  end : Int32,
) -> Unit raise AuditError {
  if self.results.length() >= 50000 {
    raise LimitExceeded("more than 50000 findings")
  }
  self.results.push({
    kind,
    start,
    end,
    start_ms: self.rate.milliseconds(start),
    end_ms: self.rate.milliseconds(end),
  })
}

///|
fn Detector::end_hold(self : Detector) -> Unit raise AuditError {
  if self.count - self.hold_start >= self.policy.min_hold {
    self.emit(Freeze, self.hold_start, self.count)
  }
}

///|
fn Detector::end_solid(self : Detector) -> Unit raise AuditError {
  if self.solid is Some(kind) &&
    self.count - self.solid_start >= self.policy.min_solid {
    self.emit(kind, self.solid_start, self.count)
  }
}

///|
fn Detector::transition(
  self : Detector,
  data : Bytes,
  change : Int32,
) -> Unit raise AuditError {
  let high = change >= self.policy.jump_mean * @frames.CELLS
  if self.pending_jump {
    if high &&
      self.penultimate is Some(before) &&
      distance(before, data) <= self.policy.return_mean * @frames.CELLS {
      self.emit(Flash, self.count - 1, self.count)
      self.pending_jump = false
      return
    }
    self.emit(Jump, self.count - 1, self.count)
  }
  self.pending_jump = high
}

///|
/// Push one row-major grid. The first observation has no temporal
/// predecessor. Invalid grid lengths are rejected before state changes.
pub fn Detector::push(
  self : Detector,
  data : Bytes,
) -> Observation raise AuditError {
  if self.closed {
    raise InvalidState("detector already closed")
  }
  if data.length() != @frames.CELLS {
    raise InvalidPlane("expected exactly 192 grid samples")
  }
  if self.count >= 100000 {
    raise LimitExceeded("detector exceeds 100000 frames")
  }
  errdefer {
    self.closed = true
  }
  let change = self.previous.map(fn(prev) { distance(prev, data) })
  let current = observe(data, self.count, change, self.policy)
  if self.anchor is Some(anchor) {
    if !close(anchor, data, self.policy.freeze_delta) {
      self.end_hold()
      self.hold_start = self.count
      self.anchor = Some(data)
    }
  } else {
    self.anchor = Some(data)
  }
  if current.solid != self.solid {
    self.end_solid()
    self.solid = current.solid
    self.solid_start = self.count
  }
  if change is Some(delta) {
    self.transition(data, delta)
    match self.largest_jump {
      Some(old) if old.movement_x100.unwrap() >= current.movement_x100.unwrap() =>
        ()
      _ => self.largest_jump = Some(current)
    }
  }
  match self.darkest {
    Some(old) if old.mean_x100 <= current.mean_x100 => ()
    _ => self.darkest = Some(current)
  }
  match self.brightest {
    Some(old) if old.mean_x100 >= current.mean_x100 => ()
    _ => self.brightest = Some(current)
  }
  self.total += current.mean_x100.to_int64()
  self.penultimate = self.previous
  self.previous = Some(data)
  self.count += 1
  current
}

///|
fn order(a : Finding, b : Finding) -> Int32 {
  if a.start != b.start {
    return a.start - b.start
  }
  if a.end != b.end {
    return a.end - b.end
  }
  a.kind.label().lexical_compare(b.kind.label())
}

///|
/// Flush pending runs at EOF and take the union when counting flagged
/// frames. Findings are sorted by start, end, then label in lexical order.
pub fn Detector::finish(self : Detector) -> Scan raise AuditError {
  if self.closed {
    raise InvalidState("detector already closed")
  }
  self.closed = true
  if self.count == 0 {
    raise InvalidState("no input frames")
  }
  self.end_solid()
  self.end_hold()
  if self.pending_jump {
    self.emit(Jump, self.count - 1, self.count)
  }
  self.results.sort_by(order)
  let mut until = 0
  let mut flagged_frames = 0
  for found in self.results {
    flagged_frames += (found.end - found.start.max(until)).max(0)
    until = until.max(found.end)
  }
  let frames = self.count.to_int64()
  {
    frames: self.count,
    policy: self.policy,
    rate: self.rate,
    findings: ReadOnlyArray::from_array(self.results[:]),
    darkest: self.darkest.unwrap(),
    brightest: self.brightest.unwrap(),
    largest_jump: self.largest_jump,
    flagged_frames,
    mean_x100: ((self.total + frames / 2L) / frames).to_int(),
  }
}

///|
/// Inspect a decoded track or a restored index with a single pass.
pub fn scan(track : Track, policy? : Policy) -> Scan raise AuditError {
  let detector = Detector::new(track.format.rate, policy?)
  for frame in track.thumbnails() {
    ignore(detector.push(frame))
  }
  detector.finish()
}
