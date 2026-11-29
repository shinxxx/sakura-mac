// Sample: count how often each word appears
#include <algorithm>
#include <cstdio>
#include <map>
#include <string>
#include <vector>

namespace sample {

/// A word and how many times it appears
struct WordCount {
    std::string word;
    int count = 0;
};

class TextStats {
public:
    // Split a line into words and count them
    void addLine(const std::string& line) {
        std::string word;
        for (char ch : line) {
            if (ch == ' ' || ch == '\t') {
                flush(word);
            } else {
                word += ch;
            }
        }
        flush(word);
        ++lineCount_;
    }

    // Return the most frequent words first
    std::vector<WordCount> topWords(size_t limit = 10) const {
        std::vector<WordCount> result;
        for (const auto& [word, count] : counts_) {
            result.push_back({word, count});
        }
        std::sort(result.begin(), result.end(),
                  [](const WordCount& a, const WordCount& b) { return a.count > b.count; });
        if (result.size() > limit) result.resize(limit);
        return result;
    }

    int lineCount() const { return lineCount_; }

private:
    void flush(std::string& word) {
        if (!word.empty()) {
            ++counts_[word];
            word.clear();
        }
    }

    std::map<std::string, int> counts_;
    int lineCount_ = 0;  // Lines read so far
};

}  // namespace sample

int main() {
    sample::TextStats stats;
    stats.addLine("the quick brown fox jumps over the lazy dog");
    for (const auto& w : stats.topWords(3)) {
        printf("%s: %d\n", w.word.c_str(), w.count);
    }
    return 0;
}
