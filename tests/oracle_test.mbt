///|
/// Independent exponential enumeration. For constant images all 192 cells
/// differ by the same value, so no thumbnail or rolling DP code is reused.
fn brute(
  a : Array[Int32],
  b : Array[Int32],
  i : Int32,
  j : Int32,
  window : Int32,
) -> (Int32, Int32) {
  if (i - j).abs() > window {
    return (999999, 0)
  }
  if i == a.length() && j == b.length() {
    return (0, 1)
  }
  let mut minimum = 999999
  let mut count = 0
  fn accept(tail : (Int32, Int32), cost : Int32) {
    let value = tail.0 + cost
    if value < minimum {
      minimum = value
      count = tail.1
    } else if value == minimum {
      count += tail.1
    }
  }
  if i < a.length() {
    accept(brute(a, b, i + 1, j, window), 48)
  }
  if j < b.length() {
    accept(brute(a, b, i, j + 1, window), 48)
  }
  if i < a.length() && j < b.length() {
    let d = (a[i] - b[j]).abs()
    accept(brute(a, b, i + 1, j + 1, window), (4 * d + d / 4).min(95))
  }
  (minimum, count)
}

///|
test "short binary-level clips agree with all feasible edit scripts" {
  let sequences = []
  for n = 1; n <= 4; n = n + 1 {
    for bits = 0; bits < 1 << n; bits = bits + 1 {
      let values = Array::makei(n, fn(i) { ((bits >> i) & 1) * 17 })
      sequences.push((values, levels(values)))
    }
  }
  let mut compared = 0
  for (a, reference) in sequences {
    for (b, candidate) in sequences {
      let difference = (a.length() - b.length()).abs()
      for window = difference; window <= 4; window = window + 1 {
        let (best, ways) = brute(a, b, 0, 0, window)
        let result = @moonframeaudit.align(reference, candidate, window~)
        assert_eq(result.cost, best)
        assert_eq(result.ties > 0, ways > 1)
        let mut i = 0
        let mut j = 0
        let mut cost = 0
        for step in result.steps {
          match step {
            Pair(x, y) => {
              assert_eq((x, y), (i, j))
              let d = (a[x] - b[y]).abs()
              cost += 4 * d + d / 4
              i += 1
              j += 1
            }
            Missing(x) => {
              assert_eq(i, x)
              cost += 48
              i += 1
            }
            Extra(y) => {
              assert_eq(j, y)
              cost += 48
              j += 1
            }
          }
          assert_true((i - j).abs() <= window)
        }
        assert_eq((i, j), (a.length(), b.length()))
        assert_eq(cost, best)
        compared += 1
      }
    }
  }
  assert_eq(
    compared,
    4500 - 2 * (2 * 4 + 4 * 8 + 8 * 16 + 2 * (2 * 8 + 4 * 16) + 3 * 2 * 16),
  )
}
