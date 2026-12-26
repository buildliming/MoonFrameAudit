///|
/// The host only handles descriptors. Header parsing, frame boundaries,
/// indexing, alignment, classification and report encoding live in MoonBit.
extern "js" fn chunks(
  path : String,
  accept : (FixedArray[Byte]) -> Bool,
) -> String =
  #| (path, accept) => {
  #|   const fs = require("node:fs");
  #|   let fd;
  #|   try {
  #|     fd = fs.openSync(path, "r");
  #|     const chunk = Buffer.alloc(1024 * 1024);
  #|     while (true) {
  #|       const n = fs.readSync(fd, chunk, 0, chunk.length, null);
  #|       if (!n || !accept(chunk.subarray(0, n))) break;
  #|     }
  #|     return "";
  #|   } catch (e) {
  #|     return String(e.message);
  #|   } finally {
  #|     if (fd !== undefined) fs.closeSync(fd);
  #|   }
  #| }

///|
extern "js" fn emit(path : String, text : String) -> String =
  #| (path, text) => {
  #|   try {
  #|     if (path) require("node:fs").writeFileSync(path, text, {flag: "wx"});
  #|     else process.stdout.write(text);
  #|     return "";
  #|   } catch (e) {
  #|     return String(e.message);
  #|   }
  #| }

///|
extern "js" fn fail_with(message : String, code : Int32) -> Unit =
  #| (message, code) => {
  #|   if (message) process.stderr.write("moonframeaudit: " + message + "\n");
  #|   process.exitCode = code;
  #| }

///|
fn read_track(path : String) -> @frames.Track raise CliError {
  let reader = @frames.Reader::new()
  let mut error = None
  let issue = chunks(path, fn(chunk) {
    let data = Bytes::from_array(chunk[:])
    reader.feed(data[:]) catch {
      e => {
        error = Some(e.to_string())
        return false
      }
    }
    true
  })
  if error is Some(message) {
    raise FileProblem("\{path}: \{message}")
  }
  if !issue.is_empty() {
    raise FileProblem(issue)
  }
  reader.finish() catch {
    e => raise FileProblem("\{path}: \{e}")
  }
}
