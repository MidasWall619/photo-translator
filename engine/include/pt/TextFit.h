#pragma once
#include <functional>
#include <string>
#include <vector>

namespace pt {

// Width of a piece of text at a font size. The phone supplies this (Core Text
// or Android's Paint), since only it knows its fonts.
using Measure = std::function<float(const std::string& text, float size)>;

struct Fitted {
    std::vector<std::string> lines;
    float size = 0;
    bool rotated = false;    // draw turned a quarter clockwise: a tall, narrow sign
    bool fits = false;       // false: too small to read here, show it in the list only
};

constexpr float lineHeight = 1.14f;

std::vector<std::string> wrap(const std::string& text, float size, float width, const Measure& measure);
Fitted fitText(const std::string& text, float width, float height, float minSize, const Measure& measure);

}
