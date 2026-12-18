#!/usr/bin/env python3
"""第 53 步：商店资料（macos/store）的自动检查。CI（ubuntu）和 run-tests.sh 都运行，不连网。

  python3 macos/tools/store/check_store.py        检查，有问题时打印出来并返回 1

检查的内容：
  - 每个语言都有 subtitle / keywords / promotional_text / description / screenshots 的文件，不是空的
  - App Store Connect 的字数限制：名字・副标题 30、关键词 100、宣传文本 170、说明 4000
  - 关键词：逗号分隔、逗号后没有空格、没有重复、不重复 App 的名字里的词
  - 名字（App.xcconfig 的 APP_DISPLAY_NAME）、副标题、关键词、截图的说明里没有价格的词；全部资料里没有别的平台的名字
  - 说明里写明是改变过的版本、不是官方版，写着 zlib（zlib 许可证的第 2 条）
  - 分类是 App Store 的分类，主分类与 Info.plist 的 LSApplicationCategoryType 相同
  - 隐私政策网址・支持网址指向本仓库（默认分支）里存在的文件；隐私政策与隐私清单（PrivacyInfo.xcprivacy）一致：不收集数据
  - 截图的说明的行数与 App 的截图场面（UITesting.storeScenes）的个数相同，每个界面测试的语言都有样本文件
  - 第 54 步：审核备注（review-notes.txt）：英文、4000 字以内；写明不是官方版、沙盒的限制、网络权限只给帮助（WKWebView）、
    宏是用户自己的（不下载代码）、不收集数据；写到的菜单项目是英文界面里真有的名字；不写联系人等个人信息、别的平台的名字
"""
import json
import plistlib
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
STORE = ROOT / "macos" / "store"
APP = ROOT / "macos" / "app"

LIMITS = {"subtitle": 30, "keywords": 100, "promotional_text": 170, "description": 4000}
FILES = ["subtitle", "keywords", "promotional_text", "description", "screenshots"]
# App Store Connect 的分类（appCategories 的 ID，macOS 用的）
CATEGORIES = {
    "BOOKS", "BUSINESS", "DEVELOPER_TOOLS", "EDUCATION", "ENTERTAINMENT", "FINANCE", "GAMES", "GRAPHICS_AND_DESIGN",
    "HEALTH_AND_FITNESS", "LIFESTYLE", "MEDICAL", "MUSIC", "NEWS", "PHOTO_AND_VIDEO", "PRODUCTIVITY", "REFERENCE",
    "SOCIAL_NETWORKING", "SPORTS", "TRAVEL", "UTILITIES", "WEATHER",
}
# Info.plist 的 LSApplicationCategoryType → App Store Connect 的分类
PLIST_CATEGORY = {
    "public.app-category.developer-tools": "DEVELOPER_TOOLS",
    "public.app-category.productivity": "PRODUCTIVITY",
    "public.app-category.utilities": "UTILITIES",
}
# 价格的词（名字・副标题・关键词・截图里不能写：App Store 审核指南 2.3.7）
PRICE_WORDS = ["free", "無料", "免费", "免費", "sale", "セール", "price", "价格"]
# 别的平台的名字（审核指南 2.3.10）
OTHER_PLATFORMS = ["android", "windows", "linux", "google play"]
# 说明里必须有的「不是官方版」的一句（zlib 许可证：改变过的版本要写明，不能冒充原版）
UNOFFICIAL = {
    "ja": "サクラエディタの公式版ではありません",
    "en-US": "It is not the official release of Sakura Editor",
    "zh-Hans": "不是 Sakura Editor 的官方版本",
}
# 隐私政策里「不收集」的一句
NO_COLLECTION = ["収集しません", "does not collect", "不收集"]
REPO_BLOB = "https://github.com/shinxxx/sakura-mac/blob/macos/"
# 界面测试的语言 → 商店的语言
TEST_LANGUAGES = {"ja": "ja", "en": "en-US", "zh-Hans": "zh-Hans"}


def xcconfig_value(key):
    for line in (APP / "Config" / "App.xcconfig").read_text(encoding="utf-8").splitlines():
        m = re.match(rf"\s*{key}\s*=\s*(.+?)\s*$", line)
        if m:
            return m.group(1)
    return None


def plist_category():
    text = (APP / "Config" / "Info.plist").read_text(encoding="utf-8")
    m = re.search(r"<key>LSApplicationCategoryType</key>\s*<string>([^<]+)</string>", text)
    return m.group(1) if m else None


def store_scenes():
    text = (APP / "Sources" / "UITesting.swift").read_text(encoding="utf-8")
    m = re.search(r"static let storeScenes = \[([^\]]*)\]", text)
    return re.findall(r'"([^"]+)"', m.group(1)) if m else []


def read(locale, name):
    path = STORE / locale / f"{name}.txt"
    return path.read_text(encoding="utf-8").strip() if path.exists() else None


# 审核备注里必须写的内容（审核员会问的地方）
REVIEW_NOTES_REQUIRED = {
    "not the official release": "不是官方版",
    "sandbox": "沙盒",
    "security-scoped bookmark": "沙盒下的文件访问",
    "edit and save shell scripts": "user-selected.executable 权限的理由（1.0.1，phase6-quarantine.md）",
    "network client": "网络权限的理由",
    "WKWebView": "网络权限的理由（帮助）",
    "makes no network connections": "App 不联网",
    "does not download, install or update any code": "不下载代码（审核指南 2.5.2）",
    "JavaScriptCore": "宏的执行方式",
    "collects no data": "隐私",
}
# 审核备注里写的菜单：「File > "Open..."」那样把项目的名字放在引号里，每个都要是英文界面里真有的名字
MENU_LINE = re.compile(r"\b(?:File|Edit|Search|Tool|Option|Window|Help) > |\(app menu\)|\bfile tree\b")


def english_ui_names():
    """英文界面的文字：原版英文语言包的字符串表 + Mac 版的 en.lproj/Localizable.strings"""
    names = set()
    rc = ROOT / "sakura_lang" / "sakura_rc_en-US.rc"
    raw = rc.read_bytes()
    text = raw.decode("utf-16") if raw[:2] in (b"\xff\xfe", b"\xfe\xff") else raw.decode("utf-8", "replace")
    for m in re.finditer(r'^\s+\w+\s+"((?:[^"]|"")*)"', text, re.M):
        names.add(m.group(1).replace("&", "").strip())
    strings = APP / "Resources" / "en.lproj" / "Localizable.strings"
    for m in re.finditer(r'^"(?:[^"\\]|\\.)*"\s*=\s*"((?:[^"\\]|\\.)*)";', strings.read_text(encoding="utf-8"), re.M):
        names.add(m.group(1).strip())
    return names


def check_review_notes():
    problems = []
    path = STORE / "review-notes.txt"
    if not path.exists():
        return ["review-notes.txt 不存在（第 54 步：审核备注）"]
    notes = path.read_text(encoding="utf-8").strip()
    if len(notes) > 4000:
        problems.append(f"review-notes.txt：{len(notes)} 个字，超过 4000")
    if any(ord(c) > 0x2FFF for c in notes):
        problems.append("review-notes.txt：审核员读英文，不要写日文・中文")
    for phrase, why in REVIEW_NOTES_REQUIRED.items():
        if phrase not in notes:
            problems.append(f"review-notes.txt：要写{why}（{phrase}）")
    for w in OTHER_PLATFORMS:
        if w in notes.lower():
            problems.append(f"review-notes.txt：不要写别的平台的名字（{w}）")
    if re.search(r"[\w.+-]+@[\w-]+\.[\w.]+", notes) or re.search(r"\+?\d[\d -]{8,}\d", notes):
        problems.append("review-notes.txt：不要写邮件地址・电话号码（联系人在网页上填，不放进仓库）")
    names = english_ui_names()
    menu_lines = [line for line in notes.splitlines() if MENU_LINE.search(line)]
    if not menu_lines:
        problems.append("review-notes.txt：没有写怎么试（菜单的项目）")
    for line in menu_lines:
        for item in re.findall(r'"([^"]+)"', line):
            if item not in names:
                problems.append(f"review-notes.txt：英文界面里没有「{item}」")
    return problems


# 原版的产品名（App 的名字里不能用：App 审核指南 4.1(c)「未经对方同意，不能在 App 的名字・图标里用别的开发者的产品名」。
# 2026-12-17 用户决定用自己的名字 Sakura Note。说明的正文里照实写「移植自サクラエディタ」不受影响）
ORIGINAL_PRODUCT_NAMES = ["sakura editor", "sakuraeditor", "サクラエディタ", "さくらエディタ", "樱花编辑器"]


def check_app_name(name):
    """App 的名字的问题（空就是没有问题）"""
    problems = []
    squeezed = re.sub(r"[\s\-_]+", " ", name.lower())
    for original in ORIGINAL_PRODUCT_NAMES:
        if original in squeezed or original.replace(" ", "") in squeezed.replace(" ", ""):
            problems.append(f"App 的名字（APP_DISPLAY_NAME）里不能用原版的产品名（{original}）：{name!r}")
            break
    return problems


def check(store_dir=None):
    """问题的一览（空就是没有问题）"""
    problems = []
    config = json.loads((STORE / "store.json").read_text(encoding="utf-8"))
    locales = config.get("locales", [])
    name = xcconfig_value("APP_DISPLAY_NAME") or ""
    if not name or len(name) > 30:
        problems.append(f"App 的名字（APP_DISPLAY_NAME）应该是 1〜30 个字：{name!r}")
    problems += check_app_name(name)
    name_words = {w.lower() for w in re.split(r"\W+", name) if w}
    if config.get("primaryLocale") not in locales:
        problems.append("primaryLocale 不在 locales 里")
    if set(locales) != set(TEST_LANGUAGES.values()):
        problems.append(f"商店的语言 {locales} 与 App 的语言（{sorted(TEST_LANGUAGES.values())}）不同")

    scenes = store_scenes()
    if not scenes:
        problems.append("UITesting.swift 里找不到 storeScenes")
    for locale in locales:
        texts = {}
        for f in FILES:
            t = read(locale, f)
            if not t:
                problems.append(f"{locale}/{f}.txt 不存在或是空的")
                continue
            texts[f] = t
            limit = LIMITS.get(f)
            if limit and len(t) > limit:
                problems.append(f"{locale}/{f}.txt：{len(t)} 个字，超过 {limit}")
        if "keywords" in texts:
            kw = texts["keywords"]
            words = kw.split(",")
            if any(w != w.strip() or not w for w in words):
                problems.append(f"{locale}/keywords.txt：逗号前后不要空格，不要空的词")
            lower = [w.strip().lower() for w in words]
            if len(set(lower)) != len(lower):
                problems.append(f"{locale}/keywords.txt：有重复的词")
            dup = [w for w in lower if w in name_words]
            if dup:
                problems.append(f"{locale}/keywords.txt：App 的名字里已经有的词不用再写：{dup}")
        for f in ["subtitle", "keywords", "screenshots"]:
            t = texts.get(f, "").lower()
            for w in PRICE_WORDS:
                if w in t:
                    problems.append(f"{locale}/{f}.txt：不要写价格的词（{w}）")
        for f, t in texts.items():
            for w in OTHER_PLATFORMS:
                if w in t.lower():
                    problems.append(f"{locale}/{f}.txt：不要写别的平台的名字（{w}）")
        desc = texts.get("description", "")
        if UNOFFICIAL.get(locale, "\0") not in desc:
            problems.append(f"{locale}/description.txt：要写明不是官方版（{UNOFFICIAL.get(locale)}）")
        if "zlib" not in desc:
            problems.append(f"{locale}/description.txt：要写 zlib 许可证")
        if "screenshots" in texts:
            lines = [l for l in texts["screenshots"].splitlines() if l.strip()]
            if len(lines) != len(scenes):
                problems.append(f"{locale}/screenshots.txt：{len(lines)} 行，截图的场面是 {len(scenes)} 个（{scenes}）")
            for l in lines:
                if len(l) > 45:
                    problems.append(f"{locale}/screenshots.txt：说明太长（{len(l)} 字）：{l}")
    for w in PRICE_WORDS:
        if w in name.lower():
            problems.append(f"App 的名字里不要写价格的词（{w}）")

    for key in ["primaryCategory", "secondaryCategory"]:
        if config.get(key) not in CATEGORIES:
            problems.append(f"store.json 的 {key} 不是 App Store 的分类：{config.get(key)}")
    if config.get("primaryCategory") == config.get("secondaryCategory"):
        problems.append("主分类和副分类相同")
    if PLIST_CATEGORY.get(plist_category() or "") != config.get("primaryCategory"):
        problems.append(f"主分类 {config.get('primaryCategory')} 与 Info.plist 的 {plist_category()} 不一致")
    if config.get("price") != "free":
        problems.append("price 现在只支持 free")

    for key in ["privacyPolicyUrl", "supportUrl"]:
        url = config.get(key, "")
        if not url.startswith(REPO_BLOB):
            problems.append(f"store.json 的 {key} 应该指向本仓库的默认分支（{REPO_BLOB}…）：{url}")
            continue
        if not (ROOT / url[len(REPO_BLOB):]).is_file():
            problems.append(f"{key} 指向的文件不存在：{url[len(REPO_BLOB):]}")

    policy_path = STORE / "privacy-policy.md"
    policy = policy_path.read_text(encoding="utf-8") if policy_path.exists() else ""
    manifest = plistlib.loads((APP / "Resources" / "PrivacyInfo.xcprivacy").read_bytes())
    collects = bool(manifest.get("NSPrivacyCollectedDataTypes")) or manifest.get("NSPrivacyTracking")
    if collects:
        problems.append("隐私清单申报了收集数据或跟踪：隐私政策和 App 隐私标签也要改")
    for phrase in NO_COLLECTION:
        if phrase not in policy:
            problems.append(f"隐私政策里没有「{phrase}」")
    for heading in ["## 日本語", "## English", "## 简体中文"]:
        for path in [policy_path, STORE / "support.md"]:
            if heading not in (path.read_text(encoding="utf-8") if path.exists() else ""):
                problems.append(f"{path.name} 没有「{heading}」")
    support = (STORE / "support.md").read_text(encoding="utf-8") if (STORE / "support.md").exists() else ""
    if "https://github.com/shinxxx/sakura-mac/issues" not in support:
        problems.append("support.md 里没有问题反馈（Issues）的链接")

    for language in TEST_LANGUAGES:
        sample = STORE / "screenshots" / f"sample-{language}.cpp"
        if not sample.is_file():
            problems.append(f"截图用的样本不存在：{sample.relative_to(ROOT)}")
    problems += check_review_notes()
    return problems


def main():
    problems = check()
    if problems:
        for p in problems:
            print("NG", p)
        return 1
    print("商店资料：没有问题")
    return 0


if __name__ == "__main__":
    sys.exit(main())
