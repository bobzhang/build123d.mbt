// build123d's text.py (FontManager) and the glyph outlines of
// Compound.make_text: OpenCascade's font manager and BRep text builder.
//
// Fonts need FreeType and the visualisation toolkit (TKService), which the
// WebAssembly build does not have: there every function fails with
// "Text isn't available in the web build".
//
// Strings come back through the shim's double buffer (read with tp_buffer),
// each as its byte count followed by its bytes. A system font is written as
// its single-stroke flag, its name and its four paths (regular, bold,
// italic, bold-italic; "" for an aspect it lacks).
#include "occt_util.hpp"
#include "topo_api.h"

#include <string>
#include <vector>

#ifndef __EMSCRIPTEN__
#include <Font_FontMgr.hxx>
#include <Font_SystemFont.hxx>
#include <Graphic3d_HorizontalTextAlignment.hxx>
#include <Graphic3d_VerticalTextAlignment.hxx>
#include <NCollection_Sequence.hxx>
#include <NCollection_String.hxx>
#include <StdPrs_BRepFont.hxx>
#include <StdPrs_BRepTextBuilder.hxx>
#include <TColStd_SequenceOfHAsciiString.hxx>
#include <TCollection_AsciiString.hxx>
#include <TCollection_HAsciiString.hxx>
#include <algorithm>
#include <filesystem>
#endif

using namespace shim;

namespace {

[[maybe_unused]] const char *k_web = "Text isn't available in the web build";

#ifndef __EMSCRIPTEN__

const Font_FontAspect k_aspects[4] = {Font_FA_Regular, Font_FA_Bold, Font_FA_Italic,
                                      Font_FA_BoldItalic};

// build123d's FONT_ASPECT: FontStyle REGULAR, BOLD, ITALIC, BOLDITALIC.
Font_FontAspect aspect_of(int style) { return k_aspects[style >= 0 && style < 4 ? style : 0]; }

// The fonts bundled with build123d, next to this file (shim/fonts).
std::string bundled_dir() {
  std::string here = __FILE__;
  size_t slash = here.find_last_of('/');
  return (slash == std::string::npos ? std::string(".") : here.substr(0, slash)) + "/fonts";
}

void push_string(const std::string &s) {
  g_buffer.push_back((double)s.size());
  for (unsigned char c : s) g_buffer.push_back((double)c);
}

void push_font(const Handle(Font_SystemFont) & font) {
  g_buffer.push_back(font->IsSingleStrokeFont() ? 1.0 : 0.0);
  push_string(font->FontName().ToCString());
  for (Font_FontAspect a : k_aspects) push_string(font->FontPath(a).ToCString());
}

// build123d FontManager.register_font: every face of the file, named by
// OpenCascade (FreeType family and style).
std::vector<std::string> register_file(const Handle(Font_FontMgr) & mgr, const std::string &path,
                                       bool override_, bool single_stroke) {
  NCollection_Sequence<Handle(Font_SystemFont)> faces;
  std::vector<std::string> names;
  if (!mgr->CheckFont(faces, TCollection_AsciiString(path.c_str()))) return names;
  for (NCollection_Sequence<Handle(Font_SystemFont)>::Iterator it(faces); it.More(); it.Next()) {
    const Handle(Font_SystemFont) &face = it.Value();
    names.push_back(face->FontName().ToCString());
    face->SetSingleStrokeFont(single_stroke);
    mgr->RegisterFont(face, override_);
  }
  return names;
}

bool has_alias(const Handle(Font_FontMgr) & mgr, const char *alias) {
  TColStd_SequenceOfHAsciiString aliases;
  mgr->GetAllAliases(aliases);
  for (TColStd_SequenceOfHAsciiString::Iterator it(aliases); it.More(); it.Next())
    if (it.Value()->String().IsEqual(alias)) return true;
  return false;
}

// build123d FontManager.__init__: the bundled single-line font, aliased
// "singleline", is added to OpenCascade's (process-wide) font manager once.
Handle(Font_FontMgr) manager() {
  Handle(Font_FontMgr) mgr = Font_FontMgr::GetInstance();
  if (!has_alias(mgr, "singleline")) {
    register_file(mgr, bundled_dir() + "/ReliefSingleLineClean-Regular.otf", false, true);
    mgr->AddFontAlias("singleline", "Relief SingleLine Clean");
  }
  return mgr;
}

Handle(Font_SystemFont) find_font(const Handle(Font_FontMgr) & mgr, const char *name, int style) {
  Font_FontAspect aspect = aspect_of(style);
  return mgr->FindFont(TCollection_AsciiString(name), Font_StrictLevel_Any, aspect, false);
}

#endif

}  // namespace

extern "C" {

int tp_font_find(const char *name, int style) {
  return guard("font_find", -1, [&]() -> int {
#ifdef __EMSCRIPTEN__
    g_error = k_web;
    return -1;
#else
    Handle(Font_SystemFont) font = find_font(manager(), name, style);
    g_buffer.clear();
    if (font.IsNull()) return 0;
    push_font(font);
    return (int)g_buffer.size();
#endif
  });
}

int tp_font_check(const char *path) {
  return guard("font_check", -1, [&]() -> int {
#ifdef __EMSCRIPTEN__
    g_error = k_web;
    return -1;
#else
    Handle(Font_SystemFont) font = manager()->CheckFont(path);
    g_buffer.clear();
    if (font.IsNull()) return 0;
    push_font(font);
    return (int)g_buffer.size();
#endif
  });
}

int tp_font_register(const char *path, int override_, int single_stroke) {
  return guard("font_register", -1, [&]() -> int {
#ifdef __EMSCRIPTEN__
    g_error = k_web;
    return -1;
#else
    if (!std::filesystem::exists(path)) {
      g_error = std::string("No such file or directory: '") + path + "'";
      return -1;
    }
    std::vector<std::string> names = register_file(manager(), path, override_, single_stroke);
    g_buffer.clear();
    g_buffer.push_back((double)names.size());
    for (const std::string &n : names) push_string(n);
    return (int)g_buffer.size();
#endif
  });
}

int tp_font_register_folder(const char *path, int override_, int single_stroke) {
  return guard("font_register_folder", -1, [&]() -> int {
#ifdef __EMSCRIPTEN__
    g_error = k_web;
    return -1;
#else
    Handle(Font_FontMgr) mgr = manager();
    std::vector<std::string> names;
    std::error_code ec;
    for (const char *ext : {"ttf", "otf", "ttc"}) {
      std::vector<std::string> files;
      for (const auto &entry : std::filesystem::directory_iterator(path, ec)) {
        std::string file = entry.path().string();
        if (entry.is_regular_file() && file.size() >= 3 &&
            file.compare(file.size() - 3, 3, ext) == 0)
          files.push_back(file);
      }
      std::sort(files.begin(), files.end());
      for (const std::string &file : files)
        for (const std::string &n : register_file(mgr, file, override_, single_stroke))
          if (std::find(names.begin(), names.end(), n) == names.end()) names.push_back(n);
    }
    g_buffer.clear();
    g_buffer.push_back((double)names.size());
    for (const std::string &n : names) push_string(n);
    return (int)g_buffer.size();
#endif
  });
}

int tp_font_list() {
  return guard("font_list", -1, [&]() -> int {
#ifdef __EMSCRIPTEN__
    g_error = k_web;
    return -1;
#else
    Font_NListOfSystemFont fonts = manager()->GetAvailableFonts();
    g_buffer.clear();
    g_buffer.push_back((double)fonts.Size());
    for (Font_NListOfSystemFont::Iterator it(fonts); it.More(); it.Next()) push_font(it.Value());
    return (int)g_buffer.size();
#endif
  });
}

void *tp_make_text(const char *txt, double size, const char *font, int style, int halign,
                   int valign) {
  return guard("make_text", (void *)nullptr, [&]() -> void * {
#ifdef __EMSCRIPTEN__
    g_error = k_web;
    return nullptr;
#else
    Handle(Font_SystemFont) system_font = find_font(manager(), font, style);
    if (system_font.IsNull()) {
      g_error = std::string("make_text: font not found: ") + font;
      return nullptr;
    }
    StdPrs_BRepTextBuilder builder;
    StdPrs_BRepFont brep_font(NCollection_String(system_font->FontName().ToCString()),
                              aspect_of(style), size);
    if (system_font->IsSingleStrokeFont()) brep_font.SetCompositeCurveMode(false);
    TopoDS_Shape text =
        builder.Perform(brep_font, NCollection_String(txt), gp_Ax3(),
                        (Graphic3d_HorizontalTextAlignment)halign,
                        (Graphic3d_VerticalTextAlignment)valign);
    if (text.IsNull()) {
      // nothing to draw (an empty or blank string): an empty compound
      TopoDS_Compound empty;
      BRep_Builder().MakeCompound(empty);
      return wrap(empty);
    }
    return wrap(text);
#endif
  });
}

}  // extern "C"
