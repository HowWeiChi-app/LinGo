#!/usr/bin/env bash
# 編譯「零記 Dev」並裝到接著的 iPhone。Dev 是另一個 App，不會動到正式版和裡面的帳本。
#
# 用法（在 repo 根目錄）：
#   bash tools/裝到手機.sh                     裝目前資料夾裡的程式（還沒 commit 的也算）
#   bash tools/裝到手機.sh main                裝 GitHub 上 main 的最新版
#   bash tools/裝到手機.sh 分支名稱             裝隊友推上來的分支
#   bash tools/裝到手機.sh main --跟著更新      開著不關，GitHub 有新的 commit 就自動重裝（Ctrl+C 停止）
#
# 第一次用：把 tools/本機設定.範例.env 複製成 tools/本機設定.env，填自己的 Team。
# iPhone 要解鎖、開啟開發者模式，接線或和 Mac 在同一個網路。

set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$PWD"

BRANCH=""
FOLLOW=no
for arg in "$@"; do
  case "$arg" in
    --跟著更新) FOLLOW=yes ;;
    -*) echo "不認得的選項：$arg" >&2; exit 1 ;;
    *) BRANCH="$arg" ;;
  esac
done
if [ $FOLLOW = yes ] && [ -z "$BRANCH" ]; then echo "--跟著更新 要指定分支，例如 main" >&2; exit 1; fi

TEAM=MLN9TUB74R
BUNDLE_ID=io.github.howweichi.lingo.dev
DEVICE=""
if [ -f "tools/本機設定.env" ]; then . "tools/本機設定.env"; fi
if [ "$BUNDLE_ID" = io.github.howweichi.lingo ]; then
  echo "BUNDLE_ID 不能和正式版一樣，會蓋掉真正的帳本" >&2; exit 1
fi

WORK="$ROOT/dist/dev"
SRC="$WORK/source"
mkdir -p "$WORK"

find_device() {
  xcrun devicectl list devices --json-output "$WORK/devices.json" >/dev/null 2>&1 || true
  python3 - "$WORK/devices.json" "$DEVICE" <<'PY'
import json, sys
try: devices = json.load(open(sys.argv[1]))["result"]["devices"]
except Exception: devices = []
found = [(d["hardwareProperties"]["udid"], d["deviceProperties"].get("name", "")) for d in devices
         if d["hardwareProperties"].get("deviceType") == "iPhone" and d["hardwareProperties"].get("reality") == "physical"
         and d["connectionProperties"].get("tunnelState") != "unavailable"]
if sys.argv[2]: found = [f for f in found if f[0] == sys.argv[2]]
if len(found) == 1: print(found[0][0])
elif not found: sys.exit("找不到 iPhone：要解鎖，並接線或和 Mac 在同一個網路")
else: sys.exit("接著不只一支 iPhone，在 tools/本機設定.env 的 DEVICE 填要裝的那支：\n" + "\n".join(f"  {u}  {n}" for u, n in found))
PY
}

# $1 是原始碼資料夾
build_and_install() {
  local app="$WORK/build/Build/Products/Release-iphoneos/LinGo.app" device
  echo "編譯中（第一次比較久）…"
  if ! xcodebuild -project "$1/ios/LinGo.xcodeproj" -scheme LinGo -configuration Release \
    -destination 'generic/platform=iOS' -derivedDataPath "$WORK/build" -allowProvisioningUpdates \
    DEVELOPMENT_TEAM="$TEAM" PRODUCT_BUNDLE_IDENTIFIER="$BUNDLE_ID" \
    INFOPLIST_KEY_CFBundleDisplayName="零記 Dev" build > "$WORK/xcodebuild.log" 2>&1; then
    grep -E 'error:' "$WORK/xcodebuild.log" | sort -u | head -20 >&2 || tail -20 "$WORK/xcodebuild.log" >&2
    echo "編譯失敗，完整紀錄在 dist/dev/xcodebuild.log" >&2
    return 1
  fi
  if [ "$(plutil -extract CFBundleIdentifier raw "$app/Info.plist")" != "$BUNDLE_ID" ]; then
    echo "編出來的不是 Dev 版，不安裝" >&2; return 1
  fi
  device="$(find_device)" || return 1
  xcrun devicectl device install app --device "$device" "$app" > "$WORK/install.log" 2>&1 \
    || { tail -5 "$WORK/install.log" >&2; return 1; }
  xcrun devicectl device process launch --terminate-existing --device "$device" "$BUNDLE_ID" >/dev/null 2>&1 \
    && echo "已裝好並打開「零記 Dev」" || echo "已裝好「零記 Dev」（手機鎖著或還沒信任開發者，沒有自動打開）"
}

if [ -z "$BRANCH" ]; then
  build_and_install "$ROOT"
  exit
fi

# GitHub 上的版本另外放一份，不動你正在改的檔案。只抓這個 repo 的分支，不抓別人 fork 的
latest() { git fetch -q origin "+refs/heads/$BRANCH:refs/remotes/origin/$BRANCH" && git rev-parse "refs/remotes/origin/$BRANCH"; }

install_commit() {
  if [ -e "$SRC/.git" ]; then git -C "$SRC" checkout -q --force --detach "$1"
  else git worktree prune; git worktree add -q --force --detach "$SRC" "$1"; fi
  echo "== ${BRANCH}：$(git log -1 --format='%h %an %s' "$1")"
  build_and_install "$SRC"
}

now="$(latest)" || { echo "GitHub 上沒有分支 ${BRANCH}，或沒有網路" >&2; exit 1; }
if [ $FOLLOW = no ]; then install_commit "$now"; exit; fi

done_commit=""
echo "每分鐘看一次 GitHub 的 ${BRANCH}，Ctrl+C 停止"
while true; do
  if [ -n "$now" ] && [ "$now" != "$done_commit" ]; then
    # 編譯失敗就等下一個 commit；只是手機沒接上的話，下一分鐘再試
    if install_commit "$now" || ! grep -q 'BUILD SUCCEEDED' "$WORK/xcodebuild.log"; then done_commit="$now"; fi
  fi
  sleep 60
  now="$(latest 2>/dev/null)" || now=""
done
