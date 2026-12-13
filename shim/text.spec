# build123d's text.py and Compound.make_text (shim/text_shim.cpp). Web build: no system fonts, "singleline" is compiled in.
# Results go to the buffer read with tp_buffer: a string is its byte count then its bytes;
# a font is single-stroke flag, name, then the paths of its 4 aspects (REGULAR, BOLD, ITALIC, BOLDITALIC).
int tp_font_find(string name, int style)                    # FontManager.find_font; buffer: one font; 0 when none
int tp_font_check(string path)                              # FontManager.check_font; buffer: one font; 0 when not a font
int tp_font_register(string path, bool override_, bool single_stroke)   # FontManager.register_font; buffer: count, names
int tp_font_register_folder(string path, bool override_, bool single_stroke)   # FontManager.register_folder; buffer: count, names
int tp_font_list()                                          # every registered font; buffer: count, fonts
shape tp_make_text(string txt, double size, string font, int style, int halign, int valign)   # Font_BRepTextBuilder; align as Graphic3d_HTA_* / Graphic3d_VTA_*
