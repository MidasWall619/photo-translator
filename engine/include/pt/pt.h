/* The engine's C interface, for Swift on iPhone and the NDK on Android.
 *
 * Plain C so both phones can call it without C++ interop. Results with a
 * variable shape come back as UTF-8 JSON, which Swift's Codable and Kotlin's
 * serialization read directly. Free every returned string with pt_free.
 * Nothing here keeps a pointer it was given after it returns. */
#ifndef PT_H
#define PT_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct { float x0, y0, x1, y1; } pt_box;    /* pixels, top left is 0, 0 */
typedef struct { const char* text; float confidence; pt_box box; } pt_line;
typedef struct { uint8_t r, g, b; } pt_rgb;
typedef struct { pt_rgb paper, ink; } pt_colours;

/* Width of text at a font size, measured by the phone's own fonts. */
typedef float (*pt_measure)(const char* text, float size, void* context);

/* [{"text", "confidence", "box": [x0, y0, x1, y1], "vertical", "lines": [indices]}] */
char* pt_group_lines(const pt_line* lines, size_t count);

/* Pixels are 4 bytes each, in R, G, B, A order. */
pt_colours pt_sign_colours(const uint8_t* rgba, int width, int height, size_t bytes_per_row, pt_box box);
double pt_contrast(pt_rgb a, pt_rgb b);

/* {"lines": [...], "size", "rotated", "fits"} */
char* pt_fit_text(const char* text, float width, float height, float min_size, pt_measure measure, void* context);

/* {"missingNumbers": [...], "repeats", "tooLong", "any"} */
char* pt_check_translation(const char* source, const char* translation);

/* {"plain", "letters": [{"source", "readings": [...]}]} */
char* pt_read_runes(const char* text);

/* [{"id", "name", "readers": [...], "translators": [...], "experimental"}] */
char* pt_languages(void);

void pt_free(char* text);

#ifdef __cplusplus
}
#endif

#endif
