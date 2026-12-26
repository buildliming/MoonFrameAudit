///|
/// Timeline on which a lookup or range starts.
pub(all) enum Side {
  Reference
  Candidate
}

///|
/// A frame has either a counterpart or a gap anchor on the other side.
/// An anchor may equal the length of the other track (a gap at EOF).
pub(all) enum Location {
  Counterpart(Int32, Kind)
  Gap(Int32, Kind)
}

///|
/// A fragment of a half-open input selection projected to the other track.
/// Deleted or added material has an empty destination and is never silently
/// mapped to a neighboring frame.
pub struct Projection {
  source : Span
  destination : Span
  kind : Kind
}

///|
fn Run::oriented(self : Run, side : Side) -> (Span, Span) {
  match side {
    Reference => (self.reference, self.candidate)
    Candidate => (self.candidate, self.reference)
  }
}

///|
fn Report::side_length(self : Report, side : Side) -> Int32 {
  match side {
    Reference => self.reference_frames
    Candidate => self.candidate_frames
  }
}

///|
/// Find the first span ending strictly after the requested frame. Searching
/// by end skips empty anchors at the same source position.
fn Report::run_after(self : Report, side : Side, index : Int32) -> Int32 {
  let mut lo = 0
  let mut hi = self.runs.length()
  while lo < hi {
    let mid = lo + (hi - lo) / 2
    let (src, _) = self.runs[mid].oriented(side)
    if src.end <= index {
      lo = mid + 1
    } else {
      hi = mid
    }
  }
  lo
}

///|
/// Look up a single zero-based frame in O(log runs). None indicates that
/// the source frame is out of bounds, while Gap is an observed edit.
pub fn Report::locate(self : Report, side : Side, index : Int32) -> Location? {
  if index < 0 || index >= self.side_length(side) {
    return None
  }
  let run = self.runs[self.run_after(side, index)]
  let (src, dst) = run.oriented(side)
  if dst.start == dst.end {
    Some(Gap(dst.start, run.kind))
  } else {
    Some(Counterpart(dst.start + index - src.start, run.kind))
  }
}

///|
/// Transfer a marker range from one clip to another. The output covers
/// every selected source frame once. Material that exists only on the
/// destination timeline creates a jump between adjacent projections.
pub fn Report::project(
  self : Report,
  side : Side,
  start : Int32,
  end : Int32,
) -> Array[Projection] raise AuditError {
  if start < 0 || end < start || end > self.side_length(side) {
    raise InvalidSetting("selection outside the source timeline")
  }
  let result = []
  if start == end {
    return result
  }
  let rate = self.reference.rate
  let first = self.run_after(side, start)
  for i = first; i < self.runs.length(); i = i + 1 {
    let run = self.runs[i]
    let (src, dst) = run.oriented(side)
    if src.start >= end {
      break
    }
    let left = src.start.max(start)
    let right = src.end.min(end)
    if right <= left {
      continue
    }
    let target = if dst.start == dst.end {
      dst
    } else {
      let shift = dst.start - src.start
      span(rate, left + shift, right + shift)
    }
    result.push({
      source: span(rate, left, right),
      destination: target,
      kind: run.kind,
    })
  }
  result
}
