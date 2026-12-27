///|
fn track(w : Int32, h : Int32) -> @moonframeaudit.Track raise {
  let fps = @moonframeaudit.Rate::new(25, 1)
  @moonframeaudit.Track::new(@moonframeaudit.Format::new(w, h, fps))
}

///|
test "row padding is ignored, including absent padding after the final row" {
  let clip = track(16, 12)
  let plane = Bytes::makei(12 * 20 - 4, fn(i) {
    if i % 20 >= 16 {
      255
    } else {
      (i / 20).to_byte()
    }
  })
  clip.push_luma(plane[:], stride=20)
  let thumb = clip.thumbnail(0).unwrap()
  assert_eq(thumb.length(), 192)
  assert_eq(thumb[191], b'\x0b')
  assert_true(clip.thumbnail(-1) is None)
  assert_true(clip.thumbnail(1) is None)
}

///|
test "frame views retain their original extent when the source grows" {
  let clip = track(16, 12)
  let first = Bytes::make(@moonframeaudit.CELLS, 40)
  clip.push_luma(first[:])
  let frames = clip.thumbnails()
  clip.push_luma(Bytes::make(@moonframeaudit.CELLS, 90)[:])
  assert_eq(frames.length(), 1)
  assert_eq(frames[0], first)
  assert_eq(clip.thumbnails().length(), 2)
  assert_eq(clip.thumbnails()[1][0].to_int(), 90)
}

///|
test "last cell contains the bottom-right remainder on odd dimensions" {
  let clip = track(17, 13)
  let src = Bytes::makei(221, fn(i) { if i == 220 { 255 } else { 0 } })
  clip.push_luma(src[:])
  assert_eq(clip.thumbnail(0).unwrap()[191].to_int(), 64)
}

///|
test "RGBA primary weights and unaffected alpha" {
  let clip = track(16, 12)
  let rgba = Bytes::makei(768, fn(i) {
    if i % 4 == i / 4 % 4 {
      255
    } else {
      0
    }
  })
  clip.push_rgba(rgba[:])
  let thumb = clip.thumbnail(0).unwrap()
  assert_eq(thumb[0].to_int(), 77)
  assert_eq(thumb[1].to_int(), 149)
  assert_eq(thumb[2].to_int(), 29)
  assert_eq(thumb[3].to_int(), 0)
}

///|
test "short or overflowing stride cannot leave a partially appended frame" {
  let clip = track(16, 12)
  let src = Bytes::make(191, 0)
  for stride in [0, 15, 16, 2147483647] {
    try clip.push_luma(src[:], stride~) catch {
      InvalidPlane(_) => ()
      e => raise e
    } noraise {
      _ => fail("expected plane error")
    }
  }
  assert_eq(clip.length(), 0)
}
