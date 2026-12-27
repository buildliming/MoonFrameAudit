///|
test "grouped runs retain both clocks and use zero-width missing anchors" {
  let a = levels([10, 60, 110, 160, 210])
  let b = levels([10, 110, 160, 160, 210])
  let report = @moonframeaudit.audit(a, b)
  assert_eq(report.counts.matched, 4)
  assert_eq(report.counts.missing, 1)
  assert_eq(report.counts.repeated, 1)
  assert_eq(report.counts.inserted, 0)
  assert_eq(report.counts.issues(), 2)
  assert_eq(report.runs.length(), 5)
  let gap = report.runs[1]
  assert_eq(gap.kind.label(), "missing")
  assert_eq(gap.reference.start_ms, 40L)
  assert_eq(gap.reference.end_ms, 80L)
  assert_eq(gap.candidate.start_ms, 40L)
  assert_eq(gap.candidate.end_ms, 40L)
  assert_eq(report.runs[3].candidate.start, 3)
  assert_eq(report.runs[3].reference.start, 4)
}

///|
test "a static source is not itself a repetition defect" {
  let a = levels([9, 9, 9])
  let report = @moonframeaudit.audit(a, a)
  assert_eq(report.counts.issues(), 0)
  assert_eq(report.runs.length(), 1)
  let b = levels([9, 9, 9, 11, 12])
  let close = @moonframeaudit.audit(a, b)
  assert_eq(close.counts.repeated, 2)
  let exact = @moonframeaudit.audit(a, b, repeat=0)
  assert_eq(exact.counts.inserted, 2)
}

///|
test "retain strongest changed pair and tolerate small coding errors" {
  let a = levels([20, 60, 100, 150, 210])
  let b = levels([21, 66, 124, 158, 211])
  let report = @moonframeaudit.audit(a, b)
  assert_eq(report.counts.changed, 3)
  assert_eq(report.counts.matched, 2)
  assert_eq(report.runs.length(), 3)
  let evidence = report.runs[1].evidence.unwrap()
  assert_eq(evidence.cand_index, 2)
  assert_eq(evidence.difference.peak, 24)
  assert_eq(evidence.difference.changed_cells, 192)
  a.push_luma(Bytes::make(192, 90)[:])
  assert_eq(report.reference_frames, 5)
}

///|
test "inserting a new first frame never references a negative predecessor" {
  let report = @moonframeaudit.audit(levels([80]), levels([15, 80]))
  assert_eq(report.counts.inserted, 1)
  assert_eq(report.runs[0].reference.end, 0)
  assert_eq(report.runs[0].candidate.end, 1)
}
