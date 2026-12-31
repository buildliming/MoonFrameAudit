///|
test "integer validation precedes floating point rounding" {
  let raw = sample().json().stringify()
  for
    value in [
      "1.0000000000000000001", "0.999999999999999999999", "1e-999", "-1e-999", "1e999",
      "1000001", "-1",
    ] {
    let bad = raw.replace(old="[0,1,2,false]", new="[0,\{value},2,false]")
    assert_true(
      (Some(@timeline.EditMap::parse(bad[:])) catch { _ => None }) is None,
    )
  }
  for value in ["1.0", "1.00e+0", "0.01e2", "100e-2"] {
    let good = raw.replace(old="[0,1,2,false]", new="[-0,\{value},2,false]")
    assert_eq(@timeline.EditMap::parse(good[:]).json().stringify(), raw)
  }
}

///|
fn constant_track(values : Array[Byte]) -> @frames.Track raise {
  let t = @frames.Track::new(
    @frames.Format::new(16, 12, @frames.Rate::new(25, 1)),
  )
  for v in values {
    t.push_luma(Bytes::make(192, v)[:])
  }
  t
}

///|
test "pair extraction follows actual alignment and preserves both originals" {
  let a = constant_track([10, 50, 90, 130, 170, 210])
  let b = constant_track([10, 90, 135, 170, 190, 210])
  let report = @audit.audit_grid(a, b)
  let edits = @timeline.EditMap::from_report(report)
  assert_eq(edits.paired, 5)
  assert_eq(edits.changed, 1)
  let (left, right) = edits.paired_tracks(a, b)
  assert_eq(
    left.index_bytes(),
    constant_track([10, 90, 130, 170, 210]).index_bytes(),
  )
  assert_eq(
    right.index_bytes(),
    constant_track([10, 90, 135, 170, 210]).index_bytes(),
  )
  assert_eq(a.length(), 6)
  assert_eq(b.length(), 6)
  let (back, _) = edits.reverse().paired_tracks(b, a)
  assert_eq(back.index_bytes(), right.index_bytes())
  assert_true((Some(edits.paired_tracks(a, right)) catch { _ => None }) is None)
  let empty = @timeline.EditMap::new(a.format.rate, 6, 6, [])
  assert_true((Some(empty.paired_tracks(a, b)) catch { _ => None }) is None)
}

///|
test "crop, selection and edges validate both half open ranges" {
  let m = sample()
  assert_eq(m.edge(8, After), Some(10))
  assert_eq(m.edge(8, Before), Some(10))
  assert_true((Some(m.edge(-1, After)) catch { _ => None }) is None)
  assert_true((Some(m.select(6, 5)) catch { _ => None }) is None)
  assert_true((Some(m.crop(0, 8, 0, 11)) catch { _ => None }) is None)
  let empty = m.crop(0, 1, 7, 8)
  assert_eq(empty.paired, 0)
  assert_eq(empty.select(0, 1).removed, 1)
}
