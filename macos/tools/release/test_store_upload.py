#!/usr/bin/env python3
"""第 53 步：store_upload.py 的测试（不连 App Store Connect：用假的 API 记下发出的请求）。

  python3 macos/tools/release/test_store_upload.py
"""
import hashlib
import os
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import store_upload  # noqa: E402

BUNDLE = "com.hanagumo.texteditor"


class FakeASC:
    """App Store Connect 的假的 API。state 是 App Store Connect 上现在的资料"""

    def __init__(self, filled=None):
        self.requests = []
        self.state = filled or {}
        self.next_id = 100
        self.uploads = []

    def new_id(self):
        self.next_id += 1
        return str(self.next_id)

    def request(self, method, path, body=None, params=None):
        self.requests.append((method, path, body))
        # 年龄分级：PATCH 时缺少 required_age 的项目就像真的 API 一样 409（GET 不返回这些项目）
        if method == "PATCH" and path.startswith("/v1/ageRatingDeclarations/"):
            sent = body["data"]["attributes"]
            for key in self.state.get("required_age", []):
                if key not in sent:
                    raise SystemExit(f"App Store Connect API 出错（PATCH {path}，HTTP 409）：The provided entity is missing a "
                                     f"required attribute: You must provide a value for the attribute '{key}' with this request")
        if method == "GET":
            return self.respond(path, params or {})
        if method == "POST":
            kind = body["data"]["type"]
            item = {"id": self.new_id(), "type": kind, "attributes": dict(body["data"].get("attributes", {}))}
            if kind == "appScreenshots":
                item["attributes"]["uploadOperations"] = [
                    {"method": "PUT", "url": "https://upload.example/1", "offset": 0, "length": 3, "requestHeaders": []},
                    {"method": "PUT", "url": "https://upload.example/2", "offset": 3,
                     "length": item["attributes"]["fileSize"] - 3, "requestHeaders": []}]
            return {"data": item}
        return {}

    def get(self, path, **params):
        return self.request("GET", path, params=params)

    def post(self, path, body):
        return self.request("POST", path, body)

    def patch(self, path, body):
        return self.request("PATCH", path, body)

    def delete(self, path):
        return self.request("DELETE", path)

    def upload(self, method, url, data, headers):
        self.uploads.append((method, url, len(data)))

    def respond(self, path, params):
        s = self.state
        if path == "/v1/apps":
            return {"data": [{"id": "APP", "attributes": {"bundleId": BUNDLE, **s.get("app", {})}}]}
        if path == "/v1/apps/APP/appInfos":
            return {"data": [{"id": "INFO", "attributes": {"state": "PREPARE_FOR_SUBMISSION"},
                              "relationships": s.get("categories", {})}]}
        if path == "/v1/appInfos/INFO/appInfoLocalizations":
            return {"data": s.get("infoLocs", [])}
        if path == "/v1/appInfos/INFO/ageRatingDeclaration":
            return {"data": {"id": "AGE", "attributes": s.get("age", {"violenceRealistic": None, "gambling": None,
                                                                      "kidsAgeBand": None})}}
        if path == "/v1/apps/APP/appPriceSchedule":
            if "price" in s:
                return {"data": {"id": "PS", "relationships": {"manualPrices": {"data": [{"type": "appPrices", "id": "P"}]}}}}
            raise SystemExit("App Store Connect API 出错（GET x，HTTP 404）：none")
        if path == "/v1/appPriceSchedules/PS/manualPrices":
            return {"data": [], "included": [{"type": "appPricePoints", "attributes": {"customerPrice": s["price"]}}]}
        if path == "/v1/apps/APP/appPricePoints":
            return {"data": [{"id": "PP1", "attributes": {"customerPrice": "0.99"}},
                             {"id": "PP0", "attributes": {"customerPrice": "0.0"}}]}
        if path == "/v1/apps/APP/appAvailabilityV2":
            if s.get("availability"):
                return {"data": {"id": "AV"}}
            raise SystemExit("App Store Connect API 出错（GET x，HTTP 404）：none")
        if path == "/v1/territories":
            return {"data": [{"id": "USA"}, {"id": "JPN"}, {"id": "CHN"}]}
        if path == "/v1/apps/APP/appStoreVersions":
            return {"data": s.get("versions", [])}
        if path.endswith("/appStoreVersionLocalizations"):
            return {"data": s.get("versionLocs", [])}
        if path.endswith("/appScreenshotSets"):
            return {"data": s.get("sets", [])}
        if path.endswith("/appScreenshots"):
            return {"data": s.get("shots", [])}
        if path.endswith("/appStoreReviewDetail"):
            if "review" in s:
                return {"data": {"id": "RD", "attributes": s["review"]}}
            raise SystemExit("App Store Connect API 出错（GET x，HTTP 404）：none")
        raise AssertionError(f"没有准备的 GET {path}")


def writes(fake):
    return [(m, p) for m, p, _ in fake.requests if m != "GET"]


class StoreUploadTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.TemporaryDirectory()
        cls.shots = Path(cls.tmp.name)
        for locale in ["ja", "en-US", "zh-Hans"]:
            (cls.shots / locale).mkdir()
            for i, scene in enumerate(store_upload.SCENES_ORDER, 1):
                (cls.shots / locale / f"{i}-{scene}.png").write_bytes(f"png-{locale}-{scene}".encode())

    @classmethod
    def tearDownClass(cls):
        cls.tmp.cleanup()

    def local(self, shots=True):
        return store_upload.local_store(self.shots if shots else None)

    def filled_state(self, local):
        """仓库的资料已经全部放上去的状态"""
        cfg = local["config"]
        info_locs, version_locs = [], []
        for locale, data in local["locales"].items():
            info_locs.append({"id": f"IL-{locale}", "attributes": {"locale": locale, **data["info"]}})
            version_locs.append({"id": f"VL-{locale}", "attributes": {"locale": locale, **data["version"]}})
        state = {
            "app": {"primaryLocale": cfg["primaryLocale"], "contentRightsDeclaration": cfg["contentRightsDeclaration"]},
            "categories": {"primaryCategory": {"data": {"id": cfg["primaryCategory"]}},
                           "secondaryCategory": {"data": {"id": cfg["secondaryCategory"]}}},
            "infoLocs": info_locs,
            "age": {"violenceRealistic": "NONE", "gambling": False, "kidsAgeBand": None},
            "price": "0.0",
            "availability": True,
            "versions": [{"id": "V", "attributes": {"appVersionState": "PREPARE_FOR_SUBMISSION",
                                                    "versionString": local["versionString"], "copyright": cfg["copyright"]}}],
            "versionLocs": version_locs,
        }
        if local.get("reviewNotes"):
            state["review"] = {"notes": local["reviewNotes"], "demoAccountRequired": False}
        return state

    def test_local_store_reads_repository(self):
        local = self.local()
        self.assertEqual(set(local["locales"]), {"ja", "en-US", "zh-Hans"})
        ja = local["locales"]["ja"]
        self.assertEqual(ja["info"]["name"], store_upload.xcconfig_value("APP_DISPLAY_NAME"), "名字只用 App.xcconfig 的")
        self.assertIn("サクラエディタの公式版ではありません", ja["version"]["description"])
        self.assertTrue(ja["info"]["privacyPolicyUrl"].startswith("https://"))
        self.assertEqual([s["fileName"] for s in ja["screenshots"]],
                         ["1-editor.png", "2-outline.png", "3-find.png", "4-settings.png"])
        self.assertEqual(ja["screenshots"][0]["checksum"], hashlib.md5(b"png-ja-editor").hexdigest())

    def test_empty_app_dry_run_lists_everything_and_writes_nothing(self):
        fake = FakeASC({"versions": [{"id": "V", "attributes": {"appVersionState": "PREPARE_FOR_SUBMISSION",
                                                                 "versionString": "1.0"}}]})
        changes = store_upload.Sync(fake, self.local(), apply=False).run(BUNDLE)
        self.assertEqual(writes(fake), [], "dry-run / status は書かない")
        text = "\n".join(changes)
        for part in ["App 的", "分类", "ja：新建 App 信息", "年龄分级", "价格：免费", "销售范围", "版本：", "en-US：新建版本的语言",
                     "zh-Hans：截图 4 张"]:
            self.assertIn(part, text)

    def test_empty_app_upload(self):
        fake = FakeASC({"versions": [{"id": "V", "attributes": {"appVersionState": "PREPARE_FOR_SUBMISSION",
                                                                 "versionString": "1.0"}}]})
        store_upload.Sync(fake, self.local(), apply=True).run(BUNDLE)
        w = writes(fake)
        self.assertIn(("PATCH", "/v1/apps/APP"), w)
        self.assertIn(("PATCH", "/v1/appInfos/INFO"), w)
        self.assertEqual(w.count(("POST", "/v1/appInfoLocalizations")), 3)
        self.assertIn(("PATCH", "/v1/ageRatingDeclarations/AGE"), w)
        self.assertIn(("POST", "/v1/appPriceSchedules"), w)
        self.assertIn(("POST", "/v2/appAvailabilities"), w)
        self.assertIn(("PATCH", "/v1/appStoreVersions/V"), w)
        self.assertEqual(w.count(("POST", "/v1/appStoreVersionLocalizations")), 3)
        self.assertEqual(w.count(("POST", "/v1/appScreenshotSets")), 3)
        self.assertEqual(w.count(("POST", "/v1/appScreenshots")), 12)
        self.assertEqual(len([x for x in w if x[0] == "PATCH" and x[1].startswith("/v1/appScreenshots/")]), 12)
        self.assertEqual(len(fake.uploads), 24, "每张分两段上传")
        bodies = {(m, p): b for m, p, b in fake.requests if m != "GET"}
        age = bodies[("PATCH", "/v1/ageRatingDeclarations/AGE")]["data"]["attributes"]
        self.assertEqual(age, {"violenceRealistic": "NONE", "gambling": False, "socialMedia": False},
                         "返回的项目和必需的 socialMedia；kidsAgeBand 不动")
        price = bodies[("POST", "/v1/appPriceSchedules")]
        self.assertEqual(price["included"][0]["relationships"]["appPricePoint"]["data"]["id"], "PP0", "免费的价格点")
        version = bodies[("PATCH", "/v1/appStoreVersions/V")]["data"]["attributes"]
        self.assertEqual(version["versionString"], store_upload.xcconfig_value("MARKETING_VERSION"))
        # 不发送联系人等个人信息
        for m, p, b in fake.requests:
            self.assertNotIn("contactEmail", str(b))
        # 名字
        info_names = [b["data"]["attributes"]["name"] for m, p, b in fake.requests if p == "/v1/appInfoLocalizations"]
        self.assertEqual(set(info_names), {store_upload.xcconfig_value("APP_DISPLAY_NAME")})

    def test_age_rating_required_attributes(self):
        """2026-11-29：GET 不返回 socialMedia，PATCH 却要求（HTTP 409）。一定发 socialMedia；
        以后 Apple 再加知道的项目时，按错误信息补上「无」再发一次；不知道的项目照样报错"""
        fake = FakeASC({"required_age": ["socialMedia", "lootBox"]})
        sync = store_upload.Sync(fake, self.local(), apply=True)
        sync.sync_age_rating({"id": "INFO"})
        patches = [b for m, p, b in fake.requests if m == "PATCH" and p == "/v1/ageRatingDeclarations/AGE"]
        self.assertEqual(len(patches), 2, "lootBox が足りない 409 のあと 1 回だけ再送")
        self.assertEqual(patches[-1]["data"]["attributes"]["lootBox"], False)
        self.assertEqual(patches[-1]["data"]["attributes"]["socialMedia"], False)
        self.assertEqual(sum("年龄分级" in c for c in sync.changes), 1)
        # 知らない項目は推測しない
        fake = FakeASC({"required_age": ["somethingNew"]})
        with self.assertRaises(SystemExit):
            store_upload.Sync(fake, self.local(), apply=True).sync_age_rating({"id": "INFO"})
        # 全部「無」のとき（GET の項目が同じ）は何も送らない：status が一致する
        fake = FakeASC({"age": {"violenceRealistic": "NONE", "gambling": False}, "required_age": ["socialMedia"]})
        sync = store_upload.Sync(fake, self.local(), apply=True)
        sync.sync_age_rating({"id": "INFO"})
        self.assertEqual(writes(fake), [])

    def test_no_version_creates_one(self):
        fake = FakeASC({"versions": [{"id": "OLD", "attributes": {"appVersionState": "READY_FOR_DISTRIBUTION"}}]})
        changes = store_upload.Sync(fake, self.local(), apply=False).run(BUNDLE)
        self.assertTrue(any("新建准备提交的版本" in c for c in changes))
        fake = FakeASC({"versions": []})
        store_upload.Sync(fake, self.local(), apply=True).run(BUNDLE)
        self.assertIn(("POST", "/v1/appStoreVersions"), writes(fake))
        self.assertEqual(writes(fake).count(("POST", "/v1/appStoreVersionLocalizations")), 3)

    def test_everything_same_means_no_changes(self):
        local = self.local(shots=False)
        fake = FakeASC(self.filled_state(local))
        self.assertEqual(store_upload.Sync(fake, local, apply=False).run(BUNDLE), [])
        self.assertEqual(writes(fake), [])

    def test_screenshots_same_are_not_uploaded_again(self):
        local = self.local()
        state = self.filled_state(local)
        state["sets"] = [{"id": "SET", "attributes": {"screenshotDisplayType": "APP_DESKTOP"}}]
        state["shots"] = [{"id": f"S{i}", "attributes": {"fileName": s["fileName"], "sourceFileChecksum": s["checksum"]}}
                          for i, s in enumerate(local["locales"]["ja"]["screenshots"])]
        fake = FakeASC(state)
        changes = store_upload.Sync(fake, local, apply=True).run(BUNDLE)
        # ja は同じ；en-US・zh-Hans は（偽の API では同じ一覧を返すので）違う → 換える
        self.assertFalse(any(c.startswith("ja：截图") for c in changes))
        self.assertTrue(any(c.startswith("en-US：截图 4 张 → 4 张") for c in changes))
        self.assertIn(("DELETE", "/v1/appScreenshots/S0"), writes(fake))

    def test_changed_text_is_patched(self):
        local = self.local(shots=False)
        state = self.filled_state(local)
        state["versionLocs"][0]["attributes"]["keywords"] = "old"
        state["infoLocs"][1]["attributes"]["subtitle"] = "old"
        fake = FakeASC(state)
        changes = store_upload.Sync(fake, local, apply=True).run(BUNDLE)
        self.assertEqual(len(changes), 2, changes)
        bodies = [b for m, p, b in fake.requests if m == "PATCH"]
        self.assertEqual({tuple(b["data"]["attributes"]) for b in bodies}, {("keywords",), ("subtitle",)})

    def test_paid_price_is_reported_not_changed(self):
        local = self.local(shots=False)
        state = self.filled_state(local)
        state["price"] = "4.99"
        fake = FakeASC(state)
        changes = store_upload.Sync(fake, local, apply=True).run(BUNDLE)
        self.assertTrue(any("价格不是免费" in c for c in changes))
        self.assertEqual(writes(fake), [])

    def test_review_notes(self):
        local = self.local(shots=False)
        local["reviewNotes"] = "notes for review"
        state = self.filled_state(local)
        del state["review"]
        fake = FakeASC(state)
        store_upload.Sync(fake, local, apply=True).run(BUNDLE)
        body = next(b for m, p, b in fake.requests if p == "/v1/appStoreReviewDetails")
        self.assertEqual(body["data"]["attributes"], {"notes": "notes for review", "demoAccountRequired": False})
        fake = FakeASC(self.filled_state(local))
        self.assertEqual(store_upload.Sync(fake, local, apply=False).run(BUNDLE), [])
        # 仓库的 review-notes.txt 会被读进来
        self.assertIn("collects no data", self.local(shots=False)["reviewNotes"])

    def test_usage(self):
        self.assertEqual(store_upload.main([]), 2)
        self.assertEqual(store_upload.main(["unknown"]), 2)


if __name__ == "__main__":
    unittest.main()
