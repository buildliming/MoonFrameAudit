///|
/// Packed 8-bit decoder input. Alpha is ignored. The two 4:2:2 formats
/// require complete, even-width macropixels including both chroma bytes.
pub(all) enum Packing {
  RGB
  BGR
  RGBA
  BGRA
  ARGB
  ABGR
  YUYV
  UYVY
}

///|
/// Fixed-point conversion of nonlinear full-range RGB to luma.
pub(all) enum Matrix {
  BT601
  BT709
}

///|
fn Matrix::luma(self : Matrix, r : Byte, g : Byte, b : Byte) -> Byte {
  let red = r.to_int()
  let green = g.to_int()
  let blue = b.to_int()
  let sum = match self {
    BT601 => red * 77 + green * 150 + blue * 29
    BT709 => red * 54 + green * 183 + blue * 19
  }
  ((sum + 128) >> 8).to_byte()
}

///|
/// Extract luma from a packed frame using a byte pitch. The input
/// may be stored bottom-up. YUYV and UYVY retain the input range.
pub fn from_packed(
  data : BytesView,
  width : Int32,
  height : Int32,
  packing : Packing,
  stride? : Int32,
  matrix~ : Matrix = BT601,
  bottom_up~ : Bool = false,
) -> Plane raise AuditError {
  dimensions(width, height)
  let step = match packing {
    RGB | BGR => 3
    RGBA | BGRA | ARGB | ABGR => 4
    YUYV | UYVY => {
      if width % 2 != 0 {
        raise InvalidPlane("4:2:2 packing requires even width")
      }
      2
    }
  }
  let pitch = stride.unwrap_or(width * step)
  layout(data, width * step, height, pitch)
  let bytes = Bytes::makei(width * height, fn(i) {
    let row = i / width
    let y = if bottom_up { height - row - 1 } else { row }
    let p = y * pitch + i % width * step
    match packing {
      YUYV => data[p]
      UYVY => data[p + 1]
      RGB | RGBA => matrix.luma(data[p], data[p + 1], data[p + 2])
      BGR | BGRA => matrix.luma(data[p + 2], data[p + 1], data[p])
      ARGB => matrix.luma(data[p + 1], data[p + 2], data[p + 3])
      ABGR => matrix.luma(data[p + 3], data[p + 2], data[p + 1])
    }
  })
  Plane::new(bytes[:], width, height)
}

///|
/// Decode unsigned 9..16 bit samples stored in 16-bit words, such as
/// planar 10-bit Y (low bits) and P010 Y (high bits). A full-scale
/// conversion rounds to nearest. Use shift_only for video code values
/// such as 64..940 that should map to exactly 16..235.
pub fn from_words(
  data : BytesView,
  width : Int32,
  height : Int32,
  bits~ : Int32,
  stride? : Int32,
  high_bits~ : Bool = false,
  big_endian~ : Bool = false,
  shift_only~ : Bool = false,
) -> Plane raise AuditError {
  dimensions(width, height)
  if bits < 9 || bits > 16 {
    raise InvalidSetting("word depth must be 9..16")
  }
  let pitch = stride.unwrap_or(width * 2)
  layout(data, width * 2, height, pitch)
  let max_value = (1 << bits) - 1
  let shift = if high_bits { 16 - bits } else { 0 }
  let low_mask = (1 << shift) - 1
  let mut bad = false
  let bytes = Bytes::makei(width * height, fn(i) {
    let p = i / width * pitch + i % width * 2
    let a = data[p].to_int()
    let b = data[p + 1].to_int()
    let word = if big_endian { a * 256 + b } else { b * 256 + a }
    let value = word >> shift
    if value > max_value || (word & low_mask) != 0 {
      bad = true
    }
    if shift_only {
      (value >> (bits - 8)).to_byte()
    } else {
      ((value * 255 + max_value / 2) / max_value).to_byte()
    }
  })
  if bad {
    raise InvalidPlane("nonzero bits outside declared word depth")
  }
  Plane::new(bytes[:], width, height)
}
