///|
/// Histogram and spatial activity of one visible plane. Gradients are
/// absolute first differences, averaged over actual adjacent pairs.
pub struct Statistics {
  samples : Int32
  minimum : Int32
  maximum : Int32
  mean : Double
  deviation : Double
  horizontal : Double
  vertical : Double
  histogram : ReadOnlyArray[Int32]
}

///|
fn average(sum : Int64, n : Int32) -> Double {
  if n == 0 {
    0.0
  } else {
    sum.to_double() / n.to_double()
  }
}

///|
/// Measure a frame or an ROI without reading hidden padding. Degenerate
/// axes have zero spatial activity.
pub fn Plane::statistics(self : Plane) -> Statistics {
  let histogram = Array::make(256, 0)
  let mut dx = 0L
  let mut dy = 0L
  for y = 0; y < self.height; y = y + 1 {
    let base = y * self.stride
    for x = 0; x < self.width; x = x + 1 {
      let pos = base + x
      let current = self.data[pos].to_int()
      histogram[current] += 1
      if x != 0 {
        dx += (current - self.data[pos - 1].to_int()).abs().to_int64()
      }
      if y != 0 {
        dy += (current - self.data[pos - self.stride].to_int()).abs().to_int64()
      }
    }
  }
  let mut minimum = 255
  let mut maximum = 0
  let mut sum = 0L
  let mut squares = 0L
  for value, count in histogram {
    if count > 0 {
      minimum = minimum.min(value)
      maximum = value
      let contribution = value.to_int64() * count.to_int64()
      sum += contribution
      squares += contribution * value.to_int64()
    }
  }
  let samples = self.width * self.height
  let mean = average(sum, samples)
  let variance = (average(squares, samples) - mean * mean).max(0.0)
  {
    samples,
    minimum,
    maximum,
    mean,
    deviation: variance.sqrt(),
    horizontal: average(dx, samples - self.height),
    vertical: average(dy, samples - self.width),
    histogram: ReadOnlyArray::from_array(histogram[:]),
  }
}

///|
/// Lower inverse empirical CDF. Zero returns the minimum observed level.
pub fn Statistics::percentile(
  self : Statistics,
  percent : Int32,
) -> Int32 raise AuditError {
  if percent < 0 || percent > 100 {
    raise InvalidSetting("percentile must be between 0 and 100")
  }
  let rank = ((self.samples.to_int64() * percent.to_int64() + 99L) / 100L)
    .to_int()
    .max(1)
  let mut total = 0
  for level, count in self.histogram {
    total += count
    if total >= rank {
      return level
    }
  }
  self.maximum
}

///|
/// Count pixels in an inclusive range of code values, e.g. legal Y.
pub fn Statistics::count(
  self : Statistics,
  low : Int32,
  high : Int32,
) -> Int32 raise AuditError {
  if low < 0 || high > 255 || low > high {
    raise InvalidSetting("expected 0 <= low <= high <= 255")
  }
  let mut total = 0
  for i = low; i <= high; i = i + 1 {
    total += self.histogram[i]
  }
  total
}

///|
/// Half-open bounds of visible content after removing dark border
/// scanlines. Coordinates refer to the plane, including any crop.
pub struct ActiveArea {
  left : Int32
  top : Int32
  right : Int32
  bottom : Int32
}

///|
/// Infer border widths using the fraction of pixels above black on
/// each row and column. This may also trim naturally dark scenes.
/// Return None when there is no qualifying row or column.
pub fn Plane::active_area(
  self : Plane,
  black~ : Int32 = 24,
  min_percent~ : Int32 = 5,
) -> ActiveArea? raise AuditError {
  if black < 0 || black > 255 || min_percent < 1 || min_percent > 100 {
    raise InvalidSetting("invalid black threshold or active percentage")
  }
  let columns = FixedArray::make(self.width, 0)
  let mut top = self.height
  let mut bottom = 0
  for y = 0; y < self.height; y = y + 1 {
    let mut active = 0
    for x = 0; x < self.width; x = x + 1 {
      if self.data[y * self.stride + x].to_int() > black {
        active += 1
        columns[x] += 1
      }
    }
    if active * 100 >= self.width * min_percent {
      top = top.min(y)
      bottom = y + 1
    }
  }
  let mut left = self.width
  let mut right = 0
  for x = 0; x < self.width; x = x + 1 {
    if columns[x] * 100 >= self.height * min_percent {
      left = left.min(x)
      right = x + 1
    }
  }
  if top >= bottom || left >= right {
    None
  } else {
    Some({ left, top, right, bottom, })
  }
}
