///|
test "binary index layout, unaligned view and exact report round trip" {
  let track = @moonframeaudit.read_y4m(stream_sample()[:])
  let index = track.index_bytes()
  assert_eq(index.length(), 32 + 192 * 2)
  assert_true(index.has_prefix(b"MFAI\x01\x10\x0c\x00\x10\x00\x00\x00"))
  let embedded = b"prefix" + index + b"suffix"
  let restored = @moonframeaudit.read_index(embedded[6:6 + index.length()])
  assert_eq(restored.index_bytes(), index)
  assert_eq(@moonframeaudit.audit(track, restored).cost, 0)
}

///|
test "index rejects every truncated prefix, forged fields and trailing data" {
  let original = levels([70]).index_bytes()
  for length = 0; length < original.length(); length = length + 1 {
    try @moonframeaudit.read_index(original[:length]) catch {
      _ => ()
    } noraise {
      _ => fail("accepted truncated index")
    }
  }
  for pos in [0, 4, 5, 6, 7, 11, 15, 19, 23, 27, 31] {
    let bad = Bytes::makei(original.length(), fn(i) {
      if pos == i {
        255
      } else {
        original[i]
      }
    })
    try @moonframeaudit.read_index(bad[:]) catch {
      _ => ()
    } noraise {
      _ => fail("accepted invalid index header")
    }
  }
  try @moonframeaudit.read_index((original + b"\x00")[:]) catch {
    InvalidPlane(_) => ()
    e => raise e
  } noraise {
    _ => fail("accepted trailing data")
  }
}

///|
test "trim an indexed track without sharing append state" {
  let track = levels([10, 20, 30, 40, 50])
  let trimmed = track.slice(1, 4)
  let view = @moonframeaudit.IndexView::open(track.index_bytes()[:])
  assert_true(view.thumbnail(5) is None)
  assert_eq(view.thumbnail(3).unwrap()[0].to_int(), 40)
  assert_eq(view.slice(1, 4).index_bytes(), trimmed.index_bytes())
  assert_eq(trimmed.index_bytes(), levels([20, 30, 40]).index_bytes())
  trimmed.push_luma(Bytes::make(192, 60)[:])
  assert_eq(track.length(), 5)
  assert_eq(trimmed.length(), 4)
}
