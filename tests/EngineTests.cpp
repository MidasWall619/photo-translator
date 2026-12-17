#include "pt/Checks.h"
#include "pt/Colours.h"
#include "pt/Grouping.h"
#include "pt/Languages.h"
#include "pt/Runes.h"
#include "pt/TextFit.h"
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

int main() {
    utf8(); grouping(); colours(); fitting(); checks(); runes(); routing();
    std::cout << (failures ? "FAILED: " : "All engine tests passed") << (failures ? std::to_string(failures) : "") << "\n";
    return failures != 0;
}
