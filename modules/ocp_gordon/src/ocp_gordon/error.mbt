// ocp_gordon/internal/error.py and the exception classes of
// interpolate_curve_network.py.
//
// Python raises several exception types; they are the variants of one
// MoonBit error type. `Error(message, code)` is ocp_gordon's own `error`
// class with its ErrorCode; `ValueError`, `RuntimeError` and `TypeError`
// are the Python built-ins; `InvalidInput`, `Intersection` and
// `Compatibility` are InvalidInputError, IntersectionError and
// CompatibilityError; `Occt` stands for the exceptions OpenCascade raises
// (Standard_ConstructionError and friends) where the Python calls OCCT.

///|
/// ocp_gordon's ErrorCode.
#derive(Eq, Debug)
pub(all) enum ErrorCode {
  GenericError
  MathError
  NullPointer
  IndexError
  InvalidArgument
}

///|
/// The errors of the Gordon-surface pipeline.
#derive(Eq, Debug)
pub(all) suberror GordonError {
  Error(String, ErrorCode)
  ValueError(String)
  RuntimeError(String)
  TypeError(String)
  InvalidInput(String)
  Intersection(String)
  Compatibility(String)
  Occt(String)
}

///|
pub impl Show for GordonError with fn output(self, logger) {
  let (kind, msg) = match self {
    Error(msg, _) => ("error", msg)
    ValueError(msg) => ("ValueError", msg)
    RuntimeError(msg) => ("RuntimeError", msg)
    TypeError(msg) => ("TypeError", msg)
    InvalidInput(msg) => ("InvalidInputError", msg)
    Intersection(msg) => ("IntersectionError", msg)
    Compatibility(msg) => ("CompatibilityError", msg)
    Occt(msg) => ("OCCT", msg)
  }
  logger.write_string(kind + ": " + msg)
}

///|
/// The error's message (Python's `str(e)`).
pub fn GordonError::message(self : GordonError) -> String {
  match self {
    Error(msg, _) => msg
    ValueError(msg)
    | RuntimeError(msg)
    | TypeError(msg)
    | InvalidInput(msg)
    | Intersection(msg)
    | Compatibility(msg)
    | Occt(msg) => msg
  }
}

///|
/// The ErrorCode of an `error` (Python's `get_code()`); other errors have
/// none.
pub fn GordonError::get_code(self : GordonError) -> ErrorCode? {
  match self {
    Error(_, code) => Some(code)
    _ => None
  }
}

///|
/// ocp_gordon's `error(message, code)`.
fn error(msg : String, code~ : ErrorCode = GenericError) -> GordonError {
  Error(msg, code)
}
