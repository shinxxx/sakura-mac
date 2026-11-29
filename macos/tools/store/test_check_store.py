#!/usr/bin/env python3
"""第 54 步：审核备注的检查（check_store.check_review_notes）的测试。改动 review-notes.txt 的副本，确认问题能被找到。

  python3 macos/tools/store/test_check_store.py -v
"""
import shutil
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import check_store  # noqa: E402


class ReviewNotesTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.saved = check_store.STORE
        store = Path(self.tmp.name) / "store"
        shutil.copytree(self.saved, store)
        check_store.STORE = store
        self.notes = store / "review-notes.txt"
        self.original = self.notes.read_text(encoding="utf-8")

    def tearDown(self):
        check_store.STORE = self.saved
        self.tmp.cleanup()

    def problems_with(self, text):
        self.notes.write_text(text, encoding="utf-8")
        return check_store.check_review_notes()

    def test_repository_notes_pass(self):
        self.assertEqual(check_store.check_review_notes(), [])
        self.assertLessEqual(len(self.original.strip()), 4000)

    def test_missing_file(self):
        self.notes.unlink()
        self.assertTrue(any("不存在" in p for p in check_store.check_review_notes()))

    def test_too_long(self):
        self.assertTrue(any("超过 4000" in p for p in self.problems_with(self.original + "x" * 4000)))

    def test_required_topics(self):
        for phrase in check_store.REVIEW_NOTES_REQUIRED:
            problems = self.problems_with(self.original.replace(phrase, "…"))
            self.assertTrue(any(phrase in p for p in problems), phrase)

    def test_menu_item_must_exist_in_english_ui(self):
        problems = self.problems_with(self.original.replace('"Open..."', '"Open File..."'))
        self.assertIn("review-notes.txt：英文界面里没有「Open File...」", problems)

    def test_no_contact_information(self):
        for extra in ["Contact: someone@example.com", "Phone: +81 90 1234 5678"]:
            problems = self.problems_with(self.original + "\n" + extra)
            self.assertTrue(any("电话号码" in p for p in problems), extra)

    def test_english_only_and_no_other_platforms(self):
        self.assertTrue(any("英文" in p for p in self.problems_with(self.original + "\nテスト")))
        self.assertTrue(any("windows" in p for p in self.problems_with(self.original + "\nUnlike the Windows version")))


if __name__ == "__main__":
    unittest.main()
