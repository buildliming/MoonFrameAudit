///|
test "lossless grid alignment detects a one-cell shift and a compensating repeat" {
  let a = track(16, 12)
  let b = track(16, 12)
  for i = 0; i < 20; i = i + 1 {
    let raw = Bytes::makei(192, fn(k) { if k == i { 101 } else { 100 } })
    a.push_luma(raw[:])
    if i != 2 {
      b.push_luma(raw[:])
    }
    if i == 15 {
      b.push_luma(raw[:])
    }
  }
  let result = @moonframeaudit.audit_grid(a, b)
  assert_eq(result.cost, 2)
  assert_eq(result.counts.missing, 1)
  assert_eq(result.counts.repeated, 1)
  assert_true(result.locate(Reference, 2) is Some(Gap(2, Missing)))
  assert_true(result.locate(Candidate, 15) is Some(Gap(16, Repeated)))
}

///|
test "unit substitution flags subtle changes; tolerant defaults stay compatible" {
  let a = levels([20, 21, 22, 23])
  let b = levels([20, 20, 22, 23])
  let result = @moonframeaudit.audit_grid(a, b)
  assert_eq(result.counts.changed, 1)
  assert_eq(result.cost, 1)
  assert_eq(@moonframeaudit.audit(a, b).counts.changed, 0)
}
