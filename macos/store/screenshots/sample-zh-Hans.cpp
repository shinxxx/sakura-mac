// 统计单词出现次数的示例
#include <algorithm>
#include <cstdio>
#include <map>
#include <string>
#include <vector>

namespace sample {

/// 单词及其出现次数
struct WordCount {
    std::string word;
    int count = 0;
};

class TextStats {
public:
    // 把一行拆成单词并计数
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

    // 按出现次数从多到少返回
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
    int lineCount_ = 0;  // 已读取的行数
};

}  // namespace sample

int main() {
    sample::TextStats stats;
    stats.addLine("樱花 春天 樱花 编辑器");
    for (const auto& w : stats.topWords(3)) {
        printf("%s: %d\n", w.word.c_str(), w.count);
    }
    return 0;
}
