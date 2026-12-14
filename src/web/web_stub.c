// Bridge between the web page and the MoonBit model (src/web/main.mbt).
//
// At start-up MoonBit registers two functions (`web_register`); the page
// calls the exported `web_rebuild` / `web_export`, which forward to them.
// Results go back to the page through Module.onMesh / onError / onExport.
// Outside Emscripten the bridge is inert, so the package still builds
// natively.

#include <moonbit.h>
#include <stdint.h>

#ifdef __EMSCRIPTEN__
#include <emscripten.h>
#else
#define EMSCRIPTEN_KEEPALIVE
#define EM_ASM(...) ((void)0)
#endif

typedef void (*rebuild_fn)(int32_t, int32_t, double, double, double, double, double, double,
                           double, double);
typedef void (*export_fn)(int32_t, int32_t);

static rebuild_fn g_rebuild;
static export_fn g_export;

MOONBIT_FFI_EXPORT void web_register(rebuild_fn rebuild, export_fn exporter) {
  g_rebuild = rebuild;
  g_export = exporter;
}

// Model `index` with up to 8 parameters (unused ones are ignored); a draft
// (non-zero) is meshed coarsely and leaves out the slow measures.
EMSCRIPTEN_KEEPALIVE void web_rebuild(int32_t index, int32_t draft, double a, double b, double c,
                                      double d, double e, double f, double g, double h) {
  if (g_rebuild) g_rebuild(index, draft, a, b, c, d, e, f, g, h);
}

// Export the last part as `kind`; `rgb` (0xRRGGBB) paints a glTF export, or
// the model's own colour when negative.
EMSCRIPTEN_KEEPALIVE void web_export(int32_t kind, int32_t rgb) {
  if (g_export) g_export(kind, rgb);
}

// The arrays are borrowed from MoonBit; the page copies them.
MOONBIT_FFI_EXPORT void web_emit_mesh(double *vertices, double *triangles,
                                      double *lines, double *stats, double *groups) {
  EM_ASM(
      {
        const f64 = (p, n) => HEAPF64.slice(p >> 3, (p >> 3) + n);
        Module.onMesh(f64($0, $1), f64($2, $3), f64($4, $5), f64($6, $7), f64($8, $9));
      },
      vertices, Moonbit_array_length(vertices), triangles, Moonbit_array_length(triangles),
      lines, Moonbit_array_length(lines), stats, Moonbit_array_length(stats), groups,
      Moonbit_array_length(groups));
  (void)vertices; (void)triangles; (void)lines; (void)stats; (void)groups;
}

MOONBIT_FFI_EXPORT void web_emit_error(moonbit_bytes_t msg) {
  EM_ASM({ Module.onError(UTF8ToString($0, $1)); }, msg, Moonbit_array_length(msg));
  (void)msg;
}

MOONBIT_FFI_EXPORT void web_emit_export(moonbit_bytes_t path) {
  EM_ASM({ Module.onExport(UTF8ToString($0, $1)); }, path, Moonbit_array_length(path));
  (void)path;
}
