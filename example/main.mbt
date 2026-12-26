///|
fn clip(values : Array[Int32]) -> @audit.Track raise {
  let rate = @audit.Rate::new(25, 1)
  let result = @audit.Track::new(@audit.Format::new(16, 12, rate))
  for luma in values {
    result.push_luma(Bytes::make(192, luma.to_byte())[:])
  }
  result
}

///|
fn main raise {
  let reference = clip([10, 60, 110, 160, 210])
  let candidate = clip([10, 110, 160, 160, 210])
  let report = @audit.audit(reference, candidate)
  assert_eq(report.counts.missing, 1)
  assert_eq(report.counts.repeated, 1)
  assert_true(report.locate(Reference, 2) is Some(Counterpart(1, Match)))
  println(report.csv(issues_only=true))
}
