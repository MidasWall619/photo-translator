#include "pt/Checks.h"
#include "pt/Utf8.h"
#include <algorithm>

namespace pt {
namespace {

// Runs of digits: "1.200,50" gives 1, 200 and 50. Separators differ between
// languages, so only the digits are compared.
std::vector<std::string> numbers(const std::u32string& s) {
    std::vector<std::string> out;
    bool open = false;
    for (char32_t c : s) {
        const int d = digitValue(c);
        if (d < 0) { open = false; continue; }
        if (!open) out.emplace_back();
        out.back() += static_cast<char>('0' + d);
        open = true;
    }
    return out;
}

std::vector<std::u32string> words(const std::u32string& s) {
    std::vector<std::u32string> out;
    bool open = false;
    for (char32_t c : s) {
        if (isSpace(c)) { open = false; continue; }
        if (!open) out.emplace_back();
        out.back() += c;
        open = true;
    }
    return out;
}

}

Warnings checkTranslation(const std::string& source, const std::string& translation) {
    const auto from = decode(source), to = decode(translation);
    Warnings w;

    auto have = numbers(to);
    for (const auto& n : numbers(from)) {
        const auto it = std::find(have.begin(), have.end(), n);
        if (it == have.end()) w.missingNumbers.push_back(n);
        else have.erase(it);
    }

    // The same 1 to 6 words, four times in a row.
    const auto t = words(to);
    for (size_t n = 1; n <= 6 && !w.repeats; ++n) {
        size_t run = 0;
        for (size_t i = n; i < t.size(); ++i) {
            run = t[i] == t[i - n] ? run + 1 : 0;
            if (run >= 3 * n) { w.repeats = true; break; }
        }
    }

    // Chinese and Japanese pack far more meaning into each character.
    size_t weight = 0;
    for (char32_t c : from) weight += isUnspaced(c) ? 5 : 1;
    w.tooLong = to.size() > 40 + 4 * weight;
    return w;
}

}
