///|
/// Changed and Match consume one frame on each track. Missing advances the
/// reference only. Inserted and Repeated advance the candidate only.
#derive(Eq)
pub(all) enum Kind {
  Match
  Changed
  Missing
  Inserted
  Repeated
}

///|
pub extend Kind with Eq::{equal, not_equal}

///|
pub fn Kind::label(self : Kind) -> String {
  match self {
    Match => "match"
    Changed => "changed"
    Missing => "missing"
    Inserted => "inserted"
    Repeated => "repeated"
  }
}

///|
/// Half-open frame and millisecond boundaries. An empty range marks the
/// insertion point on the side that did not advance.
pub struct Span {
  start : Int32
  end : Int32
  start_ms : Int64
  end_ms : Int64
}

///|
fn span(rate : Rate, start : Int32, end : Int32) -> Span raise AuditError {
  {
    start,
    end,
    start_ms: rate.milliseconds(start),
    end_ms: rate.milliseconds(end),
  }
}

///|
/// A representative changed pair. Largest mean error wins, then largest
/// peak, then earliest pair. Regions describe just this pair, not a union.
pub struct Evidence {
  ref_index : Int32
  cand_index : Int32
  difference : Difference
  reference : Bytes
  candidate : Bytes
}

///|
/// One maximal run of a single classification in the alignment.
pub struct Run {
  kind : Kind
  reference : Span
  candidate : Span
  evidence : Evidence?
}

///|
/// Counts of aligned frame pairs and one-sided frames. A repeated frame
/// is counted only as repeated, never again as inserted.
pub struct Counts {
  matched : Int32
  changed : Int32
  missing : Int32
  inserted : Int32
  repeated : Int32
}

///|
pub fn Counts::issues(self : Counts) -> Int32 {
  self.changed + self.missing + self.inserted + self.repeated
}

///|
/// Configuration snapshot for repeatable reports.
pub struct Settings {
  exact_grid : Bool
  window : Int32
  gap : Int32
  mean : Int32
  cell : Int32
  repeat : Int32
}

///|
/// A report owns its frame counts and evidence even if the tracks are later
/// extended. Retrieve the complete edit script separately with align.
pub struct Report {
  reference : Format
  candidate : Format
  reference_frames : Int32
  candidate_frames : Int32
  settings : Settings
  counts : Counts
  runs : ReadOnlyArray[Run]
  cost : Int32
  ties : Int32
  touched_band : Bool
}

///|
fn looks_repeated(
  clip : ArrayView[Bytes],
  index : Int32,
  tolerance : Int32,
) -> Bool {
  if index == 0 {
    return false
  }
  let current = clip[index]
  let previous = clip[index - 1]
  for k = 0; k < CELLS; k = k + 1 {
    if (current[k].to_int() - previous[k].to_int()).abs() > tolerance {
      return false
    }
  }
  true
}

///|
fn stronger(diff : Difference, current : Evidence?) -> Bool {
  guard current is Some(existing) else { return true }
  let old = existing.difference
  diff.mean_x100 > old.mean_x100 ||
  (diff.mean_x100 == old.mean_x100 && diff.peak > old.peak)
}

///|
priv struct Pending {
  kind : Kind
  ref_start : Int32
  cand_start : Int32
  mut worst : Evidence?
}

///|
fn Pending::close(
  self : Pending,
  rate : Rate,
  i : Int32,
  j : Int32,
) -> Run raise AuditError {
  {
    kind: self.kind,
    reference: span(rate, self.ref_start, i),
    candidate: span(rate, self.cand_start, j),
    evidence: self.worst,
  }
}

///|
fn classify_pair(
  reference : Track,
  candidate : Track,
  i : Int32,
  j : Int32,
  settings : Settings,
) -> (Kind, Difference?) raise AuditError {
  let diff = compare_frames(reference, i, candidate, j, cell=settings.cell)
  if diff.mean_x100 >= settings.mean * 100 || diff.changed_cells > 0 {
    (Changed, Some(diff))
  } else {
    (Match, None)
  }
}

///|
/// Compare two tracks, grouping adjacent operations and preserving the
/// strongest changed pair per run. Mean, cell, and repeat thresholds use
/// 8-bit luma units. The repeat threshold is inclusive for every cell of
/// the previous candidate frame and applies only to extra frames.
pub fn audit(
  reference : Track,
  candidate : Track,
  window~ : Int32 = 12,
  gap~ : Int32 = 48,
  mean~ : Int32 = 6,
  cell~ : Int32 = 24,
  repeat~ : Int32 = 3,
) -> Report raise AuditError {
  validate_threshold(cell)
  if mean < 1 || mean > 255 || repeat < 0 || repeat > 255 {
    raise InvalidSetting("mean must be in 1..255 and repeat in 0..255")
  }
  build_report(reference, candidate, {
    window,
    gap,
    mean,
    cell,
    repeat,
    exact_grid: false,
  })
}

///|
/// Lossless comparison of grid sequences with unit insertion,
/// deletion and substitution costs. A changed cell of any magnitude
/// is reported. Equal grid means need not imply equal raw frames.
pub fn audit_grid(
  reference : Track,
  candidate : Track,
  window~ : Int32 = 12,
) -> Report raise AuditError {
  build_report(reference, candidate, {
    window,
    gap: 1,
    mean: 1,
    cell: 1,
    repeat: 0,
    exact_grid: true,
  })
}

///|
fn build_report(
  reference : Track,
  candidate : Track,
  settings : Settings,
) -> Report raise AuditError {
  let repeat = settings.repeat
  let alignment = align(
    reference,
    candidate,
    window=settings.window,
    gap=settings.gap,
    exact_grid=settings.exact_grid,
  )
  let ref_frames = reference.thumbnails()
  let cand_frames = candidate.thumbnails()
  let rate = reference.format.rate
  let runs = []
  let mut pending : Pending? = None
  let mut i = 0
  let mut j = 0
  let mut matched = 0
  let mut changed = 0
  let mut missing = 0
  let mut inserted = 0
  let mut repeated = 0
  let mut region_count = 0
  for step in alignment.steps {
    let (kind, diff) : (Kind, Difference?) = match step {
      Pair(x, y) => classify_pair(reference, candidate, x, y, settings)
      Missing(_) => (Missing, None)
      Extra(y) =>
        if looks_repeated(cand_frames, y, repeat) {
          (Repeated, None)
        } else {
          (Inserted, None)
        }
    }
    let active = match pending {
      Some(p) if p.kind == kind => p
      _ => {
        if pending is Some(p) {
          runs.push(p.close(rate, i, j))
          if p.worst is Some(e) {
            region_count += e.difference.regions.length()
          }
          if region_count > 50000 || runs.length() >= 20000 {
            raise LimitExceeded(
              "too many regions or runs, compare shorter segments",
            )
          }
        }
        let next : Pending = { kind, ref_start: i, cand_start: j, worst: None, }
        pending = Some(next)
        next
      }
    }
    if diff is Some(d) && stronger(d, active.worst) {
      active.worst = Some({
        ref_index: i,
        cand_index: j,
        difference: d,
        reference: ref_frames[i],
        candidate: cand_frames[j],
      })
    }
    match kind {
      Match => {
        matched += 1
        i += 1
        j += 1
      }
      Changed => {
        changed += 1
        i += 1
        j += 1
      }
      Missing => {
        missing += 1
        i += 1
      }
      Inserted => {
        inserted += 1
        j += 1
      }
      Repeated => {
        repeated += 1
        j += 1
      }
    }
  }
  if pending is Some(last) {
    if last.worst is Some(e) &&
      region_count + e.difference.regions.length() > 50000 {
      raise LimitExceeded("too many regions, compare shorter segments")
    }
    runs.push(last.close(rate, i, j))
  }
  {
    reference: reference.format,
    candidate: candidate.format,
    reference_frames: i,
    candidate_frames: j,
    settings,
    counts: { matched, changed, missing, inserted, repeated, },
    runs: ReadOnlyArray::from_array(runs[:]),
    cost: alignment.cost,
    ties: alignment.ties,
    touched_band: alignment.touched_band,
  }
}
