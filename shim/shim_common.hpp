// Helpers shared by the C++ translation units of libocc_shim.
#pragma once

#include <atomic>
#include <exception>
#include <string>

#include <Standard_Failure.hxx>
#include <TopoDS_Shape.hxx>

namespace shim {

// The last error message of this thread ("" after a successful call).
extern thread_local std::string g_error;
// Number of TopoDS_Shape handles currently owned by MoonBit.
extern std::atomic<long> g_live;

inline const TopoDS_Shape &S(const void *s) { return *static_cast<const TopoDS_Shape *>(s); }

inline TopoDS_Shape &M(const void *s) {
  return *static_cast<TopoDS_Shape *>(const_cast<void *>(s));
}

// A new heap handle for MoonBit, or nullptr (with an error) for a null shape.
inline void *wrap(const TopoDS_Shape &s) {
  if (s.IsNull()) {
    g_error = "operation produced a null shape";
    return nullptr;
  }
  ++g_live;
  return new TopoDS_Shape(s);
}

inline void set_error(const char *where, const char *what) {
  g_error = std::string(where) + ": " + (what && *what ? what : "unknown");
}

// Run f, turning every C++ exception into an error message and a fallback.
template <class F, class R>
R guard(const char *where, R fallback, F f) {
  g_error.clear();
  try {
    return f();
  } catch (const Standard_Failure &e) {
    set_error(where, e.GetMessageString());
  } catch (const std::exception &e) {
    set_error(where, e.what());
  } catch (...) {
    set_error(where, "unknown C++ exception");
  }
  return fallback;
}

}  // namespace shim
