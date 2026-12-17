#pragma once
#include <string>
#include <string_view>

namespace pt {
// Broken bytes become U+FFFD, so text from a reader can never crash the engine.
std::u32string decode(std::string_view utf8);
std::string encode(std::u32string_view text);
bool isSpace(char32_t c);
// Scripts written without spaces between words: Chinese, Japanese and Thai.
bool isUnspaced(char32_t c);
// 0 to 9 for the digits of the scripts we read, otherwise -1.
int digitValue(char32_t c);
}
