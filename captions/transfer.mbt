///|
/// Split preserves every surviving part but never covers a target-only
/// insertion. Span keeps a continuous cue between the surviving ends.
/// Intact skips cues crossing any insertion, deletion or visual change.
pub(all) enum Strategy {
  Split
  Span
  Intact
}

///|
/// An outcome exists for every input cue, even if nothing survives.
pub(all) enum Outcome {
  Kept
  Adjusted
  Divided
  Deleted
  NeedsReview
}

///|
pub fn Outcome::label(self : Outcome) -> String {
  match self {
    Kept => "kept"
    Adjusted => "adjusted"
    Divided => "divided"
    Deleted => "deleted"
    NeedsReview => "review"
  }
}

///|
/// Result offsets refer to the half-open range of emitted cues in a
/// Transfer. All frame numbers and cue ordinals are zero based.
pub struct Decision {
  input : Int32
  first_output : Int32
  past_output : Int32
  source_start : Int32
  source_end : Int32
  removed : Int32
  added_inside : Int32
  changed : Int32
  outcome : Outcome
}

///|
pub struct Transfer {
  cues : ReadOnlyArray[Cue]
  decisions : ReadOnlyArray[Decision]
  dropped : Int32
  split : Int32
  review : Int32
}

///|
priv struct Builder {
  map : @timeline.EditMap
  strategy : Strategy
  output : Array[Cue]
  decisions : Array[Decision]
  mut size : Int32
  mut work : Int32
  mut dropped : Int32
  mut split : Int32
  mut review : Int32
}

///|
/// Preserve the sub-frame millisecond offsets at surviving outer
/// boundaries when possible. Interior pieces stop at edit boundaries.
fn Builder::emit(
  self : Builder,
  cue : Cue,
  left : Int32,
  right : Int32,
  trim_left : Int64,
  trim_right : Int64,
) -> Unit raise AuditError {
  let rate = self.map.rate
  let start = rate.milliseconds(left) + trim_left
  let end = rate.milliseconds(right) - trim_right
  if start >= end {
    raise InvalidSetting("rounded transfer collapses a cue, use frame snapping")
  }
  validate_time(start, end)
  if self.output.length() >= MAX_CUES {
    raise LimitExceeded("too many output captions")
  }
  self.size += record_size(self.output.length() + 1, cue.text)
  if self.size > MAX_TEXT {
    raise LimitExceeded("caption transfer exceeds output limit")
  }
  self.output.push({ start_ms: start, end_ms: end, text: cue.text, })
}

///|
fn Builder::transfer_one(
  self : Builder,
  item : Cue,
  selection : @timeline.Selection,
  snap : Bool,
) -> Outcome raise AuditError {
  let pieces = selection.pieces
  if pieces.length() == 0 {
    self.dropped += 1
    return Deleted
  }
  let edited = selection.removed > 0 ||
    selection.added_inside > 0 ||
    selection.changed > 0
  if self.strategy is Intact && edited {
    self.review += 1
    return NeedsReview
  }
  let first = pieces[0]
  let last = pieces[pieces.length() - 1]
  let rate = self.map.rate
  let trim_left = if !snap && first.source == selection.start {
    item.start_ms - rate.milliseconds(selection.start)
  } else {
    0L
  }
  let trim_right = if !snap && last.source + last.length == selection.end {
    rate.milliseconds(selection.end) - item.end_ms
  } else {
    0L
  }
  let ranges = selection.ranges()
  if self.strategy is Split && ranges.length() > 1 {
    for i, segment in ranges {
      let left = if i == 0 { trim_left } else { 0L }
      let right = if i + 1 == ranges.length() { trim_right } else { 0L }
      self.emit(item, segment.start, segment.end, left, right)
    }
    self.split += 1
    return Divided
  }
  self.emit(
    item,
    first.target,
    last.target + last.length,
    trim_left,
    trim_right,
  )
  let result = self.output[self.output.length() - 1]
  if edited || result.start_ms != item.start_ms || result.end_ms != item.end_ms {
    Adjusted
  } else {
    Kept
  }
}

///|
/// Transfer display intervals through one audit or a composed map.
/// Reject out-of-bounds cues. By default the exact millisecond offsets
/// at surviving ends are retained. snap expands to whole source frames.
pub fn transfer(
  map : @timeline.EditMap,
  cues : ArrayView[Cue],
  strategy~ : Strategy = Split,
  snap~ : Bool = false,
) -> Transfer raise AuditError {
  if cues.length() > MAX_CUES {
    raise LimitExceeded("too many input captions")
  }
  let rate = map.rate
  if rate.numerator > 1000 * rate.denominator {
    raise Incompatible("sub-millisecond frame durations cannot use SubRip")
  }
  let state : Builder = {
    map,
    strategy,
    output: [],
    decisions: [],
    size: 0,
    work: 0,
    dropped: 0,
    split: 0,
    review: 0,
  }
  for input, cue in cues {
    let start = @timing.boundary(
      rate,
      cue.start_ms,
      map.source_frames,
      rounding=Down,
    )
    let end = @timing.boundary(rate, cue.end_ms, map.source_frames, rounding=Up)
    let selection = map.select(start, end)
    state.work += selection.pieces.length()
    if state.work > 1000000 {
      raise LimitExceeded("too many cue intersections")
    }
    let first_output = state.output.length()
    let outcome = state.transfer_one(cue, selection, snap)
    state.decisions.push({
      input,
      first_output,
      past_output: state.output.length(),
      outcome,
      source_start: start,
      source_end: end,
      removed: selection.removed,
      added_inside: selection.added_inside,
      changed: selection.changed,
    })
  }
  {
    cues: ReadOnlyArray::from_array(state.output[:]),
    decisions: ReadOnlyArray::from_array(state.decisions[:]),
    dropped: state.dropped,
    split: state.split,
    review: state.review,
  }
}

///|
/// Return normalized SubRip, retaining the same order as the decisions.
pub fn Transfer::srt(self : Transfer) -> String raise AuditError {
  let output = []
  for cue in self.cues {
    output.push(cue)
  }
  write_srt(output[:])
}

///|
/// The decision log contains no caption text.
pub fn Transfer::json(self : Transfer) -> Json {
  let rows = []
  for item in self.decisions {
    let row : Json = {
      "input": @json.to_json(item.input),
      "outputs": @json.to_json([item.first_output, item.past_output]),
      "frames": @json.to_json([item.source_start, item.source_end]),
      "removed": @json.to_json(item.removed),
      "added_inside": @json.to_json(item.added_inside),
      "changed": @json.to_json(item.changed),
      "outcome": Json::string(item.outcome.label()),
    }
    rows.push(row)
  }
  {
    "schema": "moonframeaudit/captions/1",
    "emitted": @json.to_json(self.cues.length()),
    "deleted": @json.to_json(self.dropped),
    "split": @json.to_json(self.split),
    "review": @json.to_json(self.review),
    "decisions": Json::array(rows),
  }
}
