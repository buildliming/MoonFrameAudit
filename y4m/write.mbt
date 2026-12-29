///|
/// A validated, canonical Y4M stream description. The encoder writes
/// progressive scan and does not copy unknown metadata extensions.
pub struct Layout {
  header : Header
  preamble : Bytes
}

///|
/// Produce a canonical header. Use the same chroma spelling as the
/// underlying decoder, e.g. 420jpeg and 420mpeg2 differ in siting.
pub fn Layout::new(
  format : Format,
  chroma~ : String = "420jpeg",
) -> Layout raise AuditError {
  match chroma {
    "mono" | "420" | "420jpeg" | "420mpeg2" | "420paldv" | "422" | "444" => ()
    _ => raise InvalidSetting("unsupported Y4M chroma")
  }
  let rate = format.rate
  let line = "YUV4MPEG2 W\{format.width} H\{format.height} F\{rate.numerator}:\{rate.denominator} Ip C\{chroma}"
  let header = @frames.parse_header(@utf8.encode(line[:])[:])
  let preamble = @utf8.encode((line + "\n")[:])
  { header, preamble, }
}

///|
fn matches(plane : Plane, width : Int32, height : Int32) -> Bool {
  plane.width == width && plane.height == height
}

///|
fn write_plane(out : @buffer.Buffer, plane : Plane) -> Unit raise AuditError {
  for y = 0; y < plane.height; y = y + 1 {
    out.write_bytesview(plane.row(y))
  }
}

///|
/// Serialize one complete frame including its marker. Concatenate one
/// preamble and one or more such records. Padding is never serialized.
pub fn Layout::record(
  self : Layout,
  y : Plane,
  chroma? : (Plane, Plane),
) -> Bytes raise AuditError {
  let format = self.header.format
  if !matches(y, format.width, format.height) {
    raise InvalidPlane("luma size disagrees with header")
  }
  match (chroma_size(self.header), chroma) {
    (None, None) => ()
    (Some((w, h)), Some((u, v))) =>
      if !matches(u, w, h) || !matches(v, w, h) {
        raise InvalidPlane("chroma size disagrees with header")
      }
    _ => raise InvalidPlane("chroma planes must agree with header")
  }
  let out = @buffer.Buffer(capacity=6 + self.header.frame_bytes)
  out.write_bytesview(b"FRAME\n")
  write_plane(out, y)
  if chroma is Some((u, v)) {
    write_plane(out, u)
    write_plane(out, v)
  }
  out.to_bytes()
}
