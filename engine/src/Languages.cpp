#include "pt/Languages.h"

namespace pt {

const std::vector<Language>& languages() {
    using R = Reader;
    using T = Translator;
    static const std::vector<Language> all = {
        {"spanish", "Spanish", {R::PaddleV6, R::Tesseract}, {T::HyMt2, T::TranslateGemma, T::Madlad}},
        {"german", "German", {R::PaddleV6, R::Tesseract}, {T::HyMt2, T::TranslateGemma, T::Madlad}},
        {"french", "French", {R::PaddleV6, R::Tesseract}, {T::HyMt2, T::TranslateGemma, T::Madlad}},
        {"latin", "Latin", {R::PaddleV6, R::Tesseract}, {T::Madlad, T::TranslateGemma}},
        {"russian", "Russian", {R::PaddleV5, R::Tesseract}, {T::HyMt2, T::TranslateGemma, T::Madlad}},
        {"old-norse", "Old Norse", {R::PaddleV6, R::Tesseract}, {T::TranslateGemma, T::Madlad}, true},
        {"egyptian", "Egyptian hieroglyphs", {R::Akhet}, {T::Akhet}, true},
        {"greek", "Greek", {R::PaddleV5, R::Tesseract}, {T::TranslateGemma, T::Madlad}},
        {"ancient-greek", "Ancient Greek", {R::Tesseract, R::PaddleV5}, {T::Madlad, T::TranslateGemma}, true},
        {"hebrew", "Hebrew", {R::Tesseract}, {T::HyMt2, T::TranslateGemma, T::Madlad}},
        {"chinese", "Chinese", {R::PaddleV6, R::Tesseract}, {T::HyMt2, T::TranslateGemma, T::Madlad}},
        {"japanese", "Japanese", {R::PaddleV6, R::Tesseract}, {T::HyMt2, T::TranslateGemma, T::Madlad}},
        {"korean", "Korean", {R::PaddleV5, R::Tesseract}, {T::HyMt2, T::TranslateGemma, T::Madlad}},
        {"hindi", "Hindi", {R::PaddleV5, R::Tesseract}, {T::HyMt2, T::TranslateGemma, T::Madlad}},
    };
    return all;
}

const Language* findLanguage(const std::string& id) {
    for (const auto& l : languages()) if (l.id == id) return &l;
    return nullptr;
}

}
