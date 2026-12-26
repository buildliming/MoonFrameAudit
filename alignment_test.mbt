///|
fn levels(values : Array[Int32]) -> @moonframeaudit.Track raise {
  let result = track(16, 12)
  for value in values {
    let plane = Bytes::make(192, value.to_byte())
    result.push_luma(plane[:])
  }
  result
}

///|
test "missing frame then a repeat with unchanged total count" {
  let a = levels([10, 60, 110, 160, 210])
  let b = levels([10, 110, 160, 160, 210])
  let result = @moonframeaudit.align(a, b, window=2)
  assert_eq(result.cost, 96)
  assert_true(
    result.steps
    is [Pair(0, 0), Missing(1), Pair(2, 1), Pair(3, 2), Extra(3), Pair(4, 4)],
  )
  assert_true(result.ties > 0)
  assert_false(result.touched_band)
}

///|
test "leading insertion, trailing deletion and tight band" {
  let a = levels([10, 50, 100, 150])
  let b = levels([230, 10, 50, 100])
  let path = @moonframeaudit.align(a, b, window=1)
  assert_true(
    path.steps is [Extra(0), Pair(0, 1), Pair(1, 2), Pair(2, 3), Missing(3)],
  )
  assert_eq(path.ties, 0)
  assert_true(path.touched_band)
  let direct = @moonframeaudit.align(a, b, window=0)
  assert_eq(direct.steps.length(), 4)
  assert_true(direct.cost > path.cost)
}

///|
test "substitution beats opposing gaps for one unrelated frame" {
  let path = @moonframeaudit.align(levels([20]), levels([240]))
  assert_true(path.steps is [Pair(0, 0)])
  assert_eq(path.cost, 95)
}

///|
test "invalid band, empty track and fps mismatch stop before alignment" {
  let a = levels([30, 40, 50])
  for b in [levels([]), levels([30])] {
    try @moonframeaudit.align(a, b, window=1) catch {
      Incompatible(_) => ()
      e => raise e
    } noraise {
      _ => fail("invalid endpoint")
    }
  }
  let rate = @moonframeaudit.Rate::new(30000, 1001)
  let b = @moonframeaudit.Track::new(@moonframeaudit.Format::new(16, 12, rate))
  b.push_luma(Bytes::make(192, 1)[:])
  try @moonframeaudit.align(a, b) catch {
    Incompatible(_) => ()
    e => raise e
  } noraise {
    _ => fail("mismatched rate")
  }
}
