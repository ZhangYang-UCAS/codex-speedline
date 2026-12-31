# Codex Speedline

[English](README.md) · **适用于 OpenAI Codex 桌面端的 macOS 悬浮状态栏**。在本地或 SSH 远程开发时，直接查看 Token 生成速度、上下文占用、缓存命中率、本轮耗时和会话 API 参考费用。

[下载 Mac 版](https://github.com/ZhangYang-UCAS/codex-speedline/releases/download/v1.8.3/Codex-Speedline-1.8.3-arm64.dmg) · [中文主页与交互预览](https://zhangyang-ucas.github.io/codex-speedline/?lang=zh) · [版本记录](https://github.com/ZhangYang-UCAS/codex-speedline/releases)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/strip-dark.png">
  <img src="docs/strip-light.png" width="440" alt="Codex 状态栏，显示轮次、生成速度、Token 用量、缓存命中率、上下文和耗时">
</picture>

切换对话时，状态栏自动跟随。切到其他应用时，状态栏自动隐藏。点击左侧测速图标，即可查看会话详情。

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/session-dark.png">
  <img src="docs/session-light.png" width="344" alt="会话详情，显示平均速度、峰值速度、最近速度、会话 API 参考费用和可交互的速度与缓存命中率双曲线">
</picture>

*截图使用模拟数据。界面默认跟随 macOS 的首选语言，支持简体中文、繁体中文和英文，并自动适配浅色和深色模式。*

## 安装与启动

适用于 **Apple 芯片、macOS 14 或更高版本**，需安装 Codex 桌面端。下载版已内置 Node.js 24，SSH 主机的要求见下文。

- 打开 [DMG 安装包](https://github.com/ZhangYang-UCAS/codex-speedline/releases/download/v1.8.3/Codex-Speedline-1.8.3-arm64.dmg)，把 Codex Speedline 拖入「应用程序」。
- 使用 Homebrew 的用户也可通过项目维护的 [第三方 Tap](https://github.com/ZhangYang-UCAS/homebrew-tap) 安装。

```sh
brew install --cask zhangyang-ucas/tap/codex-speedline
```

打开「应用程序」中的 Codex Speedline，切回 Codex 对话即可看到悬浮条。通过 Homebrew 更新时，先右键退出悬浮条，再运行 `brew upgrade --cask zhangyang-ucas/tap/codex-speedline`。

此版本采用临时签名，尚未经过 Apple 公证。若首次打开时 macOS 提示无法验证开发者，请参阅 [Apple 官方说明](https://support.apple.com/zh-cn/102445)。可下载 [SHA-256 校验文件](https://github.com/ZhangYang-UCAS/codex-speedline/releases/download/v1.8.3/Codex-Speedline-1.8.3-arm64.dmg.sha256)，在同一目录执行 `shasum -a 256 -c Codex-Speedline-1.8.3-arm64.dmg.sha256`。

## 从源码构建

准备一台装有 Codex 桌面端的 Mac，安装包含 Swift 编译器的 Xcode 命令行工具和 Node.js 24。应用会在 nvm、Homebrew 和 `/usr/local/bin` 的常用安装路径查找 Node.js。

```sh
git clone https://github.com/ZhangYang-UCAS/codex-speedline.git
cd codex-speedline
make run
```

打开 Codex 对话，状态栏默认出现在屏幕上方。首次构建后，可以把 `build/Codex Speedline.app` 拖入「应用程序」，以后直接双击启动。构建过程使用系统 Swift 编译器和本机临时签名。运行 `make dmg` 可下载并校验指定版本的 Node.js，在 `build/` 中生成 Apple 芯片安装包与校验文件。

## 四个详情面板

| 点击区域 | 可查看的内容 |
| --- | --- |
| 速度表 | 会话平均、峰值、最近速度、本轮均速和会话 API 参考费用。鼠标悬停在曲线上可查看步号、时间、输出量、生成耗时和缓存命中率。 |
| Token 用量 | 本轮及会话的输入、输出、缓存读取、可用的缓存写入记录和推理输出。 |
| 上下文圆环 | 最近一次上报的上下文用量、剩余空间和输入复用率。达到 85% 时显示橙色，达到 95% 时显示红色。 |
| 计时器 | 首 Token 延迟（TTFT）、已测生成用时、工具实际占时和累计耗时。并行调用的重叠时段只计入一次实际占时。 |

拖动状态栏可以调整位置。右键可以锁定当前对话、恢复自动跟随、复位或退出。点击卡片外部即可关闭详情。

会话 API 参考费用根据已记录的 Token 用量和公开的文本模型 API 单价估算。没有匹配单价的模型显示 `—`，实际费用以服务商的账单为准。

## 如何理解测速结果

蓝线表示估算生成速度（tok/s），绿线表示同一步的缓存命中率（缓存读取量 ÷ 输入量）。横轴按最近 24 次有效测速排列，悬停时显示会话中的原始步号。缺少可靠计时的步骤会跳过，因此步号可能不连续。

会话均速按已测输出 Token 总量除以对应生成总时长计算。每次模型响应的用量记录写入后，面板就能在本轮进行期间更新。计时不足 100 毫秒或时间边界不明确的样本会从测速中排除。面板中的输出覆盖率表示可测速的输出占比，低于 50% 时均速以灰色 `≈` 标记。

## SSH 远程会话与数据读取

Speedline 以只读方式访问 `~/.codex` 下的 SQLite 索引和 JSONL 会话记录。这是一个独立项目，兼容性取决于 Codex 桌面端的内部记录格式。

打开 SSH 对话时，应用通过 Codex 登记的 OpenSSH 别名单独建立非交互连接，通过标准输入将采集程序送到远端，在内存中运行。返回的统计摘要包含指标和可用的模型标识，省略对话标题和消息正文。

远端需具备以下条件。

- SSH 别名可在非交互模式下登录，且主机密钥已经验证。
- 远端非交互 shell 能通过 PATH 找到 Node.js 24，并能读取当前用户的 `~/.codex` 会话文件。

切回本地对话或切到其他应用时，采集连接自动关闭。

## 致谢

[响应计时模块](Collector/response-metrics.mjs) 基于 [KDB-Wind/codex-tps](https://github.com/KDB-Wind/codex-tps) 改编。仓库和构建后的应用均保留了上游的 [MIT 许可声明](ThirdParty/KDB-Wind-LICENSE)。
