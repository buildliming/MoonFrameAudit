///|
fn stream_sample() -> Bytes {
  let head = b"YUV4MPEG2 W16 H12 F25:1 C420mpeg2 Ip\r\n"
  let chroma = Bytes::make(96, 77)
  head +
  b"FRAME Xid=0\n" +
  Bytes::make(192, 10) +
  chroma +
  b"FRAME\r\n" +
  Bytes::make(192, 99) +
  chroma
}

///|
test "every possible split, including between CR and LF, preserves both frames" {
  let stream = stream_sample()
  for split = 0; split <= stream.length(); split = split + 1 {
    let reader = @moonframeaudit.Reader::new()
    reader.feed(stream[:split])
    reader.feed(stream[split:])
    let clip = reader.finish()
    assert_eq(clip.length(), 2)
    assert_eq(clip.thumbnail(0).unwrap(), Bytes::make(192, 10))
    assert_eq(clip.thumbnail(1).unwrap(), Bytes::make(192, 99))
  }
}

///|
test "one byte feeds and terminal state" {
  let stream = stream_sample()
  let reader = @moonframeaudit.Reader::new()
  assert_true(reader.header() is None)
  for j = 0; j < stream.length(); j = j + 1 {
    reader.feed(stream[j:j + 1])
  }
  assert_eq(reader.header().unwrap().frame_bytes, 288)
  assert_eq(reader.finish().length(), 2)
  try reader.feed(b"") catch {
    InvalidState(_) => ()
    e => raise e
  } noraise {
    _ => fail("accepted a feed after finish")
  }
}

///|
test "reject incomplete frames, unexpected tags and invalid tail bytes" {
  let data = stream_sample()
  let head = b"YUV4MPEG2 W16 H12 F30:1 Cmono\n"
  for
    bad in [
      head,
      head + b"FRA",
      head + b"FRAME\n",
      head + b"FRAME C444\n",
      head + b"FRAMEzzz\n",
      head + b"FRAME\n" + Bytes::make(191, 9),
      Bytes::make(4098, 65),
      data + b"X",
      data[:data.length() - 1].to_owned(),
    ] {
    try @moonframeaudit.read_y4m(bad[:]) catch {
      _ => ()
    } noraise {
      _ => fail("accepted malformed Y4M")
    }
  }
}

///|
test "a malformed chunk poisons the reader even after complete frames" {
  let reader = @moonframeaudit.Reader::new()
  reader.feed(stream_sample()[:])
  try reader.feed(b"BROKEN\n") catch {
    InvalidFormat(_) => ()
    e => raise e
  } noraise {
    _ => fail("ignored trailing garbage")
  }
  try reader.finish() catch {
    InvalidState(_) => ()
    e => raise e
  } noraise {
    _ => fail("returned a partial clip after failure")
  }
}
