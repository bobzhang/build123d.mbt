# build123d's persistence.py (shim/persistence_shim.cpp): shapes to and from binary BREP in memory.
# Bytes come back packed 8 to a double in the buffer read with tp_buffer; the functions return the byte count.
int tp_brep_to_bytes(shape s)                                # BinTools::Write to a stream (with triangulation)
shape tp_brep_from_bytes(string data, int length)            # BinTools::Read from a stream
int tp_location_to_bytes(doubles trsf)                       # 7 float32: TranslationPart xyz, GetRotation xyzw
int tp_location_from_bytes(string data, int length)          # buffer: the 13 trsf parts of SetTransformation(q, v)
