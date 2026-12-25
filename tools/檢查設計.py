#!/usr/bin/env python3
"""檢查 ios/LinGo 的頁面有沒有照捲字的元件寫，GitHub 上每個 PR 也會自動跑。

用法（在 repo 根目錄）：
  python3 tools/檢查設計.py                      檢查寫法
  python3 tools/檢查設計.py --改動 origin/main    再列出這個分支有沒有動到要先問過的檔案
"""
import re, subprocess, sys, unicodedata
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
APP = ROOT / "ios" / "LinGo"

# 捲字搬來的元件：原生寫法只能出現在這裡，頁面用它們包好的元件
KIT = {"Theme.swift", "Fonts.swift", "Icons.swift", "Page.swift", "Controls.swift",
       "LiquidGlass.swift", "Menus.swift", "TabBar.swift", "TabBarSlide.swift"}
# 改了會影響全部頁面或使用者的舊資料，要先和負責人說好
GUARDED = {f"ios/LinGo/{f}" for f in KIT | {"Core.swift", "AppSettings.swift"}} | {"tools/檢查設計.py"}
GUARDED_DIRS = ("ios/LinGo/AppIcon.icon/", "ios/LinGo/Assets.xcassets/", "ios/LinGo.xcodeproj/", ".github/")

COLORS = "red|orange|yellow|green|mint|teal|cyan|blue|indigo|purple|pink|brown|white|black|gray"
RULES = [
    (r"\.font\(\.(?!app\b)\w+", "字體用 .font(.app(.body))、.font(.app(.headline, .bold))"),
    (r"(Color)?\.accentColor\b", "主題色用 Color.themeAccent"),
    (r"\.buttonStyle\(\.(plain|bordered|borderless|borderedProminent|automatic|glass|glassProminent)\b",
     "按鈕用 PillButtonStyle、CompactPillButtonStyle、.press 或 .pressCard"),
    (r"\b(UI)?Color\((hex|red|hue|white|uiColor|\.|UIColor)", "不要自己調顏色；用 themeAccent、cardFill、textSecondary、onAccent"),
    (rf"\bColor\.({COLORS})\b|(foregroundStyle|tint|fill|background|stroke|strokeBorder)\(\.({COLORS})\b",
     "不要寫死顏色；用 themeAccent、cardFill、textSecondary、onAccent"),
    (r"\.foregroundStyle\(\.(secondary|tertiary)\b", "次要文字用 .textSecondary、.textTertiary（系統的對比不夠）"),
    (r"\bImage\(systemName:", "圖示用 LIcon(\"名稱\")"),
    (r"(?<![\w.])Menu\s*[({]", "選單用 AppMenuPicker 或 ownBarItems 的 menu"),
    (r"(?<![\w.])Picker\(", "選項用 AppMenuPicker 或 OutlinedSegmentedPicker"),
    (r"(?<![\w.])DatePicker\(", "日期用 AppDateRow"),
    (r"(?<![\w.])(List|Form)\s*[({]", "清單用 ScrollView 加 SectionBox，列用 .sectionRow()"),
    (r"\.(alert|confirmationDialog)\(", "提示和確認用 .appAlert"),
    (r"\.toolbar\s*[({]", "導覽列按鈕用 .ownBarItems([OwnBarButton(…)])"),
    (r"\.swipeActions\b", "左滑刪除用 SwipeToDeleteRow"),
    (r"\.shadow\(", "陰影用 .outlinedHardShadow() 或 .card()"),
    (r"\b(Linear|Radial|Angular|Mesh)Gradient\b", "不用漸層"),
    (r"\.glassEffect\(|\.(ultraThin|thin|regular|thick)Material\b", "玻璃效果只在導覽列、選單和分頁列（LiquidGlass.swift）"),
    (r"cornerRadius:\s*\d", "圓角用 Radius.sm、Radius.md、Radius.section"),
]
# 檢查加入之前就有的寫法。不要再往這裡加；要加先和負責人說好
KNOWN = {
    ("AnalyticsTab.swift", "].map { Color(hex: $0) }"),
    ("Components.swift", ".clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))"),
    ("HomeTab.swift", 'Text("本期已超支 $\\(Int(-countdown.remaining).formatted())").font(.app(.caption)).foregroundStyle(.red)'),
    ("Pro.swift", ".toolbar {"),
    ("Tour.swift", ".fill(Color.black.opacity(0.6))"),
    ("Welcome.swift", "RoundedRectangle(cornerRadius: 6)"),
    ("Welcome.swift", ".overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.secondary.opacity(on ? 0 : 0.6), lineWidth: 1.5))"),
    ("Welcome.swift", "RoundedRectangle(cornerRadius: 2).fill(i <= index ? Color.themeAccent : Color.secondary.opacity(0.3))"),
}


def check_style():
    problems = []
    for path in sorted(APP.rglob("*.swift")):
        name = unicodedata.normalize("NFC", path.name)
        if name in KIT:
            continue
        text = path.read_text(encoding="utf-8")
        for number, line in enumerate(text.splitlines(), 1):
            code = line.strip()
            if code.startswith("//") or (name, code) in KNOWN:
                continue
            code = re.sub(r"\s//.*$", "", code)
            for pattern, hint in RULES:
                if re.search(pattern, code):
                    problems.append((path.relative_to(ROOT), number, hint, code))
        if re.search(r"\.(navigationTitle|columnTitle)\(", text) and "themedBackground(" not in text:
            problems.append((path.relative_to(ROOT), 1, "每一頁都要套 .themedBackground(title:)", "整個檔案都沒有"))
    return problems


def changed_guarded(base):
    out = subprocess.run(["git", "-c", "core.quotepath=off", "diff", "--name-only", "--no-renames", f"{base}...HEAD"],
                         cwd=ROOT, capture_output=True, text=True, check=True).stdout
    files = [unicodedata.normalize("NFC", f) for f in out.splitlines()]
    return [f for f in files if f in GUARDED or f.startswith(GUARDED_DIRS)]


def main():
    failed = False
    problems = check_style()
    for path, number, hint, code in problems:
        print(f"{path}:{number}\n    {code[:140]}\n    → {hint}")
    if problems:
        print(f"\n{len(problems)} 個地方沒有照捲字的寫法，規則在 docs/交接筆記.md 的「設計規則」。")
        failed = True
    else:
        print("寫法檢查通過")

    if "--改動" in sys.argv:
        files = changed_guarded(sys.argv[sys.argv.index("--改動") + 1])
        if files:
            print("\n這些檔案會影響全部頁面、舊資料或專案設定，要先和負責人說好：")
            print("\n".join(f"  {f}" for f in files))
            failed = True
        else:
            print("沒有動到要先問過的檔案")
    sys.exit(1 if failed else 0)


main()
