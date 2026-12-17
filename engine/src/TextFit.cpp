#include "pt/TextFit.h"
#include "pt/Utf8.h"
#include <algorithm>

namespace pt {
namespace {

// Words keep their trailing space. Unspaced scripts may break at any character.
std::vector<std::u32string> pieces(const std::u32string& s) {
    std::vector<std::u32string> out;
    bool open = false;
    for (char32_t c : s) {
        if (isSpace(c)) { if (!out.empty() && (out.back().empty() || out.back().back() != U' ')) out.back() += U' '; open = false; }
        else if (isUnspaced(c)) { out.emplace_back(1, c); open = false; }
        else { if (!open) out.emplace_back(); out.back() += c; open = true; }
    }
    return out;
}

std::string trimmed(std::u32string s) {
    while (!s.empty() && s.back() == U' ') s.pop_back();
    return encode(s);
}

}

std::vector<std::string> wrap(const std::string& text, float size, float width, const Measure& measure) {
    std::vector<std::string> out;
    std::u32string line;
    for (const auto& p : pieces(decode(text))) {
        if (!line.empty() && measure(trimmed(line + p), size) > width) { out.push_back(trimmed(line)); line = p; }
        else line += p;
    }
    if (!line.empty()) out.push_back(trimmed(line));
    return out;
}

Fitted fitText(const std::string& text, float width, float height, float minSize, const Measure& measure) {
    Fitted best;
    if (!(width > 0) || !(height > 0)) return best;
    const std::u32string letters = decode(text);
    if (height > 2.4f * width && std::none_of(letters.begin(), letters.end(), isUnspaced)) {
        best.rotated = true;
        std::swap(width, height);
    }
    float low = 1, high = std::max(1.0f, height * 0.82f);
    for (int i = 0; i < 16; ++i) {
        const float size = (low + high) / 2;
        const auto lines = wrap(text, size, width * 0.97f, measure);
        const bool ok = static_cast<float>(lines.size()) * size * lineHeight <= height * 1.03f &&
                        std::all_of(lines.begin(), lines.end(), [&](const std::string& l) { return measure(l, size) <= width * 0.98f; });
        (ok ? low : high) = size;
    }
    best.size = low;
    best.lines = wrap(text, low, width * 0.97f, measure);
    best.fits = !best.lines.empty() && low >= minSize;
    return best;
}

}
