///|
test "rational frame times round the absolute boundary once" {
  let fps = @moonframeaudit.Rate::new(60000, 2002)
  assert_eq(fps.numerator, 30000)
  assert_eq(fps.denominator, 1001)
  assert_eq(fps.milliseconds(1), 33L)
  assert_eq(fps.milliseconds(30000), 1001000L)
  try fps.milliseconds(-1) catch {
    InvalidSetting(_) => ()
    err => raise err
  } noraise {
    _ => fail("accepted negative frame")
  }
}

///|
test "odd sized planes round chroma dimensions up independently" {
  let h = @moonframeaudit.parse_header(
    b"YUV4MPEG2 W17 H13 F25:1 Ip A1:1 Xtag=v",
  )
  assert_eq(h.luma_bytes, 221)
  assert_eq(h.frame_bytes, 347)
  assert_eq(h.chroma, "420jpeg")
  let mono = @moonframeaudit.parse_header(b"YUV4MPEG2 Cmono W16 H12 F24:1")
  assert_eq(mono.frame_bytes, 192)
}

///|
test "reject conflicting layouts, malformed rates, unsupported formats and huge dimensions" {
  for
    bad in [
      b"YUV4MPEG2 W16 H12 F0:1", b"YUV4MPEG2 W16 H12 F24:1 W18", b"YUV4MPEG2 W16 H12 F24:1 C420p10",
      b"YUV4MPEG2 W16 H12 F24:1 It", b"YUV4MPEG2 W16 H12", b"YUV4MPEG2 W16 H12 F24:1\x00",
      b"YUV4MPEG2 W999999999999 H12 F24:1", b"YUV4MPEG2 W16384 H16384 F1:1", b"YUV4MPEG2 W15 H12 F1:1",
      b"YUV4MPEG2 W16 H12 F1:2:3",
    ] {
    try @moonframeaudit.parse_header(bad[:]) catch {
      _ => ()
    } noraise {
      _ => fail("accepted bad stream header")
    }
  }
}
