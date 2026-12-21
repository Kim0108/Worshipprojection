# macOS 控制台

在 Xcode 選擇 **WorshipProjection Console** scheme，於 My Mac 執行。iOS 版本仍使用 Worshipprojection scheme。

## 操作

1. 在 macOS「顯示器」設定中連接 HDMI 或 AirPlay 顯示器，並選擇延伸桌面。
2. 在控制台選擇投影顯示器，按「開始投影」。停止投影可關閉獨立輸出視窗。
3. 在歌曲庫新增或編輯歌曲，以方括號標記段落。加入今日流程後，可拖曳調整順序。
4. 選擇歌詞段落即可投放。背景支援從 Finder 匯入圖片與影片。
5. 在投影片區匯入圖片或 PDF，拖曳排序。方向鍵可換頁，編輯文字時保留給文字編輯器。
6. 透過「投影」選單操作黑畫面、換頁與投影。投影與換頁快捷鍵可在選單中查看。

7. 在工具列開啟「Web 提詞」，啟動後可直接複製網址，供同一區域網路的瀏覽器觀看歌詞。

## 介面操作

工具列可切換歌詞與簡報、選擇顯示器及匯入匯出專案。左側資源欄支援搜尋與資料夾選擇，窄視窗可用工具列按鈕展開。選取歌曲只會準備段落，點擊段落卡片才會投放。黑畫面、投影與換頁控制固定在預覽下方。投影片排序與刪除可展開「管理投影片」。

## 資料與顯示

Mac 資料保存在使用者的 Application Support 下的 WorshipProjection Console 目錄。JSON／TXT 專案沿用既有格式，包含歌曲與今日流程副本。背景及投影片素材不包含在專案匯出中。

預覽與投影以 16:9 畫面呈現，其他比例的螢幕會留黑。背景圖片與影片填滿此畫面，超出範圍的部分會裁切。投影片完整顯示並保留比例。

## 尚需實機驗證

- HDMI、AirPlay、顯示器拔插與解析度變更。
- 影片長時間循環、預覽與輸出同步、背景轉場。
- Finder 匯入、PDF 轉換及專案往返。

## 格式檢查

在已安裝 Xcode 的 Mac 上可執行下列檢查。

```sh
xcrun swiftc -module-cache-path /tmp/worship-swift-cache Worshipprojection/Models/Models.swift Tests/ProjectFormatChecks.swift -o /tmp/worship-format-check
/tmp/worship-format-check
```
