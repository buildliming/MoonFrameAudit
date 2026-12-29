///|
/// Presentation-order boundaries in the caller's clock. The final
/// boundary is exclusive, so duration is explicit for the last frame.
/// Supports signed start times and nonuniform frame durations.
pub struct Stamps {
  hz : Int32
  frames : Int32
  start : Int64
  end : Int64
  priv boundaries : ReadOnlyArray[Int64]
}

///|
/// A copy of the supplied timeline is retained. Duplicate or regressing
/// timestamps are rejected with their position, never silently sorted.
pub fn Stamps::new(
  hz : Int32,
  boundaries : ArrayView[Int64],
) -> Stamps raise AuditError {
  if hz < 1 || hz > 1000000000 {
    raise InvalidSetting("invalid PTS clock")
  }
  let frames = boundaries.length() - 1
  if frames < 1 || frames > 100000 {
    raise InvalidSetting("expected 1..100000 presentation intervals")
  }
  for i, stamp in boundaries {
    if stamp < -4000000000000000000L || stamp > 4000000000000000000L {
      raise LimitExceeded("timestamps must be within +/- 4e18 ticks")
    }
    if i > 0 && stamp <= boundaries[i - 1] {
      raise InvalidSetting("non-increasing presentation time at \{i}")
    }
  }
  {
    hz,
    frames,
    start: boundaries[0],
    end: boundaries[frames],
    boundaries: ReadOnlyArray::from_array(boundaries),
  }
}

///|
/// Construct a drift-free constant-rate presentation schedule.
/// The clock must be fine enough to distinguish adjacent frames.
pub fn Stamps::constant(
  rate : Rate,
  frames : Int32,
  hz~ : Int32 = 1000000,
) -> Stamps raise AuditError {
  check_density(rate, hz)
  if frames < 1 || frames > 100000 {
    raise InvalidSetting("frame count must be in 1..100000")
  }
  let times = []
  for i = 0; i <= frames; i = i + 1 {
    times.push(ticks_at_frame(rate, i, hz~))
  }
  Stamps::new(hz, times[:])
}

///|
fn check_density(rate : Rate, hz : Int32) -> Unit raise AuditError {
  if hz < 1 ||
    hz > 1000000000 ||
    hz.to_int64() * rate.denominator.to_int64() < rate.numerator.to_int64() {
    raise InvalidSetting("clock is too coarse or outside 1..1000000000")
  }
}

///|
/// Boundary frames returns the exclusive end tick.
pub fn Stamps::tick(self : Stamps, boundary : Int32) -> Int64? {
  if boundary >= 0 && boundary <= self.frames {
    Some(self.boundaries[boundary])
  } else {
    None
  }
}

///|
pub fn Stamps::duration(self : Stamps, index : Int32) -> Int64? {
  if index >= 0 && index < self.frames {
    Some(self.boundaries[index + 1] - self.boundaries[index])
  } else {
    None
  }
}

///|
/// Binary search for the unique containing [start,end) frame.
pub fn Stamps::locate(self : Stamps, tick : Int64) -> Int32? {
  if tick < self.start || tick >= self.end {
    return None
  }
  let mut lo = 0
  let mut hi = self.frames
  while hi - lo > 1 {
    let mid = lo + (hi - lo) / 2
    if self.boundaries[mid] <= tick {
      lo = mid
    } else {
      hi = mid
    }
  }
  Some(lo)
}

///|
/// Diagnostics compare each duration against the corresponding rounded
/// interval in a drift-free nominal clock. Phase includes any accumulated
/// divergence from the first frame; timestamp origins are ignored.
pub struct Cadence {
  shortest : Int64
  longest : Int64
  early : Int32
  late : Int32
  worst_interval : Int32
  worst_delta : Int64
  worst_boundary : Int32
  worst_phase : Int64
  end_drift : Int64
}

///|
pub fn Stamps::cadence(
  self : Stamps,
  rate : Rate,
  tolerance~ : Int64 = 1L,
) -> Cadence raise AuditError {
  if tolerance < 0L {
    raise InvalidSetting("negative timestamp tolerance")
  }
  check_density(rate, self.hz)
  let mut shortest = self.end - self.start
  let mut longest = 0L
  let mut early = 0
  let mut late = 0
  let mut worst_interval = 0
  let mut worst_delta = 0L
  let mut worst_boundary = 0
  let mut worst_phase = 0L
  let mut ideal = 0L
  for i = 0; i < self.frames; i = i + 1 {
    let actual = self.boundaries[i + 1] - self.boundaries[i]
    let next = ticks_at_frame(rate, i + 1, hz=self.hz)
    let delta = actual - (next - ideal)
    let phase = self.boundaries[i + 1] - self.start - next
    if delta.abs() > worst_delta.abs() {
      worst_delta = delta
      worst_interval = i
    }
    if phase.abs() > worst_phase.abs() {
      worst_phase = phase
      worst_boundary = i + 1
    }
    shortest = shortest.min(actual)
    longest = longest.max(actual)
    if delta < -tolerance {
      early += 1
    } else if delta > tolerance {
      late += 1
    }
    ideal = next
  }
  {
    shortest,
    longest,
    early,
    late,
    worst_interval,
    worst_delta,
    worst_boundary,
    worst_phase,
    end_drift: self.end - self.start - ideal,
  }
}

///|
/// Each entry references a source frame at the rounded output frame
/// start. No interpolation is performed. The last output frame may
/// extend past the source end by less than one scheduled interval.
pub struct Sampling {
  source_frames : Int32
  rate : Rate
  indices : ReadOnlyArray[Int32]
  omitted : Int32
  repeated : Int32
}

///|
/// Normalize presentation times with a sample-and-hold schedule.
/// Source and target cursors move monotonically, so this is linear
/// in the sum of their lengths.
pub fn Stamps::schedule(
  self : Stamps,
  target : Rate,
) -> Sampling raise AuditError {
  check_density(target, self.hz)
  let indices = []
  let mut source = 0
  let mut repeated = 0
  let mut last = -1
  while true {
    let at = ticks_at_frame(target, indices.length(), hz=self.hz)
    if at >= self.end - self.start {
      break
    }
    if indices.length() >= 100000 {
      raise LimitExceeded("sampling would exceed 100000 frames")
    }
    while source + 1 < self.frames &&
          self.boundaries[source + 1] - self.start <= at {
      source += 1
    }
    if last == source {
      repeated += 1
    }
    indices.push(source)
    last = source
  }
  let omitted = self.frames - (indices.length() - repeated)
  {
    source_frames: self.frames,
    rate: target,
    indices: ReadOnlyArray::from_array(indices[:]),
    omitted,
    repeated,
  }
}

///|
/// Apply the timing map to indexed thumbnails while preserving provenance
/// in indices. The input track's rate metadata is superseded by its PTS.
pub fn Sampling::apply(
  self : Sampling,
  track : @frames.Track,
) -> @frames.Track raise AuditError {
  if self.source_frames != track.length() {
    raise Incompatible("PTS count differs from indexed track length")
  }
  let src = track.format
  let result = @frames.Track::new(
    @frames.Format::new(src.width, src.height, self.rate),
  )
  for frame in self.indices {
    result.append_frame(track, frame)
  }
  result
}
