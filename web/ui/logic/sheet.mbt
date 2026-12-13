///|
/// On a phone the controls are a sheet over the 3D view, resting at one
/// of three heights: a peek at the models and the title, half the
/// screen, or nearly all of it.
#derive(Eq, Debug)
pub(all) enum Sheet {
  Peek
  Half
  Full
}

///|
/// The sheet's heights, shortest first.
pub let sheets : Array[Sheet] = [Peek, Half, Full]

///|
/// The name the page's stylesheet knows the height by (`data-sheet`).
pub fn Sheet::name(self : Sheet) -> String {
  match self {
    Peek => "peek"
    Half => "half"
    Full => "full"
  }
}

///|
/// The next height up for a tap on the handle; from the top, back down
/// to the peek.
pub fn Sheet::next(self : Sheet) -> Sheet {
  match self {
    Peek => Half
    Half => Full
    Full => Peek
  }
}

///|
/// How much of a `height`-pixel screen the sheet covers at each height,
/// in the order of `sheets`. web/style.css sets the same: 132px, 50dvh
/// and 100dvh - 56px.
pub fn sheet_stops(height : Double) -> Array[Double] {
  [132.0, height * 0.5, height - 56.0]
}

///|
/// Where a dragged sheet comes to rest: the height nearest to where it
/// would coast to, let go `visible` pixels high and moving `velocity`
/// pixels per millisecond (up is positive), so a flick carries it on.
pub fn settle_sheet(
  visible : Double,
  velocity : Double,
  stops : Array[Double],
) -> Sheet {
  let coast = visible + velocity * 200.0
  let mut best = 0
  for i, stop in stops {
    if (stop - coast).abs() < (stops[best] - coast).abs() {
      best = i
    }
  }
  sheets[best]
}
