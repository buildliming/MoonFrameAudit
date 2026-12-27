///|
test "single frame lookup distinguishes gaps, mapped frames and bad indices" {
  let a = levels([10, 60, 110, 160, 210])
  let b = levels([10, 110, 160, 160, 210])
  let report = @moonframeaudit.audit(a, b)
  assert_true(report.locate(Reference, 1) is Some(Gap(1, Missing)))
  assert_true(report.locate(Candidate, 3) is Some(Gap(4, Repeated)))
  assert_true(report.locate(Reference, 3) is Some(Counterpart(2, Match)))
  assert_true(report.locate(Candidate, 2) is Some(Counterpart(3, Match)))
  assert_true(report.locate(Reference, -1) is None)
  assert_true(report.locate(Candidate, 5) is None)
}

///|
test "project a trimmed selection across an insertion and a missing tail" {
  let report = @moonframeaudit.audit(
    levels([10, 50, 90, 130, 170]),
    levels([10, 50, 20, 90, 130]),
  )
  let parts = report.project(Reference, 1, 5)
  assert_eq(parts.length(), 3)
  assert_eq(parts[0].source.start, 1)
  assert_eq(parts[0].destination.end, 2)
  assert_eq(parts[1].destination.start, 3)
  assert_eq(parts[1].destination.end, 5)
  assert_eq(parts[2].destination.start, 5)
  assert_eq(parts[2].destination.end, 5)
  let back = report.project(Candidate, 2, 4)
  assert_eq(back.length(), 2)
  assert_eq(back[0].destination.start, 2)
  assert_eq(back[0].destination.end, 2)
  assert_eq(back[1].destination.end_ms, 120L)
  assert_eq(report.project(Reference, 5, 5).length(), 0)
  try report.project(Candidate, 2, 1) catch {
    InvalidSetting(_) => ()
    e => raise e
  } noraise {
    _ => fail("accepted inverted range")
  }
}
