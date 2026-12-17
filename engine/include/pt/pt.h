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

/* 1 for the same text, 0 for nothing in common, by edit distance. */
double pt_similarity(const char* a, const char* b);

/* {"missingNumbers": [...], "repeats", "tooLong", "any"} */
char* pt_check_translation(const char* source, const char* translation);

/* {"plain", "letters": [{"source", "readings": [...]}]} */
char* pt_read_runes(const char* text);

/* [{"id", "name", "readers": [...], "translators": [...], "experimental"}] */
char* pt_languages(void);

/* Live camera: follows sentences from frame to frame. Feed each frame's
 * lines (not yet grouped) with the time in seconds. Returns the live tracks:
 * [{"id", "text", "version", "confidence", "box", "firstSeen", "lastSeen", "hits", "stable"}] */
typedef struct pt_tracker pt_tracker;
pt_tracker* pt_tracker_new(void);
char* pt_tracker_update(pt_tracker* tracker, const pt_line* lines, size_t count, double time);
void pt_tracker_free(pt_tracker* tracker);

/* Recording transcript. Times are seconds from the start of the recording. */
typedef struct pt_transcript pt_transcript;
pt_transcript* pt_transcript_new(void);
void pt_transcript_note(pt_transcript* transcript, int track, double start, double end, const char* original, const char* translation);
char* pt_transcript_json(const pt_transcript* transcript);    /* [{"track", "start", "end", "original", "translation"}] */
char* pt_transcript_text(const pt_transcript* transcript);
char* pt_transcript_srt(const pt_transcript* transcript);
void pt_transcript_free(pt_transcript* transcript);

void pt_free(char* text);

#ifdef __cplusplus
}
#endif

#endif
