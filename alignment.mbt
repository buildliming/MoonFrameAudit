///|
/// One monotone step. Indices start at zero. Missing consumes only a
/// reference frame. Extra consumes only a candidate frame.
pub(all) enum Step {
  Pair(Int32, Int32)
  Missing(Int32)
  Extra(Int32)
}

///|
/// Cost and diagnostics of the minimum-cost path inside the requested band.
/// Ties count alternative predecessor moves on the selected traceback.
pub struct Alignment {
  steps : Array[Step]
  cost : Int32
  ties : Int32
  touched_band : Bool
}

///|
const INF : Int32 = 1000000000

///|
const DIAGONAL : Int32 = 1

///|
const DELETE : Int32 = 2

///|
const INSERT : Int32 = 4

///|
const PRIMARY_TIE : Int32 = 8

///|
/// Scaled mean absolute block error plus a contribution from the worst cell.
/// A single substitution costs less than deleting and inserting at that
/// position. This keeps isolated visual changes paired for inspection.
fn pair_cost(a : Bytes, b : Bytes, gap : Int32) -> (Int32, Int32) {
  let mut total = 0
  let mut peak = 0
  for k = 0; k < CELLS; k = k + 1 {
    let delta = (a[k].to_int() - b[k].to_int()).abs()
    total += delta
    if delta > peak {
      peak = delta
    }
  }
  let scaled_mean = (4 * total + CELLS / 2) / CELLS
  ((scaled_mean + peak / 4).min(2 * gap - 1), if total == 0 { 1 } else { 0 })
}

///|
/// Each row represents diagonals j-i in [-window, window]. The previous row
/// at offset k is (i-1,j-1), k+1 is (i-1,j), and k-1 on the current row is
/// (i,j-1). Off-band cells can never be predecessors.
priv struct Lattice {
  window : Int32
  width : Int32
  moves : FixedArray[Byte]
  mut prev : FixedArray[Int32]
  mut curr : FixedArray[Int32]
  // The secondary score counts complete grid matches, at most 100000.
  mut prev_exact : FixedArray[Int32]
  mut curr_exact : FixedArray[Int32]
}

///|
fn Lattice::new(n : Int32, window : Int32) -> Lattice raise AuditError {
  let width = 2 * window + 1
  if n + 1 > 8000000 / width {
    raise LimitExceeded(
      "traceback exceeds 8000000 slots, reduce window or clip length",
    )
  }
  {
    window,
    width,
    moves: FixedArray::make((n + 1) * width, 0),
    prev: FixedArray::make(width, INF),
    curr: FixedArray::make(width, INF),
    prev_exact: FixedArray::make(width, 0),
    curr_exact: FixedArray::make(width, 0),
  }
}

///|
fn Lattice::row(
  self : Lattice,
  a : ArrayView[Bytes],
  b : ArrayView[Bytes],
  i : Int32,
  gap : Int32,
  exact_grid : Bool,
) -> Unit {
  let start = (i - self.window).max(0)
  let end = (i + self.window).min(b.length())
  for j = start; j <= end; j = j + 1 {
    let k = j - i + self.window
    if i == 0 && j == 0 {
      self.curr[k] = 0
      continue
    }
    let (pair, delta) = if i > 0 && j > 0 {
      let (cost, delta) = if exact_grid {
        if a[i - 1] == b[j - 1] {
          (0, 0)
        } else {
          (gap, 0)
        }
      } else {
        pair_cost(a[i - 1], b[j - 1], gap)
      }
      (self.prev[k] + cost, delta)
    } else {
      (INF, 0)
    }
    let drop = if i > 0 && k + 1 < self.width {
      self.prev[k + 1] + gap
    } else {
      INF
    }
    let extra = if j > 0 && k > 0 { self.curr[k - 1] + gap } else { INF }
    let best = pair.min(drop).min(extra)
    self.curr[k] = best
    // Prefer exact matches only among paths with the same primary cost.
    // Leave exact-grid edit distance independent of the size of a change.
    let mut direction = 0
    let mut choices = 0
    let mut exact = -1
    if pair == best {
      choices += 1
      direction = DIAGONAL
      exact = self.prev_exact[k] + delta
    }
    if drop == best {
      choices += 1
      if self.prev_exact[k + 1] >= exact {
        direction = DELETE
        exact = self.prev_exact[k + 1]
      }
    }
    if extra == best {
      choices += 1
      if self.curr_exact[k - 1] >= exact {
        direction = INSERT
        exact = self.curr_exact[k - 1]
      }
    }
    self.curr_exact[k] = exact
    let flags = if choices > 1 { direction | PRIMARY_TIE } else { direction }
    self.moves[i * self.width + k] = flags.to_byte()
  }
  let saved = self.prev
  self.prev = self.curr
  self.curr = saved
  let saved_exact = self.prev_exact
  self.prev_exact = self.curr_exact
  self.curr_exact = saved_exact
}

///|
/// On ties prefer leaving the latest extra or missing frame unmatched.
/// A run of identical frames therefore retains its earliest correspondence.
fn Lattice::traceback(
  self : Lattice,
  n : Int32,
  m : Int32,
) -> Alignment raise AuditError {
  let steps = []
  let mut i = n
  let mut j = m
  let mut ties = 0
  let mut touched_band = false
  while i > 0 || j > 0 {
    let offset = j - i
    if offset.abs() == self.window && self.window < n.max(m) {
      touched_band = true
    }
    let flags = self.moves[i * self.width + offset + self.window].to_int()
    if (flags & PRIMARY_TIE) != 0 {
      ties += 1
    }
    if (flags & INSERT) != 0 {
      j -= 1
      steps.push(Extra(j))
    } else if (flags & DELETE) != 0 {
      i -= 1
      steps.push(Missing(i))
    } else if (flags & DIAGONAL) != 0 {
      i -= 1
      j -= 1
      steps.push(Pair(i, j))
    } else {
      raise InvalidState("unreachable traceback position \{i},\{j}")
    }
  }
  steps.rev_in_place()
  { steps, cost: self.prev[m - n + self.window], ties, touched_band, }
}

///|
/// Globally align two non-empty clips of equal rational frame rate. The
/// maximum absolute difference between consumed frame counts is window.
/// A zero window requests direct frame-by-frame comparison. Gap cost is
/// measured in the same units as four times mean luma error plus peak / 4.
/// Among equal costs, maximize complete grid matches before applying
/// the stable edit ordering. Ties still describe the primary cost alone.
/// With exact_grid, each unequal grid costs one gap irrespective of
/// amplitude. This is banded edit distance for lossless material.
pub fn align(
  reference : Track,
  candidate : Track,
  window~ : Int32 = 12,
  gap~ : Int32 = 48,
  exact_grid~ : Bool = false,
) -> Alignment raise AuditError {
  let n = reference.length()
  let m = candidate.length()
  if n == 0 || m == 0 {
    raise Incompatible("both tracks must contain at least one frame")
  }
  if reference.format.rate != candidate.format.rate {
    raise Incompatible("frame rates differ, normalize the time bases first")
  }
  if window < 0 || window > 128 {
    raise InvalidSetting("window must be in 0..128")
  }
  if gap < 1 || gap > 256 {
    raise InvalidSetting("gap must be in 1..256")
  }
  if (n - m).abs() > window {
    raise Incompatible("length difference exceeds window \{window}")
  }
  let lattice = Lattice::new(n, window.min(n.max(m)))
  let a = reference.thumbnails()
  let b = candidate.thumbnails()
  for i = 0; i <= n; i = i + 1 {
    lattice.row(a, b, i, gap, exact_grid)
  }
  lattice.traceback(n, m)
}
