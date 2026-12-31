///|
fn subtle(values : Array[Int32]) -> @moonframeaudit.Track raise {
  let out = track(16, 12)
  for value in values {
    out.push_luma((Bytes::make(1, value.to_byte()) + Bytes::make(191, 80))[:])
  }
  out
}

///|
test "one luma step in one cell disambiguates a deletion without hiding the primary tie" {
  let long = subtle([80, 81])
  let short = subtle([81])
  let deletion = @moonframeaudit.align(long, short)
  assert_eq(deletion.cost, 48)
  assert_eq(deletion.ties, 1)
  assert_true(deletion.steps is [Missing(0), Pair(1, 0)])
  assert_true(
    @moonframeaudit.align(short, long).steps is [Extra(0), Pair(0, 1)],
  )
  assert_true(
    @moonframeaudit.align(subtle([81, 81]), short).steps
    is [Pair(0, 0), Missing(1)],
  )
}

///|
test "distinct equally scored grids retain stable order even when magnitudes differ" {
  let long = subtle([80, 81])
  let short = subtle([82])
  assert_true(
    @moonframeaudit.align(long, short).steps is [Pair(0, 0), Missing(1)],
  )
  assert_true(
    @moonframeaudit.align(long, short, exact_grid=true).steps
    is [Pair(0, 0), Missing(1)],
  )
}

///|
/// Pair cost is zero for every pair of these frames. Any primary minimum
/// matches the entire shorter input. Enumerate all subsequences of the
/// longer input and count bit differences independently of the DP.
fn min_differences(short : Array[Int32], long : Array[Int32]) -> Int32 {
  let mut best = short.length()
  for subset = 1; subset < 1 << long.length(); subset = subset + 1 {
    let mut i = 0
    let mut different = 0
    for j, v in long {
      if (subset & (1 << j)) != 0 {
        if i < short.length() && short[i] != v {
          different += 1
        }
        i += 1
      }
    }
    if i == short.length() {
      best = best.min(different)
    }
  }
  best
}

///|
test "rounded ties maximize complete grid matches across 900 low motion pairs" {
  let cases = []
  for n = 1; n <= 4; n = n + 1 {
    for bits = 0; bits < 1 << n; bits = bits + 1 {
      let values = Array::makei(n, fn(i) { 80 + ((bits >> i) & 1) })
      cases.push((values, subtle(values)))
    }
  }
  let mut checked = 0
  for (a, left) in cases {
    for (b, right) in cases {
      let difference = (a.length() - b.length()).abs()
      let path = @moonframeaudit.align(left, right, window=difference)
      assert_eq(path.cost, 48 * difference)
      let mut observed = 0
      for step in path.steps {
        if step is Pair(i, j) && a[i] != b[j] {
          observed += 1
        }
      }
      let expected = if a.length() <= b.length() {
        min_differences(a, b)
      } else {
        min_differences(b, a)
      }
      assert_eq(observed, expected)
      checked += 1
    }
  }
  assert_eq(checked, 900)
}
