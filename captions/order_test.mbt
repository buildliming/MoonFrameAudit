///|
test "all input permutations preserve true temporal overlaps and short gaps" {
  let cues = [
    @captions.Cue::new(10L, 100L, "a"),
    @captions.Cue::new(30L, 55L, "b"),
    @captions.Cue::new(105L, 140L, "c"),
  ]
  for
    order in [[2, 0, 1], [2, 1, 0], [0, 2, 1], [1, 0, 2], [1, 2, 0], [0, 1, 2]] {
    let input = order.map(fn(i) { cues[i] })
    let issues = @captions.check(input[:], min_gap=6L)
    let mut backwards = 0
    let mut overlaps = 0
    let mut narrow = 0
    for item in issues {
      match item.problem {
        Unsorted => {
          assert_true(item.cue > 0 && order[item.cue - 1] > order[item.cue])
          backwards += 1
        }
        Overlap(index) => {
          assert_eq(order[item.cue], 1)
          assert_eq(order[index], 0)
          overlaps += 1
        }
        NarrowGap(ms) => {
          assert_eq(order[item.cue], 2)
          assert_eq(ms, 5L)
          narrow += 1
        }
        _ => fail("unexpected duration warning")
      }
    }
    assert_eq(overlaps, 1)
    assert_eq(narrow, 1)
    let expected = (if order[0] > order[1] { 1 } else { 0 }) +
      (if order[1] > order[2] { 1 } else { 0 })
    assert_eq(backwards, expected)
  }
}

///|
test "ties follow input order and half open intervals can touch" {
  let cues = [
    @captions.Cue::new(0L, 100L, "a"),
    @captions.Cue::new(0L, 100L, "b"),
    @captions.Cue::new(15L, 50L, "c"),
    @captions.Cue::new(100L, 150L, "d"),
  ]
  let issues = @captions.check(cues[:])
  assert_eq(issues.length(), 2)
  assert_true(issues[0] is { cue: 1, problem: Overlap(0), })
  assert_true(issues[1] is { cue: 2, problem: Overlap(0), })
  assert_true(
    (Some(@captions.check([], min_gap=-1L)) catch { _ => None }) is None,
  )
  assert_true(
    (Some(@captions.check([], end_ms=-1L)) catch { _ => None }) is None,
  )
  assert_eq(@captions.check([]).length(), 0)
}

///|
test "identity transfer accepts exactly the serializer limit, then rejects one more unit" {
  let first = @captions.Cue::new(0L, 40L, String::make(65000, 'x'))
  let items = Array::make(61, first)
  let remaining = 4000000 - 61 * 65000 - 9 * 34 - 53 * 35
  items.push(@captions.Cue::new(0L, 40L, String::make(remaining, 'y')))
  let identity = @timeline.EditMap::identity(@frames.Rate::new(25, 1), 1)
  assert_eq(@captions.write_srt(items[:]).length(), 4000000)
  let transfer = @captions.transfer(identity, items[:])
  assert_eq(transfer.srt().length(), 4000000)
  items[61] = @captions.Cue::new(0L, 40L, String::make(remaining + 1, 'y'))
  assert_true((Some(@captions.write_srt(items[:])) catch { _ => None }) is None)
  assert_true(
    (Some(@captions.transfer(identity, items[:])) catch { _ => None }) is None,
  )
}
