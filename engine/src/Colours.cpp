#include "pt/Colours.h"
#include <algorithm>
#include <array>
#include <cmath>
#include <vector>

namespace pt {
namespace {

double luminance(Rgb c) {
    auto f = [](uint8_t v) { const double x = v / 255.0; return x <= 0.04045 ? x / 12.92 : std::pow((x + 0.055) / 1.055, 2.4); };
    return 0.2126 * f(c.r) + 0.7152 * f(c.g) + 0.0722 * f(c.b);
}

Rgb at(const ImageView& m, int x, int y) {
    const uint8_t* p = m.pixels + static_cast<size_t>(y) * m.bytesPerRow + static_cast<size_t>(x) * 4;
    return {p[0], p[1], p[2]};
}

int pixel(float v, int limit) {      // also safe for NaN and infinity
    if (!(v > 0)) return 0;
    return v >= static_cast<float>(limit) ? limit : static_cast<int>(v);
}

}

double contrast(Rgb a, Rgb b) {
    const double x = luminance(a), y = luminance(b);
    return (std::max(x, y) + 0.05) / (std::min(x, y) + 0.05);
}

SignColours signColours(const ImageView& m, const Box& box) {
    const Rgb black{20, 16, 14}, white{255, 255, 255};
    if (!m.pixels || m.width <= 0 || m.height <= 0) return {white, black};
    const int x0 = pixel(box.x0, m.width - 1), y0 = pixel(box.y0, m.height - 1);
    const int x1 = std::max(x0 + 1, pixel(box.x1, m.width)), y1 = std::max(y0 + 1, pixel(box.y1, m.height));
    const int w = x1 - x0, h = y1 - y0;

    std::array<std::vector<uint8_t>, 3> edge;
    auto note = [&](Rgb c) { edge[0].push_back(c.r); edge[1].push_back(c.g); edge[2].push_back(c.b); };
    for (int k = 0; k < 60; ++k) {
        const int i = k * w / 60, j = k * h / 60;
        note(at(m, x0 + i, y0)); note(at(m, x0 + i, y1 - 1)); note(at(m, x0, y0 + j)); note(at(m, x1 - 1, y0 + j));
    }
    auto median = [](std::vector<uint8_t>& v) { auto mid = v.begin() + static_cast<std::ptrdiff_t>(v.size() / 2); std::nth_element(v.begin(), mid, v.end()); return *mid; };
    const Rgb paper{median(edge[0]), median(edge[1]), median(edge[2])};

    struct Sample { int distance; Rgb c; };
    std::vector<Sample> inside;
    const int step = std::max(1, static_cast<int>(std::sqrt(static_cast<double>(w) * h / 2500)));
    for (int y = y0; y < y1; y += step)
        for (int x = x0; x < x1; x += step) {
            const Rgb c = at(m, x, y);
            const int dr = c.r - paper.r, dg = c.g - paper.g, db = c.b - paper.b;
            inside.push_back({dr * dr + dg * dg + db * db, c});
        }
    const size_t top = std::max<size_t>(1, inside.size() / 16);
    std::partial_sort(inside.begin(), inside.begin() + static_cast<std::ptrdiff_t>(top), inside.end(),
                      [](const Sample& a, const Sample& b) { return a.distance > b.distance; });
    unsigned long r = 0, g = 0, b = 0;
    for (size_t i = 0; i < top; ++i) { r += inside[i].c.r; g += inside[i].c.g; b += inside[i].c.b; }
    Rgb ink{static_cast<uint8_t>(r / top), static_cast<uint8_t>(g / top), static_cast<uint8_t>(b / top)};
    if (contrast(ink, paper) < 4.5) ink = contrast(black, paper) >= contrast(white, paper) ? black : white;
    return {paper, ink};
}

}
