#include "pt/Transcript.h"
#include "pt/Tracking.h"
#include <algorithm>
#include <cmath>
#include <cstdio>

namespace pt {

namespace { constexpr double rejoin = 2.0; }

void Transcript::note(int track, double start, double end, const std::string& original, const std::string& translation) {
    if (original.empty()) return;
    if (!(end >= start)) end = start;

    // The latest entry for this track.
    for (auto it = all_.rbegin(); it != all_.rend(); ++it) {
        if (it->track != track) continue;
        if (it->original == original || similarity(it->original, original) > 0.6f) {
            it->original = original;
            if (!translation.empty()) it->translation = translation;
            it->start = std::min(it->start, start);
            it->end = std::max(it->end, end);
            return;
        }
        break;    // the track now shows something else: a new entry
    }
    for (auto& e : all_)
        if (e.original == original && start >= e.end - 0.001 && start - e.end <= rejoin) {
            e.track = track;
            e.end = std::max(e.end, end);
            if (!translation.empty()) e.translation = translation;
            return;
        }
    all_.push_back({track, start, end, original, translation});
}

std::vector<TranscriptEntry> Transcript::entries() const {
    auto out = all_;
    std::stable_sort(out.begin(), out.end(), [](const TranscriptEntry& a, const TranscriptEntry& b) { return a.start < b.start; });
    return out;
}

std::string timestamp(double seconds, bool subtitles) {
    if (!(seconds > 0)) seconds = 0;
    const long long ms = std::llround(seconds * 1000);
    const long long h = ms / 3600000, m = ms / 60000 % 60, s = ms / 1000 % 60, rest = ms % 1000;
    char buf[40];
    if (subtitles) std::snprintf(buf, sizeof buf, "%02lld:%02lld:%02lld,%03lld", h, m, s, rest);
    else if (h > 0) std::snprintf(buf, sizeof buf, "%lld:%02lld:%02lld.%lld", h, m, s, rest / 100);
    else std::snprintf(buf, sizeof buf, "%02lld:%02lld.%lld", m, s, rest / 100);
    return buf;
}

std::string Transcript::text() const {
    std::string out;
    for (const auto& e : entries()) {
        out += "[" + timestamp(e.start, false) + " – " + timestamp(e.end, false) + "] " + e.original + "\n";
        if (!e.translation.empty()) out += "    " + e.translation + "\n";
        out += "\n";
    }
    return out;
}

std::string Transcript::srt() const {
    std::string out;
    int n = 0;
    for (const auto& e : entries()) {
        const double end = std::max(e.end, e.start + 1.0);    // too short to read otherwise
        out += std::to_string(++n) + "\n" + timestamp(e.start, true) + " --> " + timestamp(end, true) + "\n";
        out += (e.translation.empty() ? e.original : e.translation) + "\n\n";
    }
    return out;
}

}
