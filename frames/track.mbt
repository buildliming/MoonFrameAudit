///|
/// The two clips share this normalized grid even if one was downscaled.
pub const COLS : Int32 = 16

///|
pub const ROWS : Int32 = 12

///|
pub const CELLS : Int32 = COLS * ROWS

///|
const MAX_FRAMES : Int32 = 100000

///|
/// Append-only video index. A frame occupies 192 sample bytes plus object
/// metadata. Neither the input array nor a view into it is retained.
pub struct Track {
  format : Format
  priv samples : Array[Bytes]
}

///|
/// Start indexing decoded frames. Use a separate track for each input.
pub fn Track::new(format : Format) -> Track {
  { format, samples: [], }
}

///|
pub fn Track::length(self : Track) -> Int32 {
  self.samples.length()
}

///|
/// Row-major 16 x 12 thumbnail of block means, or None outside the track.
pub fn Track::thumbnail(self : Track, frame : Int32) -> Bytes? {
  self.samples.get(frame)
}

///|
/// A read-only view of the currently indexed frames. Subsequent appends
/// do not change the length of this view.
pub fn Track::thumbnails(self : Track) -> ArrayView[Bytes] {
  self.samples[:]
}

///|
/// Reuse one already indexed frame. No pixels are expanded or resampled.
/// The original geometry must match but the output rate may differ.
pub fn Track::append_frame(
  self : Track,
  source : Track,
  index : Int32,
) -> Unit raise AuditError {
  if self.length() >= MAX_FRAMES {
    raise LimitExceeded("track is full")
  }
  if self.format.width != source.format.width ||
    self.format.height != source.format.height {
    raise Incompatible("cannot copy between different frame dimensions")
  }
  guard source.thumbnail(index) is Some(frame) else {
    raise InvalidSetting("source frame outside track")
  }
  self.samples.push(frame)
}

///|
/// Validate the last accessible byte without overflowing a strided offset.
fn check_plane(
  format : Format,
  size : Int32,
  stride : Int32,
  channels : Int32,
) -> Unit raise AuditError {
  let row = format.width * channels
  if stride < row {
    raise InvalidPlane("row stride \{stride} is shorter than \{row} bytes")
  }
  if size < row || (size - row) / stride < format.height - 1 {
    raise InvalidPlane("incomplete final scanline for height \{format.height}")
  }
}

///|
/// Full-range integer approximation to BT.601 luma. Alpha is ignored, so
/// callers should composite transparent input onto the intended background.
fn rgb_luma(r : Byte, g : Byte, b : Byte) -> Int32 {
  (77 * r.to_int() + 150 * g.to_int() + 29 * b.to_int() + 128) >> 8
}

///|
/// Partition on integer boundaries rather than discarding edge pixels.
/// The largest possible cell is ceil(16384/16) * ceil(16384/12), so
/// accumulation plus half a cell of rounding fits a signed 32-bit word.
fn extract(
  format : Format,
  pixels : BytesView,
  stride : Int32,
  rgba : Bool,
) -> Bytes {
  let width = format.width
  let height = format.height
  Bytes::makei(CELLS, fn(index) {
    let col = index % COLS
    let row = index / COLS
    let left = col * width / COLS
    let right = (col + 1) * width / COLS
    let top = row * height / ROWS
    let bottom = (row + 1) * height / ROWS
    let area = (right - left) * (bottom - top)
    let mut sum = 0
    for y = top; y < bottom; y = y + 1 {
      let base = y * stride
      if rgba {
        for x = left; x < right; x = x + 1 {
          let p = base + x * 4
          sum += rgb_luma(pixels[p], pixels[p + 1], pixels[p + 2])
        }
      } else {
        for x = left; x < right; x = x + 1 {
          sum += pixels[base + x].to_int()
        }
      }
    }
    ((sum + area / 2) / area).to_byte()
  })
}

///|
fn Track::append(
  self : Track,
  pixels : BytesView,
  stride : Int32,
  rgba : Bool,
) -> Unit raise AuditError {
  if self.length() >= MAX_FRAMES {
    raise LimitExceeded("more than \{MAX_FRAMES} frames in one track")
  }
  check_plane(self.format, pixels.length(), stride, if rgba { 4 } else { 1 })
  self.samples.push(extract(self.format, pixels, stride, rgba))
}

///|
/// Append one 8-bit luma plane. Stride is in bytes and may include row padding.
pub fn Track::push_luma(
  self : Track,
  pixels : BytesView,
  stride? : Int32,
) -> Unit raise AuditError {
  self.append(pixels, stride.unwrap_or(self.format.width), false)
}

///|
/// Append one straight RGBA8 frame. Supply the same range on both timelines.
pub fn Track::push_rgba(
  self : Track,
  pixels : BytesView,
  stride? : Int32,
) -> Unit raise AuditError {
  self.append(pixels, stride.unwrap_or(self.format.width * 4), true)
}
