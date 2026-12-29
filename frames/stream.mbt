///|
priv enum Phase {
  NeedStream
  NeedFrame
  ReadLuma
  SkipChroma
  Closed
  Broken
}

///|
/// Incremental 8-bit YUV4MPEG2 reader. Feed chunks of any size, then finish
/// exactly once. Errors are terminal, so corrupt input cannot yield a partial
/// success after a later feed. Retains one plane plus track thumbnails.
struct Reader {
  mut phase : Phase
  line : @buffer.Buffer
  mut header : Header?
  mut track : Track?
  mut plane : FixedArray[Byte]
  mut offset : Int32
}

///|
pub fn Reader::new() -> Reader {
  {
    phase: NeedStream,
    line: @buffer.Buffer(),
    header: None,
    track: None,
    plane: [],
    offset: 0,
  }
}

///|
/// Available after the stream header has been consumed.
pub fn Reader::header(self : Reader) -> Header? {
  self.header
}

///|
fn Reader::consume_line(self : Reader) -> Unit raise AuditError {
  let raw = self.line.to_bytes()
  self.line.reset()
  let line = raw[:].strip_suffix(b"\r").unwrap_or(raw[:])
  match self.phase {
    NeedStream => {
      let header = parse_header(line)
      self.header = Some(header)
      self.track = Some(Track::new(header.format))
      self.plane = FixedArray::make(header.luma_bytes, 0)
      self.phase = NeedFrame
    }
    NeedFrame => {
      check_frame_marker(line, self.track.unwrap().length())
      self.phase = ReadLuma
      self.offset = 0
    }
    _ => raise InvalidState("unexpected header while reading payload")
  }
}

///|
fn Reader::read_line_part(
  self : Reader,
  input : BytesView,
) -> Int32 raise AuditError {
  let until_lf = input.find(b"\n")
  let length = until_lf.unwrap_or(input.length())
  if length > 4097 - self.line.length() {
    raise LimitExceeded("header exceeds 4096 bytes plus optional CR")
  }
  self.line.write_bytesview(input[:length])
  if until_lf is Some(_) {
    self.consume_line()
    length + 1
  } else {
    length
  }
}

///|
fn Reader::read_luma_part(
  self : Reader,
  input : BytesView,
) -> Int32 raise AuditError {
  let header = self.header.unwrap()
  let count = (header.luma_bytes - self.offset).min(input.length())
  let track = self.track.unwrap()
  if count == header.luma_bytes {
    track.push_luma(input[:count])
  } else {
    self.plane.blit_from_bytesview(self.offset, input[:count])
    if self.offset + count == header.luma_bytes {
      let plane = Bytes::from_array(self.plane[:])
      track.push_luma(plane[:])
    }
  }
  self.offset += count
  if self.offset == header.luma_bytes {
    self.phase = if header.frame_bytes == header.luma_bytes {
      NeedFrame
    } else {
      SkipChroma
    }
  }
  count
}

///|
fn Reader::consume(self : Reader, chunk : BytesView) -> Unit raise AuditError {
  let mut pos = 0
  while pos < chunk.length() {
    match self.phase {
      NeedStream | NeedFrame => pos += self.read_line_part(chunk[pos:])
      ReadLuma => pos += self.read_luma_part(chunk[pos:])
      SkipChroma => {
        let end = self.header.unwrap().frame_bytes
        let count = (end - self.offset).min(chunk.length() - pos)
        self.offset += count
        pos += count
        if self.offset == end {
          self.phase = NeedFrame
        }
      }
      Closed | Broken => raise InvalidState("reader is no longer active")
    }
  }
}

///|
/// All input data is consumed synchronously, including partial headers.
pub fn Reader::feed(self : Reader, chunk : BytesView) -> Unit raise AuditError {
  match self.phase {
    Closed | Broken => raise InvalidState("reader is no longer active")
    _ => {
      errdefer {
        self.phase = Broken
      }
      self.consume(chunk)
    }
  }
}

///|
/// Require a complete file, including the last chroma sample. Empty tracks
/// cannot be meaningfully compared and are rejected here.
pub fn Reader::finish(self : Reader) -> Track raise AuditError {
  let phase = self.phase
  self.phase = Closed
  match phase {
    NeedStream => raise InvalidFormat("incomplete stream header")
    NeedFrame => {
      let track = self.track.unwrap()
      if !self.line.is_empty() {
        raise InvalidFormat(
          "incomplete frame header at frame \{track.length()}",
        )
      }
      if track.length() == 0 {
        raise InvalidFormat("Y4M stream contains no frames")
      }
      track
    }
    ReadLuma => {
      let frame = self.track.unwrap().length()
      raise InvalidFormat("truncated luma plane at frame \{frame}")
    }
    SkipChroma => {
      let frame = self.track.unwrap().length() - 1
      raise InvalidFormat("truncated chroma plane at frame \{frame}")
    }
    Broken | Closed => raise InvalidState("reader is no longer active")
  }
}

///|
/// Convenience entry point for an in-memory Y4M stream.
pub fn read_y4m(input : BytesView) -> Track raise AuditError {
  let reader = Reader::new()
  reader.feed(input)
  reader.finish()
}

///|
/// Validate an ASCII frame marker without the line terminator.
pub fn check_frame_marker(
  line : BytesView,
  frame : Int32,
) -> Unit raise AuditError {
  if frame < 0 {
    raise InvalidSetting("negative frame index")
  }
  check_line(line)
  if !line.equal(b"FRAME") && !line.has_prefix(b"FRAME ") {
    raise InvalidFormat("expected FRAME marker at frame \{frame}")
  }
  if frame >= MAX_FRAMES {
    raise LimitExceeded("more than \{MAX_FRAMES} frames in Y4M stream")
  }
  // Only metadata extensions are safe to ignore. Reject overrides
  // that would change the layout or field order of a single frame.
  if line.length() > 5 {
    for token in @utf8.decode_lossy(line[6:]).split(" ") {
      if !token.is_empty() && !token.has_prefix("X") {
        raise InvalidFormat("unsupported tag \{token} at frame \{frame}")
      }
    }
  }
}
