// build123d's Text sketch object (objects_sketch.py). In the WebAssembly
// build there are no system fonts: use font="singleline" (build123d's
// bundled single-line font, compiled in) or a font file (`font_path`); the
// default "Arial" fails there with an error saying so.

///|
/// Text of `font_size` in the XY plane (build123d `Text`).
///
/// `font` names an installed font in `font_style` (or "singleline",
/// build123d's bundled single-line font); `font_path` is a font file to use
/// instead. After construction `font` and `font_path` hold the font that was
/// actually used. `text_align` places the text against its origin
/// (horizontal LEFT, CENTER or RIGHT; vertical BOTTOM, CENTER, TOP or
/// TOPFIRSTLINE) and `align` then aligns its bounding box. With `path` (an
/// Edge or Wire) the glyphs follow it from `position_on_path` (0 to 1).
/// Single-line fonts are outlined `single_line_width` wide (default 4% of
/// `font_size`). `rotation` turns the result about z.
pub fn Text::Text(
  txt : String,
  font_size : Double,
  font? : String = "Arial",
  font_path? : String,
  font_style? : @enums.FontStyle = Regular,
  text_align? : (@enums.TextAlign, @enums.TextAlign) = (Center, Center),
  align? : (@enums.Align, @enums.Align),
  path? : &@topology.AnyShape,
  position_on_path? : Double = 0.0,
  single_line_width? : Double,
  rotation? : Double = 0.0,
) -> Text raise {
  let single_line_width = match single_line_width {
    // single-line fonts need a width to become faces: 4% of font_size
    None => 0.04 * font_size
    Some(w) if w <= 0.0 =>
      raise @geometry.ValueError(
        "single_line_width (\{@geometry.py_repr(w)}) must be greater than 0",
      )
    Some(w) => w
  }
  let text_string = @topology.Compound::make_text(
    txt,
    font_size,
    font~,
    font_path?,
    font_style~,
    text_align~,
    align?,
    position_on_path~,
    text_path?=path,
    single_line_width~,
  )
  let (resolved_font, resolved_path, _) = @topology.Compound::resolve_font(
    font~,
    font_path?,
    font_style~,
  )
  {
    base: sketch_object(text_string, rotation, None),
    txt,
    font_size,
    font: resolved_font,
    font_path: resolved_path,
    font_style,
    text_align,
    position_on_path,
    single_line_width,
    rotation,
  }
}
