// 単語の出現回数を数えるサンプル
#include <algorithm>
#include <cstdio>
#include <map>
#include <string>
#include <vector>

namespace sample {

/// 単語と出現回数
struct WordCount {
    std::string word;
    int count = 0;
};

class TextStats {
public:
    // 1 行を単語に分けて数える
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

    // 多い順に上位の単語を返す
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
    int lineCount_ = 0;  // 読んだ行数
};

}  // namespace sample

int main() {
    sample::TextStats stats;
    stats.addLine("サクラ さくら サクラ 桜");
    for (const auto& w : stats.topWords(3)) {
        printf("%s: %d\n", w.word.c_str(), w.count);
    }
    return 0;
}
