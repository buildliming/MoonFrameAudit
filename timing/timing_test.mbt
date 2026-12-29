///|
test "signed rescaling rounds away on ties and preserves huge ticks" {
  assert_eq(@timing.rescale(-1L, 2, 1), -1L)
  assert_eq(@timing.rescale(-1L, 2, 1, rounding=Up), 0L)
  assert_eq(@timing.rescale(-1L, 2, 1, rounding=Down), -1L)
  assert_eq(@timing.rescale(1L, 2, 1), 1L)
  let max = 9223372036854775807L
  let min = -9223372036854775807L - 1L
  for x in [min, max, 0L, 123456789L, -123456789L] {
    assert_eq(@timing.rescale(x, 90000, 90000), x)
  }
  assert_true((Some(@timing.rescale(max, 1, 2)) catch { _ => None }) is None)
  assert_true((Some(@timing.rescale(min, 1, 2)) catch { _ => None }) is None)
  assert_true((Some(@timing.rescale(1L, 0, 2)) catch { _ => None }) is None)
}

///|
test "integer clocks have no cumulative drift for NTSC" {
  let rate = @timing.Rate::new(30000, 1001)
  assert_eq(@timing.ticks_at_frame(rate, 30000, hz=48000), 48048000L)
  assert_eq(@timing.frame_at_ms(rate, 1001L), 30)
  assert_eq(@timing.frame_at_ms(rate, 33L), 0)
  assert_eq(@timing.frame_at_ms(rate, 33L, rounding=Up), 1)
  for i = 0; i <= 3600; i = i + 1 {
    assert_eq(@timing.boundary(rate, rate.milliseconds(i), 3600), i)
  }
  assert_eq(@timing.boundary(rate, 34L, 10, rounding=Down), 1)
  assert_eq(@timing.boundary(rate, 34L, 10, rounding=Up), 2)
}

///|
test "drop counter transitions for every minute of one day" {
  for (hz, nominal, skip) in [(30000, 30, 2), (60000, 60, 4)] {
    let scale = @timing.Timecode::new(@timing.Rate::new(hz, 1001), drop=true)
    for minute = 0; minute < 1440; minute = minute + 1 {
      let labels = minute * 60 * nominal
      let first = labels -
        skip * (minute - minute / 10) +
        (if minute % 10 == 0 { 0 } else { skip })
      for offset in [-1, 0, 1] {
        let i = first + offset
        if i >= 0 {
          let address = scale.format(i)
          assert_eq(scale.parse(address[:]), i)
        }
      }
    }
  }
  let scale = @timing.Timecode::new(@timing.Rate::new(30000, 1001), drop=true)
  assert_eq(scale.format(1800), "00:01:00;02")
  assert_eq(scale.format(17982), "00:10:00;00")
  assert_eq(scale.format(107892), "01:00:00;00")
  assert_eq(scale.offset("00:00:00;00", -1, wrap=true), "23:59:59;29")
  for
    addr in [
      "00:01:00;00", "00:01:00;01", "00:00:00;30", "aa:01:01;03", "24:00:00;00",
      "00:00:00:00",
    ] {
    assert_true((Some(scale.parse(addr[:])) catch { _ => None }) is None)
  }
  let film = @timing.Timecode::new(@timing.Rate::new(24000, 1001))
  assert_eq(film.format(24), "00:00:01:00")
  assert_true(
    (Some(@timing.Timecode::new(film.rate, drop=true)) catch { _ => None })
    is None,
  )
}

///|
test "nonuniform PTS track is immutable, includes negative pre-roll and exact EOF" {
  let stamps = [-10L, 10L, 90L, 110L]
  let s = @timing.Stamps::new(1000, stamps[:])
  stamps[1] = 0L
  assert_eq(s.tick(1), Some(10L))
  assert_eq(s.duration(1), Some(80L))
  assert_eq(s.locate(-11L), None)
  assert_eq(s.locate(-10L), Some(0))
  assert_eq(s.locate(9L), Some(0))
  assert_eq(s.locate(10L), Some(1))
  assert_eq(s.locate(110L), None)
  let fps = @timing.Rate::new(25, 1)
  let report = s.cadence(fps)
  assert_eq(report.early, 2)
  assert_eq(report.late, 1)
  assert_eq(report.worst_delta, 40L)
  assert_eq(report.end_drift, 0L)
  let plan = s.schedule(fps)
  assert_eq(plan.indices[2], 1)
  assert_eq(plan.omitted, 1)
  assert_eq(plan.repeated, 1)
  let source = @frames.Track::new(@frames.Format::new(16, 12, fps))
  for value in [40, 50, 60] {
    source.push_luma(Bytes::make(192, value.to_byte())[:])
  }
  let output = plan.apply(source)
  assert_eq(output.thumbnail(1), source.thumbnail(1))
  assert_eq(output.thumbnail(2), source.thumbnail(1))
  assert_eq(output.length(), 3)
  assert_eq(source.thumbnail(2).unwrap()[0], 60)
  assert_true(
    (Some(plan.apply(source.slice(0, 2))) catch { _ => None }) is None,
  )
  let regular = @timing.Stamps::constant(fps, 500, hz=1000)
  assert_eq(regular.cadence(fps).worst_phase, 0L)
  assert_eq(regular.schedule(fps).indices.length(), 500)
  assert_true(
    (Some(@timing.Stamps::new(25, [1L, 1L])) catch { _ => None }) is None,
  )
  assert_true(
    (Some(@timing.Stamps::constant(fps, 3, hz=10)) catch { _ => None }) is None,
  )
}
