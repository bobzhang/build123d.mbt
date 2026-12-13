// build123d's persistence.py: shapes serialised to binary BREP in memory
// (BinTools::Write / Read on string streams, as BinTools.Write_s / Read_s)
// and locations to seven float32 values (translation, then the rotation
// quaternion).
//
// Byte results are packed eight to a double in the shim's buffer (read with
// tp_buffer); each function returns the number of bytes, -1 on failure.
#include "occt_util.hpp"
#include "topo_api.h"

#include <BinTools.hxx>
#include <TopoDS_Shape.hxx>
#include <gp_Quaternion.hxx>
#include <gp_Trsf.hxx>
#include <gp_Vec.hxx>

#include <cstring>
#include <sstream>
#include <string>

using namespace shim;

namespace {

int put_bytes(const std::string &bytes) {
  g_buffer.assign((bytes.size() + 7) / 8, 0.0);
  if (!bytes.empty()) std::memcpy(g_buffer.data(), bytes.data(), bytes.size());
  return (int)bytes.size();
}

}  // namespace

extern "C" {

int tp_brep_to_bytes(const void *s) {
  return guard("brep_to_bytes", -1, [&]() -> int {
    std::ostringstream out(std::ios::out | std::ios::binary);
    BinTools::Write(S(s), out);
    if (!out) {
      g_error = "serialize_shape: BinTools::Write failed";
      return -1;
    }
    return put_bytes(out.str());
  });
}

void *tp_brep_from_bytes(const char *data, int length) {
  return guard("brep_from_bytes", (void *)nullptr, [&]() -> void * {
    std::istringstream in(std::string(data, (size_t)(length > 0 ? length : 0)),
                          std::ios::in | std::ios::binary);
    TopoDS_Shape shape;
    try {
      BinTools::Read(shape, in);
    } catch (...) {
      shape.Nullify();
    }
    if (shape.IsNull()) {
      g_error = "deserialize_shape: the bytes are not a binary BREP shape";
      return nullptr;
    }
    return wrap(shape);
  });
}

int tp_location_to_bytes(double *trsf) {
  return guard("location_to_bytes", -1, [&]() -> int {
    gp_Trsf transform = trsf_from(trsf);
    gp_XYZ translation = transform.TranslationPart();
    gp_Quaternion rotation = transform.GetRotation();
    const float values[7] = {(float)translation.X(), (float)translation.Y(),
                             (float)translation.Z(), (float)rotation.X(),
                             (float)rotation.Y(),    (float)rotation.Z(),
                             (float)rotation.W()};
    return put_bytes(std::string(reinterpret_cast<const char *>(values), sizeof values));
  });
}

int tp_location_from_bytes(const char *data, int length) {
  return guard("location_from_bytes", -1, [&]() -> int {
    if (length < 28) {
      g_error = "deserialize_location: 28 bytes (7 float32) expected";
      return -1;
    }
    float v[7];
    std::memcpy(v, data, sizeof v);
    gp_Vec translation(v[0], v[1], v[2]);
    gp_Quaternion rotation(v[3], v[4], v[5], v[6]);
    gp_Trsf transform;
    transform.SetTransformation(rotation, translation);
    g_buffer.assign(13, 0.0);
    trsf_to(transform, g_buffer.data());
    return 13;
  });
}

}  // extern "C"
