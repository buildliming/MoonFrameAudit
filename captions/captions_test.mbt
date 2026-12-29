///|
test "UTF-8 SubRip text, CRLF and multiline cues round trip through identity" {
  let text = "\uFEFF2\r\n00:00:00,011 --> 00:00:01,222\r\n字幕测试\r\nSecond line\r\n\r\n"
  let cues = @captions.parse_srt(text[:])
  assert_eq(cues.length(), 1)
  assert_eq(cues[0].text, "字幕测试\nSecond line")
  let map = @timeline.EditMap::identity(@frames.Rate::new(30000, 1001), 90)
  let result = @captions.transfer(map, cues[:])
  assert_true(result.decisions[0].outcome is Kept)
  let serialized = result.srt()
  assert_eq(
    serialized, "1\n00:00:00,011 --> 00:00:01,222\n字幕测试\nSecond line\n\n",
  )
  assert_eq(@captions.parse_srt(serialized[:])[0].end_ms, 1222L)
  assert_false(result.json().stringify().contains("字幕"))
}

///|
test "insertions split text and deleted cues are logged" {
  let map = @timeline.EditMap::new(@frames.Rate::new(25, 1), 6, 8, [
    @timeline.Link::new(0, 0, 2),
    @timeline.Link::new(3, 5, 3),
  ])
  let cues = [
    @captions.Cue::new(17L, 209L, "survivor"),
    @captions.Cue::new(80L, 120L, "removed"),
  ]
  let result = @captions.transfer(map, cues[:])
  assert_eq(result.cues.length(), 2)
  assert_eq(result.cues[0].start_ms, 17L)
  assert_eq(result.cues[0].end_ms, 80L)
  assert_eq(result.cues[1].start_ms, 200L)
  assert_eq(result.cues[1].end_ms, 289L)
  assert_eq(result.dropped, 1)
  assert_eq(result.split, 1)
  assert_eq(result.decisions[0].removed, 1)
  assert_eq(result.decisions[0].added_inside, 3)
  let strict = @captions.transfer(map, cues[:], strategy=Intact)
  assert_eq(strict.cues.length(), 0)
  assert_eq(strict.review, 1)
  let merged = @captions.transfer(map, cues[:], strategy=Span, snap=true)
  assert_eq(merged.cues.length(), 1)
  assert_eq(merged.cues[0].end_ms, 320L)
}

///|
test "bad clocks, malformed records and off-timeline cues are errors" {
  for bad in ["00:60:00,000", "ab:00:00,000", "00:00:00.000", "00:00:00,00"] {
    assert_true(
      (Some(@captions.parse_stamp(bad[:])) catch { _ => None }) is None,
    )
  }
  assert_eq(@captions.format_stamp(359999999L), "99:59:59,999")
  for
    input in [
      "1\nbad\ntext", "0\n00:00:00,000 --> 00:00:00,100\ntext", "1\n00:00:00,000 --> 00:00:00,100",
    ] {
    assert_true(
      (Some(@captions.parse_srt(input[:])) catch { _ => None }) is None,
    )
  }
  let map = @timeline.EditMap::identity(@frames.Rate::new(25, 1), 10)
  let cue = @captions.Cue::new(1L, 401L, "past eof")
  assert_true(
    (Some(@captions.transfer(map, [cue])) catch { _ => None }) is None,
  )
}

///|
test "caption checks remember the furthest overlapping interval" {
  let items = [
    @captions.Cue::new(10L, 200L, "a"),
    @captions.Cue::new(20L, 40L, "b"),
    @captions.Cue::new(90L, 180L, "c"),
    @captions.Cue::new(205L, 300L, "d"),
  ]
  let issues = @captions.check(
    items[:],
    min_gap=10L,
    min_duration=30L,
    end_ms=280L,
  )
  assert_eq(issues.length(), 5)
  assert_true(issues[0].problem is Overlap(0))
  assert_true(issues[1].problem is TooShort(20L))
  assert_true(issues[2].problem is Overlap(0))
  assert_true(issues[3].problem is NarrowGap(5L))
  assert_true(issues[4].problem is PastEnd(20L))
}
