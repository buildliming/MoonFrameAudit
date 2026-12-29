///|
pub using @frames {type Rate, type AuditError}

///|
/// A one-to-one, rate-preserving clip correspondence. Length counts
/// frames on either timeline. Both starts are zero based.
pub struct Link {
  source : Int32
  target : Int32
  length : Int32
  changed : Bool
}

///|
/// Create an independent correspondence for a manually supplied
/// editorial decision. Reel bounds are checked when building a map.
pub fn Link::new(
  source : Int32,
  target : Int32,
  length : Int32,
  changed~ : Bool = false,
) -> Link raise AuditError {
  if length < 1 ||
    length > 100000 ||
    source < 0 ||
    target < 0 ||
    source > 100000 - length ||
    target > 100000 - length {
    raise InvalidSetting("invalid frame link")
  }
  { source, target, length, changed, }
}

///|
/// A monotone partial bijection. Deleted source frames and target-only
/// additions are represented by gaps between links. Status changed
/// indicates at least one comparison in the chain reported a change.
pub struct EditMap {
  source_frames : Int32
  target_frames : Int32
  rate : Rate
  links : ReadOnlyArray[Link]
  paired : Int32
  changed : Int32
}

///|
/// Coalesce only if no material on either timeline is skipped and if
/// visual change status is constant.
fn append(out : Array[Link], item : Link) -> Unit {
  if !out.is_empty() {
    let last = out.length() - 1
    let prev = out[last]
    if prev.source + prev.length == item.source &&
      prev.target + prev.length == item.target &&
      prev.changed == item.changed {
      out[last] = { ..prev, length: prev.length + item.length, }
      return
    }
  }
  out.push(item)
}

///|
/// Validate the order supplied by the caller. Overlapping, out-of-range,
/// or backwards edits fail instead of being silently reordered.
pub fn EditMap::new(
  rate : Rate,
  source_frames : Int32,
  target_frames : Int32,
  links : ArrayView[Link],
) -> EditMap raise AuditError {
  if source_frames < 1 ||
    source_frames > 100000 ||
    target_frames < 1 ||
    target_frames > 100000 {
    raise InvalidSetting("map lengths must be in 1..100000")
  }
  if links.length() > source_frames.min(target_frames) {
    raise InvalidSetting("more links than available frame pairs")
  }
  let result = []
  let mut source_end = 0
  let mut target_end = 0
  let mut paired = 0
  let mut changed = 0
  for i, link in links {
    if link.source < source_end || link.target < target_end {
      raise InvalidSetting("overlap or reordering at link \{i}")
    }
    source_end = link.source + link.length
    target_end = link.target + link.length
    if source_end > source_frames || target_end > target_frames {
      raise InvalidSetting("out of bounds at link \{i}")
    }
    paired += link.length
    if link.changed {
      changed += link.length
    }
    append(result, link)
  }
  {
    rate,
    source_frames,
    target_frames,
    paired,
    changed,
    links: ReadOnlyArray::from_array(result[:]),
  }
}

///|
/// Project a reference to a candidate from a finished audit. No image
/// data, alignment costs, or per-frame arrays are retained.
pub fn EditMap::from_report(report : @audit.Report) -> EditMap raise AuditError {
  let links = []
  for run in report.runs {
    match run.kind {
      Match | Changed =>
        links.push(
          Link::new(
            run.reference.start,
            run.candidate.start,
            run.reference.end - run.reference.start,
            changed=run.kind is Changed,
          ),
        )
      Missing | Repeated | Inserted => ()
    }
  }
  EditMap::new(
    report.reference.rate,
    report.reference_frames,
    report.candidate_frames,
    links[:],
  )
}

///|
/// Map a timeline onto itself. Useful as the initial revision of a chain.
pub fn EditMap::identity(
  rate : Rate,
  frames : Int32,
) -> EditMap raise AuditError {
  let all = Link::new(0, 0, frames)
  EditMap::new(rate, frames, frames, [all])
}

///|
/// Invert only paired material. Inserted frames become unmapped sources.
pub fn EditMap::reverse(self : EditMap) -> EditMap {
  let swapped = []
  for link in self.links {
    swapped.push({ ..link, source: link.target, target: link.source, })
  }
  {
    ..self,
    source_frames: self.target_frames,
    target_frames: self.source_frames,
    links: ReadOnlyArray::from_array(swapped[:]),
  }
}

///|
/// Compose A to B and B to C by intersecting intervals on B. Complexity
/// is linear in link counts. Deletions cannot regain a correspondence.
/// The caller must identify B; rate and length alone do not prove identity.
pub fn EditMap::then_map(
  self : EditMap,
  next : EditMap,
) -> EditMap raise AuditError {
  if self.target_frames != next.source_frames || self.rate != next.rate {
    raise Incompatible("intermediate timeline has a different duration or rate")
  }
  let result = []
  let mut i = 0
  let mut j = 0
  while i < self.links.length() && j < next.links.length() {
    let left = self.links[i]
    let right = next.links[j]
    let left_end = left.target + left.length
    let right_end = right.source + right.length
    let start = left.target.max(right.source)
    let end = left_end.min(right_end)
    if start < end {
      append(result, {
        source: left.source + start - left.target,
        target: right.target + start - right.source,
        length: end - start,
        changed: left.changed || right.changed,
      })
    }
    if left_end <= right_end {
      i += 1
    }
    if right_end <= left_end {
      j += 1
    }
  }
  EditMap::new(self.rate, self.source_frames, next.target_frames, result[:])
}

///|
fn EditMap::first_after(self : EditMap, index : Int32) -> Int32 {
  let mut lo = 0
  let mut hi = self.links.length()
  while lo < hi {
    let mid = lo + (hi - lo) / 2
    let link = self.links[mid]
    if link.source + link.length <= index {
      lo = mid + 1
    } else {
      hi = mid
    }
  }
  lo
}

///|
/// Locate one source frame. A valid but deleted frame returns None.
/// An invalid lookup is a caller error and raises InvalidSetting.
pub fn EditMap::locate(
  self : EditMap,
  frame : Int32,
) -> Int32? raise AuditError {
  if frame < 0 || frame >= self.source_frames {
    raise InvalidSetting("frame outside source")
  }
  let pos = self.first_after(frame)
  if pos == self.links.length() || frame < self.links[pos].source {
    return None
  }
  let link = self.links[pos]
  Some(link.target + frame - link.source)
}

///|
/// Classify gaps on both sides without pretending an insertion and
/// deletion in a single gap have a known chronological order.
pub struct Gap {
  source_start : Int32
  source_end : Int32
  target_start : Int32
  target_end : Int32
}

///|
/// Report leading, internal and trailing discontinuities, including
/// simultaneous unmatched material in both revisions.
pub fn EditMap::gaps(self : EditMap) -> Array[Gap] {
  let result = []
  let mut a = 0
  let mut b = 0
  fn emit(left : Int32, right : Int32) {
    if left != a || right != b {
      result.push(Gap::{
        source_start: a,
        source_end: left,
        target_start: b,
        target_end: right,
      })
    }
  }
  for link in self.links {
    emit(link.source, link.target)
    a = link.source + link.length
    b = link.target + link.length
  }
  emit(self.source_frames, self.target_frames)
  result
}
