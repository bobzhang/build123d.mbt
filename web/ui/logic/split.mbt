///|
/// On a wide screen the panel of controls is beside the view, and its
/// edge can be dragged: it is `panel_default` pixels wide to start with,
/// and between `panel_min` and `panel_max`. (web/style.css also keeps
/// 360 pixels for the view.)
pub let panel_default : Double = 360.0

///|
pub let panel_min : Double = 280.0

///|
pub let panel_max : Double = 640.0

///|
/// The width the panel takes when asked for `x` pixels: whole pixels,
/// within its bounds, and the default for something that isn't a number
/// (a setting that was never saved).
pub fn panel_width(x : Double) -> Double {
  if x.is_nan() {
    return panel_default
  }
  x.clamp(min=panel_min, max=panel_max).round()
}
