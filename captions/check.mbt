///|
/// Technical caption checks, independent of language and reading speed.
/// Several findings can describe the same cue.
pub(all) enum Problem {
  Unsorted
  Overlap(Int32)
  TooShort(Int64)
  PastEnd(Int64)
  NarrowGap(Int64)
}

///|
pub struct Warning {
  cue : Int32
  problem : Problem
}

///|
/// Validate a sequence in display order. For overlapping captions,
/// name the earlier cue with the furthest end. A backward start is
/// flagged as unsorted. Timing checks still use original cue ordinals.
/// Durations and the optional media limit are in milliseconds.
pub fn check(
  cues : ArrayView[Cue],
  min_duration~ : Int64 = 1L,
  min_gap~ : Int64 = 0L,
  end_ms? : Int64,
) -> Array[Warning] raise AuditError {
  if min_duration < 1L || min_gap < 0L {
    raise InvalidSetting("invalid minimum caption duration or gap")
  }
  if end_ms is Some(limit) && limit < 0L {
    raise InvalidSetting("negative media duration")
  }
  if cues.length() > MAX_CUES {
    raise LimitExceeded("too many captions to check")
  }
  let warnings : Array[Warning] = []
  let mut furthest = 0
  for i, cue in cues {
    if i > 0 {
      let previous = cues[furthest]
      let gap = cue.start_ms - previous.end_ms
      if cue.start_ms < cues[i - 1].start_ms {
        warnings.push({ cue: i, problem: Unsorted, })
      } else if gap < 0L && previous.start_ms < cue.end_ms {
        warnings.push({ cue: i, problem: Overlap(furthest), })
      } else if gap >= 0L && gap < min_gap {
        warnings.push({ cue: i, problem: NarrowGap(gap), })
      }
      if cue.end_ms > previous.end_ms {
        furthest = i
      }
    }
    let duration = cue.end_ms - cue.start_ms
    if duration < min_duration {
      warnings.push({ cue: i, problem: TooShort(duration), })
    }
    if end_ms is Some(limit) && cue.end_ms > limit {
      warnings.push({ cue: i, problem: PastEnd(cue.end_ms - limit), })
    }
  }
  warnings
}
