///|
/// Constant-size accumulator for independent frames. Merge adjacent
/// segments in playback order. Counts are exact up to 100000 frames.
struct Pool {
  mut count : Int32
  mut exact : Int32
  mut first : Measurement?
  mut worst : Measurement?
  mut worst_number : Int32
  mut absolute : Int64
  mut squared : Int64
  mut signed_sum : Int64
  mut above : Int64
  mut peak : Int32
  mut similarity : Double
}

///|
pub fn Pool::new() -> Pool {
  {
    count: 0,
    exact: 0,
    first: None,
    worst: None,
    worst_number: 0,
    absolute: 0L,
    squared: 0L,
    signed_sum: 0L,
    above: 0L,
    peak: 0,
    similarity: 0.0,
  }
}

///|
fn Pool::check(
  self : Pool,
  item : Measurement,
  incoming : Int32,
) -> Unit raise AuditError {
  if self.count > 100000 - incoming {
    raise LimitExceeded("metric pool exceeds 100000 frames")
  }
  if self.first is Some(start) {
    if start.threshold != item.threshold ||
      start.width != item.width ||
      start.height != item.height {
      raise Incompatible("metrics must share a threshold and plane size")
    }
  }
}

///|
fn Pool::consider(self : Pool, item : Measurement, number : Int32) -> Unit {
  if self.worst is Some(previous) &&
    previous.score.squared >= item.score.squared {
    return
  }
  self.worst = Some(item)
  self.worst_number = number
}

///|
/// Accumulate a measurement. Rejected frames do not advance the counter.
pub fn Pool::add(self : Pool, item : Measurement) -> Unit raise AuditError {
  self.check(item, 1)
  if self.count == 0 {
    self.first = Some(item)
  }
  self.consider(item, self.count)
  let score = item.score
  self.absolute += score.absolute
  self.squared += score.squared
  self.signed_sum += score.signed_sum
  self.above += score.above
  self.peak = self.peak.max(score.peak)
  self.similarity += score.block_ssim
  if score.squared == 0L {
    self.exact += 1
  }
  self.count += 1
}

///|
/// Concatenate the next segment without modifying it. For equal squared
/// error, the earliest frame in the combined sequence wins.
pub fn Pool::merge(self : Pool, next : Pool) -> Unit raise AuditError {
  guard next.first is Some(item) else { return }
  if physical_equal(self, next) {
    raise InvalidSetting("cannot merge a pool into itself")
  }
  self.check(item, next.count)
  if self.count == 0 {
    self.first = Some(item)
  }
  self.consider(next.worst.unwrap(), self.count + next.worst_number)
  self.absolute += next.absolute
  self.squared += next.squared
  self.signed_sum += next.signed_sum
  self.above += next.above
  self.peak = self.peak.max(next.peak)
  self.similarity += next.similarity
  self.exact += next.exact
  self.count += next.count
}

///|
/// Sequence PSNR is calculated from pooled squared error. No per-frame
/// infinities enter the reduction. Worst frame is selected by MSE.
pub struct Summary {
  frames : Int32
  exact : Int32
  score : Score
  worst_number : Int32
  worst : Measurement
}

///|
pub fn Pool::summary(self : Pool) -> Summary raise AuditError {
  guard self.worst is Some(worst) else {
    raise InvalidState("no measured frames")
  }
  let n = self.count.to_int64() * worst.score.samples
  let score = make_score(
    n,
    self.absolute,
    self.squared,
    self.signed_sum,
    self.above,
    self.peak,
    self.similarity / self.count.to_double(),
  )
  {
    frames: self.count,
    exact: self.exact,
    score,
    worst_number: self.worst_number,
    worst,
  }
}

///|
/// Independent channel scores. Chrominance is never upsampled or mixed
/// into the luma error. A mono source returns no chroma summaries.
pub struct Comparison {
  y : Summary
  chroma : (Summary, Summary)?
  rate : @frames.Rate
  mode : String
}

///|
fn equivalent_chroma(a : String, b : String) -> Bool {
  a == b || (a == "420" && b == "420jpeg") || (a == "420jpeg" && b == "420")
}

///|
/// Compare synchronized Y4M streams from the first frame through EOF.
/// Misaligned timelines must be audited separately before this pass.
/// Configuration and cursor checks run before requesting any frame data.
/// No result is returned on truncation, unequal length or plane mismatch.
pub fn compare_streams(
  a : @y4m.Cursor,
  b : @y4m.Cursor,
  threshold~ : Int32 = 1,
  luma_only~ : Bool = false,
) -> Comparison raise AuditError {
  check_threshold(threshold)
  if physical_equal(a, b) || !a.is_fresh() || !b.is_fresh() {
    raise InvalidState("comparison requires independent fresh cursors")
  }
  let ref_format = a.header.format
  let other = b.header.format
  if ref_format.rate != other.rate ||
    ref_format.width != other.width ||
    ref_format.height != other.height {
    raise Incompatible("stream dimensions or frame rates differ")
  }
  if !luma_only && !equivalent_chroma(a.header.chroma, b.header.chroma) {
    raise Incompatible("chroma formats or sample locations differ")
  }
  let y = Pool::new()
  let cb = Pool::new()
  let cr = Pool::new()
  while true {
    let left = a.next()
    let right = b.next()
    match (left, right) {
      (None, None) => break
      (Some(x), Some(z)) => {
        if x.number != y.count || z.number != y.count {
          raise InvalidState("comparison requires independent fresh cursors")
        }
        y.add(measure(x.y, z.y, threshold~))
        if !luma_only {
          match (x.chroma, z.chroma) {
            (Some((u, v)), Some((s, t))) => {
              cb.add(measure(u, s, threshold~))
              cr.add(measure(v, t, threshold~))
            }
            (None, None) => ()
            _ => raise Incompatible("inconsistent chroma planes")
          }
        }
      }
      _ => raise Incompatible("unequal stream lengths at frame \{y.count}")
    }
  }
  let chroma = if cb.count > 0 {
    Some((cb.summary(), cr.summary()))
  } else {
    None
  }
  let mode = if luma_only { "luma-only" } else { a.header.chroma }
  { y: y.summary(), chroma, rate: ref_format.rate, mode, }
}
