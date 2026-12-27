///|
/// MFAI v1 header: magic, revision, grid size, flags, then six little-endian
/// signed 32-bit fields. The frame data is a contiguous row-major byte grid.
const INDEX_HEADER : Int32 = 32

///|
/// The maximum index size is known before reading any untrusted bytes.
pub const INDEX_LIMIT : Int32 = INDEX_HEADER + MAX_FRAMES * CELLS

///|
fn read_le(bytes : BytesView, offset : Int32) -> Int32 {
  let lo = bytes[offset].to_int()
  let mid = bytes[offset + 1].to_int() << 8
  let upper = bytes[offset + 2].to_int() << 16
  let hi = bytes[offset + 3].to_int() << 24
  lo | mid | upper | hi
}

///|
fn index_header(input : BytesView) -> (Format, Int32) raise AuditError {
  if input.length() < INDEX_HEADER {
    raise InvalidPlane("truncated frame index header")
  }
  if !input.has_prefix(b"MFAI") {
    raise InvalidPlane("not a MoonFrameAudit index")
  }
  if input[4] != 1 {
    raise InvalidPlane("unsupported frame index version")
  }
  if input[5].to_int() != COLS || input[6].to_int() != ROWS {
    raise InvalidPlane("incompatible frame index grid")
  }
  if input[7] != 0 {
    raise InvalidPlane("unknown frame index flags")
  }
  let width = read_le(input, 8)
  let height = read_le(input, 12)
  let num = read_le(input, 16)
  let den = read_le(input, 20)
  let frames = read_le(input, 24)
  let payload = read_le(input, 28)
  if frames < 1 || frames > MAX_FRAMES {
    raise InvalidPlane("index frame count outside 1..\{MAX_FRAMES}")
  }
  if payload != frames * CELLS {
    raise InvalidPlane("index payload length disagrees with frame count")
  }
  let rate = Rate::new(num, den)
  let format = Format::new(width, height, rate)
  (format, frames)
}

///|
/// Encode compact reusable luma thumbnails for later comparisons. This
/// representation is visually informative and must be treated as media.
pub fn Track::index_bytes(self : Track) -> Bytes raise AuditError {
  if self.length() == 0 {
    raise InvalidPlane("cannot export an empty frame index")
  }
  let payload = self.length() * CELLS
  let out = @buffer.Buffer(capacity=INDEX_HEADER + payload)
  out.write_bytesview(b"MFAI")
  out.write_byte(1)
  out.write_byte(COLS.to_byte())
  out.write_byte(ROWS.to_byte())
  out.write_byte(0)
  out.write_int_le(self.format.width)
  out.write_int_le(self.format.height)
  out.write_int_le(self.format.rate.numerator)
  out.write_int_le(self.format.rate.denominator)
  out.write_int_le(self.length())
  out.write_int_le(payload)
  for thumbnail in self.samples {
    out.write_bytesview(thumbnail[:])
  }
  out.to_bytes()
}

///|
/// Validated, zero-copy view of an existing index. Only decoded ranges
/// allocate per-frame storage.
pub struct IndexView {
  format : Format
  frames : Int32
  priv bytes : BytesView
}

///|
pub fn IndexView::open(bytes : BytesView) -> IndexView raise AuditError {
  if bytes.length() > INDEX_LIMIT {
    raise LimitExceeded("index exceeds \{INDEX_LIMIT} bytes")
  }
  let (format, frames) = index_header(bytes)
  let expected = INDEX_HEADER + frames * CELLS
  if bytes.length() != expected {
    raise InvalidPlane("index length \{bytes.length()}, expected \{expected}")
  }
  { format, frames, bytes, }
}

///|
/// Access one row-major thumbnail without materializing the whole track.
pub fn IndexView::thumbnail(self : IndexView, frame : Int32) -> BytesView? {
  if frame < 0 || frame >= self.frames {
    return None
  }
  let start = INDEX_HEADER + frame * CELLS
  Some(self.bytes[start:start + CELLS])
}

///|
/// Decode a nonempty [start,end) range into a new track starting at time zero.
pub fn IndexView::slice(
  self : IndexView,
  start : Int32,
  end : Int32,
) -> Track raise AuditError {
  if start < 0 || end > self.frames || start >= end {
    raise InvalidSetting("index selection must be nonempty and in bounds")
  }
  let track = Track::new(self.format)
  for i = start; i < end; i = i + 1 {
    track.samples.push(self.thumbnail(i).unwrap().to_owned())
  }
  track
}

///|
/// Restore an entire index, checking exact length before any frame allocation.
pub fn read_index(bytes : BytesView) -> Track raise AuditError {
  let index = IndexView::open(bytes)
  index.slice(0, index.frames)
}

///|
/// Select [start,end) before alignment, e.g. to remove known leader material
/// larger than the search window. The new track is independently appendable.
/// Its frame numbers and timestamps restart at zero.
pub fn Track::slice(
  self : Track,
  start : Int32,
  end : Int32,
) -> Track raise AuditError {
  if start < 0 || end > self.length() || start >= end {
    raise InvalidSetting("clip selection must be nonempty and in bounds")
  }
  let track = Track::new(self.format)
  for i = start; i < end; i = i + 1 {
    track.samples.push(self.samples[i])
  }
  track
}
