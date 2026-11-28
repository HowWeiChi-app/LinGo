# 零記 LinGo

零記 LinGo 是 iPhone 記帳 App：記下支出、收入和轉帳，訂閱到期自動入帳，用圖表看錢花到哪裡。原名 CMoney，用 SwiftUI + SwiftData 製作。目前只有 iPhone 版。

## 功能

- **摘要**：零用錢倒數（有零用錢訂閱時顯示）；切換月份，看本月消費總額、預算監控、資產淨值和最近交易
- **記帳**：支出、收入、轉帳；分類、帳戶、時間、商店名稱、備註
- **訂閱**：每週、每月或每年自動入帳（打開 App 或回到前景時處理）
- **帳本**：搜尋歷史交易、依類型和分類篩選、編輯與刪除
- **分析**：本週、本月、年度的分類佔比、收支趨勢、預算監控和支出排行榜
- **帳戶**：現金、銀行、信用卡、簽帳金融卡、電子支付、投資帳戶
- **備份**：分享 CSV，或每天、每週、每月自動備份到本機或自選資料夾（含 iCloud 雲碟）；設定備份密碼後是 AES 加密的 `.lingo` 檔，沒設密碼就是未加密的 CSV
- **安全與外觀**：Face ID 安全鎖、可換字體
- **App 捷徑**：用 Siri 或捷徑 App「記一筆支出」
- **App 內更新**（側載版）：打開時檢查新版、簽名快到期時提醒，交給 SideInstaller 重新安裝

貨幣目前只有新台幣。規劃中的學生功能寫在[路線圖](docs/路線圖.md)。

## 零用錢倒數

摘要分頁最上方顯示「距離下次發零用錢還有 N 天，每天平均還能花 $X」。

**怎麼開啟**：記帳分頁選「收入」，分類選「零用錢」，開啟「設為訂閱」並選重複週期。沒有這種訂閱時不顯示倒數。

**怎麼算**：

- N：今天到下次發錢日的天數。有多個零用錢訂閱時，用最快發錢的那一個。
- X：（本期零用錢 − 本期支出）÷ N，無條件捨去到整數。
- 本期零用錢：這一期收到的「零用錢」分類收入，臨時多給、沒設訂閱的也算。上一期沒花完的錢和帳戶原有餘額不算。
- 本期支出：從本期收到零用錢那天起、下次發錢日之前的支出，不分帳戶和分類；轉帳不算。
- 花超過時顯示 $0 和「本期已超支」的金額。
- 發錢日當天、零用錢還沒入帳前，顯示「今天發零用錢，今天還能花 $X」，X 是上一期剩下的金額。

零用錢到了訂閱的時間，在打開 App 或回到前景時才會自動入帳。倒數固定看今天，不受摘要分頁的月份切換影響。

## 設計

- 以原生 SwiftUI 元件為主（List、TabView），圖表有進場和切換動畫
- 圖示使用 Apple 的 SF Symbols

## 專案結構

完整的資料夾地圖、依功能分類的檔案對照和資料相容規則，寫在 [`docs/專案架構.md`](docs/專案架構.md)。

| 路徑 | 內容 |
|---|---|
| `ios/` | iPhone App（原生 SwiftUI），程式碼在 `ios/LinGo/`。分頁是 `SummaryTab`、`LedgerTab`、`RecordTab`、`AnalyticsTab`、`SettingsTab`，資料模型在 `Core.swift`，備份在 `Backup.swift`、`BackupImport.swift` |
| `docs/` | 專案架構（`專案架構.md`）、路線圖（`路線圖.md`） |
| `release/` | 更新資訊（`latest.json`），已安裝的 App 讀它檢查新版 |
| `tools/` | 發版腳本（`發版.sh`） |
| `.github/workflows/` | 自動化流程：編譯 iPhone App |

## 安裝

需求：iOS 27、Xcode 27。

沒有簽名的安裝檔和側載步驟在 [GitHub Releases](https://github.com/HowWeiChi-app/LinGo/releases)。自己編譯：用 Xcode 打開 `ios/LinGo.xcodeproj`，在 Signing & Capabilities 換成自己的 Team，執行到 iPhone 或模擬器。

只想確認能不能編譯：

```bash
xcodebuild -project ios/LinGo.xcodeproj -scheme LinGo -destination 'generic/platform=iOS Simulator' build
```

## 從 CMoney 搬資料

LinGo 的 Bundle ID 是 `io.github.howweichi.lingo`，和舊的 CMoney 不同，所以兩個 App 會並存，LinGo 一開始是空的。**資料確認搬完之前不要刪掉 CMoney。**

CSV 和加密備份的內容相同，只有交易紀錄：

| 會帶過去 | 不會帶過去（要自己重設） |
|---|---|
| 日期、類型、金額、商店名稱、分類名稱、帳戶名稱、備註（標籤） | 帳戶餘額和帳戶類別、每月預算、訂閱設定、自訂分類的圖示與顏色、字體和安全鎖等設定、備份密碼 |

步驟：

1. 在 CMoney 記下各帳戶的類別與餘額、每月預算、有哪些訂閱。
2. CMoney「設定 → 匯出並分享 CSV」，存到「檔案」。舊的 `.cmoney` 加密備份也可以匯入，需要當初的備份密碼。
3. 在 LinGo「設定 → 帳戶管理」先建好同名、正確類別的帳戶（匯入時自動建立的帳戶一律是「現金」）。
4. LinGo「設定 → 從備份匯入資料」，選「只匯入交易，不更動帳戶餘額」。
5. 回帳戶管理填入餘額、重設預算。
6. 訂閱：打開該筆交易，開啟「設為訂閱」。下次入帳日從設定當天起算一個週期，所以在原本的扣款日設定。

## 授權

程式碼以 [PolyForm Noncommercial License 1.0.0](https://polyformproject.org/licenses/noncommercial/1.0.0) 授權（全文見 `LICENSE`）：可以免費使用、修改和分享，但不能用在商業用途。介面使用的 Apple SF Symbols 依 Apple 的授權使用。

帳本資料存在自己的裝置上；備份存到哪裡由你決定。App 打開時和進入設定頁時會向 GitHub 讀取版本資訊，不會送出帳本資料。
