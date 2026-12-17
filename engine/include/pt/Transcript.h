#pragma once
#include <string>
#include <vector>

namespace pt {

struct TranscriptEntry {
    int track = 0;
    double start = 0, end = 0;    // seconds from the start of the recording
    std::string original, translation;
};

// Everything that was on screen while recording, in order, with times.
class Transcript {
public:
    // Adds or extends the entry for a track. A better reading of the same
    // words replaces the old one. The same words coming back within two
    // seconds, after the reader lost them for a moment, extend the old entry.
    void note(int track, double start, double end, const std::string& original, const std::string& translation);

    std::vector<TranscriptEntry> entries() const;    // by start time
    std::string text() const;                        // for reading: [00:03.2 – 00:07.9] then both texts
    std::string srt() const;                         // subtitles, which video players show over the video

private:
    std::vector<TranscriptEntry> all_;
};

// 75.25 seconds: "01:15.2", or "00:01:15,250" for subtitles. Hours appear when needed.
std::string timestamp(double seconds, bool subtitles);

}
