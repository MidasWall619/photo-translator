#include "pt/Tracking.h"
#include "pt/Utf8.h"
#include <algorithm>
#include <map>

namespace pt {

float overlap(const Box& a, const Box& b) {
    const float w = std::min(a.x1, b.x1) - std::max(a.x0, b.x0), h = std::min(a.y1, b.y1) - std::max(a.y0, b.y0);
    if (!(w > 0) || !(h > 0)) return 0;
    const float shared = w * h, all = a.width() * a.height() + b.width() * b.height() - shared;
    return all > 0 ? shared / all : 0;
}

float similarity(const std::string& a, const std::string& b) {
    const std::u32string x = decode(a), y = decode(b);
    if (x.empty() && y.empty()) return 1;
    std::vector<size_t> row(y.size() + 1);
    for (size_t j = 0; j <= y.size(); ++j) row[j] = j;
    for (size_t i = 1; i <= x.size(); ++i) {
        size_t diagonal = row[0];
        row[0] = i;
        for (size_t j = 1; j <= y.size(); ++j) {
            const size_t above = row[j];
            row[j] = std::min({row[j] + 1, row[j - 1] + 1, diagonal + (x[i - 1] == y[j - 1] ? 0 : 1)});
            diagonal = above;
        }
    }
    return 1.0f - static_cast<float>(row[y.size()]) / static_cast<float>(std::max(x.size(), y.size()));
}

Tracker::Tracker(TrackerOptions options) : options_(options) {}

std::vector<Track> Tracker::update(const std::vector<Block>& blocks, double time) {
    // Every plausible pairing, best first. A pair matches if it stayed put and
    // reads roughly the same, or moved but reads almost exactly the same.
    struct Pair { float score; size_t block, state; };
    std::vector<Pair> pairs;
    for (size_t b = 0; b < blocks.size(); ++b)
        for (size_t s = 0; s < live_.size(); ++s) {
            const Box &n = blocks[b].box, &o = live_[s].track.box;
            const float iou = overlap(n, o), sim = similarity(blocks[b].text, live_[s].track.text);
            const float ratio = o.height() > 0 ? n.height() / o.height() : 0;
            const bool sameSize = ratio > 0.6f && ratio < 1.6f;
            if ((iou > 0.3f && sim > 0.3f) || (sim > 0.8f && sameSize)) pairs.push_back({iou + sim, b, s});
        }
    std::stable_sort(pairs.begin(), pairs.end(), [](const Pair& p, const Pair& q) { return p.score > q.score; });

    std::vector<int> stateOf(blocks.size(), -1);
    std::vector<bool> taken(live_.size(), false);
    for (const auto& p : pairs)
        if (stateOf[p.block] < 0 && !taken[p.state]) { stateOf[p.block] = static_cast<int>(p.state); taken[p.state] = true; }

    for (size_t b = 0; b < blocks.size(); ++b) {
        const Block& block = blocks[b];
        if (block.text.empty()) continue;
        if (stateOf[b] < 0) {
            State fresh;
            fresh.track.id = next_++;
            fresh.track.box = block.box;
            fresh.track.firstSeen = time;
            live_.push_back(fresh);
            taken.push_back(true);
            stateOf[b] = static_cast<int>(live_.size() - 1);
        }
        State& s = live_[static_cast<size_t>(stateOf[b])];
        Track& t = s.track;
        if (t.hits > 0) {
            const float k = overlap(block.box, t.box) < 0.3f ? 1.0f : options_.smoothing;    // moved: jump
            t.box = {t.box.x0 + k * (block.box.x0 - t.box.x0), t.box.y0 + k * (block.box.y0 - t.box.y0),
                     t.box.x1 + k * (block.box.x1 - t.box.x1), t.box.y1 + k * (block.box.y1 - t.box.y1)};
        }
        t.lastSeen = time;
        ++t.hits;

        s.readings.push_back({block.text, block.confidence});
        if (s.readings.size() > options_.memory) s.readings.erase(s.readings.begin());
        // The vote: total confidence per reading. Ties go to the newest.
        std::map<std::string, std::pair<float, int>> votes;
        for (const auto& r : s.readings) { auto& v = votes[r.text]; v.first += std::max(r.confidence, 0.05f); ++v.second; }
        std::string best = s.readings.back().text;
        for (auto it = s.readings.rbegin(); it != s.readings.rend(); ++it)
            if (votes[it->text].first > votes[best].first) best = it->text;
        if (best != t.text) { t.text = best; ++t.version; }
        t.confidence = votes[best].first / static_cast<float>(votes[best].second);
        t.stable = votes[best].second >= options_.minAgreeing;
    }

    live_.erase(std::remove_if(live_.begin(), live_.end(), [&](const State& s) { return time - s.track.lastSeen > options_.maxAge; }),
                live_.end());
    std::vector<Track> out;
    for (const auto& s : live_) out.push_back(s.track);
    return out;
}

}
