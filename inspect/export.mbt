///|
fn observation_json(value : Observation) -> Json {
  let motion = match value.movement_x100 {
    Some(delta) => @json.to_json(delta)
    None => Json::null()
  }
  {
    "frame": @json.to_json(value.number),
    "mean_x100": @json.to_json(value.mean_x100),
    "min": @json.to_json(value.minimum),
    "max": @json.to_json(value.maximum),
    "movement_x100": motion,
  }
}

///|
/// Export timings and levels only. Image data is excluded.
pub fn Scan::json(self : Scan) -> Json {
  let list = []
  for item in self.findings {
    let row : Json = {
      "kind": Json::string(item.kind.label()),
      "start": @json.to_json(item.start),
      "end": @json.to_json(item.end),
      "start_ms": Json::number(item.start_ms.to_double()),
      "end_ms": Json::number(item.end_ms.to_double()),
    }
    list.push(row)
  }
  let config = self.policy
  let largest = match self.largest_jump {
    None => Json::null()
    Some(item) => observation_json(item)
  }
  {
    "schema": "moonframeaudit/inspect/1",
    "frames": @json.to_json(self.frames),
    "fps_num": @json.to_json(self.rate.numerator),
    "fps_den": @json.to_json(self.rate.denominator),
    "mean_x100": @json.to_json(self.mean_x100),
    "flagged_frames": @json.to_json(self.flagged_frames),
    "darkest": observation_json(self.darkest),
    "brightest": observation_json(self.brightest),
    "largest_jump": largest,
    "policy": {
      "black": @json.to_json(config.black),
      "white": @json.to_json(config.white),
      "coverage": @json.to_json(config.coverage),
      "flat_range": @json.to_json(config.flat_range),
      "min_solid": @json.to_json(config.min_solid),
      "freeze_delta": @json.to_json(config.freeze_delta),
      "min_hold": @json.to_json(config.min_hold),
      "jump_mean": @json.to_json(config.jump_mean),
      "return_mean": @json.to_json(config.return_mean),
    },
    "findings": Json::array(list),
  }
}
