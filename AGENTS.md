# 零記 LinGo：給 AI 助理的規則

SwiftUI + SwiftData 的 iPhone 記帳 App，最低 iOS 26，介面只有繁體中文。改之前先讀 `docs/交接筆記.md`；檔案對照和資料相容規則在 `docs/專案架構.md`。

## 不能違反

1. **畫面照捲字的元件寫，不要發明新樣式。** 只用 `SectionBox`、`PillButtonStyle`、`AppMenuPicker`、`OutlinedSegmentedPicker`、`AppDateRow`、`.appAlert`、`LIcon`、`.font(.app(…))`、`Color.themeAccent`、`.textSecondary`、`.themedBackground(title:)` 這些現成的。完整對照在交接筆記的「設計規則」。
2. **不要用** `List`、`Form`、`Menu`、`Picker`、`DatePicker`、`.alert`、`.toolbar`、`.shadow`、漸層、`Image(systemName:)`、系統按鈕樣式、寫死的顏色、字級和圓角。
3. **只改使用者要求的地方。** 不要順手美化、重新排版、改名或重構其他頁面。不加第六個分頁。
4. **沒有得到使用者明確同意，不要改**：`Theme`、`Fonts`、`Icons`、`Page`、`Controls`、`LiquidGlass`、`Menus`、`TabBar`、`TabBarSlide`、`Core`、`AppSettings`（`.swift`）、`AppIcon.icon`、`Assets.xcassets`、`LinGo.xcodeproj`、`.github/`、`tools/檢查設計.py`。
5. 檢查沒過就改程式，不要改檢查腳本，也不要把寫法加進它的例外清單。
6. 不要放進金鑰、真名、學校、真實帳本。這個 repo 是公開的。

7. **不要主動做 Android 版。** 使用者明確要求時，用 Dart（Flutter）寫在 `android/`，元件從捲字 JuanGo 的 `android/lib/` 搬；不用 Kotlin、Compose 或 React Native，也不要用 Flutter 改寫 iPhone 版。細節在交接筆記的「如果要做 Android 版」。

## 資料

- 「商店名稱」存在 `Transaction.note`，「備註」存在 `tags`。
- 新增交易照 `RecordTab.saveTransaction()`：`applyBalanceEffect()`、`insert`、`save()`、`Reminders.recordedToday()`。
- 用畫面的 `@Environment(\.modelContext)`，不要用 `DataController.shared`。
- 不要改現有模型的欄位、列舉的中文原始值、CSV 欄位、`UserDefaults` 鍵名和「零用錢」分類名稱。

## AI 功能

- 用 Foundation Models，先檢查 `SystemLanguageModel.default.availability`；不能用時手動記帳要照常運作。
- 數字由程式算。AI 只能提案，使用者按下確認才寫入。
- iOS 27 的 API 包在 `if #available(iOS 27, *)`。

## 做完之前

```bash
python3 tools/檢查設計.py
xcodebuild -project ios/LinGo.xcodeproj -scheme LinGo -destination 'generic/platform=iOS Simulator' build
```

動到畫面就實際打開看，淺色和深色都看。沒有看過就說沒有看過。在分支上改，用 PR 合併，不要直接推 `main`。
