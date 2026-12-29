///|
/// A half-open source range projected through surviving material.
/// removed counts missing source frames. added_inside counts skipped
/// destination frames between the first and last surviving pairs.
pub struct Selection {
  start : Int32
  end : Int32
  removed : Int32
  added_inside : Int32
  changed : Int32
  pieces : ReadOnlyArray[Link]
}

///|
/// Project an interval in O(log links + returned pieces). Selections
/// outside the source are rejected. Empty selections are supported.
pub fn EditMap::select(
  self : EditMap,
  start : Int32,
  end : Int32,
) -> Selection raise AuditError {
  if start < 0 || start > end || end > self.source_frames {
    raise InvalidSetting("selection outside source")
  }
  let mut removed = end - start
  let mut added_inside = 0
  let mut changed = 0
  let pieces = []
  let mut prev_end = None
  for i = self.first_after(start); i < self.links.length(); i = i + 1 {
    let item = self.links[i]
    if item.source >= end {
      break
    }
    let source = item.source.max(start)
    let until = end.min(item.source + item.length)
    let length = until - source
    if length == 0 {
      continue
    }
    let target = item.target + source - item.source
    if prev_end is Some(after) {
      added_inside += target - after
    }
    prev_end = Some(target + length)
    if item.changed {
      changed += length
    }
    removed -= length
    pieces.push(Link::{ source, target, length, changed: item.changed, })
  }
  {
    start,
    end,
    removed,
    added_inside,
    changed,
    pieces: ReadOnlyArray::from_array(pieces[:]),
  }
}

///|
/// A contiguous target range, annotated if any of its pixels were
/// classified as changed by any revision in the chain.
pub struct Range {
  start : Int32
  end : Int32
  changed : Bool
}

///|
/// Merge touching pieces, never bridge new material. Removing source
/// material may shorten a cue without splitting it on the target.
pub fn Selection::ranges(self : Selection) -> Array[Range] {
  let ranges : Array[Range] = []
  for link in self.pieces {
    let end = link.target + link.length
    if !ranges.is_empty() {
      let k = ranges.length() - 1
      let last = ranges[k]
      if last.end == link.target {
        ranges[k] = {
          start: last.start,
          end,
          changed: last.changed || link.changed,
        }
        continue
      }
    }
    ranges.push({ start: link.target, end, changed: link.changed, })
  }
  ranges
}

///|
/// Choose an explicit direction when a point falls on an edit.
pub(all) enum Bias {
  Before
  After
}

///|
/// Transfer an edit boundary, including end-of-stream. Before follows
/// the left neighbor, After the right. If that neighbor was deleted,
/// return None rather than moving the marker to an arbitrary survivor.
pub fn EditMap::edge(
  self : EditMap,
  boundary : Int32,
  bias : Bias,
) -> Int32? raise AuditError {
  if boundary < 0 || boundary > self.source_frames {
    raise InvalidSetting("boundary outside source")
  }
  match bias {
    Before if boundary == 0 => Some(0)
    Before => self.locate(boundary - 1).map(fn(frame) { frame + 1 })
    After if boundary == self.source_frames => Some(self.target_frames)
    After => self.locate(boundary)
  }
}

///|
/// Crop the two revisions independently. Coordinates are rebased to
/// the new starts. A pair survives only when both frames are included.
pub fn EditMap::crop(
  self : EditMap,
  source_start : Int32,
  source_end : Int32,
  target_start : Int32,
  target_end : Int32,
) -> EditMap raise AuditError {
  if source_start >= source_end ||
    target_start < 0 ||
    target_start >= target_end ||
    target_end > self.target_frames {
    raise InvalidSetting("empty or invalid crop")
  }
  let selected = self.select(source_start, source_end)
  let links = []
  for piece in selected.pieces {
    let left = target_start.max(piece.target)
    let right = target_end.min(piece.target + piece.length)
    if left < right {
      links.push(Link::{
        source: piece.source - source_start + left - piece.target,
        target: left - target_start,
        length: right - left,
        changed: piece.changed,
      })
    }
  }
  EditMap::new(
    self.rate,
    source_end - source_start,
    target_end - target_start,
    links[:],
  )
}

///|
/// Materialize two thumbnail tracks containing only corresponding pairs.
/// This is useful for independent quality checks with a zero-width band.
pub fn EditMap::paired_tracks(
  self : EditMap,
  source : @frames.Track,
  target : @frames.Track,
) -> (@frames.Track, @frames.Track) raise AuditError {
  if source.length() != self.source_frames ||
    target.length() != self.target_frames ||
    source.format.rate != self.rate ||
    target.format.rate != self.rate {
    raise Incompatible("frame counts or rates differ from edit map")
  }
  if self.paired == 0 {
    raise Incompatible("no surviving pairs")
  }
  let a = @frames.Track::new(source.format)
  let b = @frames.Track::new(target.format)
  for link in self.links {
    for i = 0; i < link.length; i = i + 1 {
      a.append_frame(source, link.source + i)
      b.append_frame(target, link.target + i)
    }
  }
  (a, b)
}
