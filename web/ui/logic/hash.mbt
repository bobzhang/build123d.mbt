///|
/// The link to a model and its parameters: #gear/24,2,12,20,6,1.
pub fn format_hash(model : Int32, values : Array[Double]) -> String {
  let id = @spec.models[model].id
  "#" + id + "/" + values.map(fmt_value).join(",")
}

///|
/// What a link asks for: a model and its parameters, snapped to their
/// ranges. A link to a model with none, the wrong number of them or
/// something other than numbers among them gets the model's defaults, and
/// one to an unknown model the first model's.
pub fn parse_hash(hash : StringView) -> (Int32, Array[Double]) {
  let h = if hash.has_prefix("#") { hash.exact_view(start=1) } else { hash }
  let (id, list) = match h.find("/") {
    Some(i) => (h.exact_view(end=i), Some(h.exact_view(start=i + 1)))
    None => (h, None)
  }
  guard @spec.find(id) is Some((index, model)) else {
    return (0, @spec.models[0].defaults())
  }
  let given : Array[Double] = []
  if list is Some(list) {
    for item in list.split(",") {
      guard parse_number(item) is Some(x) else {
        return (index, model.defaults())
      }
      given.push(x)
    }
  }
  match model.accept(given) {
    Some(values) => (index, values)
    None => (index, model.defaults())
  }
}
