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
#include <iostream>
#include <limits>
#include <set>

using namespace pt;
static int failures = 0;
#define CHECK(x) do { if (!(x)) { ++failures; std::cerr << __FILE__ << ":" << __LINE__ << ": " #x "\n"; } } while (0)

static void utf8() {
    for (const char* s : {"plain", "Größe", "猫舌の方は", "𓂋𓏤", "ᚼᛅᚱ", ""}) CHECK(encode(decode(s)) == s);
    CHECK(decode("\xE7\x8C") == U"\uFFFD\uFFFD");      // cut short
    CHECK(decode("\xC0\xAF").front() == U'\uFFFD');     // overlong
    CHECK(decode("\xED\xA0\x80").front() == U'\uFFFD'); // surrogate
    CHECK(digitValue(U'५') == 5 && digitValue(U'７') == 7 && digitValue(U'x') == -1);
}

static void grouping() {
    auto g = groupLines({{"700 €", .9f, {900, 600, 1100, 700}}, {"amueblado, 3 hab.", .8f, {100, 185, 720, 255}}, {"Se alquila piso", .98f, {100, 100, 700, 170}}});
    CHECK(g.size() == 2);
    CHECK(g[0].text == "Se alquila piso amueblado, 3 hab." && g[1].text == "700 €");
    CHECK(g[0].confidence == .8f && g[0].box.x1 == 720 && g[0].box.y0 == 100);
    CHECK((g[0].lines == std::vector<size_t>{2, 1}));
    CHECK(groupLines({{"冷やし中華", 1, {0, 0, 500, 100}}, {"はじめました", 1, {0, 110, 600, 210}}})[0].text == "冷やし中華はじめました");
    CHECK(groupLines({{"Betreten ver-", 1, {0, 0, 500, 50}}, {"boten", 1, {0, 55, 200, 105}}})[0].text == "Betreten verboten");
    CHECK(groupLines({{"BIG", 1, {0, 0, 500, 200}}, {"small print", 1, {0, 210, 500, 240}}}).size() == 2);   // heading and body
    CHECK(groupLines({{"left", 1, {0, 0, 100, 40}}, {"right", 1, {300, 45, 400, 85}}}).size() == 2);         // two columns
    auto v = groupLines({{"営業中", 1, {0, 0, 50, 300}}, {"準備中", 1, {60, 0, 110, 300}}});
    CHECK(v.size() == 2 && v[0].vertical);
    CHECK(groupLines({}).empty() && groupLines({{"  ", 1, {0, 0, 9, 9}}}).empty());
}

static std::vector<uint8_t> sign(int w, int h, Rgb paper, Rgb ink) {
    std::vector<uint8_t> p(static_cast<size_t>(w * h * 4), 255);
    for (int y = 0; y < h; ++y) for (int x = 0; x < w; ++x) {
        const Rgb c = y > h / 4 && y < 3 * h / 4 && x > 8 && x < w - 8 && x % 10 < 4 ? ink : paper;
        uint8_t* q = &p[static_cast<size_t>((y * w + x) * 4)]; q[0] = c.r; q[1] = c.g; q[2] = c.b;
    }
    return p;
}

static void colours() {
    CHECK(std::abs(contrast({0, 0, 0}, {255, 255, 255}) - 21) < .01);
    auto red = sign(200, 60, {250, 240, 230}, {170, 20, 10});
    auto c = signColours({red.data(), 200, 60, 800}, {0, 0, 200, 60});
    CHECK(c.paper.r == 250 && c.ink.r == 170 && c.ink.g == 20);            // keeps red lettering red
    auto faint = sign(200, 60, {200, 200, 200}, {180, 180, 180});
    CHECK(contrast(signColours({faint.data(), 200, 60, 800}, {0, 0, 200, 60}).ink, {200, 200, 200}) >= 4.5);
    auto dark = sign(200, 60, {30, 40, 90}, {40, 50, 100});
    CHECK(signColours({dark.data(), 200, 60, 800}, {0, 0, 200, 60}).ink.r == 255);
    const float inf = std::numeric_limits<float>::infinity(), nan = std::numeric_limits<float>::quiet_NaN();
    for (Box b : {Box{-50, -50, 900, 900}, Box{500, 500, 600, 600}, Box{50, 50, 10, 10}, Box{nan, nan, nan, nan}, Box{-inf, -inf, inf, inf}})
        signColours({red.data(), 200, 60, 800}, b);                          // bad boxes must stay inside the picture
    signColours({}, {0, 0, 10, 10});
}

static void fitting() {
    const Measure m = [](const std::string& s, float size) { float w = 0; for (char32_t c : decode(s)) w += isUnspaced(c) ? size : size * .5f; return w; };
    auto f = fitText("Free noodle refill", 300, 150, 10, m);
    CHECK(f.fits && !f.rotated && f.lines.size() >= 2);
    for (const auto& l : f.lines) CHECK(m(l, f.size) <= 300);
    CHECK(static_cast<float>(f.lines.size()) * f.size * lineHeight <= 150 * 1.04f);
    CHECK(fitText("Emergency exit", 40, 400, 8, m).rotated && !fitText("非常口", 40, 400, 8, m).rotated);
    CHECK(wrap("冷やし中華", 10, 25, m).size() == 3);
    CHECK((wrap("a  b", 10, 500, m) == std::vector<std::string>{"a b"}));
    CHECK(!fitText("A long sentence that cannot possibly fit in here", 20, 10, 8, m).fits);
    CHECK(!fitText("", 100, 100, 8, m).fits && !fitText("x", 0, 10, 8, m).fits);
}

static void checks() {
    CHECK(!checkTranslation("Menú por 14 €", "Set menu for €14").any());
    CHECK(checkTranslation("700 €", "seven hundred").missingNumbers == std::vector<std::string>{"700"});
    CHECK(checkTranslation("10 + 10", "10").missingNumbers.size() == 1);
    CHECK(!checkTranslation("१५ रुपये", "15 rupees").any());
    CHECK(checkTranslation("Hola", "the the the the the").repeats);
    CHECK(checkTranslation("Hola", "go to the go to the go to the go to the").repeats);
    CHECK(!checkTranslation("No, no, no", "No, no, no").repeats);
    CHECK(checkTranslation("Hola", std::string(200, 'a')).tooLong);
    CHECK(!checkTranslation("猫舌の方はお声がけください", "If you are sensitive to very hot food, please let our staff know").tooLong);
}

static void runes() {
    auto r = readRunes("ᚼᛅᚱᛅᛚᛏᚱ");
    CHECK(plainReading(r) == "haraltr");
    CHECK(r[5].readings.size() == 2 && r[0].readings.size() == 1);
    CHECK(plainReading(readRunes("ok ᚠ")) == "ok f");
}

static void routing() {
    std::set<std::string> ids;
    for (const auto& l : languages()) { CHECK(!l.readers.empty() && !l.translators.empty()); CHECK(ids.insert(l.id).second); }
    CHECK(ids.size() == 14 && findLanguage("hebrew") && !findLanguage("klingon"));
    for (const char* id : {"latin", "greek", "old-norse"})                  // Hy-MT2 doesn't cover these
        for (auto t : findLanguage(id)->translators) CHECK(t != Translator::HyMt2);
}

static Block block(const char* text, Box b, float confidence = .9f) {
    Block k;
    k.text = text; k.box = b; k.confidence = confidence;
    return k;
}

static void tracking() {
    CHECK(overlap({0, 0, 10, 10}, {0, 0, 10, 10}) == 1 && overlap({0, 0, 10, 10}, {20, 20, 30, 30}) == 0);
    CHECK(overlap({0, 0, 10, 10}, {5, 0, 15, 10}) > .33f && overlap({0, 0, 10, 10}, {5, 0, 15, 10}) < .34f);
    CHECK(similarity("Ausgang", "Ausgang") == 1 && similarity("Ausgang", "Ausqang") > .8f && similarity("Ausgang", "Bahnhof") < .3f);
    CHECK(similarity("", "") == 1 && similarity("abc", "") == 0);

    Tracker t;
    auto a = t.update({block("Ausgang", {100, 100, 300, 140}), block("Bahnhof", {100, 300, 300, 340})}, 0);
    CHECK(a.size() == 2 && !a[0].stable && a[0].id != a[1].id && a[0].version == 1);
    // A misread on one frame doesn't win the vote, and the box is smoothed.
    auto b = t.update({block("Ausqang", {110, 100, 310, 140}, .5f), block("Bahnhof", {100, 300, 300, 340})}, .3);
    CHECK(b.size() == 2 && b[0].id == a[0].id && b[0].text == "Ausgang" && !b[0].stable);
    CHECK(b[0].box.x0 > 100 && b[0].box.x0 < 110);
    CHECK(b[1].stable && b[1].hits == 2);
    auto c = t.update({block("Ausgang", {110, 100, 310, 140})}, .6);
    CHECK(c[0].stable && c[0].text == "Ausgang" && c[0].version == 1);
    // A camera pan: the same words far away still belong to the same track.
    auto d = t.update({block("Ausgang", {400, 500, 600, 540})}, .9);
    CHECK(d[0].id == a[0].id && d[0].box.x0 == 400);
    // Unseen for longer than maxAge: gone. New words: a new track.
    auto e = t.update({block("Gleis 3", {100, 100, 300, 140})}, 2.5);
    CHECK(e.size() == 1 && e[0].id > a[1].id && e[0].firstSeen == 2.5);
    CHECK(t.update({}, 10).empty());
    // A better reading that wins the vote bumps the version.
    Tracker u;
    u.update({block("Ausqang", {0, 0, 200, 40}, .4f)}, 0);
    u.update({block("Ausgang", {0, 0, 200, 40}, .9f)}, .1);
    auto f = u.update({block("Ausgang", {0, 0, 200, 40}, .9f)}, .2);
    CHECK(f[0].text == "Ausgang" && f[0].version == 2 && f[0].stable);
}

static void transcripts() {
    CHECK(timestamp(75.25, false) == "01:15.2" && timestamp(75.25, true) == "00:01:15,250");
    CHECK(timestamp(3725.5, false) == "1:02:05.5" && timestamp(-3, false) == "00:00.0");

    Transcript t;
    t.note(1, 3.2, 4.0, "Ausgang", "Exit");
    t.note(1, 3.2, 7.9, "Ausgang", "");                       // extends, keeps the translation
    t.note(2, 1.0, 2.0, "Gleis 3", "Platform 3");
    t.note(2, 1.0, 2.5, "Gleis 3 ->", "Platform 3 ->");       // a better reading of the same sign
    t.note(3, 9.0, 10.0, "Ausgang", "Exit");                  // back after a short loss: joined
    t.note(4, 30.0, 31.0, "Ausgang", "Exit");                 // much later: a new entry
    t.note(5, 0, 0, "", "nothing");                           // ignored
    auto e = t.entries();
    CHECK(e.size() == 3);
    CHECK(e[0].original == "Gleis 3 ->" && e[0].translation == "Platform 3 ->" && e[0].end == 2.5);
    CHECK(e[1].original == "Ausgang" && e[1].start == 3.2 && e[1].end == 10.0 && e[1].translation == "Exit");
    CHECK(e[2].start == 30.0);
    CHECK(t.text().find("[00:03.2 – 00:10.0] Ausgang\n    Exit\n") != std::string::npos);
    CHECK(t.srt().rfind("1\n00:00:01,000 --> 00:00:02,500\nPlatform 3 ->\n\n2\n", 0) == 0);
    CHECK(t.srt().find("00:00:30,000 --> 00:00:31,000") != std::string::npos);
    Transcript blink;
    blink.note(1, 5, 5, "Hi", "");
    CHECK(blink.srt() == "1\n00:00:05,000 --> 00:00:06,000\nHi\n\n");   // shown for at least a second
}

int main() {
    utf8(); grouping(); colours(); fitting(); checks(); runes(); routing(); tracking(); transcripts();
    std::cout << (failures ? "FAILED: " : "All engine tests passed") << (failures ? std::to_string(failures) : "") << "\n";
    return failures != 0;
}
