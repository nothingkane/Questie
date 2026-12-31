# QST-ADR-001 Questie 點任務就用 Polestar 導航：Questie 決定去哪、Polestar 負責帶路

> 狀態：已拍板、已實作（2026-11-28 學長「直接做xD」）。基底是正式版 12.15.0；本機 luacheck 0 警告、busted 4071 通過 0 失敗（1 個待定要 QuestieDB 原始碼才能跑，跟本功能無關）；已裝進家機遊戲。11/28 16:15 學長第一輪實機：驗收 1 的箭頭與小地圖蹤跡通過（點荒蕪之地的任務，箭頭換目標、Polestar 排出兩段旅程），世界地圖上的蹤跡還沒看；確認 Polestar 隱藏時蹤跡會一起收掉（Polestar 的 `Maps/RouteLines.lua` 隱藏就不畫），要只關指南視窗用 `/run Polestar.Set("ui.shown", false)` 或小地圖按鈕右鍵選單的「指南視窗」，學長實測可用。16:30 學長回報驗收 2～6、8 也都測完沒問題（「都驗好了~都沒問題」），**驗收全數通過**
> 本機測試環境：Lua 5.1.5 與 luacheck 在 `C:\Users\CavilLevin\tools\lua51`，busted 用 `bash C:/Users/CavilLevin/tools/lua51/busted.sh -p ".test.lua" .`（C 模組用 pip 的 ziglang 編譯，2026-11-28 建）
> 日期：2026-11-28
> 起因：學長 2026-11-28 10:04「妳把這個專案 fork 下來，然後寫ADR 怎麼把剛剛 polestar 的蹤跡、任務箭頭導引加到 Questie 裡面，然後點截圖或是任務書裡面的任務時，就顯示導引」。截圖是 Questie 的任務追蹤列，以及永恆的世界地圖任務日誌。
> 位置：fork `nothingkane/Questie`，分支 `polestar-nav`。ADR 放在 `docs/fork-adr/`，不放上游的 `docs/adr/`，免得之後合併上游時編號撞號（上游已經用到 0003）。

## 背景

當天早上先查過 Polestar（永恆的練功導引插件）：它的導航引擎可以接受「手動目標」，給它一個點，它就畫箭頭、算步行路線、把飛行點和船排進去，世界地圖跟小地圖上也會畫出蹤跡。缺點是要從它自己的查詢視窗搜任務名稱、按「指引我」才會動，學長覺得太麻煩，後來用巨集代替。

Questie 這邊正好反過來：任務在哪裡、哪個目標最近，它都知道，追蹤列和任務日誌也都是學長每天在點的地方，但它沒有箭頭，也不畫路線。唯一的導航功能是 Ctrl＋左鍵把目標丟給 TomTom，可是學長沒裝 TomTom。

所以這份 ADR 要決定的是：怎麼讓「在 Questie 點任務」直接變成「Polestar 開始帶路」。

## 查證到的事實

| 事實 | 出處 |
|---|---|
| Polestar 的導航程式（`Polestar/Nav` 加 `Polestar_Nav/Routing`）約 3 萬行 Lua；步行路網資料 `Polestar_Nav_EK` 29MB、`Polestar_Nav_Kalimdor` 38MB | 家機 `E:\World of Warcraft\_forever_\Interface\AddOns`，`wc -l`、`du -sh` |
| Polestar 的全域變數 `Polestar` 就是它的內部命名空間，`Polestar.Nav.SetTarget(map, x, y, label, f, stop, z)` 可以從外面呼叫：`map` 是 uiMapID，`x`、`y` 是 0～100 的百分比，`f` 不給代表遊戲目前的地圖座標框架 | `Polestar/Core/Init.lua:11`（`Polestar = ns`）、`Polestar/Nav/Nav.lua:368`、`Polestar/Core/Compat.lua:1232` |
| `Nav.SetTarget` **不在** Polestar 正式公開的 API 裡；`Polestar.API` 第 1 版只有 `ReplaceSteps` 一個函式，文件說只有列在裡面的才保證改版不變。（2026-12-03 補：寫這條時沒查到 Polestar 另有給其他插件用的導航介面 `Polestar.Nav.API`（`Navigate`／`Cancel`）；它的取消會把箭頭交回指南，守不住 D13，所以仍用 `Nav.SetTarget`，見 D14。`SetTarget` 不在保證不變的範圍內這個風險照舊） | `Polestar/Core/API.lua:1-20`、`Polestar/Nav/Journey.lua:399-413` |
| Polestar 自己的組隊面板、限時任務、服務 NPC 地圖點都是呼叫同一個 `Nav.SetTarget`，所以它確實是設定導航目標的正規入口，不是偶然能用的內部函式 | `Polestar/Quests/Party.lua:2100`、`Quests/Timed.lua:394`、`Maps/Services.lua:139` |
| 用 `Nav.SetTarget` 設的目標，在 Polestar 正在跑的指南換步驟或換指南時會被清掉 | `Polestar/Nav/Nav.lua:1059-1069`（`stepMoved`） |
| 「隱藏 Polestar」會把世界地圖、小地圖上的蹤跡全部收掉，只有箭頭能透過「隱藏時保留箭頭」留下；只關指南視窗（`ui.shown`）則箭頭和蹤跡都留著 | `Polestar/Nav/MapCanvas.lua:161`、`Maps/RouteLines.lua:226`、`Core/Init.lua:1251-1266`；當天學長實機回報「地圖的蹤跡沒顯示」時，他的角色存檔是 `hidden = true` |
| `Nav.ClearTarget()` 會清掉手動目標；`Nav.GetTarget()` 回傳現在的目標表，手動目標的 `kind` 是 `"manual"` | `Polestar/Nav/Nav.lua:372-384, 429-443` |
| Questie 已經有「找這個任務最近的點」：沒完成就找還沒做完的目標裡最近的出生點，完成了就找交任務的 NPC | `Modules/Libs/DistanceUtils.lua:114-148`（`GetNearestSpawnForQuest`） |
| Questie 的 TomTom 導航 `TrackerUtils.SetQuestTomTomTarget(questId)` 就是「資格判斷 → 找最近點 → 換成 uiMapID 丟出去」三步，資格判斷用 `TrackerMapEligibility` 的 `canNavigateQuest` | `Modules/Tracker/TrackerUtils.lua:146-178` |
| Questie 有「焦點任務」：`TrackerUtils:FocusQuest(questId)` 會把其他任務的圖示淡掉，並設成遊戲的超級追蹤（super tracking）；四個地方會呼叫它：追蹤列左邊的焦點按鈕（截圖裡的 `…`、`?` 圖示）、右鍵選單、`QuestieTracker`、跟隨遊戲追蹤 | `Modules/Tracker/TrackerUtils.lua:631-657`；呼叫端 `LinePool/QuestFocusButton.lua:67`、`LinePool/TrackerMenu.lua:362`、`QuestieTracker.lua:217`、`TrackerSuperTrack.lua:41` |
| Questie 已經在聽 `SUPER_TRACKING_CHANGED`：開了 `trackerFollowSuperTracking`，玩家在暴雪地圖或任務日誌換了追蹤任務，Questie 就跟著把它設成焦點。這個選項預設是關的 | `Modules/Tracker/TrackerSuperTrack.lua:28-57`、`Modules/EventHandler/EventHandler.lua:212`、`Modules/Options/QuestieOptionsDefaults.lua:111` |
| 追蹤列任務標題的點擊預設值：左鍵開任務日誌、Ctrl＋左鍵設 TomTom、Shift＋左鍵分享、取消追蹤沒綁；右鍵選單裡另有「Show in Quest Log」 | `Modules/Options/QuestieOptionsDefaults.lua:126-129`、`LinePool/TrackerLine.lua:231-260`、`LinePool/TrackerMenu.lua:306` |
| Questie 沒有掛暴雪任務日誌（`QuestMapFrame`）的任何一列；它有一個 `TaintWatch` 模組專門記錄可能汙染暴雪程式碼的呼叫，註解寫明永恆會擋下帶著 Questie 汙染的暴雪程式碼 | `grep` `QuestMapFrame`／`QuestScrollFrame` 無 hook；`Modules/TaintWatch/TaintWatch.lua:9-11` |
| 任務進度更新時都會走 `QuestieQuest:UpdateQuest(questId)`（完成時改畫交任務 NPC，否則畫目標） | `Modules/Quest/QuestieQuest.lua:449-470`，呼叫端 `QuestLifecycle.lua:205` 等四處 |
| 當天的巨集實測：在任務日誌選了「遺失的卷軸碎片」後，`C_SuperTrack.GetSuperTrackedQuestID()` 和 `C_QuestLog.GetSelectedQuest()` 都回 692 | 學長 2026-11-28 09:52 截圖 |
| 授權：Polestar 是 GPL-3.0-only；Questie 是混合的，`LICENSE.md` 有一段「All rights reserved」聲明，2026-10-21 之後的新貢獻才算 GPLv3。D1 的橋接不複製 Polestar 任何程式碼，只在執行時呼叫，所以不牽涉授權相容問題；移植就會牽涉 | `Polestar/README.txt`、`Questie/LICENSE.md:1-25` |

## 決策

| # | 決策 | 為什麼 | 信心 |
|---|---|---|---|
| D1 | **做成橋接，不移植**：Questie 算出要去的點，交給 `Polestar.Nav.SetTarget`；箭頭、路線、蹤跡、飛行點都用 Polestar 自己的。Questie 這邊只新增一個小模組 | 移植等於把 3 萬行導航程式加 67MB 路網資料搬進 Questie，還要跟著 Polestar 改版一直重搬。橋接只要幾十行，Polestar 更新後馬上吃得到新路線。代價是 Polestar 一定要裝著、而且不能隱藏（見 D6） | 0.9 |
| D2 | **目標點沿用 Questie 的判斷**：資格用 `TrackerMapEligibility` 的 `canNavigateQuest`，點用 `DistanceUtils.GetNearestSpawnForQuest`，也就是 Ctrl＋左鍵設 TomTom 那一套，只把最後一步從 TomTom 換成 Polestar | 同一個任務，TomTom 導航跟 Polestar 導航會指到同一點，不會出現兩套判斷打架。另一條路是改呼叫 Polestar 的 `Lookup.Guide("quest", id)`，讓 Polestar 用它自己的資料生成整份指南；但那會一直開新分頁（上限 6 個）、還會把正在跑的練功指南擠到旁邊，而且跟 Questie 地圖上的圖示可能指到不同點 | 0.85 |
| D3 | **導航跟著「焦點任務」走**：在 `TrackerUtils:FocusQuest` 成功之後設 Polestar 目標，在 `TrackerUtils:UnFocus` 時清掉。這樣追蹤列的焦點按鈕、右鍵選單的焦點、跟隨遊戲追蹤，四個入口一次全部接上 | `FocusQuest` 是所有「我現在要做這個任務」動作的唯一匯流點，掛這裡不用一個一個入口改。「焦點」本來就會把其他任務圖示淡掉，再加上導航，意思是一致的 | 0.85 |
| D4 | **任務進度變了就重新指**：焦點任務走到 `QuestieQuest:UpdateQuest` 時，重算最近點；點真的換了才重設（例如三片卷軸撿到一片，換指下一片最近的；任務完成就改指交任務的 NPC）。任務交掉或放棄、焦點消失時清掉目標 | 不重新指的話，撿完第一個目標箭頭還停在原地，學長得自己再點一次。只有點變了才重設，是因為 `SetTarget` 會重算整條路線，每殺一隻怪都重算太浪費 | 0.8 |
| D5 | **只清自己設的目標**：記住 `SetTarget` 回傳的目標表，清除前先比對 `Polestar.Nav.GetTarget()` 還是不是它，不是就不動 | 學長可能在 Polestar 裡自己指了別的地方，或正在跑 Polestar 的指南，Questie 不該把別人的箭頭拔掉 | 0.85 |
| D6 | **Polestar 不在、被隱藏、或 API 改了的時候要講話**：每次呼叫前檢查 `Polestar.Nav.SetTarget` 存在，用 `pcall` 包起來；失敗時在聊天框印一次原因（沒裝、函式不見了），裝了 TomTom 就退回 TomTom。偵測到 Polestar 是隱藏狀態時也印一次提醒：「蹤跡要 Polestar 開著才看得到，可以只關指南視窗」 | `Nav.SetTarget` 不是公開 API（見事實表），Polestar 改版時可能改名或改參數。早上學長就遇過「按了沒反應」，原因是 Polestar 被隱藏，這種狀況要讓他一眼看懂，不能再安靜失敗 | 0.85 |
| D7 | **座標直接用 Questie 的**：區域 ID 用 `ZoneDB:GetUiMapIdByAreaId` 換成 uiMapID，`x`、`y` 照原本 0～100 的值，`f` 不給（目前的地圖框架），`label` 用目標名稱或 NPC 名稱 | 推論：Questie 地圖上的圖示就是用同一組座標畫在遊戲目前的地圖上，Polestar 把 `f` 不給的座標也當成目前的地圖框架，所以兩邊應該對得上。這一點還沒實機確認，列進驗收第 3 條 | 0.75 |
| D8 | **程式落點**：新增 `Modules/Tracker/TrackerPolestarNav.lua`（橋接本體）與同目錄的 `.test.lua`；改 `TrackerUtils.lua` 的 `FocusQuest`／`UnFocus` 各加一行、`QuestieQuest.lua` 的 `UpdateQuest` 加一行、`Questie_Forever.toc` 加檔、Questie 選項加一個開關「焦點任務用 Polestar 導航」，預設開 | 照 Questie 自己的慣例：一個模組一個檔、測試放旁邊、用 `QuestieLoader` 匯入（`AGENTS.md`「Code Style」）。改動集中在少數幾行，之後合併上游時衝突最少 | 0.8 |
| D9 | ~~**分支策略**：上游有新版時，把上游合進 `master`，再把 `master` 合進 `polestar-nav`~~ **撤回，改為 D12** | 學長 2026-11-28 回 Q3：「我知道，所以之後就用 rebase 處理」 | — |
| D10 | **追蹤列任務標題左鍵＝焦點＋導航**（新快捷鍵設定 `trackerbindFocusQuest`，預設左鍵），原本左鍵的「開任務日誌」預設改成 Alt＋左鍵；標題左鍵與焦點按鈕共用同一段切換邏輯 `QuestFocusButton.Toggle`，點已關注的任務會取消關注 | 學長 2026-11-28 回 Q1～Q3：「直接做xD」，Q1 照建議。共用切換邏輯是為了讓點標題跟點按鈕的結果永遠一樣，包括 Questie 資料庫沒有的任務改用遊戲追蹤那一條 | 0.85 |
| D11 | **任務日誌入口：把 `trackerFollowSuperTracking` 預設打開**，不掛 `C_QuestLog.SetSelectedQuest`。在日誌點任務 → 遊戲換超級追蹤 → Questie 跟著設焦點 → D3 開始導航 | 學長出門前要我「需要測試的妳先依照查到的資料處理」。查到的依據有兩個：Questie 自己的註解寫這個選項就是「跟隨在暴雪地圖或任務日誌上做的超級追蹤變更」（`TrackerSuperTrack.lua:28`）；當天巨集截圖裡，在日誌選了 692 之後超級追蹤也是 692。兩者都還不是「點了會換」的直接證明，所以列進驗收第 6 條；不成立時再改掛事後通知 | 0.7 |
| D12 | **分支策略改用 rebase，而且疊在上游最新的正式版標籤上**：上游發新版時，`git fetch upstream --tags`，再 `git rebase --onto <新標籤> <舊標籤> polestar-nav`，推送時用 `--force-with-lease`。fork 的 `master` 只拿來跟上游同步，不拿來疊功能 | 學長 2026-11-28 回 Q3：「之後就用 rebase 處理」。疊在標籤而不是 `master`，是實作當天撞到的：上游 `master` 比正式版 12.15.0 多 26 個 commit，Forever 的 TOC 要求 QuestieDB 第 5 版合約，但正式發布的 QuestieDB 1.1.5／1.1.6 只有第 4 版（`Questie_Forever.toc` 的 `X-QuestieDB-Contract`，本機 `QuestieDB` 的 `X-Contract-Version: 4`）。疊在 `master` 上的版本裝進遊戲會載不起來。目前基底：`bundle/v12.23.1+v1.1.20`（2027-01-01 在家機從 12.23.0 rebase 上來，16 個 commit，撞一處衝突：`Questie_Forever.toc` 上游把版號與 QuestieDB 合約改在 `OptionalDeps` 的上兩行，照舊取上游的版號與合約、保留 `OptionalDeps` 裡的 Polestar。合約從 6 跳到 8，搭配 QuestieDB 1.1.20（`X-Contract-Version: 8`）。本機 busted 6136 通過、1 失敗、4 待定，luacheck 525 個檔 0 警告。失敗的是上游自己的 `QuestieEvent.test.lua:239`：測試假造 2025/2/8，`QuestieEvent:Load` 卻拿真的系統年份查春節日期，跨到 2027 就撞到春節檔期；沒有 fork 改動的 12.23.0 與 12.23.1 今天跑也都失敗，系統時鐘撥回 2026-12-31 則 6137 全過。遊戲裡兩邊都是真日期，不受影響。打包後跟官方 zip 比對的差異範圍跟上一次相同。前一次是 2026-12-29 在公司機從 12.22.0 rebase 上來，中間的 12.22.1 直接跳過，15 個 commit 都沒有衝突。合約仍是 6，搭配 QuestieDB 1.1.18（第 7 版，`config.minSupportedContract` 是 1）。本機 busted 6108 通過、0 失敗、4 待定（跟上次同樣那 4 個），luacheck 525 個檔 0 警告。打包後跟官方 zip 比對的差異範圍跟上一次相同。前一次是 2026-12-25 在家機從 12.21.0 rebase 上來，14 個 commit 都沒有衝突。Questie 要的合約仍是 6，QuestieDB 1.1.16 自己升到第 7 版，但它的 `config.minSupportedContract` 是 1，第 6 版照收。本機 busted 6088 通過、0 失敗、4 待定（204 個測試檔分四份並行跑），luacheck 525 個檔 0 警告。打包後跟官方 zip 比對的差異範圍跟上一次相同。前一次是 2026-12-18 在家機從 12.20.0 rebase 上來，13 個 commit 都沒有衝突。合約仍是 6，搭配 QuestieDB 1.1.15。本機 busted 5871 通過、0 失敗、4 待定，luacheck 520 個檔 0 警告。打包後跟官方 zip 比對的差異範圍跟上一次相同。前一次是 2026-12-14 在公司機從 12.19.1 rebase 上來，12 個 commit 都沒有衝突。合約仍是 6，搭配 QuestieDB 1.1.14。fork 掛的三處與五個橋接函式都還在。本機 busted 5746 通過、0 失敗、4 待定（跟上次同樣那 4 個），luacheck 516 個檔 0 警告。打包後跟官方 zip 比對的差異範圍跟上一次相同。前一次是 2026-12-11 在家機從 12.18.0 rebase 上來，中間的 12.19.0 直接跳過。12.19.0 起 Forever 要求 QuestieDB 第 6 版合約，搭配 QuestieDB 1.1.13（`X-Contract-Version: 6`）。撞到三處衝突，都是 import 撞在同一位置：`QuestieQuest.lua` 上游加 `JourneyWindow`、fork 加 `TrackerPolestarNav`；`TrackerUtils.lua` 上游加 `MapIconFlash`、fork 加 `QuestieWaypoints` 與 `TrackerPolestarNav`，兩邊都留；`Questie_Forever.toc` 照舊取上游的版號與合約、保留 `OptionalDeps` 裡的 Polestar。fork 掛的 `FocusQuest`、`UnFocus`、`UpdateQuest` 三處與五個橋接函式都還在。本機 busted 5706 通過、0 失敗、4 待定（1 個是 QuestieDB 原始碼的一致性測試，3 個是上游 Journey 測試自己標的待定），fork 的 `TrackerPolestarNav` 測試 16 通過，luacheck 516 個檔 0 警告。打包後跟官方 zip 比對的差異範圍跟上一次相同。前一次是 2026-12-03 在公司機從 12.16.0 rebase 上來，中間的 12.17.0／12.17.1 直接跳過，9 個 commit 都沒有衝突。上游這兩版大改了 `TrackerUtils.lua` 與 `QuestieQuest.lua`，但 fork 掛的 `FocusQuest`、`UnFocus`、`UpdateQuest` 三處位置沒變，橋接用到的 `IsTomTomAvailable`、`SetTomTomTarget`、`GetNearestSpawnForQuest`、`RefreshAndGetCapabilities`、`GetUiMapIdByAreaId` 也都還在。合約仍是 5，搭配 QuestieDB 1.1.10。本機 busted 4434 通過、0 失敗、1 待定（同樣是要 QuestieDB 原始碼的一致性測試），luacheck 0 警告。打包後跟官方 zip 的 Questie 資料夾比對（去掉 CR）：只差 fork 改過的 9 個程式檔、新增的 `TrackerPolestarNav.lua`，以及 5 個 TOC（多一行 `TrackerPolestarNav.lua`；Forever 的 `OptionalDeps` 多 Polestar；每次打包都不同的 `X-BUILD-COMMIT`）。前一次是 2026-11-29 從 12.15.0 到 12.16.0，12.16.0 起正式版也要求合約 5，搭配 QuestieDB 1.1.7，撞到兩處衝突：上游把 `QuestieQuest.ToggleQuestNotes` 改名成 `MapIconVisibility.ToggleQuestNotes`，`QuestFocusButton.Toggle` 改用新名字；`Questie_Forever.toc` 取上游的版號與合約、保留 `OptionalDeps` 裡的 Polestar。上游新增的 `TrackerQuestLogButton` 只接「開任務日誌」那個快捷鍵，其他點擊轉回追蹤列，跟這裡的左鍵關注不衝突） | 0.85 |
| D13 | **取消焦點＝箭頭一定消失**：`Clear` 改呼叫 `Nav.ClearTarget`（沒有才退回 `ReleaseTarget`）。`ClearTarget` 除了清掉 Questie 設的點，也把 Polestar 指南當下那個點略過，直到指南走到下一步；`ReleaseTarget` 會把箭頭交回背景的指南 | 2026-11-28 19:53 學長拍板「**提案 2：取消焦點＝箭頭一定消失**」「**那個指南學長用不上**」。當晚實機：背景留著一份 Polestar 指南分頁，取消焦點後箭頭改指「前往 大河林地」，診斷印出焦點 nil、手動點 false，證實是指南接手、不是 Questie 沒放 | 0.9 |
| D14 | **先不改用 Polestar 給其他插件的導航介面 `Polestar.Nav.API`，繼續用 `Nav.SetTarget`／`GetTarget`／`ClearTarget`**（2026-12-03 對 Polestar 0.4.4.2 評估，程式沒動） | 設目標這半邊換得過去：`API.Navigate(owner, map, x, y, title)` 先檢查座標（0～1 的比例，而且要換得到世界座標），再呼叫同一個 `Nav.SetTarget`，然後記下擁有者（`Polestar/Nav/Journey.lua:399-406`），換過去只要把座標除以 100。卡在取消：`API.Cancel(owner)` 確認目標還是自己的以後，呼叫的是 `Nav.ReleaseTarget`（`Journey.lua:408-413`），背景有指南時箭頭會交回指南，正是 D13 修掉的情況，驗收第 2 條會再次失敗。公開介面裡唯一會呼叫 `ClearTarget` 的是 minor 1 的 `API.Dismiss(owner)`（`Journey.lua:553`），但它是給「自己在畫面上顯示目標」的插件用的：要先用 `API.Follow` 註冊成跟隨者，註冊後 Polestar 會多跑一個每 0.25 秒的取樣計時器（`Journey.lua:509-532`），每次換目標還會回呼一次；而且 `Dismiss` 不看擁有者，當下是誰的目標都清，要守住 D5 得先用 `API.Active()` 確認擁有者是 Questie。為了拿到 `ClearTarget` 而假裝成跟隨者，只是借公開介面的名義做非公開的事，不會比現在穩。另外，0.4.4.2 的 `SetTarget`（回傳目標表）、`GetTarget`、`ClearTarget`、`ReleaseTarget` 簽名和行為都跟 11/28 查的一樣（`Nav/Nav.lua:382-398, 443-459`），現在的寫法沒壞。`Nav.API` 寫在 Polestar 的 `docs/ARCHITECTURE.md`，有沒有列進 `Core/API.lua` 說的改版保證（`docs/API.md`）沒查到，插件包裡沒有 docs。改的時機：Polestar 的 `API.Cancel` 有「清掉、不交回指南」的選項，或是 `Nav.ClearTarget` 不見了（D6 會在聊天框報）。改的時候要上機重驗驗收 1、2、5 | 0.8 |

## 待確認

| # | 問題 | 我的建議 |
|---|---|---|
| Q1 | 追蹤列上「點任務」要用哪個動作觸發導航？截圖裡每個任務左邊有焦點按鈕（`…` 進行中、`?` 可交），標題本身左鍵目前是開任務日誌 | 已答，見 D10 |
| Q2 | 任務日誌（截圖二，世界地圖右邊那排）要怎麼接？Questie 沒有掛那個清單，最省事的是開 `trackerFollowSuperTracking`，讓「遊戲換追蹤任務」帶動 Questie 焦點，再帶動導航。但我**還沒確認**在永恆的任務日誌點一個任務，會不會換掉遊戲的追蹤任務 | 已答，見 D11（依查到的資料先開選項；實機驗證方法留在驗收第 6 條） |
| Q3 | fork 版裝進遊戲之後，Questie 就不能再直接抓官方 release 更新，否則會把這個功能蓋掉 | 已答，見 D12（學長知道，改用 rebase） |

## 不做

- **移植 Polestar 的導航程式進 Questie**：3 萬行程式加 67MB 資料，還得跟著 Polestar 改版一直重搬，見 D1。
- **用 Questie 自己的折線渲染器畫一條直線蹤跡**：Questie 有一套畫 NPC 巡邏路線的渲染器（`Modules/Map/Waypoints/`，`docs/waypoints.md`），技術上可以畫，但只能畫直線，會穿山越嶺。Polestar 的蹤跡是沿著路走的，比直線有用得多。
- **讓 Questie 在 Polestar 被隱藏時自己補畫蹤跡**：等於做第二套導航，跟上一條同一個問題。改成 D6 的提醒，請學長用「只關指南視窗」的方式用 Polestar。
- **改 Polestar 的程式碼**：Polestar 也是幾天就更新一次，改了會被蓋掉。這份 ADR 只動 Questie 的 fork。
- **送 PR（合併請求）回上游 Questie**：上游不會想依賴一個非公開的 Polestar 函式。真的要送，得先請 Polestar 作者把設目標的函式放進 `Polestar.API`，這是另一件事。

## 驗收

1. 追蹤列點焦點按鈕（照 Q1 的結論，也包括點標題）：Polestar 的箭頭出現並指向那個任務最近的目標，世界地圖和小地圖上都畫出蹤跡。
2. 再點一次焦點按鈕取消焦點：箭頭和蹤跡消失；Polestar 背景有指南在跑時也一樣消失，不交回指南（D13）。
3. 箭頭指的點和 Questie 地圖上那個目標的圖示重疊，差距在十碼以內（驗 D7 的座標推論）。拿一個永恆重做過地圖的區域再驗一次。
4. 撿到第一個任務物品後，箭頭自動換到下一個最近的目標；任務完成後改指交任務的 NPC。
5. Polestar 隱藏時點焦點：聊天框出現一次提醒，告訴你蹤跡為什麼看不到、怎麼開回來；停用 Polestar 時點焦點：聊天框說 Polestar 沒載入，Questie 其他功能照常。
6. 任務日誌：點日誌裡一個不是目前追蹤中的任務，Polestar 的箭頭換過去（驗 D11）。沒換的話，先打 `/dump C_SuperTrack.GetSuperTrackedQuestID()` 看遊戲的超級追蹤有沒有跟著換：沒換代表 D11 的推論不成立，要改掛 `C_QuestLog.SetSelectedQuest` 的事後通知；有換但箭頭沒動，代表是 Questie 這邊的問題。
7. `busted -p ".test.lua" .` 全綠、`luacheck` 沒有新警告；新模組的測試要包含「Polestar 不存在」「`SetTarget` 丟錯誤」「目標已被別人換掉時不清除」三種情況。
8. 開一場正常的練功（接任務、做目標、交任務），BugSack 裡沒有新的 Questie 錯誤，也沒有新的「動作被擋」（ADDON_ACTION_BLOCKED）。

## 相關

- 當天的 Polestar 調查與巨集：`.ai_memory/surveys/wow-forever-addons-2026-11.md`
- Questie 上游：`https://github.com/Questie/Questie`；fork：`https://github.com/nothingkane/Questie`
- Polestar 原始碼：`https://github.com/fitzforge/polestar`
- Questie 既有 ADR：`docs/adr/0001`～`0003`；Questie 永恆相容工作清單：`FOREVER_WORK_LEFT_TO_DO.md`
