#pragma once
#include <string>
#include <vector>

namespace pt {

struct Box {
    float x0 = 0, y0 = 0, x1 = 0, y1 = 0;
    float width() const { return x1 - x0; }
    float height() const { return y1 - y0; }
};

struct Line {
    std::string text;
    float confidence = 1;
    Box box;
};

struct Block {
    std::string text;
    float confidence = 1;         // the lowest of its lines
    Box box;                      // around all of its lines
    bool vertical = false;
    std::vector<size_t> lines;    // indices into the input, top to bottom
};

// Translators see only text, so a sentence split over several lines has to be
// joined first. Joins stacked lines of similar size that overlap sideways.
std::vector<Block> groupLines(const std::vector<Line>& lines);

}
