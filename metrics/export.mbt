///|
/// Totals with potentially more than 53 significant bits are decimal
/// strings. JSON null represents PSNR for a perfect match.
pub fn Score::json(self : Score) -> Json {
  let db = match self.psnr {
    None => Json::null()
    Some(value) => Json::number(value)
  }
  {
    "samples": Json::number(self.samples.to_double()),
    "absolute": Json::string(self.absolute.to_string()),
    "squared": Json::string(self.squared.to_string()),
    "signed_sum": Json::string(self.signed_sum.to_string()),
    "above": Json::number(self.above.to_double()),
    "mae": Json::number(self.mae),
    "mse": Json::number(self.mse),
    "bias": Json::number(self.bias),
    "peak": @json.to_json(self.peak),
    "psnr_db": db,
    "block_ssim": Json::number(self.block_ssim),
  }
}

///|
pub fn Summary::json(self : Summary) -> Json {
  let peak = self.worst
  let block = peak.worst
  {
    "width": @json.to_json(peak.width),
    "height": @json.to_json(peak.height),
    "threshold": @json.to_json(peak.threshold),
    "frames": @json.to_json(self.frames),
    "exact_frames": @json.to_json(self.exact),
    "score": self.score.json(),
    "worst_frame": {
      "index": @json.to_json(self.worst_number),
      "score": peak.score.json(),
      "peak_xy": @json.to_json([peak.peak_x, peak.peak_y]),
      "lowest_block_xywh": @json.to_json([
        block.x,
        block.y,
        block.width,
        block.height,
      ]),
      "lowest_block_ssim": Json::number(block.ssim),
    },
  }
}

///|
pub fn Comparison::json(self : Comparison) -> Json {
  let (u, v) = match self.chroma {
    None => (Json::null(), Json::null())
    Some((cb, cr)) => (cb.json(), cr.json())
  }
  {
    "schema": "moonframeaudit/metrics/1",
    "fps_num": @json.to_json(self.rate.numerator),
    "fps_den": @json.to_json(self.rate.denominator),
    "mode": Json::string(self.mode),
    "y": self.y.json(),
    "cb": u,
    "cr": v,
  }
}
