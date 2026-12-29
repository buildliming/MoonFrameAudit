///|
fn format_json(format : Format, frames : Int32) -> Json {
  {
    "width": @json.to_json(format.width),
    "height": @json.to_json(format.height),
    "frames": @json.to_json(frames),
    "fps_num": @json.to_json(format.rate.numerator),
    "fps_den": @json.to_json(format.rate.denominator),
  }
}

///|
fn span_json(value : Span) -> Json {
  // 100000 frames * 1000000 fps denominator * 1000 fits exactly in 53 bits.
  {
    "start": @json.to_json(value.start),
    "end": @json.to_json(value.end),
    "start_ms": Json::number(value.start_ms.to_double()),
    "end_ms": Json::number(value.end_ms.to_double()),
  }
}

///|
fn box_json(box : Box) -> Json {
  @json.to_json([box.left, box.top, box.right, box.bottom])
}

///|
fn region_json(region : Region) -> Json {
  {
    "grid": box_json(region.grid),
    "reference": box_json(region.reference),
    "candidate": box_json(region.candidate),
    "cells": @json.to_json(region.cells),
    "peak": @json.to_json(region.peak),
  }
}

///|
fn evidence_json(evidence : Evidence?, thumbnails : Bool) -> Json {
  guard evidence is Some(item) else { return Json::null() }
  let diff = item.difference
  let regions = []
  for region in diff.regions {
    regions.push(region_json(region))
  }
  let values : Map[String, Json] = {
    "ref_index": @json.to_json(item.ref_index),
    "cand_index": @json.to_json(item.cand_index),
    "mean_x100": @json.to_json(diff.mean_x100),
    "peak": @json.to_json(diff.peak),
    "changed_cells": @json.to_json(diff.changed_cells),
    "regions": Json::array(regions),
  }
  if thumbnails {
    values["reference_hex"] = Json::string(@hex.encode(item.reference[:]))
    values["candidate_hex"] = Json::string(@hex.encode(item.candidate[:]))
  }
  Json::object(values)
}

///|
/// Machine-readable versioned report. Thumbnails are opt-in since even
/// a small grayscale preview may contain recognizable visual information.
pub fn Report::json(self : Report, thumbnails~ : Bool = false) -> Json {
  let runs = []
  for run in self.runs {
    let row : Json = {
      "kind": Json::string(run.kind.label()),
      "reference": span_json(run.reference),
      "candidate": span_json(run.candidate),
      "evidence": evidence_json(run.evidence, thumbnails),
    }
    runs.push(row)
  }
  let cfg = self.settings
  let counts = self.counts
  {
    "schema": "moonframeaudit/1",
    "reference": format_json(self.reference, self.reference_frames),
    "candidate": format_json(self.candidate, self.candidate_frames),
    "grid": @json.to_json([COLS, ROWS]),
    "settings": {
      "exact_grid": Json::boolean(cfg.exact_grid),
      "window": @json.to_json(cfg.window),
      "gap": @json.to_json(cfg.gap),
      "cell": @json.to_json(cfg.cell),
      "mean": @json.to_json(cfg.mean),
      "repeat": @json.to_json(cfg.repeat),
    },
    "counts": {
      "matched": @json.to_json(counts.matched),
      "changed": @json.to_json(counts.changed),
      "missing": @json.to_json(counts.missing),
      "inserted": @json.to_json(counts.inserted),
      "repeated": @json.to_json(counts.repeated),
    },
    "alignment": {
      "cost": @json.to_json(self.cost),
      "ties": @json.to_json(self.ties),
      "touched_band": Json::boolean(self.touched_band),
    },
    "runs": Json::array(runs),
  }
}

///|
fn span_columns(value : Span) -> String {
  "\{value.start},\{value.end},\{value.start_ms},\{value.end_ms}"
}

///|
/// CSV has only internal labels and decimal integers, so no locale or
/// user-controlled free text enters a spreadsheet. Unavailable fields are empty.
pub fn Report::csv(self : Report, issues_only~ : Bool = false) -> String {
  let out = StringBuilder()
  out.write_string("kind,ref_start,ref_end,ref_start_ms,ref_end_ms,")
  out.write_string("cand_start,cand_end,cand_start_ms,cand_end_ms,")
  out.write_string("worst_ref,worst_cand,mean_x100,peak,changed_cells\r\n")
  for run in self.runs {
    if issues_only && run.kind == Match {
      continue
    }
    out.write_string(run.kind.label())
    out.write_string(",")
    out.write_string(span_columns(run.reference))
    out.write_string(",")
    out.write_string(span_columns(run.candidate))
    match run.evidence {
      None => out.write_string(",,,,,")
      Some(item) => {
        let d = item.difference
        out.write_string(",\{item.ref_index},\{item.cand_index}")
        out.write_string(",\{d.mean_x100},\{d.peak},\{d.changed_cells}")
      }
    }
    out.write_string("\r\n")
  }
  out.to_string()
}
