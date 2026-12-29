///|
fn plane(bytes : Bytes) -> @metrics.Plane raise {
  @metrics.Plane::new(bytes[:], bytes.length(), 1)
}

///|
test "perfect score has no finite PSNR and constant shifts change luminance" {
  let a = plane(b"\x00\x00")
  let b = plane(b"\xff\xff")
  let perfect = @metrics.measure(a, a).score
  assert_true(perfect.psnr is None)
  assert_eq(perfect.block_ssim, 1.0)
  let changed = @metrics.measure(a, b).score
  assert_eq(changed.psnr.unwrap(), 0.0)
  assert_eq(changed.mse, 65025.0)
  assert_eq(changed.mae, 255.0)
  assert_true(
    (changed.block_ssim - 6.5025 / (65025.0 + 6.5025)).abs() < 0.0000001,
  )
  assert_eq(@metrics.measure(b, a).score.bias, -255.0)
}

///|
test "area weighted edge, inclusive mask and negative covariance" {
  let a = plane(Bytes::make(9, 0))
  let b = plane(Bytes::make(8, 0) + b"\x0a")
  let blocks = []
  let m = @metrics.measure(a, b, threshold=10, visit=fn(row) {
    blocks.push(row)
  })
  assert_eq(m.peak_x, 8)
  assert_eq(m.score.above, 1L)
  assert_eq(m.score.squared, 100L)
  assert_eq(blocks.length(), 2)
  assert_eq(blocks[1].width, 1)
  assert_true(
    (m.score.block_ssim - (8.0 + 6.5025 / 106.5025) / 9.0).abs() < 0.0000001,
  )
  assert_eq(
    @metrics.error_map(a, b, binary_at=10).packed(),
    Bytes::make(8, 0) + b"\xff",
  )
  assert_eq(@metrics.error_map(b, a).packed(), b.packed())
  let backwards = @metrics.measure(plane(b"\xff\x00"), plane(b"\x00\xff"))
  assert_true(backwards.score.block_ssim < -0.99)
}

///|
test "peak coordinates respect raster order across tile boundaries" {
  let a = @metrics.Plane::new(Bytes::make(18, 0)[:], 9, 2)
  let b = @metrics.Plane::new(
    Bytes::makei(18, fn(i) { if i == 8 || i == 9 { 100 } else { 0 } })[:],
    9,
    2,
  )
  let m = @metrics.measure(a, b)
  assert_eq(m.peak_x, 8)
  assert_eq(m.peak_y, 0)
}

///|
test "pool uses global MSE and preserves index after rejected merges" {
  let a = plane(b"\x00")
  let b = plane(b"\x0a")
  let lhs = @metrics.Pool::new()
  let rhs = @metrics.Pool::new()
  lhs.add(@metrics.measure(a, a))
  rhs.add(@metrics.measure(a, b))
  rhs.add(@metrics.measure(b, a))
  lhs.merge(rhs)
  let first = lhs.summary()
  assert_eq(first.exact, 1)
  assert_eq(first.worst_number, 1)
  assert_eq(first.score.signed_sum, 0L)
  assert_eq(first.score.mse, 200.0 / 3.0)
  assert_true(
    (Some(lhs.add(@metrics.measure(a, b, threshold=2))) catch { _ => None })
    is None,
  )
  assert_true((Some(lhs.merge(lhs)) catch { _ => None }) is None)
  assert_eq(lhs.summary().frames, 3)
  assert_eq(rhs.summary().frames, 2)
}

///|
test "extreme 256x256 plane exceeds signed 32-bit squared error" {
  let a = @metrics.Plane::new(Bytes::make(65536, 0)[:], 256, 256)
  let b = @metrics.Plane::new(Bytes::make(65536, 255)[:], 256, 256)
  assert_eq(@metrics.measure(a, b).score.squared, 4261478400L)
}
