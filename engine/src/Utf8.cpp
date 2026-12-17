#include "pt/Utf8.h"

namespace pt {

std::u32string decode(std::string_view s) {
    std::u32string out;
    out.reserve(s.size());
    for (size_t i = 0; i < s.size();) {
        const auto b = static_cast<unsigned char>(s[i]);
        const int n = b < 0x80 ? 0 : (b >> 5) == 6 ? 1 : (b >> 4) == 14 ? 2 : (b >> 3) == 30 ? 3 : -1;
        char32_t c = n == 0 ? b : n == 1 ? b & 31u : n == 2 ? b & 15u : b & 7u;
        bool ok = n >= 0 && i + static_cast<size_t>(n) < s.size();
        for (int k = 1; ok && k <= n; ++k) {
            const auto x = static_cast<unsigned char>(s[i + static_cast<size_t>(k)]);
            ok = (x & 0xC0) == 0x80;
            c = (c << 6) | (x & 63u);
        }
        static constexpr char32_t smallest[] = {0, 0x80, 0x800, 0x10000};
        if (ok && (c < smallest[n] || c > 0x10FFFF || (c >= 0xD800 && c < 0xE000))) ok = false;
        out.push_back(ok ? c : U'\uFFFD');
        i += ok ? static_cast<size_t>(n) + 1 : 1;
    }
    return out;
}

std::string encode(std::u32string_view text) {
    std::string out;
    for (char32_t c : text) {
        auto put = [&](char32_t v) { out.push_back(static_cast<char>(v)); };
        if (c < 0x80) put(c);
        else if (c < 0x800) { put(0xC0 | (c >> 6)); put(0x80 | (c & 63)); }
        else if (c < 0x10000) { put(0xE0 | (c >> 12)); put(0x80 | ((c >> 6) & 63)); put(0x80 | (c & 63)); }
        else { put(0xF0 | (c >> 18)); put(0x80 | ((c >> 12) & 63)); put(0x80 | ((c >> 6) & 63)); put(0x80 | (c & 63)); }
    }
    return out;
}

bool isSpace(char32_t c) {
    return c == U' ' || (c >= 9 && c <= 13) || c == 0xA0 || c == 0x3000 || (c >= 0x2000 && c <= 0x200A) || c == 0x2028 || c == 0x2029;
}

bool isUnspaced(char32_t c) {
    return (c >= 0x0E00 && c <= 0x0E7F) || (c >= 0x3001 && c <= 0x30FF) || (c >= 0x3400 && c <= 0x9FFF) ||
           (c >= 0xF900 && c <= 0xFAFF) || (c >= 0xFF00 && c <= 0xFFEF) || (c >= 0x20000 && c <= 0x3FFFF);
}

int digitValue(char32_t c) {
    // ASCII, Arabic, Persian, Devanagari, Bengali, Thai, full-width
    for (char32_t zero : {U'0', U'\u0660', U'\u06F0', U'\u0966', U'\u09E6', U'\u0E50', U'\uFF10'})
        if (c >= zero && c <= zero + 9) return static_cast<int>(c - zero);
    return -1;
}

}
