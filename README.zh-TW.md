<div align="center">

<img src="site/assets/icon.png" width="96" alt="PRSS 圖示">

# PRSS

把 RSS 排成一份報紙的 Mac 閱讀器，側欄 AI 直接用你自己的 Claude Code 或 Codex。

**[官網](https://prss.dorara.app)** · **[下載](https://github.com/t42ji2ji/prss/releases/latest/download/PRSS.dmg)** · [English](README.md)

<a href="https://prss.dorara.app"><img src="site/assets/paper.jpg" width="760" alt="報紙版面：上面一排是過去七天，下面是頭條和大圖卡片"></a>

</div>

## 有什麼

- **報紙版面**（View ▸ Newspaper Layout）：勾選要看的來源，排成有頭條、有大圖的頭版。上面一排是過去七天，每個資料夾也有自己的頭版。
- **AI 側欄**（⌘J）：針對正在讀的文章發問。直接用你 Mac 上已經裝好的 Claude Code 或 Codex，不用 API key，也不用另外註冊。
- **翻譯**：按一下，每段原文下面出現繁體中文翻譯。
- **本機閱讀模式**：用 Mozilla Readability 在你的 Mac 上抓出全文，不經過任何伺服器。
- 其餘都是 NetNewsWire 的底子：快、原生，訂閱存在你自己的 Mac 上。

## 安裝

下載 [PRSS.dmg](https://github.com/t42ji2ji/prss/releases/latest/download/PRSS.dmg)，把 PRSS 拖進「應用程式」再打開。需要 macOS 15 以上。

AI 功能（側欄和翻譯）需要先裝好並登入 [Claude Code](https://docs.anthropic.com/en/docs/claude-code) 或 [Codex](https://github.com/openai/codex)，其他功能不需要。

## 從原始碼編譯

打開 `NetNewsWire.xcodeproj`，編譯 `NetNewsWire` scheme（scheme、target 和執行檔沿用上游的名字）。簽名設定來自 `../SharedXcodeSettings/DeveloperSettings.xcconfig`，可以用 `./setup.sh` 產生。第一次編譯前先跑一次 `buildscripts/updateSecrets.sh` 產生 `SecretKey.swift`。

## 授權

GPL-3.0，見 [LICENSE](LICENSE)。PRSS 是 Ranchero Software 的 [NetNewsWire](https://github.com/Ranchero-Software/NetNewsWire) 的分支，NetNewsWire 採 MIT 授權（[LICENSE-NetNewsWire](LICENSE-NetNewsWire)）。

Claude 和 Codex 是 Anthropic 和 OpenAI 的商標，PRSS 與兩家公司無關。
