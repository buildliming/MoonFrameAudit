///|
test "singleton export has no predecessor, jump, alerts or image payload" {
  let d = detector()
  ignore(d.push(Bytes::make(192, 80)))
  let doc = d.finish().json()
  assert_true(
    doc
    is {
      "schema": String("moonframeaudit/inspect/1"),
      "frames": Number(1.0, ..),
      "darkest": { "movement_x100": Null, "mean_x100": Number(8000.0, ..), .. },
      "largest_jump": Null,
      "findings": [],
      ..
    },
  )
  assert_false(doc.stringify().contains("thumbnail"))
}

///|
test "inclusive 75 percent coverage and ordered overlapping findings in JSON" {
  let policy = @inspect.Policy::new(min_hold=2, coverage=75)
  let d = @inspect.Detector::new(@inspect.Rate::new(30000, 1001), policy~)
  let dark = Bytes::make(144, 20) + Bytes::make(48, 80)
  let white = Bytes::make(144, 235) + Bytes::make(48, 80)
  for grid in [dark, dark, white, white] {
    ignore(d.push(grid))
  }
  let result = d.finish().json()
  assert_true(
    result
    is {
      "flagged_frames": Number(4.0, ..),
      "policy": { "coverage": Number(75.0, ..), .. },
      "largest_jump": {
        "frame": Number(2.0, ..),
        "movement_x100": Number(16125.0, ..),
        ..
      },
      "findings": [
        { "kind": String("black"), "end_ms": Number(67.0, ..), .. },
        { "kind": String("freeze"), .. },
        { "kind": String("jump"), "start_ms": Number(67.0, ..), .. },
        { "kind": String("freeze"), .. },
        { "kind": String("white"), "end_ms": Number(133.0, ..), .. },
      ],
      ..
    },
  )
  let other = @inspect.Detector::new(@inspect.Rate::new(25, 1), policy~)
  assert_true(
    other.push(Bytes::make(143, 20) + Bytes::make(49, 80)).solid is None,
  )
}

///|
test "closed empty detector and inconsistent policy bounds are rejected" {
  let d = detector()
  assert_true((Some(d.finish()) catch { _ => None }) is None)
  assert_true((Some(d.push(Bytes::make(192, 0))) catch { _ => None }) is None)
  assert_true(
    (Some(@inspect.Policy::new(black=235)) catch { _ => None }) is None,
  )
  assert_true(
    (Some(@inspect.Policy::new(freeze_delta=256)) catch { _ => None }) is None,
  )
  assert_true(
    (Some(@inspect.Policy::new(min_solid=0)) catch { _ => None }) is None,
  )
  assert_true(
    (Some(@inspect.Policy::new(return_mean=48)) catch { _ => None }) is None,
  )
}
