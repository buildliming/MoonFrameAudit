///|
let usage =
  #|Usage: moon run --target js cmd/audit -- REF.y4m CAND.y4m [options]
  #|       moon run --target js cmd/audit -- --index REF.y4m REF.mfi
  #|       moon run --target js cmd/audit -- --metrics REF.y4m CAND.y4m [--luma-only]
  #|       moon run --target js cmd/audit -- --inspect INPUT.y4m
  #|       moon run --target js cmd/audit -- --retime MAP.json IN.srt OUT.srt [--snap]
  #|  --snap         Expand subtitle boundaries to surviving whole frames
  #|Audit and inspect also accept .mfi indexes. Metrics require raw Y4M.
  #|  --map          Emit a reusable edit map instead of a visual report
  #|  --window N     Maximum cumulative frame offset, 0..128 (12)
  #|  --exact-grid   Lossless grid edit distance, no threshold options
  #|  --gap N        Cost of an unmatched frame, 1..256 (48)
  #|  --mean N       Mean luma change threshold, 1..255 (6)
  #|  --cell N       Single-cell change threshold, 1..255 (24)
  #|  --repeat N     Previous-frame tolerance per cell, 0..255 (3)
  #|  --thumbnails   Include 16x12 grayscale evidence in JSON
  #|  --csv          Emit CSV instead of JSON
  #|  --issues-csv   CSV without matching runs
  #|  --output FILE  Create a new output file, refusing to overwrite
  #|  --fail-on-change  Return 3 after emitting a report with differences
  #|Exit: 0 success, 1 input/comparison/output error, 2 usage, 3 differences.

///|
priv suberror CliError {
  Usage(String)
  FileProblem(String)
}

///|
priv struct Options {
  edit_map : Bool
  exact_grid : Bool
  reference : String
  candidate : String
  window : Int32
  gap : Int32
  cell : Int32
  mean : Int32
  repeat : Int32
  csv : Bool
  issues_only : Bool
  thumbnails : Bool
  output : String
  fail_on_change : Bool
}

///|
fn number(
  name : String,
  value : String,
  min : Int32,
  max : Int32,
) -> Int32 raise CliError {
  let n = @string.parse_int(value, radix=10) catch {
    _ => raise Usage("expected an integer for \{name}")
  }
  if n < min || n > max {
    raise Usage("\{name} must be in \{min}..\{max}")
  }
  n
}

///|
fn parse(args : ArrayView[String]) -> Options raise CliError {
  if args.length() < 2 || args[0].has_prefix("--") || args[1].has_prefix("--") {
    raise Usage("supply two Y4M files first")
  }
  let mut window = 12
  let mut gap = 48
  let mut mean = 6
  let mut cell = 24
  let mut repeat = 3
  let mut csv = false
  let mut issues_only = false
  let mut thumbnails = false
  let mut output = ""
  let mut fail_on_change = false
  let mut i = 2
  let seen : Map[String, Bool] = Map([])
  while i < args.length() {
    let name = args[i]
    i += 1
    if seen.contains(name) {
      raise Usage("duplicate option \{name}")
    }
    seen[name] = true
    match name {
      "--exact-grid" | "--map" => ()
      "--csv" | "--issues-csv" => {
        if csv {
          raise Usage("choose one CSV mode")
        }
        csv = true
        issues_only = name == "--issues-csv"
      }
      "--fail-on-change" => fail_on_change = true
      "--thumbnails" => thumbnails = true
      "--window" | "--gap" | "--mean" | "--cell" | "--repeat" | "--output" => {
        if i >= args.length() || args[i].is_empty() || args[i].has_prefix("--") {
          raise Usage("missing value for \{name}")
        }
        let arg = args[i]
        i += 1
        match name {
          "--window" => window = number(name, arg, 0, 128)
          "--gap" => gap = number(name, arg, 1, 256)
          "--mean" => mean = number(name, arg, 1, 255)
          "--cell" => cell = number(name, arg, 1, 255)
          "--repeat" => repeat = number(name, arg, 0, 255)
          _ => output = arg
        }
      }
      _ => raise Usage("unknown option \{name}")
    }
  }
  let exact_grid = seen.contains("--exact-grid")
  let edit_map = seen.contains("--map")
  if edit_map && (csv || thumbnails) {
    raise Usage("--map cannot be combined with CSV or thumbnails")
  }
  if exact_grid {
    for key in ["--mean", "--cell", "--repeat", "--gap"] {
      if seen.contains(key) {
        raise Usage("cannot combine --exact-grid with \{key}")
      }
    }
  }
  if thumbnails && csv {
    raise Usage("thumbnails require JSON output")
  }
  {
    reference: args[0],
    edit_map,
    exact_grid,
    candidate: args[1],
    window,
    gap,
    cell,
    mean,
    repeat,
    csv,
    issues_only,
    thumbnails,
    output,
    fail_on_change,
  }
}

///|
fn execute(opts : Options) -> Unit raise {
  let a = read_track(opts.reference)
  let b = read_track(opts.candidate)
  let report = if opts.exact_grid {
    @frames.audit_grid(a, b, window=opts.window)
  } else {
    @frames.audit(
      a,
      b,
      window=opts.window,
      gap=opts.gap,
      cell=opts.cell,
      mean=opts.mean,
      repeat=opts.repeat,
    )
  }
  let text = if opts.edit_map {
    @timeline.EditMap::from_report(report).json().stringify() + "\n"
  } else if opts.csv {
    report.csv(issues_only=opts.issues_only)
  } else {
    report.json(thumbnails=opts.thumbnails).stringify() + "\n"
  }
  let issue = emit(opts.output, text)
  if !issue.is_empty() {
    raise FileProblem(issue)
  }
  if opts.fail_on_change && report.counts.issues() > 0 {
    fail_with("", 3)
  }
}

///|
fn dispatch(args : ArrayView[String]) -> Unit raise {
  if args is ["--retime", ..] {
    guard args is [_, map, source, output, .. tail] &&
      !output.is_empty() &&
      !output.has_prefix("--") &&
      (tail is [] || tail is ["--snap"]) else {
      raise Usage("expected --retime MAP.json IN.srt OUT.srt [--snap]")
    }
    let edits = @timeline.EditMap::parse(read_text(map, 8000000)[:])
    let cues = @captions.parse_srt(read_text(source, 12000000)[:])
    let result = @captions.transfer(edits, cues[:], snap=!tail.is_empty())
    let issue = emit(output, result.srt())
    if !issue.is_empty() {
      raise FileProblem(issue)
    }
    println(result.json().stringify())
    return
  }
  if args is ["--inspect", name] {
    println(@inspect.scan(read_track(name)).json().stringify())
    return
  }
  if args is ["--metrics", ..] {
    match args {
      [_, a, b] => score_streams(a, b, false)
      [_, a, b, "--luma-only"] => score_streams(a, b, true)
      _ => raise Usage("expected --metrics REF.y4m CAND.y4m [--luma-only]")
    }
    return
  }
  if args is ["--index", ..] {
    guard args is [_, source, output] && output.has_suffix(".mfi") else {
      raise Usage("expected --index INPUT.y4m OUTPUT.mfi")
    }
    let issue = save_index(output, read_track(source).index_bytes())
    if !issue.is_empty() {
      raise FileProblem(issue)
    }
    return
  }
  execute(parse(args))
}

///|
fn main {
  let args = @env.args()[2:]
  if args is ["--help"] || args is ["-h"] {
    println(usage)
    return
  }
  dispatch(args) catch {
    Usage(message) => fail_with(message + "\n" + usage, 2)
    FileProblem(message) => fail_with(message, 1)
    error => fail_with(error.to_string(), 1)
  }
}
