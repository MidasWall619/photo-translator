#include "pt/Grouping.h"
#include "pt/Utf8.h"
#include <algorithm>
#include <numeric>

namespace pt {
namespace {

std::u32string trim(std::u32string s) {
    while (!s.empty() && isSpace(s.back())) s.pop_back();
    size_t i = 0;
    while (i < s.size() && isSpace(s[i])) ++i;
    return s.substr(i);
}

bool isLower(char32_t c) {
    return (c >= U'a' && c <= U'z') || (c >= 0xDF && c <= 0xFF && c != 0xF7) || (c >= 0x3B1 && c <= 0x3C9) || (c >= 0x430 && c <= 0x45F);
}

void append(std::u32string& out, const std::u32string& next) {
    if (out.empty() || next.empty()) { out += next; return; }
    if (out.back() == U'-' && isLower(next.front())) out.pop_back();      // a word broken across lines
    else if (!(isUnspaced(out.back()) && isUnspaced(next.front()))) out += U' ';
    out += next;
}

}

std::vector<Block> groupLines(const std::vector<Line>& lines) {
    std::vector<size_t> order(lines.size());
    std::iota(order.begin(), order.end(), size_t{0});
    std::stable_sort(order.begin(), order.end(), [&](size_t a, size_t b) {
        const Box &p = lines[a].box, &q = lines[b].box;
        return p.y0 != q.y0 ? p.y0 < q.y0 : p.x0 < q.x0;
    });

    struct Building { Block block; std::u32string text; Box last; };
    std::vector<Building> all;
    for (size_t i : order) {
        const Line& line = lines[i];
        const std::u32string text = trim(decode(line.text));
        if (text.empty()) continue;
        const Box& b = line.box;
        const float h = b.height();
        const bool vertical = h > 2 * b.width() && text.size() > 1;

        Building* home = nullptr;
        float nearest = 0;
        for (auto& g : all) {
            if (vertical || g.block.vertical) continue;
            const Box& l = g.last;
            const float H = std::max(l.height(), 1.0f), gap = b.y0 - l.y1;
            const float overlap = std::min(b.x1, l.x1) - std::max(b.x0, l.x0);
            const bool joins = overlap > 0.4f * std::min(b.width(), l.width()) && gap > -0.5f * h &&
                               gap < 0.7f * std::min(h, H) && h / H > 0.65f && h / H < 1.5f;
            if (joins && (!home || gap < nearest)) { home = &g; nearest = gap; }
        }
        if (!home) {
            all.push_back({});
            home = &all.back();
            home->block.vertical = vertical;
            home->block.confidence = line.confidence;
            home->block.box = b;
        }
        append(home->text, text);
        Block& k = home->block;
        k.confidence = std::min(k.confidence, line.confidence);
        k.box = {std::min(k.box.x0, b.x0), std::min(k.box.y0, b.y0), std::max(k.box.x1, b.x1), std::max(k.box.y1, b.y1)};
        k.lines.push_back(i);
        home->last = b;
    }

    std::vector<Block> out;
    for (auto& g : all) { g.block.text = encode(g.text); out.push_back(std::move(g.block)); }
    return out;
}

}
