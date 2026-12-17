#pragma once
#include <string>
#include <vector>

namespace pt {

enum class Reader { PaddleV6, PaddleV5, Tesseract, Akhet };
enum class Translator { HyMt2, TranslateGemma, Madlad, Akhet };

struct Language {
    std::string id, name;
    std::vector<Reader> readers;            // try in this order
    std::vector<Translator> translators;    // best first
    bool experimental = false;
};

// The order of the translators is a starting guess. The test kit's
// results/winners.json decides it (doc, phase 1).
const std::vector<Language>& languages();
const Language* findLanguage(const std::string& id);

}
