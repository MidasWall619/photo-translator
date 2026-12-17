#pragma once
#include "pt/Grouping.h"
#include <cstddef>
#include <cstdint>

namespace pt {

struct Rgb { uint8_t r = 0, g = 0, b = 0; };

// Borrowed pixels, 4 bytes each in R, G, B, A order.
struct ImageView {
    const uint8_t* pixels = nullptr;
    int width = 0, height = 0;
    size_t bytesPerRow = 0;
};

struct SignColours { Rgb paper, ink; };

double contrast(Rgb a, Rgb b);    // 1 to 21, the WCAG ratio

// Paper is the median colour around the box's edge. Ink is the colour inside
// that differs from it most, unless that would be hard to read (under 4.5).
SignColours signColours(const ImageView& image, const Box& box);

}
