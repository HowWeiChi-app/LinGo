#!/usr/bin/env bash
# 編譯要發布的 iPhone 版，放到 dist/release/。
# iPhone 版沒有簽名，安裝時用 SideInstaller、Sideloadly 或 AltStore 以自己的 Apple ID 簽。
#
# 用法：在 repo 根目錄執行  bash tools/發版.sh "這版改了什麼（App 內更新提醒會顯示）"
# 最後會重寫 release/latest.json：已經安裝的 App 讀它檢查有沒有新版。
# 要等 GitHub Release 的安裝檔換好才能推它，App 才不會抓到舊檔。

set -euo pipefail
cd "$(dirname "$0")/.."

project=(ios/*.xcodeproj)
APP="$(basename "${project[0]}" .xcodeproj)"
VERSION="$(sed -n 's/.*MARKETING_VERSION = \([^;]*\);.*/\1/p' "${project[0]}/project.pbxproj" | head -1)"

OUT="$PWD/dist/release"
IPA="$OUT/$APP-$VERSION.ipa"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$OUT"
rm -f "$IPA"

echo "== iPhone $VERSION"
# DEPLOYMENT_POSTPROCESSING 和 STRIP_INSTALLED_PRODUCT 會去掉除錯符號，
# 少了它們，執行檔會帶著編譯這台電腦的資料夾路徑。
if ! xcodebuild -project "${project[0]}" -target "$APP" -configuration Release -sdk iphoneos \
  CODE_SIGNING_ALLOWED=NO DEPLOYMENT_POSTPROCESSING=YES STRIP_INSTALLED_PRODUCT=YES \
  SYMROOT="$WORK/products" OBJROOT="$WORK/objects" build > "$WORK/xcodebuild.log" 2>&1; then
  tail -30 "$WORK/xcodebuild.log" >&2
  exit 1
fi
mkdir "$WORK/Payload"
cp -R "$WORK/products/Release-iphoneos/$APP.app" "$WORK/Payload/"
(cd "$WORK" && zip -qry "$IPA" Payload)

BUILD="$(sed -n 's/.*CURRENT_PROJECT_VERSION = \([^;]*\);.*/\1/p' "${project[0]}/project.pbxproj" | head -1)"
python3 tools/寫更新資訊.py "$VERSION" "$BUILD" "${1:-}"

echo "== 完成"
(cd "$OUT" && shasum -a 256 "$APP-$VERSION.ipa")
