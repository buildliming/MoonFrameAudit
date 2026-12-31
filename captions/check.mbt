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
/// Validate timing in chronological order, returning findings in input
/// order. Equal starts retain input order. For overlapping captions,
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
  if cues.is_empty() {
    return []
  }
  let order = Array::makei(cues.length(), fn(i) { i })
  for i = 1; i < cues.length(); i = i + 1 {
    if cues[i].start_ms < cues[i - 1].start_ms {
      order.sort_by(fn(a, b) {
        let by_time = cues[a].start_ms.compare(cues[b].start_ms)
        if by_time == 0 {
          a.compare(b)
        } else {
          by_time
        }
      })
      break
    }
  }
  let timing : Array[Problem?] = Array::make(cues.length(), None)
  let mut furthest = order[0]
  for k = 1; k < order.length(); k = k + 1 {
    let i = order[k]
    let gap = cues[i].start_ms - cues[furthest].end_ms
    if gap < 0L {
      timing[i] = Some(Overlap(furthest))
    } else if gap < min_gap {
      timing[i] = Some(NarrowGap(gap))
    }
    if cues[i].end_ms > cues[furthest].end_ms {
      furthest = i
    }
  }
  let warnings : Array[Warning] = []
  for i, cue in cues {
    if i > 0 && cue.start_ms < cues[i - 1].start_ms {
      warnings.push({ cue: i, problem: Unsorted, })
    }
    if timing[i] is Some(problem) {
      warnings.push({ cue: i, problem, })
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
