#!/usr/bin/env python3
"""第 54 步：审核备注的检查（check_store.check_review_notes）的测试。改动 review-notes.txt 的副本，确认问题能被找到。

  python3 macos/tools/store/test_check_store.py -v
"""
import shutil
import sys
import tempfile
import subprocess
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


class AppNameTests(unittest.TestCase):
    """2026-12-17 改名：App 的名字・图标不用原版的（App 审核指南 4.1(c)）。"""

    def test_repository_name_passes(self):
        name = check_store.xcconfig_value("APP_DISPLAY_NAME")
        self.assertEqual(name, "Sakura Note")
        self.assertEqual(check_store.check_app_name(name), [])

    def test_original_product_name_is_rejected(self):
        for name in ["Sakura Editor for Mac", "SakuraEditor", "Sakura-Editor Pro", "sakura  editor", "サクラエディタ Mac", "樱花编辑器"]:
            self.assertTrue(check_store.check_app_name(name), name)

    def test_names_with_sakura_alone_pass(self):
        for name in ["Sakura Note", "Sakura Port", "Sakurairo"]:
            self.assertEqual(check_store.check_app_name(name), [], name)

    def test_icon_is_not_made_from_the_original_icon(self):
        root = Path(__file__).resolve().parents[3]
        source = (root / "macos" / "tools" / "icon" / "make_app_icon.py").read_text(encoding="utf-8")
        self.assertNotIn("icon_std", source, "图标不从原版的图标（icon_std.ico）生成")
        self.assertNotIn(".ico", source)

    def test_old_name_is_gone(self):
        """旧的名字只留在改名的说明・历史的记录・安装脚本（删旧版）里。"""
        root = Path(__file__).resolve().parents[3]
        allowed = {"macos/tools/install-app.sh", "macos/tools/run-tests.sh", "macos/tools/store/test_check_store.py",
                   "macos/docs/phase6-rename.md", "macos/docs/phase4-store.md", "macos/docs/phase2-release.md",
                   "macos/docs/phase5-step64.md", "macos/docs/phase5-step64-diff.csv"}
        # 只看 git 管理的文件（Mac 上的构建产物文件夹里留着旧的名字，不算）
        listed = subprocess.run(["git", "-C", str(root), "ls-files", "-z", "--", "macos", ".github/workflows"],
                                capture_output=True, check=True).stdout.decode("utf-8").split("\0")
        self.assertGreater(len(listed), 100)
        found = []
        for rel in listed:
            path = root / rel
            if not rel or rel in allowed or not path.is_file():
                continue
            if path.suffix.lower() in {".png", ".ttf", ".bmp", ".ico", ".jpg", ".car", ".bin", ".dat"}:
                continue
            try:
                text = path.read_text(encoding="utf-8")
            except (UnicodeDecodeError, OSError):
                continue
            if "Sakura Editor for Mac" in text:
                found.append(rel)
        self.assertEqual(found, [])


if __name__ == "__main__":
    unittest.main()
