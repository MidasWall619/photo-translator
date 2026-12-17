#pragma once
#include <string>
#include <vector>

namespace pt {

// Signs that a translation went wrong, found without knowing the language.
struct Warnings {
    std::vector<std::string> missingNumbers;    // a price, date or dose that changed
    bool repeats = false;                       // the model got stuck in a loop
    bool tooLong = false;                       // far longer than the original
    bool any() const { return !missingNumbers.empty() || repeats || tooLong; }
};

Warnings checkTranslation(const std::string& source, const std::string& translation);

}
