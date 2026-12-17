#include "pt/pt.h"
#include "pt/Checks.h"
#include "pt/Colours.h"
#include "pt/Grouping.h"
#include "pt/Languages.h"
#include "pt/Runes.h"
#include "pt/TextFit.h"
#include "pt/Tracking.h"
#include "pt/Transcript.h"
#include "pt/Utf8.h"
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>

namespace {

using namespace pt;

// Just enough JSON writing for the shapes in pt.h.
struct Json {
    std::string out;
    bool first = true;

    void comma() { if (!first) out += ','; first = false; }
    Json& open(char c) { comma(); out += c; first = true; return *this; }
    Json& close(char c) { out += c; first = false; return *this; }
    Json& key(const char* k) { comma(); quote(k); out += ':'; first = true; return *this; }

    void quote(const std::string& s) {
        out += '"';
        for (char32_t c : decode(s)) {    // re-encoding also cleans broken UTF-8
            if (c == U'"') out += "\\\"";
            else if (c == U'\\') out += "\\\\";
            else if (c < 0x20) { char buf[8]; std::snprintf(buf, sizeof buf, "\\u%04x", static_cast<unsigned>(c)); out += buf; }
            else out += encode(std::u32string(1, c));
        }
        out += '"';
    }
    Json& str(const std::string& s) { comma(); quote(s); return *this; }
    Json& num(double v, int digits = 6) {
        comma();
        if (!std::isfinite(v)) { out += '0'; return *this; }
        char buf[32];
        std::snprintf(buf, sizeof buf, "%.*g", digits, v);
        out += buf;
        return *this;
    }
    Json& boolean(bool b) { comma(); out += b ? "true" : "false"; return *this; }
    Json& strings(const std::vector<std::string>& v) { open('['); for (const auto& s : v) str(s); return close(']'); }

    char* release() const {
        char* p = static_cast<char*>(std::malloc(out.size() + 1));
        if (p) std::memcpy(p, out.c_str(), out.size() + 1);
        return p;
    }
};

Box box(pt_box b) { return {b.x0, b.y0, b.x1, b.y1}; }

std::vector<Line> linesFrom(const pt_line* lines, size_t count) {
    std::vector<Line> in;
    if (lines) for (size_t i = 0; i < count; ++i) in.push_back({lines[i].text ? lines[i].text : "", lines[i].confidence, box(lines[i].box)});
    return in;
}

void putBox(Json& j, const Box& b) { j.open('[').num(b.x0).num(b.y0).num(b.x1).num(b.y1).close(']'); }
pt_rgb rgb(Rgb c) { return {c.r, c.g, c.b}; }
const char* text(const char* s) { return s ? s : ""; }

const char* name(Reader r) {
    switch (r) {
        case Reader::PaddleV6: return "PP-OCRv6";
        case Reader::PaddleV5: return "PP-OCRv5";
        case Reader::Tesseract: return "Tesseract";
        case Reader::Akhet: return "akhet";
    }
    return "?";
}

const char* name(Translator t) {
    switch (t) {
        case Translator::HyMt2: return "Hy-MT2";
        case Translator::TranslateGemma: return "TranslateGemma";
        case Translator::Madlad: return "MADLAD-400";
        case Translator::Akhet: return "akhet";
    }
    return "?";
}

}

extern "C" {

char* pt_group_lines(const pt_line* lines, size_t count) {
    Json j;
    j.open('[');
    for (const auto& b : groupLines(linesFrom(lines, count))) {
        j.open('{');
        j.key("text").str(b.text);
        j.key("confidence").num(b.confidence);
        j.key("box");
        putBox(j, b.box);
        j.key("vertical").boolean(b.vertical);
        j.key("lines").open('[');
        for (size_t i : b.lines) j.num(static_cast<double>(i));
        j.close(']').close('}');
    }
    return j.close(']').release();
}

pt_colours pt_sign_colours(const uint8_t* rgba, int width, int height, size_t bytes_per_row, pt_box b) {
    const SignColours c = signColours({rgba, width, height, bytes_per_row}, box(b));
    return {rgb(c.paper), rgb(c.ink)};
}

double pt_contrast(pt_rgb a, pt_rgb b) { return contrast({a.r, a.g, a.b}, {b.r, b.g, b.b}); }

char* pt_fit_text(const char* s, float width, float height, float min_size, pt_measure measure, void* context) {
    Fitted f;
    if (measure) {
        const Measure m = [&](const std::string& t, float size) { return measure(t.c_str(), size, context); };
        f = fitText(text(s), width, height, min_size, m);
    }
    Json j;
    j.open('{');
    j.key("lines").strings(f.lines);
    j.key("size").num(f.size);
    j.key("rotated").boolean(f.rotated);
    j.key("fits").boolean(f.fits);
    return j.close('}').release();
}

double pt_similarity(const char* a, const char* b) { return similarity(text(a), text(b)); }

char* pt_check_translation(const char* source, const char* translation) {
    const Warnings w = checkTranslation(text(source), text(translation));
    Json j;
    j.open('{');
    j.key("missingNumbers").strings(w.missingNumbers);
    j.key("repeats").boolean(w.repeats);
    j.key("tooLong").boolean(w.tooLong);
    j.key("any").boolean(w.any());
    return j.close('}').release();
}

char* pt_read_runes(const char* s) {
    const auto letters = readRunes(text(s));
    Json j;
    j.open('{');
    j.key("plain").str(plainReading(letters));
    j.key("letters").open('[');
    for (const auto& l : letters) {
        j.open('{');
        j.key("source").str(l.source);
        j.key("readings").strings(l.readings);
        j.close('}');
    }
    return j.close(']').close('}').release();
}

char* pt_languages(void) {
    Json j;
    j.open('[');
    for (const auto& l : languages()) {
        j.open('{');
        j.key("id").str(l.id);
        j.key("name").str(l.name);
        j.key("readers").open('[');
        for (auto r : l.readers) j.str(name(r));
        j.close(']');
        j.key("translators").open('[');
        for (auto t : l.translators) j.str(name(t));
        j.close(']');
        j.key("experimental").boolean(l.experimental);
        j.close('}');
    }
    return j.close(']').release();
}

struct pt_tracker { pt::Tracker tracker{pt::TrackerOptions{}}; };
struct pt_transcript { pt::Transcript transcript; };

pt_tracker* pt_tracker_new(void) { return new pt_tracker(); }
void pt_tracker_free(pt_tracker* t) { delete t; }

char* pt_tracker_update(pt_tracker* t, const pt_line* lines, size_t count, double time) {
    Json j;
    j.open('[');
    if (t)
        for (const auto& k : t->tracker.update(groupLines(linesFrom(lines, count)), time)) {
            j.open('{');
            j.key("id").num(k.id);
            j.key("text").str(k.text);
            j.key("version").num(k.version);
            j.key("confidence").num(k.confidence);
            j.key("box");
            putBox(j, k.box);
            j.key("firstSeen").num(k.firstSeen, 10);
            j.key("lastSeen").num(k.lastSeen, 10);
            j.key("hits").num(k.hits);
            j.key("stable").boolean(k.stable);
            j.close('}');
        }
    return j.close(']').release();
}

pt_transcript* pt_transcript_new(void) { return new pt_transcript(); }
void pt_transcript_free(pt_transcript* t) { delete t; }

void pt_transcript_note(pt_transcript* t, int track, double start, double end, const char* original, const char* translation) {
    if (t) t->transcript.note(track, start, end, text(original), text(translation));
}

char* pt_transcript_json(const pt_transcript* t) {
    Json j;
    j.open('[');
    if (t)
        for (const auto& e : t->transcript.entries()) {
            j.open('{');
            j.key("track").num(e.track);
            j.key("start").num(e.start, 10);
            j.key("end").num(e.end, 10);
            j.key("original").str(e.original);
            j.key("translation").str(e.translation);
            j.close('}');
        }
    return j.close(']').release();
}

static char* copy(const std::string& s) {
    char* p = static_cast<char*>(std::malloc(s.size() + 1));
    if (p) std::memcpy(p, s.c_str(), s.size() + 1);
    return p;
}

char* pt_transcript_text(const pt_transcript* t) { return copy(t ? t->transcript.text() : ""); }
char* pt_transcript_srt(const pt_transcript* t) { return copy(t ? t->transcript.srt() : ""); }

void pt_free(char* s) { std::free(s); }

}
