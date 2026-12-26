///|
/// A half-open rectangle. Pixel bounds refer to the input resolution, not
/// the size of an expanded thumbnail in the viewer.
pub struct Box {
  left : Int32
  top : Int32
  right : Int32
  bottom : Int32
}

///|
/// Four-connected cells over the threshold. The bounds include any holes.
/// Cell count is the area on the grid, independent of bounding box area.
pub struct Region {
  grid : Box
  reference : Box
  candidate : Box
  cells : Int32
  peak : Int32
}

///|
/// Difference between a pair of thumbnails. Mean is in hundredths of a
/// luma level. Peak and each entry of deltas use the original 0..255 scale.
pub struct Difference {
  mean_x100 : Int32
  peak : Int32
  changed_cells : Int32
  deltas : Bytes
  regions : ReadOnlyArray[Region]
}

///|
fn Box::pixels(self : Box, format : Format) -> Box {
  {
    left: self.left * format.width / COLS,
    top: self.top * format.height / ROWS,
    right: self.right * format.width / COLS,
    bottom: self.bottom * format.height / ROWS,
  }
}

///|
fn find_regions(
  deltas : Bytes,
  threshold : Int32,
  a : Format,
  b : Format,
) -> Array[Region] {
  let result = []
  let visited = FixedArray::make(CELLS, false)
  let stack = []
  fn visit(k : Int32) {
    if !visited[k] && deltas[k].to_int() >= threshold {
      stack.push(k)
      visited[k] = true
    }
  }
  for origin = 0; origin < CELLS; origin = origin + 1 {
    visit(origin)
    if stack.is_empty() {
      continue
    }
    let mut count = 0
    let mut left = COLS
    let mut top = ROWS
    let mut right = 0
    let mut bottom = 0
    let mut peak = 0
    while stack.pop() is Some(k) {
      let x = k % COLS
      let y = k / COLS
      count += 1
      left = left.min(x)
      top = top.min(y)
      right = right.max(x + 1)
      bottom = bottom.max(y + 1)
      peak = peak.max(deltas[k].to_int())
      if x > 0 {
        visit(k - 1)
      }
      if x + 1 < COLS {
        visit(k + 1)
      }
      if y > 0 {
        visit(k - COLS)
      }
      if y + 1 < ROWS {
        visit(k + COLS)
      }
    }
    let grid : Box = { left, top, right, bottom, }
    result.push({
      grid,
      reference: grid.pixels(a),
      candidate: grid.pixels(b),
      cells: count,
      peak,
    })
  }
  result
}

///|
fn validate_threshold(cell : Int32) -> Unit raise AuditError {
  if cell < 1 || cell > 255 {
    raise InvalidSetting("cell threshold must be in 1..255")
  }
}

///|
/// Compare any two indexed frames without requiring equal sizes or rates.
/// This operation is purely spatial. Use align or audit for temporal matching.
pub fn compare_frames(
  reference : Track,
  ref_index : Int32,
  candidate : Track,
  cand_index : Int32,
  cell~ : Int32 = 24,
) -> Difference raise AuditError {
  validate_threshold(cell)
  guard reference.thumbnail(ref_index) is Some(a) else {
    raise InvalidSetting("reference frame \{ref_index} is out of range")
  }
  guard candidate.thumbnail(cand_index) is Some(b) else {
    raise InvalidSetting("candidate frame \{cand_index} is out of range")
  }
  let mut total = 0
  let mut peak = 0
  let mut changed_cells = 0
  let deltas = Bytes::makei(CELLS, fn(i) {
    let d = (a[i].to_int() - b[i].to_int()).abs()
    total += d
    peak = peak.max(d)
    if d >= cell {
      changed_cells += 1
    }
    d.to_byte()
  })
  let regions = if changed_cells == 0 {
    []
  } else {
    find_regions(deltas, cell, reference.format, candidate.format)
  }
  {
    mean_x100: (total * 100 + CELLS / 2) / CELLS,
    peak,
    changed_cells,
    deltas,
    regions: ReadOnlyArray::from_array(regions[:]),
  }
}
