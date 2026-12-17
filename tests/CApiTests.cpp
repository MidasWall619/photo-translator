#include "pt/pt.h"
#include <iostream>
#include <string>
#include <vector>

extern "C" int pt_header_is_c(void);

static int failures = 0;
#define CHECK(x) do { if (!(x)) { ++failures; std::cerr << __FILE__ << ":" << __LINE__ << ": " #x "\n"; } } while (0)

// Takes ownership of a returned string.
static std::string take(char* s) { std::string out = s ? s : "(null)"; pt_free(s); return out; }

static float halfEm(const char* text, float size, void* context) {
    ++*static_cast<int*>(context);
    return static_cast<float>(std::string(text).size()) * size * .5f;
}

int main() {
    CHECK(pt_header_is_c());

    const std::vector<pt_line> lines = {{"amueblado", .8f, {100, 185, 720, 255}}, {"Se alquila piso", .98f, {100, 100, 700, 170}}, {nullptr, 1, {0, 0, 1, 1}}};
    CHECK(take(pt_group_lines(lines.data(), lines.size())) ==
          R"([{"text":"Se alquila piso amueblado","confidence":0.8,"box":[100,100,720,255],"vertical":false,"lines":[1,0]}])");
    CHECK(take(pt_group_lines(nullptr, 3)) == "[]");
    CHECK(take(pt_group_lines(std::vector<pt_line>{{"say \"hi\"\\\n", 1, {0, 0, 9, 9}}}.data(), 1)).find(R"("say \"hi\"\\")") != std::string::npos);
    CHECK(take(pt_group_lines(std::vector<pt_line>{{"\xE7\x8C", 1, {0, 0, 9, 9}}}.data(), 1)).find("\xEF\xBF\xBD") != std::string::npos);

    int calls = 0;
    const std::string fit = take(pt_fit_text("Free noodle refill", 300, 150, 10, halfEm, &calls));
    CHECK(calls > 0 && fit.find(R"("fits":true)") != std::string::npos && fit.find(R"("rotated":false)") != std::string::npos);
    CHECK(take(pt_fit_text("x", 100, 100, 8, nullptr, nullptr)) == R"({"lines":[],"size":0,"rotated":false,"fits":false})");

    CHECK(take(pt_check_translation("700 €", "seven hundred")) == R"({"missingNumbers":["700"],"repeats":false,"tooLong":false,"any":true})");
    CHECK(take(pt_check_translation(nullptr, nullptr)).find(R"("any":false)") != std::string::npos);

    const std::string runes = take(pt_read_runes("ᚼᛏ"));
    CHECK(runes == R"({"plain":"ht","letters":[{"source":"ᚼ","readings":["h"]},{"source":"ᛏ","readings":["t","d"]}]})");

    const std::string langs = take(pt_languages());
    CHECK(langs.front() == '[' && langs.find(R"({"id":"hebrew","name":"Hebrew","readers":["Tesseract"])") != std::string::npos);

    std::vector<uint8_t> white(40 * 10 * 4, 255);
    const pt_colours c = pt_sign_colours(white.data(), 40, 10, 160, {0, 0, 40, 10});
    CHECK(c.paper.r == 255 && pt_contrast(c.ink, c.paper) >= 4.5);

    CHECK(pt_similarity("Ausgang", "Ausgang") == 1 && pt_similarity("Ausgang", nullptr) == 0 && pt_similarity("Ausgang", "Ausqang") > .8);

    pt_tracker* tracker = pt_tracker_new();
    const std::vector<pt_line> frame = {{"Ausgang", .9f, {100, 100, 300, 140}}};
    take(pt_tracker_update(tracker, frame.data(), frame.size(), 1000.25));
    const std::string tracks = take(pt_tracker_update(tracker, frame.data(), frame.size(), 1000.5));
    CHECK(tracks == R"([{"id":1,"text":"Ausgang","version":1,"confidence":0.9,"box":[100,100,300,140],"firstSeen":1000.25,"lastSeen":1000.5,"hits":2,"stable":true}])");
    CHECK(take(pt_tracker_update(tracker, nullptr, 0, 1010)) == "[]");
    pt_tracker_free(tracker);
    CHECK(take(pt_tracker_update(nullptr, frame.data(), 1, 0)) == "[]");

    pt_transcript* transcript = pt_transcript_new();
    pt_transcript_note(transcript, 1, 3.2, 7.9, "Ausgang", "Exit");
    pt_transcript_note(transcript, 2, 1, 2, "Gleis", nullptr);
    CHECK(take(pt_transcript_json(transcript)) ==
          R"([{"track":2,"start":1,"end":2,"original":"Gleis","translation":""},{"track":1,"start":3.2,"end":7.9,"original":"Ausgang","translation":"Exit"}])");
    CHECK(take(pt_transcript_text(transcript)).find("[00:03.2 – 00:07.9] Ausgang") != std::string::npos);
    CHECK(take(pt_transcript_srt(transcript)).find("2\n00:00:03,200 --> 00:00:07,900\nExit") != std::string::npos);
    pt_transcript_free(transcript);
    CHECK(take(pt_transcript_srt(nullptr)).empty());

    std::cout << (failures ? "FAILED: " + std::to_string(failures) : "All C interface tests passed") << "\n";
    return failures != 0;
}
