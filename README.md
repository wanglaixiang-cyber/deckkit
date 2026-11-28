# deckkit

把 Windows 游戏装进 Steam Deck 的 Steam 库、给 Steam 游戏打补丁、把 Deck 家目录共享给 Mac。

一个命令行入口 + 三个服务 + 一个菜单栏 App。个人自用工具，只在 macOS + SteamOS 3.x 上实测过；
路径、主机名、网段都在 `services/*/mac/config.env`，改成你自己的。

## 快速开始

```bash
ln -sf ~/PycharmProjects/deckkit/bin/deck ~/bin/deck   # 之后任意目录直接敲 deck

deck            # 概览：有哪些服务、Deck 在不在线、各自什么状态
deck doctor     # 环境体检（Deck 可达 / 免密 sudo / 编译工具）
deck ssh        # SSH 到 Deck
deck help       # 用法 + 每个服务最常用的命令
```

## 三个服务

| 服务 | 干什么 | 最常用的 |
|---|---|---|
| `games` | Windows 游戏装到 Deck，自动登记进 Steam「非 Steam 游戏」 | `deck games add '<setup.exe 或游戏主程序>'` · `deck games fix <名字>` · `deck games rm <名字>` |
| `patches` | Steam 游戏补丁：解包 → 挂载进游戏目录 | `deck patches add '<补丁.exe>'` · `deck patches mount <补丁>` · `deck patches unmount <补丁>` |
| `files` | Deck 家目录共享给 Mac（NFS，访达侧边栏里出现「deck」） | `deck files status` · `deck files mount` · `deck files check` |

每个服务的细节（实测过程、已知边界、设计原因）在同目录的 `SERVICE.md`。

## 菜单栏

```bash
deck menu --install    # 编译 + 装到 /Applications/DeckKit.app 并启动
```

常驻菜单栏：Deck 在线状态与电量/温度，每个服务一行摘要，点一下就在终端里执行。
里面的「游戏管理（终端）」是方向键操作的游戏列表（↑↓ 选、回车展开、q 退出）。
它还负责代跑前端 —— macOS 的「本地网络」权限按启动它的 App 判定，终端拿不到。

## 其它命令

`deck status` / `deck list` / `deck logs` / `deck vitals` / `deck push` / `deck root` —— 见 `deck help`。

## 环境要求

- Mac：macOS 11+、Xcode 命令行工具
- Deck：SteamOS 3.x、已开 SSH、`deck` 用户免密 sudo
- 同一局域网，mDNS 可用（`steamdeck.local`）

## 许可

MIT，见 [LICENSE](LICENSE)。
