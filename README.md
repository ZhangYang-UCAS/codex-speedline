# Codex Speedline

**A native macOS HUD for OpenAI Codex Desktop.** Track generation speed in tokens per second, context window usage, prompt cache hits and estimated session API cost while Codex works on your Mac or over SSH.

[中文说明](README.zh-CN.md) · Codex 桌面端悬浮状态栏，查看 Token 生成速度、上下文占用和缓存命中率。

[Download for Mac](https://github.com/ZhangYang-UCAS/codex-speedline/releases/download/v1.8.3/Codex-Speedline-1.8.3-arm64.dmg) · [Interactive preview](https://zhangyang-ucas.github.io/codex-speedline/?lang=en) · [Releases](https://github.com/ZhangYang-UCAS/codex-speedline/releases)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/en-strip-dark.png">
  <img src="docs/en-strip-light.png" width="440" alt="Codex Speedline showing turns, tok/s, token count, cache hit rate, context usage and elapsed time">
</picture>

The strip follows the selected conversation and hides when you switch apps. Click the speedometer to see which steps ran quickly, how many tokens they produced, how much input came from the cache and the estimated session API cost.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/en-session-dark.png">
  <img src="docs/en-session-light.png" width="344" alt="Session panel with average, peak and latest speed, a blue speed line, a green cache hit rate line and estimated API cost">
</picture>

*The screenshots use simulated data. The app follows your macOS language preferences and supports English, Simplified Chinese and Traditional Chinese.*

## Install

For **Apple silicon, macOS 14 or newer**, with Codex Desktop installed. The app bundles Node.js 24 for local use. See below for SSH requirements.

- Open the [DMG](https://github.com/ZhangYang-UCAS/codex-speedline/releases/download/v1.8.3/Codex-Speedline-1.8.3-arm64.dmg) and drag Codex Speedline into Applications.
- Or install via our [third-party Homebrew tap](https://github.com/ZhangYang-UCAS/homebrew-tap).

```sh
brew install --cask zhangyang-ucas/tap/codex-speedline
```

Launch Codex Speedline from Applications and switch to a Codex chat. To update with Homebrew, quit from the strip’s context menu and run `brew upgrade --cask zhangyang-ucas/tap/codex-speedline`.

The build is ad hoc signed and has not been notarized by Apple. macOS may block the first launch. See [Apple’s guidance](https://support.apple.com/en-us/102445). To verify the image, download the [checksum](https://github.com/ZhangYang-UCAS/codex-speedline/releases/download/v1.8.3/Codex-Speedline-1.8.3-arm64.dmg.sha256) to the same folder and run `shasum -a 256 -c Codex-Speedline-1.8.3-arm64.dmg.sha256`.

## Build from source

You need macOS, the Codex desktop app, Xcode Command Line Tools with Swift, and Node.js 24 with the built-in `node:sqlite` module. The app looks for Node in standard nvm, Homebrew and `/usr/local/bin` locations.

```sh
git clone https://github.com/ZhangYang-UCAS/codex-speedline.git
cd codex-speedline
make run
```

Open a conversation in Codex. The strip appears near the top of the screen. After the first build, you can move `build/Codex Speedline.app` to Applications and launch it directly. The build uses the system Swift compiler and ad hoc code signing. Run `make dmg` to fetch and verify the pinned Node.js runtime and create the Apple silicon disk image and checksum in `build/`.

## Explore a conversation

| Click | What you can inspect |
| --- | --- |
| Speedometer | Session average, peak and latest speed, the current turn average and estimated session API cost. Hover over the chart for step number, time, tokens, duration and cache hits. |
| Token count | Input, cached reads, cache writes when available, output and reasoning tokens. |
| Context ring | Latest reported usage, remaining space and input reuse. The ring turns orange at 85% and red at 95%. |
| Timer | Time to first token (TTFT), measured generation time and tool time. Overlapping tool calls count once toward elapsed tool time. |

Drag the strip to move it. Right-click to pin the current conversation, resume following, reset the position or quit. Click outside a detail panel to dismiss it.

The session API reference cost is estimated from recorded token usage and published text-model API prices. Models without matching pricing information show `—`, and provider billing remains authoritative.

## Reading the chart

Blue shows estimated **tokens/s**. Green shows **cached input / total input** for the same response. The horizontal axis covers the latest 24 measurable responses. Hover to see the original step number, including gaps where timing was unavailable.

Speedline divides total measured output tokens by total measured generation time. It uses completed response records as they arrive during a turn. Windows shorter than 100 ms and ambiguous timings are excluded from speed estimates. The panel shows the share of output tokens covered by these measurements. A gray `≈` marks averages with less than 50% coverage.

## SSH and data access

Speedline reads Codex's SQLite indexes and JSONL session records under `~/.codex` in read-only mode. These internal formats can change with Codex updates. This is an independent project.

When you select an SSH conversation, Speedline opens a separate non-interactive connection using the OpenSSH alias registered in Codex. It sends the collector through standard input and runs it in memory on the remote host. The host returns a metrics summary over SSH. The collector omits the conversation title and message bodies from that summary.

For remote use, the alias must already work with batch authentication and a verified host key. The remote shell needs Node.js 24 on its PATH and access to its own `~/.codex` session files. Switching back to a local chat or leaving Codex closes the collector connection.

## Credits

The response timing logic in [response-metrics.mjs](Collector/response-metrics.mjs) adapts [KDB-Wind/codex-tps](https://github.com/KDB-Wind/codex-tps). Its [MIT notice](ThirdParty/KDB-Wind-LICENSE) is included in the repository and app bundle.
