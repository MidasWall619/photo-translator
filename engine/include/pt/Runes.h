#pragma once
#include <string>
#include <vector>

namespace pt {

struct RuneLetter {
    std::string source;
    std::vector<std::string> readings;    // most likely first; more than one means it is ambiguous
};

// Younger and Elder Futhark to letters. Younger Futhark has only 16 runes, so
// one rune can stand for several sounds. Anything else passes through as it is.
std::vector<RuneLetter> readRunes(const std::string& text);
std::string plainReading(const std::vector<RuneLetter>& letters);

}
