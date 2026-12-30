#!/bin/bash
# 使い捨ての Mac（GitHub）だけで動かす：App を作って、本物のマウス・本物の入力メソッドで確かめるものを全部動かす。
#   ci-only/real.sh <mouse|ime> <結果のフォルダー>
#     mouse：mousetest・dragtest・envtest の全部の場面（約 45 分）
#     ime：probes/app/realime（日本語・中国語の入力メソッドで乱数の操作。約 45 分）
# 入り口は .github/workflows/retest-ci.yml（Run workflow の real）。結果は OK／NG の行（log.txt）と画像で、だめなものがあっても戻り値は 0
[ "$GITHUB_ACTIONS" = true ] || { echo "使い捨ての Mac（GitHub）だけで動かします"; exit 2; }
kind=$1; root=$(cd "$(dirname "$0")/../../../.." && pwd); mkdir -p "$2"; out=$(cd "$2" && pwd); tmp=${RUNNER_TEMP:-/tmp}

# 画面をできるだけ大きくする（初めは 1024×768）
cat > "$tmp/mode.swift" <<'S'
import CoreGraphics
let d = CGMainDisplayID(), all = (CGDisplayCopyAllDisplayModes(d, [kCGDisplayShowDuplicateLowResolutionModes: true] as CFDictionary) as? [CGDisplayMode]) ?? []
if let m = all.filter({ $0.isUsableForDesktopGUI() && $0.width >= 1280 && $0.width <= 1920 && $0.pixelWidth == $0.width }).max(by: { $0.width * $0.height < $1.width * $1.height }) {
    var c: CGDisplayConfigRef?; CGBeginDisplayConfiguration(&c); CGConfigureDisplayWithDisplayMode(c, d, m, nil); print("set", m.width, m.height, CGCompleteDisplayConfiguration(c, .permanently).rawValue)
}
print("now", CGDisplayBounds(d))
S
xcrun swift "$tmp/mode.swift" || true

case "$kind" in
ime)
    cd "$root/macos/tools/full-retest/probes" || exit 1
    { ./host.sh make && ./host.sh build realime; } || { tail -40 "$root"/macos/app/build/probes/*.log; exit 1; }
    mkdir -p "$out/shots"; export REALIME_SHOTS="$out/shots" REALIME_ALL=1 REALIME_PANES=1
    seed=${REAL_SEED:-1}
    for a in more more-zh digits steps "ja $seed 100000 1200" "zh $seed 100000 800"; do
        date +%T; read -r -a args <<< "$a"; ./host.sh run realime "${args[@]}" > "$out/${args[0]}.log" 2>&1 || echo "${args[0]} rc $?"
        grep -v '^|' "$out/${args[0]}.log" | cut -c1-500 | tail -30
    done
    screencapture -x "$out/screen.png" || true ;;
mouse)
    # ふだんの App と同じ起動（テストの印は付けない）。編号は測試用
    cd "$root/macos/app" && xcodegen generate --quiet || exit 1
    xcodebuild -project SakuraMac.xcodeproj -scheme SakuraMac -configuration Release -derivedDataPath build-ci ARCHS=arm64 ONLY_ACTIVE_ARCH=NO CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= \
        ENABLE_HARDENED_RUNTIME=NO SAKURA_APP_ID=com.hanagumo.texteditor.autotest build > "$tmp/build.log" 2>&1 || { grep -E "error:" "$tmp/build.log" | head -20; exit 1; }
    cp -R "build-ci/Build/Products/Release/Sakura Note.app" /Applications/; app="/Applications/Sakura Note.app"
    # 日本語にして、Dock には App だけを大きく置く（dragtest が Dock のアイコンへ落とす）
    defaults write -g AppleLanguages '(ja)'
    defaults write com.apple.dock persistent-apps -array "<dict><key>tile-data</key><dict><key>file-data</key><dict><key>_CFURLString</key><string>$app</string><key>_CFURLStringType</key><integer>0</integer></dict></dict></dict>"
    defaults write com.apple.dock tilesize -int 64; killall Dock; sleep 4
    # envtest の用意：プリンター（ippeveprinter が PDF で受け取る）と、自分に向けた NFS
    mkdir -p "$HOME/spool" "$HOME/share" "$HOME/nfs"; chmod 777 "$HOME/share"
    (nohup ippeveprinter -d "$HOME/spool" -k -f application/pdf,image/pwg-raster,image/urf,image/jpeg -p 8631 TestPrinter > "$HOME/ipp.txt" 2>&1 &); sleep 4
    lpadmin -p TestPrinter -E -v ipp://localhost:8631/ipp/print -m everywhere; lpoptions -d TestPrinter; lpstat -p -d -v
    echo "$HOME/share -mapall=$(id -u):$(id -g) localhost" | sudo tee /etc/exports; sudo nfsd enable; sudo nfsd start; sleep 3
    sudo mount -t nfs -o resvport,nolocks localhost:"$HOME/share" "$HOME/nfs"; mount | grep nfs
    # REAL_ONLY：「<mousetest・dragtest・envtest> [場面の名前の一部]」だけ動かす
    tool=${REAL_ONLY%% *}; scenes=; case "$REAL_ONLY" in *" "*) scenes=${REAL_ONLY#* } ;; esac
    for n in ${tool:-mousetest dragtest envtest}; do
        date +%T; mkdir -p "$out/$n"; "$root/macos/tools/full-retest/ci-only/run.sh" $n "$app" "$out/$n" ${scenes:+"$scenes"} > "$out/$n/log.txt" 2>&1 || echo "$n rc $?"
        cut -c1-300 "$out/$n/log.txt"; pkill -x "Sakura Note"; sleep 2
    done
    tail -20 "$HOME/ipp.txt" > "$out/ipp.txt" || true ;;
*) echo "mouse か ime です：$kind"; exit 2 ;;
esac
exit 0
