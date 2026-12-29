///|
fn detector() -> @inspect.Detector raise {
  @inspect.Detector::new(@inspect.Rate::new(25, 1))
}

///|
test "freeze and black can overlap, coverage uses interval union" {
  let d = detector()
  for i = 0; i < 5; i = i + 1 {
    assert_eq(d.push(Bytes::make(192, 16)).number, i)
  }
  let s = d.finish()
  assert_eq(s.flagged_frames, 5)
  assert_eq(s.findings.length(), 2)
  assert_true(s.findings[0].kind is Black)
  assert_true(s.findings[1].kind is Freeze)
  assert_eq(s.findings[1].end_ms, 200L)
  assert_true((Some(d.finish()) catch { _ => None }) is None)
  assert_true((Some(d.push(Bytes::make(192, 16))) catch { _ => None }) is None)
}

///|
test "isolated flash consumes two jumps, final jump is flushed" {
  let d = detector()
  for value in [80, 220, 83, 170] {
    ignore(d.push(Bytes::make(192, value.to_byte())))
  }
  let s = d.finish()
  assert_eq(s.findings.length(), 3)
  // All four inputs are spatially uniform even though their levels differ.
  assert_true(s.findings[0] is { kind: Flat, start: 0, end: 4, .. })
  assert_true(s.findings[1] is { kind: Flash, start: 1, end: 2, .. })
  assert_true(s.findings[2] is { kind: Jump, start: 3, end: 4, .. })
  assert_eq(s.largest_jump.unwrap().number, 1)
  assert_eq(s.darkest.number, 0)
  assert_eq(s.brightest.number, 1)
}

///|
test "a ramp remains mobile even if each consecutive change is small" {
  let cfg = @inspect.Policy::new(freeze_delta=1, min_hold=3)
  let d = @inspect.Detector::new(@inspect.Rate::new(30000, 1001), policy=cfg)
  for i = 0; i < 10; i = i + 1 {
    ignore(d.push(Bytes::make(192, (100 + i).to_byte())))
  }
  let s = d.finish()
  assert_eq(s.findings.length(), 1)
  assert_true(s.findings[0].kind is Flat)
  assert_eq(s.findings[0].end_ms, 334L)
}

///|
test "bad settings, short grid and a singleton observation" {
  assert_true(
    (Some(@inspect.Policy::new(coverage=50)) catch { _ => None }) is None,
  )
  let d = detector()
  assert_true((Some(d.push(b"")) catch { _ => None }) is None)
  let obs = d.push(Bytes::make(192, 235))
  assert_true(obs.movement_x100 is None)
  assert_true(obs.solid is Some(White))
  let s = d.finish()
  assert_eq(s.frames, 1)
  assert_true(s.largest_jump is None)
  assert_eq(s.flagged_frames, 0)
}
