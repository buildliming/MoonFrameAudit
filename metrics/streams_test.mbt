///|
fn mono_fixture() -> Bytes {
  b"YUV4MPEG2 W16 H12 F25:1 Ip Cmono\nFRAME\n" + Bytes::make(192, 50)
}

///|
test "invalid threshold rejects before either reader advances" {
  let a = @y4m.Cursor::from_bytes(mono_fixture())
  let b = @y4m.Cursor::from_bytes(mono_fixture())
  for t in [0, 256] {
    try @metrics.compare_streams(a, b, threshold=t) catch {
      InvalidSetting(_) => ()
      e => raise e
    } noraise {
      _ => fail("accepted invalid threshold")
    }
  }
  let result = @metrics.compare_streams(a, b, threshold=255)
  assert_eq(result.y.exact, 1)
  assert_true(
    result.json() is { "mode": String("mono"), "cb": Null, "cr": Null, .. },
  )
  assert_true(
    result.y.score.json() is { "psnr_db": Null, "squared": String("0"), .. },
  )
}

///|
test "alias and partially read cursors preserve the fresh inputs" {
  let a = @y4m.Cursor::from_bytes(mono_fixture())
  let b = @y4m.Cursor::from_bytes(mono_fixture())
  try @metrics.compare_streams(a, a) catch {
    InvalidState(_) => ()
    e => raise e
  } noraise {
    _ => fail("accepted self comparison")
  }
  assert_eq(a.next().unwrap().number, 0)
  try @metrics.compare_streams(b, a) catch {
    InvalidState(_) => ()
    e => raise e
  } noraise {
    _ => fail("accepted exhausted cursor")
  }
  assert_eq(b.next().unwrap().number, 0)
}

///|
test "shorter streams and truncated planes cannot return a partial score" {
  let frame = b"FRAME\n" + Bytes::make(192, 40)
  let one = mono_fixture()
  let two = one + frame
  for pair in [(one, two), (two, one)] {
    let (a, b) = pair
    try
      @metrics.compare_streams(
        @y4m.Cursor::from_bytes(a),
        @y4m.Cursor::from_bytes(b),
      )
    catch {
      Incompatible(_) => ()
      e => raise e
    } noraise {
      _ => fail("accepted different lengths")
    }
  }
  let bad = @y4m.Cursor::from_bytes(one + b"FRAME\n\x00")
  try @metrics.compare_streams(@y4m.Cursor::from_bytes(two), bad) catch {
    InvalidFormat(_) => ()
    e => raise e
  } noraise {
    _ => fail("ignored truncated tail")
  }
}

///|
test "420 aliases and independent signed chroma errors on 17 by 13 frames" {
  let prefix = b"YUV4MPEG2 W17 H13 F25:1 Ip C"
  let frame = b"FRAME\n" + Bytes::make(221, 80)
  let a = @y4m.Cursor::from_bytes(
    prefix + b"420\n" + frame + Bytes::make(126, 128),
  )
  let b = @y4m.Cursor::from_bytes(
    prefix +
    b"420jpeg\n" +
    frame +
    Bytes::make(62, 128) +
    b"\x7e" +
    Bytes::make(63, 129),
  )
  let result = @metrics.compare_streams(a, b, threshold=2)
  let (u, v) = result.chroma.unwrap()
  assert_eq(result.y.exact, 1)
  assert_eq(u.score.samples, 63L)
  assert_eq(u.score.signed_sum, -2L)
  assert_eq(u.score.above, 1L)
  assert_eq(v.score.signed_sum, 63L)
  assert_eq(v.score.above, 0L)
  assert_true(
    result.json()
    is {
      "schema": String("moonframeaudit/metrics/1"),
      "cb": {
        "worst_frame": { "peak_xy": [Number(8.0, ..), Number(6.0, ..)], .. },
        ..
      },
      "cr": { "score": { "squared": String("63"), .. }, .. },
      ..
    },
  )
}

///|
test "luma only is explicit and cannot waive frame rate mismatch" {
  let a = @y4m.Cursor::from_bytes(mono_fixture())
  let b = @y4m.Cursor::from_bytes(
    b"YUV4MPEG2 W16 H12 F25:1 Ip C422\nFRAME\n" + Bytes::make(384, 50),
  )
  let c = @y4m.Cursor::from_bytes(
    b"YUV4MPEG2 W16 H12 F30:1 Ip Cmono\nFRAME\n" + Bytes::make(192, 50),
  )
  assert_true(
    (Some(@metrics.compare_streams(a, b)) catch { _ => None }) is None,
  )
  assert_true(
    (Some(@metrics.compare_streams(a, c, luma_only=true)) catch { _ => None })
    is None,
  )
  let luma = @metrics.compare_streams(a, b, luma_only=true)
  assert_eq(luma.mode, "luma-only")
  assert_true(luma.chroma is None)
  assert_eq(luma.y.exact, 1)
}

///|
test "pool rejects the first excess frame without changing totals" {
  let p = @metrics.Pool::new()
  assert_true((Some(p.summary()) catch { _ => None }) is None)
  let m = @metrics.measure(plane(b"\xff"), plane(b"\x00"))
  for i = 0; i < 100000; i = i + 1 {
    p.add(m)
  }
  try p.add(m) catch {
    LimitExceeded(_) => ()
    e => raise e
  } noraise {
    _ => fail("exceeded pool limit")
  }
  let copy = @metrics.Pool::new()
  copy.merge(p)
  assert_eq(copy.summary().score.squared, 6502500000L)
  assert_eq(copy.summary().worst_number, 0)
  assert_eq(p.summary().frames, 100000)
}

///|
test "failed reader does not trigger its peer callback" {
  let mut calls = 0
  let fresh = @y4m.Cursor::open(fn() {
    calls += 1
    if calls == 1 {
      Some(b"YUV4MPEG2 W16 H12 F25:1 Ip Cmono\n")
    } else {
      Some(b"FRAME\n" + Bytes::make(192, 10))
    }
  })
  let failed = @y4m.Cursor::from_bytes(b"YUV4MPEG2 W16 H12 F25:1 Ip Cmono\n")
  assert_true((Some(failed.next()) catch { _ => None }) is None)
  assert_false(failed.is_fresh())
  assert_true(
    (Some(@metrics.compare_streams(fresh, failed)) catch { _ => None }) is None,
  )
  assert_true(fresh.is_fresh())
  assert_eq(calls, 1)
  assert_eq(fresh.next().unwrap().number, 0)
  assert_eq(calls, 2)
}
