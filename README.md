<div align="center">

<img src="site/assets/icon.png" width="96" alt="PRSS app icon">

# PRSS

A Mac RSS reader that lays your feeds out as a newspaper, with an AI sidebar that uses your own Claude Code or Codex.

**[Website](https://prss.dorara.app)** · **[Download](https://github.com/t42ji2ji/prss/releases/latest/download/PRSS.dmg)** · [中文](README.zh-TW.md)

<a href="https://prss.dorara.app"><img src="site/assets/paper.jpg" width="760" alt="The newspaper layout: the past seven days in a row, then a front page with a lead story and picture cards"></a>

</div>

## What's in it

- **Newspaper layout** (View ▸ Newspaper Layout): tick the sources you want and they become a front page with a lead story and pictures. A row on top shows each of the past seven days, and every folder gets its own front page.
- **AI sidebar** (⌘J): ask about the open article. It talks to the Claude Code or Codex already installed on your Mac, so there's no API key and no extra account.
- **Morning brief**: each morning the AI reads the past day's new articles and writes up the highlights (in Traditional Chinese).
- **Translation**: one click puts a Traditional Chinese translation under each paragraph.
- **Reader View, locally**: the full article is pulled out of the page on your Mac with Mozilla's Readability. No server in between.
- Everything else from NetNewsWire: fast, native, and your subscriptions stay on your Mac.

## Install

Download [PRSS.dmg](https://github.com/t42ji2ji/prss/releases/latest/download/PRSS.dmg), drag PRSS into Applications and open it. macOS 15 or later.

The AI features (sidebar, morning brief, translation) need [Claude Code](https://docs.anthropic.com/en/docs/claude-code) or [Codex](https://github.com/openai/codex) installed and signed in. Everything else works without them.

## Build from source

Open `NetNewsWire.xcodeproj` and build the `NetNewsWire` scheme (the scheme, target and executable keep their upstream names). Code signing settings come from `../SharedXcodeSettings/DeveloperSettings.xcconfig`; `./setup.sh` creates it for your team.

## License

GPL-3.0, see [LICENSE](LICENSE). PRSS is a fork of [NetNewsWire](https://github.com/Ranchero-Software/NetNewsWire) by Ranchero Software, which is MIT-licensed ([LICENSE-NetNewsWire](LICENSE-NetNewsWire)).

Claude and Codex are trademarks of Anthropic and OpenAI; PRSS is not affiliated with either.
