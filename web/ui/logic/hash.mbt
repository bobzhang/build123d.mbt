///|
/// The link to a model and its parameters: #gear/24,2,12,20,6,1.
pub fn format_hash(model : Int, values : Array[Double]) -> String {
  let id = @spec.models[model].id
  "#" + id + "/" + values.map(fmt_value).join(",")
}

///|
/// What a link asks for: the model (the first when the id is unknown) and
/// its parameters, snapped to their ranges, or the defaults when the link
/// has none or the wrong number of them.
pub fn parse_hash(hash : StringView) -> (Int, Array[Double]) {
  let h = if hash.has_prefix("#") { hash.exact_view(start=1) } else { hash }
  let (id, list) = match h.find("/") {
    Some(i) => (h.exact_view(end=i), Some(h.exact_view(start=i + 1)))
    None => (h, None)
  }
  let (index, model) = match @spec.find(id) {
    Some(found) => found
    None => (0, @spec.models[0])
  }
  let given : Array[Double] = []
  if list is Some(list) {
    for item in list.split(",") {
      if parse_number(item) is Some(x) {
        given.push(x)
      }
    }
  }
  match model.accept(given) {
    Some(values) => (index, values)
    None => (index, model.defaults())
  }
}
