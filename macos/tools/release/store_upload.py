#!/usr/bin/env python3
"""第 53 步：把商店资料（macos/store）放到 App Store Connect（用 API 密钥，不用 Apple ID 的密码）。

  store_upload.py status   [截图的文件夹]   只读：比较 App Store Connect 上的资料和仓库里的，打印不同的地方（全部相同时返回 0，有不同时返回 1）
  store_upload.py upload   [截图的文件夹]   把不同的地方改成仓库里的（App Store Connect 的资料提交审核之前可以随时再改）
  store_upload.py dry-run  [截图的文件夹]   打印 upload 要改的地方，不改

截图的文件夹是 compose_screenshots 的输出（<语言>/<序号>-<场面>.png）。不指定时不比较、不上传截图。
环境变量 ASC_KEY_ID、ASC_ISSUER_ID、ASC_KEY_PATH（store.sh 从 ~/.config/sakura-mac/signing.env 读进来），BUNDLE_ID。

放上去的东西：
  - App：主要语言、内容版权（不用第三方的内容）
  - App 信息：主分类・副分类；各语言的名字（App.xcconfig 的 APP_DISPLAY_NAME）、副标题、隐私政策网址
  - 年龄分级：全部「无」（文本编辑器，没有那些内容）
  - 价格：免费；销售范围：所有国家和地区（还没有设置时）
  - 准备提交的版本（没有时建）：版本号（App.xcconfig 的 MARKETING_VERSION）、版权；各语言的说明、关键词、宣传文本、支持网址、营销网址
  - 截图（Mac 用，APP_DESKTOP）：与仓库的图不同时全部换掉
  - 审核信息的备注（macos/store/review-notes.txt 有时。第 54 步）：联系人的姓名・电话・邮件不放进仓库，在网页上填

App 隐私标签（「不收集数据」）没有 API，在网页上填（macos/docs/phase4-privacy.md）。
"""
import hashlib
import json
import os
import re
import sys
from pathlib import Path

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import asc  # noqa: E402

ROOT = Path(__file__).resolve().parents[3]
STORE = ROOT / "macos" / "store"
SCENES_ORDER = ["editor", "outline", "find", "settings"]

# 可以修改的版本的状态（提交审核之前、被拒以后）
EDITABLE_VERSION_STATES = {"PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED", "METADATA_REJECTED",
                           "INVALID_BINARY"}
DONE_APP_INFO_STATES = {"READY_FOR_DISTRIBUTION", "REPLACED_WITH_NEW_INFO", "READY_FOR_SALE"}

# 年龄分级：程度的项目是 NONE，有无的项目是 false（只发 App Store Connect 返回的项目，项目以后有增减也不出错）
AGE_RATING_NONE = {
    "alcoholTobaccoOrDrugUseOrReferences", "contests", "gamblingSimulated", "gunsOrOtherWeapons",
    "medicalOrTreatmentInformation", "profanityOrCrudeHumor", "sexualContentGraphicAndNudity", "sexualContentOrNudity",
    "horrorOrFearThemes", "matureOrSuggestiveThemes", "violenceCartoonOrFantasy", "violenceRealistic",
    "violenceRealisticProlongedGraphicOrSadistic",
}
AGE_RATING_FALSE = {
    "gambling", "unrestrictedWebAccess", "lootBox", "messagingAndChat", "parentalControls", "ageAssurance",
    "userGeneratedContent", "advertising", "healthOrWellnessTopics", "gamblingAndContests", "seventeenPlus",
    "socialMedia",
}
# 改年龄分级时一定要发的项目（GET 不返回，PATCH 却要求：2026-11-29「You must provide a value for the attribute 'socialMedia'」）
AGE_RATING_REQUIRED = {"socialMedia": False}


def xcconfig_value(key):
    for line in (ROOT / "macos" / "app" / "Config" / "App.xcconfig").read_text(encoding="utf-8").splitlines():
        m = re.match(rf"\s*{key}\s*=\s*(.+?)\s*$", line)
        if m:
            return m.group(1)
    raise SystemExit(f"App.xcconfig 里没有 {key}")


def local_store(screenshots_dir=None):
    """仓库里的商店资料"""
    config = json.loads((STORE / "store.json").read_text(encoding="utf-8"))
    name = xcconfig_value("APP_DISPLAY_NAME")
    locales = {}
    for locale in config["locales"]:
        def read(f):
            return (STORE / locale / f"{f}.txt").read_text(encoding="utf-8").strip()
        shots = []
        if screenshots_dir:
            d = Path(screenshots_dir) / locale
            files = sorted(d.glob("*.png"), key=lambda p: p.name) if d.is_dir() else []
            shots = [{"fileName": p.name, "path": str(p), "fileSize": p.stat().st_size,
                      "checksum": hashlib.md5(p.read_bytes()).hexdigest()} for p in files]
        locales[locale] = {
            "info": {"name": name, "subtitle": read("subtitle"), "privacyPolicyUrl": config["privacyPolicyUrl"]},
            "version": {"description": read("description"), "keywords": read("keywords"),
                        "promotionalText": read("promotional_text"), "supportUrl": config["supportUrl"],
                        "marketingUrl": config["marketingUrl"]},
            "screenshots": shots,
        }
    notes_path = STORE / "review-notes.txt"
    return {
        "config": config,
        "versionString": xcconfig_value("MARKETING_VERSION"),
        "locales": locales,
        "reviewNotes": notes_path.read_text(encoding="utf-8").strip() if notes_path.exists() else None,
        "screenshots": bool(screenshots_dir),
    }


def get_optional(c, path, **params):
    """没有时（404）返回 None"""
    try:
        return c.get(path, **params)
    except SystemExit as e:
        if "HTTP 404" in str(e):
            return None
        raise


def ref(kind, id_):
    return {"data": {"type": kind, "id": id_}}


class Sync:
    """比较、修改。apply=False 时只记下要改的地方（self.changes）"""

    def __init__(self, c, local, apply):
        self.c, self.local, self.apply = c, local, apply
        self.changes = []

    def change(self, text, method=None, path=None, body=None):
        self.changes.append(text)
        print(("修改：" if self.apply else "不同：") + text, flush=True)
        if self.apply and method:
            return self.c.request(method, path, body=body)
        return None

    @staticmethod
    def diff(remote, wanted):
        return {k: v for k, v in wanted.items() if (remote or {}).get(k) != v}

    def run(self, bundle_id):
        app = asc.find_app(self.c, bundle_id)
        if not app:
            raise SystemExit(f"App Store Connect 里没有 Bundle ID 是 {bundle_id} 的 App 记录")
        self.app_id = app["id"]
        cfg = self.local["config"]
        self.sync_app(app, cfg)
        info = self.sync_app_info(cfg)
        if info:
            self.sync_age_rating(info)
        self.sync_price()
        self.sync_availability()
        version = self.sync_version(cfg)
        if version:
            self.sync_version_localizations(version)
            if self.local["reviewNotes"] is not None:
                self.sync_review_detail(version)
        return self.changes

    # App
    def sync_app(self, app, cfg):
        wanted = {"primaryLocale": cfg["primaryLocale"], "contentRightsDeclaration": cfg["contentRightsDeclaration"]}
        d = self.diff(app["attributes"], wanted)
        if d:
            self.change(f"App 的 {', '.join(d)} → {d}", "PATCH", f"/v1/apps/{self.app_id}",
                        {"data": {"type": "apps", "id": self.app_id, "attributes": d}})

    # App 信息（分类、名字、副标题、隐私政策网址）
    def sync_app_info(self, cfg):
        infos = self.c.get(f"/v1/apps/{self.app_id}/appInfos", include="primaryCategory,secondaryCategory").get("data", [])
        editable = [i for i in infos
                    if (i["attributes"].get("state") or i["attributes"].get("appStoreState")) not in DONE_APP_INFO_STATES]
        if not editable:
            print("App 信息：没有可以修改的（已经上架、等待审核中等），跳过")
            return None
        info = editable[0]
        rel = info.get("relationships", {})
        current = {k: ((rel.get(k) or {}).get("data") or {}).get("id") for k in ["primaryCategory", "secondaryCategory"]}
        wanted = {"primaryCategory": cfg["primaryCategory"], "secondaryCategory": cfg["secondaryCategory"]}
        d = self.diff(current, wanted)
        if d:
            self.change(f"分类 {current} → {wanted}", "PATCH", f"/v1/appInfos/{info['id']}",
                        {"data": {"type": "appInfos", "id": info["id"],
                                  "relationships": {k: ref("appCategories", v) for k, v in wanted.items()}}})
        locs = {l["attributes"]["locale"]: l for l in
                self.c.get(f"/v1/appInfos/{info['id']}/appInfoLocalizations", limit=50).get("data", [])}
        for locale, data in self.local["locales"].items():
            have = locs.get(locale)
            if not have:
                self.change(f"{locale}：新建 App 信息的语言（名字・副标题・隐私政策网址）", "POST", "/v1/appInfoLocalizations",
                            {"data": {"type": "appInfoLocalizations", "attributes": {"locale": locale, **data["info"]},
                                      "relationships": {"appInfo": ref("appInfos", info["id"])}}})
                continue
            d = self.diff(have["attributes"], data["info"])
            if d:
                self.change(f"{locale}：{', '.join(d)}", "PATCH", f"/v1/appInfoLocalizations/{have['id']}",
                            {"data": {"type": "appInfoLocalizations", "id": have["id"], "attributes": d}})
        return info

    def sync_age_rating(self, info):
        got = get_optional(self.c, f"/v1/appInfos/{info['id']}/ageRatingDeclaration")
        if not got or not got.get("data"):
            print("年龄分级：App Store Connect 没有返回，跳过")
            return
        decl = got["data"]
        attrs = decl.get("attributes", {})
        wanted = {}
        for k in attrs:
            if k in AGE_RATING_NONE:
                wanted[k] = "NONE"
            elif k in AGE_RATING_FALSE:
                wanted[k] = False
        d = self.diff(attrs, wanted)
        if d:
            body = dict(d)
            for k, v in AGE_RATING_REQUIRED.items():
                body.setdefault(k, v)
            # 还缺别的必需项目时（Apple 以后加的）：是知道的项目就补上「无」再发一次
            for _ in range(5):
                try:
                    self.change(f"年龄分级：{len(d)} 项改成「无」", "PATCH", f"/v1/ageRatingDeclarations/{decl['id']}",
                                {"data": {"type": "ageRatingDeclarations", "id": decl["id"], "attributes": body}})
                    break
                except SystemExit as e:
                    m = re.search(r"provide a value for the attribute '(\w+)'", str(e))
                    key = m.group(1) if m else None
                    if key in body or not (key in AGE_RATING_NONE or key in AGE_RATING_FALSE):
                        raise
                    body[key] = "NONE" if key in AGE_RATING_NONE else False
                    self.changes.pop()
                    print(f"年龄分级：App Store Connect 要求「{key}」，补上「无」再发一次", flush=True)

    def sync_price(self):
        if self.local["config"].get("price") != "free":
            return
        schedule = get_optional(self.c, f"/v1/apps/{self.app_id}/appPriceSchedule", include="manualPrices")
        if schedule and schedule.get("data"):
            prices = ((schedule["data"].get("relationships") or {}).get("manualPrices") or {}).get("data")
            if prices:
                # 已经设置了价格：免费以外时只报告（改价格请在网页上确认）
                points = get_optional(self.c, f"/v1/appPriceSchedules/{schedule['data']['id']}/manualPrices",
                                      include="appPricePoint", limit=5) or {}
                included = points.get("included", [])
                if any((p.get("attributes") or {}).get("customerPrice") not in ("0", "0.0", "0.00") for p in included):
                    self.changes.append("价格不是免费（没有自动修改，请在网页的「价格与销售范围」确认）")
                    print("不同：价格不是免费（没有自动修改）")
                return
        points = self.c.get(f"/v1/apps/{self.app_id}/appPricePoints", **{"filter[territory]": "USA", "limit": 200})
        free = next((p for p in points.get("data", [])
                     if p["attributes"].get("customerPrice") in ("0", "0.0", "0.00")), None)
        if not free:
            raise SystemExit("找不到免费的价格点")
        self.change("价格：免费", "POST", "/v1/appPriceSchedules", {
            "data": {"type": "appPriceSchedules", "relationships": {
                "app": ref("apps", self.app_id), "baseTerritory": ref("territories", "USA"),
                "manualPrices": {"data": [{"type": "appPrices", "id": "${free}"}]}}},
            "included": [{"type": "appPrices", "id": "${free}", "attributes": {"startDate": None},
                          "relationships": {"appPricePoint": ref("appPricePoints", free["id"])}}]})

    def sync_availability(self):
        if not self.local["config"].get("availableInAllTerritories"):
            return
        have = get_optional(self.c, f"/v1/apps/{self.app_id}/appAvailabilityV2")
        if have and have.get("data"):
            return	# 已经设置了销售范围：不改（以后的修改在网页上）
        territories = self.c.get("/v1/territories", limit=200).get("data", [])
        ids = [t["id"] for t in territories]
        self.change(f"销售范围：所有国家和地区（{len(ids)} 个）", "POST", "/v2/appAvailabilities", {
            "data": {"type": "appAvailabilities", "attributes": {"availableInNewTerritories": True},
                     "relationships": {"app": ref("apps", self.app_id), "territoryAvailabilities": {
                         "data": [{"type": "territoryAvailabilities", "id": f"${{{t}}}"} for t in ids]}}},
            "included": [{"type": "territoryAvailabilities", "id": f"${{{t}}}", "attributes": {"available": True},
                          "relationships": {"territory": ref("territories", t)}} for t in ids]})

    # 准备提交的版本
    def sync_version(self, cfg):
        versions = self.c.get(f"/v1/apps/{self.app_id}/appStoreVersions",
                              **{"filter[platform]": "MAC_OS", "limit": 20}).get("data", [])

        def state(v):
            return v["attributes"].get("appVersionState") or v["attributes"].get("appStoreState")
        editable = [v for v in versions if state(v) in EDITABLE_VERSION_STATES or
                    v["attributes"].get("appStoreState") in EDITABLE_VERSION_STATES]
        wanted = {"versionString": self.local["versionString"], "copyright": cfg["copyright"]}
        if not editable:
            created = self.change(f"新建准备提交的版本 {wanted['versionString']}", "POST", "/v1/appStoreVersions", {
                "data": {"type": "appStoreVersions", "attributes": {"platform": "MAC_OS", **wanted},
                         "relationships": {"app": ref("apps", self.app_id)}}})
            if not created:
                print("（版本建好以后再比较说明、截图）")
                return None
            return created["data"]
        version = editable[0]
        d = self.diff(version["attributes"], wanted)
        if d:
            self.change(f"版本：{d}", "PATCH", f"/v1/appStoreVersions/{version['id']}",
                        {"data": {"type": "appStoreVersions", "id": version["id"], "attributes": d}})
        return version

    def sync_version_localizations(self, version):
        locs = {l["attributes"]["locale"]: l for l in
                self.c.get(f"/v1/appStoreVersions/{version['id']}/appStoreVersionLocalizations", limit=50).get("data", [])}
        for locale, data in self.local["locales"].items():
            have = locs.get(locale)
            if not have:
                created = self.change(f"{locale}：新建版本的语言（说明・关键词・宣传文本・网址）", "POST",
                                      "/v1/appStoreVersionLocalizations",
                                      {"data": {"type": "appStoreVersionLocalizations",
                                                "attributes": {"locale": locale, **data["version"]},
                                                "relationships": {"appStoreVersion": ref("appStoreVersions", version["id"])}}})
                if not created:
                    if data["screenshots"]:
                        self.changes.append(f"{locale}：截图 {len(data['screenshots'])} 张")
                        print(f"不同：{locale}：截图 {len(data['screenshots'])} 张（语言建好以后上传）")
                    continue
                have = created["data"]
            else:
                d = self.diff(have["attributes"], data["version"])
                if d:
                    self.change(f"{locale}：{', '.join(d)}", "PATCH", f"/v1/appStoreVersionLocalizations/{have['id']}",
                                {"data": {"type": "appStoreVersionLocalizations", "id": have["id"], "attributes": d}})
            if self.local["screenshots"]:
                self.sync_screenshots(locale, have, data["screenshots"])

    def sync_screenshots(self, locale, localization, shots):
        if not shots:
            self.changes.append(f"{locale}：没有截图的文件")
            print(f"不同：{locale}：截图的文件夹里没有这个语言的图")
            return
        sets = self.c.get(f"/v1/appStoreVersionLocalizations/{localization['id']}/appScreenshotSets", limit=50).get("data", [])
        desktop = next((s for s in sets if s["attributes"].get("screenshotDisplayType") == "APP_DESKTOP"), None)
        existing = []
        if desktop:
            existing = self.c.get(f"/v1/appScreenshotSets/{desktop['id']}/appScreenshots", limit=50).get("data", [])
        have = [(s["attributes"].get("fileName"), s["attributes"].get("sourceFileChecksum")) for s in existing]
        want = [(s["fileName"], s["checksum"]) for s in shots]
        if have == want:
            return
        self.change(f"{locale}：截图 {len(existing)} 张 → {len(shots)} 张（全部换掉）")
        if not self.apply:
            return
        if not desktop:
            desktop = self.c.post("/v1/appScreenshotSets", {"data": {
                "type": "appScreenshotSets", "attributes": {"screenshotDisplayType": "APP_DESKTOP"},
                "relationships": {"appStoreVersionLocalization": ref("appStoreVersionLocalizations", localization["id"])}}})["data"]
        for s in existing:
            self.c.delete(f"/v1/appScreenshots/{s['id']}")
        for shot in shots:
            data = Path(shot["path"]).read_bytes()
            reserved = self.c.post("/v1/appScreenshots", {"data": {
                "type": "appScreenshots", "attributes": {"fileName": shot["fileName"], "fileSize": len(data)},
                "relationships": {"appScreenshotSet": ref("appScreenshotSets", desktop["id"])}}})["data"]
            for op in reserved["attributes"].get("uploadOperations") or []:
                part = data[op["offset"]:op["offset"] + op["length"]]
                self.c.upload(op["method"], op["url"], part, op.get("requestHeaders") or [])
            self.c.patch(f"/v1/appScreenshots/{reserved['id']}", {"data": {
                "type": "appScreenshots", "id": reserved["id"],
                "attributes": {"uploaded": True, "sourceFileChecksum": shot["checksum"]}}})
            print(f"  上传了 {locale}/{shot['fileName']}", flush=True)

    # 第 54 步：审核信息的备注
    def sync_review_detail(self, version):
        got = get_optional(self.c, f"/v1/appStoreVersions/{version['id']}/appStoreReviewDetail")
        wanted = {"notes": self.local["reviewNotes"], "demoAccountRequired": False}
        if not got or not got.get("data"):
            self.change("审核信息：新建（备注、不需要演示帐号）", "POST", "/v1/appStoreReviewDetails", {
                "data": {"type": "appStoreReviewDetails", "attributes": wanted,
                         "relationships": {"appStoreVersion": ref("appStoreVersions", version["id"])}}})
            return
        detail = got["data"]
        d = self.diff(detail["attributes"], wanted)
        if d:
            self.change(f"审核信息：{', '.join(d)}", "PATCH", f"/v1/appStoreReviewDetails/{detail['id']}",
                        {"data": {"type": "appStoreReviewDetails", "id": detail["id"], "attributes": d}})
        missing = [k for k in ["contactFirstName", "contactLastName", "contactPhone", "contactEmail"]
                   if not detail["attributes"].get(k)]
        if missing:
            print("提醒：审核信息的联系人（姓名・电话・邮件）还没有填，请在网页上填（不放进仓库）")


def main(argv):
    if not argv or argv[0] not in ("status", "upload", "dry-run"):
        print(__doc__)
        return 2
    bundle_id = os.environ.get("BUNDLE_ID") or xcconfig_value("PRODUCT_BUNDLE_IDENTIFIER")
    local = local_store(argv[1] if len(argv) > 1 else None)
    sync = Sync(asc.client_from_env(), local, apply=argv[0] == "upload")
    changes = sync.run(bundle_id)
    if argv[0] == "upload":
        print(f"完成：改了 {len(changes)} 处")
        return 0
    print("与仓库相同" if not changes else f"不同的地方：{len(changes)} 处")
    return 0 if not changes else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
