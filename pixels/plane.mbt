///|
pub using @frames {type AuditError}

///|
/// Immutable 8-bit plane. Coordinates are relative to the first visible
/// pixel. Padding and other planes are never included in a returned row.
pub struct Plane {
  width : Int32
  height : Int32
  stride : Int32
  priv data : BytesView
}

///|
fn dimensions(width : Int32, height : Int32) -> Unit raise AuditError {
  if width <= 0 || height <= 0 {
    raise InvalidPlane("empty pixel plane")
  }
  if width > 16384 || height > 16384 || width * height > 33554432 {
    raise LimitExceeded("plane exceeds 16384 per side or 33554432 samples")
  }
}

///|
/// Check in terms of remaining rows so an untrusted pitch cannot wrap.
fn layout(
  data : BytesView,
  row : Int32,
  height : Int32,
  stride : Int32,
) -> Unit raise AuditError {
  if stride < row {
    raise InvalidPlane("stride is shorter than one visible row")
  }
  if data.length() < row || (data.length() - row) / stride < height - 1 {
    raise InvalidPlane("truncated plane or invalid row stride")
  }
}

///|
/// Wrap a decoder's Y plane without copying, including the Y plane of
/// NV12 or I420. The final row does not require trailing padding.
pub fn Plane::new(
  data : BytesView,
  width : Int32,
  height : Int32,
  stride? : Int32,
) -> Plane raise AuditError {
  dimensions(width, height)
  let stride = stride.unwrap_or(width)
  layout(data, width, height, stride)
  let size = stride * (height - 1) + width
  { width, height, stride, data: data[:size], }
}

///|
/// A cropped view keeps the original pitch and backing storage.
pub fn Plane::crop(
  self : Plane,
  x : Int32,
  y : Int32,
  width : Int32,
  height : Int32,
) -> Plane raise AuditError {
  if x < 0 ||
    y < 0 ||
    width < 1 ||
    height < 1 ||
    x > self.width - width ||
    y > self.height - height {
    raise InvalidPlane("crop outside plane")
  }
  let start = y * self.stride + x
  Plane::new(self.data[start:], width, height, stride=self.stride)
}

///|
/// Borrow a single active row. Out-of-bounds requests are recoverable.
pub fn Plane::row(self : Plane, y : Int32) -> BytesView raise AuditError {
  if y < 0 || y >= self.height {
    raise InvalidPlane("row outside plane")
  }
  let start = y * self.stride
  self.data[start:start + self.width]
}

///|
pub fn Plane::sample(self : Plane, x : Int32, y : Int32) -> Byte? {
  if x < 0 || x >= self.width || y < 0 || y >= self.height {
    return None
  }
  Some(self.data[y * self.stride + x])
}

///|
/// Materialize tightly packed scanlines for encoders requiring planar input.
pub fn Plane::packed(self : Plane) -> Bytes {
  if self.stride == self.width {
    return self.data.to_owned()
  }
  Bytes::makei(self.width * self.height, fn(i) {
    self.data[i / self.width * self.stride + i % self.width]
  })
}

///|
/// Append the visible rectangle directly to a matching thumbnail index.
pub fn Plane::append_to(
  self : Plane,
  track : @frames.Track,
) -> Unit raise AuditError {
  if self.width != track.format.width || self.height != track.format.height {
    raise Incompatible("plane geometry differs from track")
  }
  track.push_luma(self.data, stride=self.stride)
}

///|
/// Select every other row for separate field analysis. No interpolation
/// or assertion about presentation order is made.
pub fn Plane::field(self : Plane, odd~ : Bool) -> Plane raise AuditError {
  let first = if odd { 1 } else { 0 }
  let rows = (self.height + 1 - first) / 2
  if rows == 0 {
    raise InvalidPlane("no odd scanline")
  }
  if rows == 1 {
    return self.crop(0, first, self.width, 1)
  }
  Plane::new(
    self.data[first * self.stride:],
    self.width,
    rows,
    stride=self.stride * 2,
  )
}

///|
/// Expand limited-range luma into 0..255 or contract full-range luma into
/// 16..235. Footroom and headroom are clipped only on expansion.
pub fn Plane::map_range(self : Plane, expand~ : Bool) -> Plane {
  let data = Bytes::makei(self.width * self.height, fn(i) {
    let pixel = self.data[i / self.width * self.stride + i % self.width].to_int()
    if expand {
      (((pixel.max(16).min(235) - 16) * 255 + 109) / 219).to_byte()
    } else {
      (16 + (pixel * 219 + 127) / 255).to_byte()
    }
  })
  { width: self.width, height: self.height, stride: self.width, data: data[:], }
}
