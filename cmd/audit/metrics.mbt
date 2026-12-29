///|
extern "js" fn open_file(name : String) -> Int32 =
  #| (path) => {
  #|   try { return require("node:fs").openSync(path, "r"); }
  #|   catch { return -1; }
  #| }

///|
extern "js" fn read_into(fd : Int32, buf : FixedArray[Byte]) -> Int32 =
  #| (fd, buf) => {
  #|   try { return require("node:fs").readSync(fd, buf, 0, buf.length, null); }
  #|   catch { return -1; }
  #| }

///|
extern "js" fn close_file(fd : Int32) -> Unit =
  #| (fd) => { require("node:fs").closeSync(fd); }

///|
fn cursor(fd : Int32, name : String) -> @y4m.Cursor raise @frames.AuditError {
  let buf = FixedArray::make(262144, b'\x00')
  @y4m.Cursor::open(() => {
    let n = read_into(fd, buf)
    if n < 0 {
      raise InvalidState("cannot read \{name}")
    }
    if n == 0 {
      None
    } else {
      Some(Bytes::from_array(buf[:n]))
    }
  })
}

///|
fn score_streams(a : String, b : String, luma_only : Bool) -> Unit raise {
  let left = open_file(a)
  if left < 0 {
    raise FileProblem("cannot open \{a}")
  }
  defer close_file(left)
  let right = open_file(b)
  if right < 0 {
    raise FileProblem("cannot open \{b}")
  }
  defer close_file(right)
  let report = @metrics.compare_streams(
    cursor(left, a),
    cursor(right, b),
    luma_only~,
  )
  println(report.json().stringify())
}
