#pragma once
#include "pt/Grouping.h"
#include <string>
#include <vector>

namespace pt {

// A sentence followed from frame to frame of the live camera. The reader gets
// a few letters wrong on some frames, so each track keeps the reading it has
// seen most often, and only counts as stable once readings agree.
struct Track {
    int id = 0;
    std::string text;            // the agreed reading
    int version = 0;             // goes up whenever the agreed reading changes
    float confidence = 0;        // average for the agreed reading
    Box box;                     // smoothed, so the painted text doesn't jitter
    double firstSeen = 0, lastSeen = 0;
    int hits = 0;                // frames it was seen in
    bool stable = false;         // the agreed reading was seen at least twice
};

struct TrackerOptions {
    double maxAge = 1.2;         // seconds a track survives unseen
    int minAgreeing = 2;
    float smoothing = 0.5f;      // 0 keeps the old box, 1 jumps to the new one
    size_t memory = 8;           // readings kept for the vote
};

class Tracker {
public:
    explicit Tracker(TrackerOptions options = {});
    // One frame's blocks, after groupLines. Returns the live tracks, oldest first.
    std::vector<Track> update(const std::vector<Block>& blocks, double time);

private:
    struct Reading { std::string text; float confidence; };
    struct State { Track track; std::vector<Reading> readings; };
    TrackerOptions options_;
    std::vector<State> live_;
    int next_ = 1;
};

float overlap(const Box& a, const Box& b);                    // intersection over union, 0 to 1
float similarity(const std::string& a, const std::string& b); // 1 is the same text, by edit distance

}
