#include "pt/Runes.h"
#include "pt/Utf8.h"
#include <map>

namespace pt {
namespace {

// Keep in step with RUNES in testkit/kit.py. The kit's tests compare the two.
const std::map<char32_t, std::vector<std::string>>& table() {
    static const std::map<char32_t, std::vector<std::string>> t = {
        {U'ᚠ', {"f"}}, {U'ᚢ', {"u", "o", "y", "ø", "w"}}, {U'ᚦ', {"þ", "ð"}}, {U'ᚬ', {"ą", "o"}}, {U'ᚭ', {"ą", "o"}},
        {U'ᚱ', {"r"}}, {U'ᚴ', {"k", "g"}}, {U'ᚼ', {"h"}}, {U'ᚽ', {"h"}}, {U'ᚾ', {"n"}}, {U'ᚿ', {"n"}},
        {U'ᛁ', {"i", "e", "j"}}, {U'ᛅ', {"a", "æ"}}, {U'ᛆ', {"a", "æ"}}, {U'ᛋ', {"s"}}, {U'ᛌ', {"s"}},
        {U'ᛏ', {"t", "d"}}, {U'ᛐ', {"t", "d"}}, {U'ᛒ', {"b", "p"}}, {U'ᛓ', {"b", "p"}}, {U'ᛘ', {"m"}}, {U'ᛙ', {"m"}},
        {U'ᛚ', {"l"}}, {U'ᛦ', {"ʀ"}}, {U'ᚨ', {"a"}}, {U'ᚲ', {"k"}}, {U'ᚷ', {"g"}}, {U'ᚹ', {"w"}}, {U'ᚺ', {"h"}},
        {U'ᚻ', {"h"}}, {U'ᛃ', {"j"}}, {U'ᛄ', {"j"}}, {U'ᛇ', {"ï"}}, {U'ᛈ', {"p"}}, {U'ᛉ', {"z"}}, {U'ᛊ', {"s"}},
        {U'ᛖ', {"e"}}, {U'ᛗ', {"m"}}, {U'ᛜ', {"ŋ"}}, {U'ᛝ', {"ŋ"}}, {U'ᛞ', {"d"}}, {U'ᛟ', {"o"}},
        {U'᛫', {" "}}, {U'᛬', {" "}}, {U'᛭', {" "}},
    };
    return t;
}

}

std::vector<RuneLetter> readRunes(const std::string& text) {
    std::vector<RuneLetter> out;
    for (char32_t c : decode(text)) {
        const std::string self = encode(std::u32string(1, c));
        const auto it = table().find(c);
        out.push_back({self, it == table().end() ? std::vector<std::string>{self} : it->second});
    }
    return out;
}

std::string plainReading(const std::vector<RuneLetter>& letters) {
    std::string out;
    for (const auto& l : letters) if (!l.readings.empty()) out += l.readings.front();
    return out;
}

}
