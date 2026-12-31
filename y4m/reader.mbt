///|
pub using @frames {type AuditError, type Header, type Format}

///|
pub using @pixels {type Plane}

///|
/// Pull bytes from a file, network adapter or a decoder. None means
/// definitive EOF. Chunks must be nonempty and immutable.
priv struct Source {
  read : () -> Bytes? raise AuditError
  mut rest : BytesView
  mut eof : Bool
}

///|
fn Source::ready(self : Source) -> Bool raise AuditError {
  if !self.rest.is_empty() {
    return true
  }
  if self.eof {
    return false
  }
  match (self.read)() {
    Some(chunk) => {
      if chunk.length() == 0 {
        raise InvalidState("source returned an empty chunk instead of EOF")
      }
      self.rest = chunk[:]
      true
    }
    None => {
      self.eof = true
      false
    }
  }
}

///|
fn Source::line(self : Source) -> BytesView raise AuditError {
  let text = @buffer.Buffer()
  while self.ready() {
    let lf = self.rest.find(b"\n")
    let count = lf.unwrap_or(self.rest.length())
    if count > 4097 - text.length() {
      raise LimitExceeded("Y4M line exceeds 4096 bytes plus optional CR")
    }
    text.write_bytesview(self.rest[:count])
    if lf is Some(_) {
      self.rest = self.rest[count + 1:]
      let raw = text.to_bytes()
      return raw[:].strip_suffix(b"\r").unwrap_or(raw[:])
    }
    self.rest = self.rest[count:]
  }
  raise InvalidFormat("unterminated Y4M line")
}

///|
/// Retain a view if the entire plane is available. Otherwise assemble
/// exactly one payload across chunk boundaries.
fn Source::plane(
  self : Source,
  width : Int32,
  height : Int32,
  frame : Int32,
) -> Plane raise AuditError {
  let length = width * height
  if self.ready() && self.rest.length() >= length {
    let data = self.rest[:length]
    self.rest = self.rest[length:]
    return Plane::new(data, width, height)
  }
  let buf = @buffer.Buffer(capacity=length)
  while buf.length() < length {
    if !self.ready() {
      raise InvalidFormat("truncated pixel plane at frame \{frame}")
    }
    let count = self.rest.length().min(length - buf.length())
    buf.write_bytesview(self.rest[:count])
    self.rest = self.rest[count:]
  }
  Plane::new(buf.to_bytes()[:], width, height)
}

///|
/// Chroma is ordered Cb, Cr. Planes remain valid after advancing.
pub struct Frame {
  number : Int32
  y : Plane
  chroma : (Plane, Plane)?
}

///|
/// Single-pass frame cursor. The input adapter owns the file handle.
/// Read to None to validate the entire input, including the final plane.
pub struct Cursor {
  header : Header
  priv source : Source
  priv mut count : Int32
  priv mut failed : Bool
  priv mut busy : Bool
}

///|
/// Parse the header immediately. Chunks may split any field or sample.
pub fn Cursor::open(
  read : () -> Bytes? raise AuditError,
) -> Cursor raise AuditError {
  let source : Source = { read, rest: b"", eof: false, }
  let header = @frames.parse_header(source.line())
  { header, source, count: 0, failed: false, busy: false, }
}

///|
pub fn Cursor::from_bytes(bytes : Bytes) -> Cursor raise AuditError {
  let mut consumed = false
  Cursor::open(fn() {
    if consumed || bytes.length() == 0 {
      return None
    }
    consumed = true
    Some(bytes)
  })
}

///|
fn chroma_size(header : Header) -> (Int32, Int32)? {
  let width = header.format.width
  let height = header.format.height
  match header.chroma {
    "mono" => None
    "444" => Some((width, height))
    "422" => Some(((width + 1) / 2, height))
    _ => Some(((width + 1) / 2, (height + 1) / 2))
  }
}

///|
/// Read and validate the next complete frame. EOF is repeatable.
/// Any parse or input error closes this cursor to further reads.
pub fn Cursor::next(self : Cursor) -> Frame? raise AuditError {
  if self.failed || self.busy {
    raise InvalidState("cursor failed or read re-entered")
  }
  self.busy = true
  defer {
    self.busy = false
  }
  errdefer {
    self.failed = true
  }
  let source = self.source
  if !source.ready() {
    if self.count == 0 {
      raise InvalidFormat("Y4M stream contains no frames")
    }
    return None
  }
  let number = self.count
  @frames.check_frame_marker(source.line(), number)
  let fmt = self.header.format
  let y = source.plane(fmt.width, fmt.height, number)
  let chroma = match chroma_size(self.header) {
    None => None
    Some((w, h)) => {
      let u = source.plane(w, h, number)
      let v = source.plane(w, h, number)
      Some((u, v))
    }
  }
  self.count += 1
  Some({ number, y, chroma, })
}

///|
/// True only before the first read, outside a callback, on a healthy cursor.
/// This check never requests bytes from the source.
pub fn Cursor::is_fresh(self : Cursor) -> Bool {
  self.count == 0 && !self.failed && !self.busy
}

///|
/// Decode luma planes into a fresh index. A partial cursor is
/// rejected so that index time zero always matches source time zero.
pub fn Cursor::index(self : Cursor) -> @frames.Track raise AuditError {
  if !self.is_fresh() {
    raise InvalidState("indexing requires a fresh cursor")
  }
  let track = @frames.Track::new(self.header.format)
  while self.next() is Some(frame) {
    frame.y.append_to(track)
  }
  track
}
