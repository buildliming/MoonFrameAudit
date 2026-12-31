///|
pub using @pixels {type Plane}

///|
pub using @frames {type AuditError}

///|
/// A strict full-resolution comparison in code values. Bias is the
/// candidate minus the reference. Exact equality has no finite PSNR.
pub struct Score {
  samples : Int64
  absolute : Int64
  squared : Int64
  signed_sum : Int64
  above : Int64
  peak : Int32
  mae : Double
  mse : Double
  bias : Double
  psnr : Double?
  block_ssim : Double
}

///|
/// A non-overlapping block, possibly partial at the image boundary.
pub struct Block {
  x : Int32
  y : Int32
  width : Int32
  height : Int32
  ssim : Double
  squared : Int32
  peak : Int32
}

///|
/// Worst block is selected by minimum similarity, then raster order.
/// Exact peak coordinates are relative to the input views.
pub struct Measurement {
  width : Int32
  height : Int32
  threshold : Int32
  peak_x : Int32
  peak_y : Int32
  worst : Block
  score : Score
}

///|
fn make_score(
  n : Int64,
  absolute : Int64,
  squared : Int64,
  signed_sum : Int64,
  above : Int64,
  peak : Int32,
  similarity : Double,
) -> Score {
  let area = n.to_double()
  let mse = squared.to_double() / area
  let psnr = if squared == 0L {
    None
  } else {
    Some(10.0 * @math.log10(65025.0 / mse))
  }
  {
    samples: n,
    absolute,
    squared,
    signed_sum,
    above,
    peak,
    mse,
    psnr,
    mae: absolute.to_double() / area,
    bias: signed_sum.to_double() / area,
    block_ssim: similarity,
  }
}

///|
/// Uniform samples with population moments, K1=0.01, K2=0.03, L=255.
/// Compute centered moments in Double before multiplying. All integer
/// totals are limited to at most 64 samples per tile.
fn similarity(
  n : Int32,
  x : Int32,
  y : Int32,
  xx : Int32,
  yy : Int32,
  xy : Int32,
) -> Double {
  let count = n.to_double()
  let a = x.to_double()
  let b = y.to_double()
  let aa = a * a
  let bb = b * b
  let ab = a * b
  let var_a = count * xx.to_double() - aa
  let var_b = count * yy.to_double() - bb
  let cov = count * xy.to_double() - ab
  let c1 = 6.5025 * count * count
  let c2 = 58.5225 * count * count
  let luminance = (2.0 * ab + c1) / (aa + bb + c1)
  let structure = (2.0 * cov + c2) / (var_a + var_b + c2)
  (luminance * structure).clamp(min=-1.0, max=1.0)
}

///|
fn check_pair(a : Plane, b : Plane, threshold : Int32) -> Unit raise AuditError {
  if a.width != b.width || a.height != b.height {
    raise Incompatible("pixel comparisons require identical visible dimensions")
  }
  check_threshold(threshold)
}

///|
fn check_threshold(threshold : Int32) -> Unit raise AuditError {
  if threshold < 1 || threshold > 255 {
    raise InvalidSetting("pixel threshold must be in 1..255")
  }
}

///|
/// Compare two visible planes. Similarity uses 8x8 tiles weighted by
/// actual area, including the right and bottom edges. The optional
/// visitor can collect a heatmap without allocating it for every call.
pub fn measure(
  reference : Plane,
  candidate : Plane,
  threshold~ : Int32 = 1,
  visit? : (Block) -> Unit,
) -> Measurement raise AuditError {
  check_pair(reference, candidate, threshold)
  let width = reference.width
  let height = reference.height
  let mut worst : Block? = None
  let mut absolute = 0L
  let mut signed_sum = 0L
  let mut squared = 0L
  let mut above = 0L
  let mut peak = 0
  let mut peak_x = 0
  let mut peak_y = 0
  let mut weighted = 0.0
  for top = 0; top < height; top = top + 8 {
    let h = (height - top).min(8)
    for left = 0; left < width; left = left + 8 {
      let w = (width - left).min(8)
      let mut sum_a = 0
      let mut sum_b = 0
      let mut aa = 0
      let mut bb = 0
      let mut ab = 0
      let mut distance = 0
      let mut changed = 0
      let mut maximum = 0
      for y = top; y < top + h; y = y + 1 {
        let row_a = reference.row(y)
        let row_b = candidate.row(y)
        for x = left; x < left + w; x = x + 1 {
          let a = row_a[x].to_int()
          let b = row_b[x].to_int()
          sum_a += a
          sum_b += b
          aa += a * a
          bb += b * b
          ab += a * b
          let delta = (a - b).abs()
          distance += delta
          if delta >= threshold {
            changed += 1
          }
          maximum = maximum.max(delta)
          if delta > peak ||
            (delta == peak && (y < peak_y || (y == peak_y && x < peak_x))) {
            peak = delta
            peak_x = x
            peak_y = y
          }
        }
      }
      let n = w * h
      let ssim = similarity(n, sum_a, sum_b, aa, bb, ab)
      let sse = aa + bb - 2 * ab
      let block : Block = {
        x: left,
        y: top,
        width: w,
        height: h,
        ssim,
        peak: maximum,
        squared: sse,
      }
      if visit is Some(f) {
        f(block)
      }
      match worst {
        Some(prev) if prev.ssim <= ssim => ()
        _ => worst = Some(block)
      }
      absolute += distance.to_int64()
      signed_sum += (sum_b - sum_a).to_int64()
      squared += sse.to_int64()
      above += changed.to_int64()
      weighted += ssim * n.to_double()
    }
  }
  let samples = width * height
  let score = make_score(
    samples.to_int64(),
    absolute,
    squared,
    signed_sum,
    above,
    peak,
    weighted / samples.to_double(),
  )
  { width, height, threshold, peak_x, peak_y, worst: worst.unwrap(), score, }
}

///|
/// Absolute pixel error image. Optional thresholding produces a binary
/// mask at 0 and 255, independent of any thumbnail-level thresholds.
pub fn error_map(
  a : Plane,
  b : Plane,
  binary_at? : Int32,
) -> Plane raise AuditError {
  check_pair(a, b, binary_at.unwrap_or(1))
  let out = FixedArray::make(a.width * a.height, b'\x00')
  for y = 0; y < a.height; y = y + 1 {
    let ra = a.row(y)
    let rb = b.row(y)
    for x = 0; x < a.width; x = x + 1 {
      let delta = (ra[x].to_int() - rb[x].to_int()).abs()
      out[y * a.width + x] = match binary_at {
        Some(t) => if delta >= t { 255 } else { 0 }
        None => delta.to_byte()
      }
    }
  }
  Plane::new(Bytes::from_array(out[:])[:], a.width, a.height)
}
