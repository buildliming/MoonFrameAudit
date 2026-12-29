///|
fn mono() -> Bytes {
  b"YUV4MPEG2 W16 H12 F25:1 Ip Cmono\r\nFRAME Xtag=1\r\n" +
  Bytes::make(192, 132)
}

///|
test "pull cursor accepts every split, consumes CRLF and never re-polls EOF" {
  let raw = mono()
  for k = 1; k < raw.length(); k = k + 1 {
    let mut reads = 0
    let cursor = @y4m.Cursor::open(fn() {
      reads += 1
      match reads {
        1 => Some(raw[:k].to_owned())
        2 => Some(raw[k:].to_owned())
        _ => None
      }
    })
    let frame = cursor.next().unwrap()
    assert_eq(frame.number, 0)
    assert_true(frame.chroma is None)
    assert_eq(frame.y.packed(), Bytes::make(192, 132))
    assert_true(cursor.next() is None)
    assert_true(cursor.next() is None)
    assert_eq(reads, 3)
  }
}

///|
test "writer strips pitch and cursor preserves both odd chroma planes" {
  let fmt = @y4m.Cursor::from_bytes(b"YUV4MPEG2 W17 H13 F25:1 Ip C420jpeg\n").header.format
  let y = @y4m.Plane::new(Bytes::make(18 * 13, 100)[:], 17, 13, stride=18)
  for
    (mode, w, h) in [
      ("420jpeg", 9, 7),
      ("420mpeg2", 9, 7),
      ("422", 9, 13),
      ("444", 17, 13),
    ] {
    let layout = @y4m.Layout::new(fmt, chroma=mode)
    let u = @y4m.Plane::new(Bytes::make(w * h, 55)[:], w, h)
    let v = @y4m.Plane::new(Bytes::make(w * h, 230)[:], w, h)
    let record = layout.record(y, chroma=(u, v))
    let contents = layout.preamble + record + record
    let cursor = @y4m.Cursor::from_bytes(contents)
    assert_eq(record.length(), 6 + 17 * 13 + 2 * w * h)
    let f = cursor.next().unwrap()
    let (a, b) = f.chroma.unwrap()
    assert_eq(a.packed(), u.packed())
    assert_eq(b.packed(), v.packed())
    assert_eq(cursor.next().unwrap().number, 1)
    assert_eq(f.y.packed(), y.packed())
    assert_true(cursor.next() is None)
    assert_eq(@y4m.Cursor::from_bytes(contents).index().length(), 2)
    let bad = @y4m.Cursor::from_bytes(
      contents[:contents.length() - 1].to_owned(),
    )
    ignore(bad.next())
    assert_true((Some(bad.next()) catch { _ => None }) is None)
    assert_true((Some(bad.next()) catch { _ => None }) is None)
    assert_true((Some(layout.record(y)) catch { _ => None }) is None)
  }
}

///|
test "reject non-progressing sources, layout injection and truncated records" {
  assert_true(
    (Some(@y4m.Cursor::open(fn() { Some(b"") })) catch { _ => None }) is None,
  )
  let fmt = @y4m.Cursor::from_bytes(mono()).header.format
  assert_true(
    (Some(@y4m.Layout::new(fmt, chroma="420\nFRAME")) catch { _ => None })
    is None,
  )
  let bytes = mono()
  for i = 0; i < bytes.length(); i = i + 1 {
    let result = Some(@y4m.Cursor::from_bytes(bytes[:i].to_owned()).index()) catch {
      _ => None
    }
    assert_true(result is None)
  }
}
