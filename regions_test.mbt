///|
test "adjacent and diagonal cells yield different components at two resolutions" {
  let a = levels([0])
  let b = track(32, 24)
  let plane = Bytes::makei(768, fn(k) {
    let x = k % 32 / 2
    let y = k / 32 / 2
    match (x, y) {
      (0, 0) | (1, 0) | (0, 1) => 24
      (2, 1) => 255
      (15, 0) => 44
      _ => 0
    }
  })
  b.push_luma(plane[:])
  let diff = @moonframeaudit.compare_frames(a, 0, b, 0)
  assert_eq(diff.changed_cells, 5)
  assert_eq(diff.peak, 255)
  assert_eq(diff.mean_x100, 193)
  assert_eq(diff.regions.length(), 3)
  let corner = diff.regions[0]
  assert_eq(corner.cells, 3)
  assert_eq(corner.reference.bottom, 2)
  assert_eq(corner.candidate.bottom, 4)
  assert_eq(diff.regions[1].grid.right, 16)
  assert_eq(diff.regions[2].peak, 255)
}

///|
test "one connected region covers every pixel including the fractional grid tail" {
  let a = levels([1])
  let b = track(33, 25)
  b.push_luma(Bytes::make(825, 30)[:])
  let d = @moonframeaudit.compare_frames(a, 0, b, 0)
  assert_eq(d.regions[0].cells, 192)
  assert_eq(d.regions[0].candidate.right, 33)
  assert_eq(d.regions[0].candidate.bottom, 25)
  let quiet = @moonframeaudit.compare_frames(a, 0, b, 0, cell=30)
  assert_eq(quiet.regions.length(), 0)
  assert_eq(quiet.peak, 29)
}

///|
test "comparison validates frame indices and cell threshold" {
  let a = levels([1])
  for (i, j, cell) in [(-1, 0, 24), (0, 1, 24), (0, 0, 0), (0, 0, 256)] {
    try @moonframeaudit.compare_frames(a, i, a, j, cell~) catch {
      InvalidSetting(_) => ()
      e => raise e
    } noraise {
      _ => fail("invalid comparison request")
    }
  }
}
