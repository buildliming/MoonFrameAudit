///|
test "nested ROI respects unpadded last row, histogram, derivatives and fields" {
  let data = b"\x00\x01\x02\xfe\xff\x03\x04\x05\xfe\xff\x06\x07\x08"
  let p = @pixels.Plane::new(data[:], 3, 3, stride=5)
  let roi = p.crop(1, 0, 2, 3)
  assert_eq(roi.packed(), b"\x01\x02\x04\x05\x07\x08")
  assert_eq(roi.field(odd=true).packed(), b"\x04\x05")
  assert_eq(roi.field(odd=false).packed(), b"\x01\x02\x07\x08")
  let stats = roi.statistics()
  assert_eq(stats.mean, 4.5)
  assert_eq(stats.horizontal, 1.0)
  assert_eq(stats.vertical, 3.0)
  assert_eq(stats.count(1, 4), 3)
  assert_eq(stats.percentile(50), 4)
  assert_eq(stats.percentile(0), 1)
  assert_eq(stats.percentile(100), 8)
  assert_eq(roi.sample(2, 0), None)
  assert_true((Some(roi.crop(2147483647, 0, 1, 1)) catch { _ => None }) is None)
  assert_true(
    (Some(@pixels.Plane::new(data[:], 2, 2, stride=2147483647)) catch {
      _ => None
    })
    is None,
  )
}

///|
test "packed camera formats and padded inverted input" {
  let rgb = b"\xff\x00\x00\x00\xff\x00"
  let bgr = b"\x00\x00\xff\x00\xff\x00"
  assert_eq(@pixels.from_packed(rgb[:], 2, 1, RGB).packed(), b"\x4d\x95")
  assert_eq(@pixels.from_packed(bgr[:], 2, 1, BGR).packed(), b"\x4d\x95")
  assert_eq(
    @pixels.from_packed(rgb[:], 1, 2, RGB, bottom_up=true).packed(),
    b"\x95\x4d",
  )
  assert_eq(
    @pixels.from_packed(b"\x00\x00\xff\x80", 1, 1, BGRA, matrix=BT709).packed(),
    b"\x36",
  )
  assert_eq(
    @pixels.from_packed(b"\xff\x00\x00\x00", 1, 1, RGBA).packed(),
    b"\x4d",
  )
  assert_eq(
    @pixels.from_packed(b"\x00\xff\x00\x00", 1, 1, ARGB).packed(),
    b"\x4d",
  )
  assert_eq(
    @pixels.from_packed(b"\x00\x00\x00\xff", 1, 1, ABGR).packed(),
    b"\x4d",
  )
  assert_eq(
    @pixels.from_packed(b"\x10\x80\xeb\x80", 2, 1, YUYV).packed(),
    b"\x10\xeb",
  )
  assert_eq(
    @pixels.from_packed(b"\x80\x10\x80\xeb", 2, 1, UYVY).packed(),
    b"\x10\xeb",
  )
  assert_true(
    (Some(@pixels.from_packed(b"\x00\x00", 1, 1, YUYV)) catch { _ => None })
    is None,
  )
}

///|
test "10-bit code values, high-bit storage, range and invalid padding" {
  let p = @pixels.from_words(
    b"\x40\x00\xac\x03",
    2,
    1,
    bits=10,
    shift_only=true,
  )
  assert_eq(p.packed(), b"\x10\xeb")
  assert_eq(p.map_range(expand=true).packed(), b"\x00\xff")
  assert_eq(
    p.map_range(expand=true).map_range(expand=false).packed(),
    p.packed(),
  )
  let high = @pixels.from_words(
    b"\x00\x00\xff\xc0",
    2,
    1,
    bits=10,
    big_endian=true,
    high_bits=true,
  )
  assert_eq(high.packed(), b"\x00\xff")
  assert_true(
    (Some(@pixels.from_words(b"\x00\x04", 1, 1, bits=10)) catch { _ => None })
    is None,
  )
  assert_true(
    (Some(@pixels.from_words(b"\x01\x00", 1, 1, bits=10, high_bits=true)) catch {
      _ => None
    })
    is None,
  )
}

///|
test "dark border detection returns no crop for a fully black shot" {
  let p = @pixels.Plane::new(b"\x00\x00\x00\x00\x80\x00\x00\x00\x00", 3, 3)
  assert_true(
    p.active_area() is Some({ left: 1, top: 1, right: 2, bottom: 2, }),
  )
  assert_true(p.active_area(black=128) is None)
}
