///|
fn sample() -> @timeline.EditMap raise {
  let rate = @timeline.Rate::new(25, 1)
  @timeline.EditMap::new(rate, 8, 10, [
    @timeline.Link::new(0, 1, 2),
    @timeline.Link::new(3, 3, 2, changed=true),
    @timeline.Link::new(5, 7, 3),
  ])
}

///|
test "map retains gaps at both ends and disambiguates insertion edges" {
  let edits = sample()
  assert_eq(edits.paired, 7)
  assert_eq(edits.changed, 2)
  assert_eq(edits.gaps().length(), 3)
  assert_eq(edits.edge(0, Before), Some(0))
  assert_eq(edits.edge(0, After), Some(1))
  assert_eq(edits.edge(5, Before), Some(5))
  assert_eq(edits.edge(5, After), Some(7))
  assert_eq(edits.edge(2, After), None)
  assert_eq(edits.edge(3, Before), None)
  let selection = edits.select(1, 7)
  assert_eq(selection.removed, 1)
  assert_eq(selection.added_inside, 2)
  assert_eq(selection.changed, 2)
  let ranges = selection.ranges()
  assert_eq(ranges.length(), 2)
  assert_true(ranges[0] is { start: 2, end: 5, changed: true, })
  assert_true(ranges[1] is { start: 7, end: 9, changed: false, })
  assert_eq(edits.select(1, 1).pieces.length(), 0)
  assert_eq(edits.crop(1, 7, 3, 9).paired, 4)
}

///|
test "round trip rejects descending, out-of-bounds and duplicate map fields" {
  let original = sample().json().stringify()
  let copy = @timeline.EditMap::parse(original[:])
  assert_eq(copy.json().stringify(), original)
  for
    bad in [
      original.replace(old="[3,3,2,true]", new="[3,2,2,true]"),
      original.replace(old="[5,7,3,false]", new="[5,7,4,false]"),
      original.replace(old="[0,1,2,false]", new="[0,1,2,0]"),
      original.replace(old="[0,1,2,false]", new="[0,1.5,2,false]"),
      original.replace(old="{", new="{\"links\":[],"),
      "{}",
      "[",
    ] {
    assert_true(
      (Some(@timeline.EditMap::parse(bad[:])) catch { _ => None }) is None,
    )
  }
}

///|
test "composition agrees with independent frame lookup across 32 x 32 edit masks" {
  let rate = @timeline.Rate::new(25, 1)
  for i = 0; i < 32; i = i + 1 {
    let first = []
    for k = 0; k < 5; k = k + 1 {
      if (i & (1 << k)) != 0 {
        first.push(@timeline.Link::new(k, k + 1, 1, changed=k == 3))
      }
    }
    let a = @timeline.EditMap::new(rate, 5, 6, first[:])
    for j = 0; j < 32; j = j + 1 {
      let second = []
      for k = 0; k < 5; k = k + 1 {
        if (j & (1 << k)) != 0 {
          second.push(@timeline.Link::new(k + 1, k * 2, 1, changed=k == 2))
        }
      }
      let b = @timeline.EditMap::new(rate, 6, 9, second[:])
      let both = a.then_map(b)
      let reverse = both.reverse()
      for k = 0; k < 5; k = k + 1 {
        let expected = match a.locate(k) {
          None => None
          Some(m) => b.locate(m)
        }
        assert_eq(both.locate(k), expected)
        if expected is Some(other) {
          assert_eq(reverse.locate(other), Some(k))
          assert_eq(
            both.select(k, k + 1).changed,
            if k == 2 || k == 3 {
              1
            } else {
              0
            },
          )
        }
      }
    }
  }
}
