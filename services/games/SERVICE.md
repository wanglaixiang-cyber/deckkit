# Steam Deck 上的 Windows 游戏：装 → 进 Steam 列表 → 卸载

入口只有一个 `deck games add <你选中的那个文件/目录>`，**是安装包还是免安装游戏，服务自己判断**：

| 你给的 | 判断 | 流程 |
|---|---|---|
| 安装包（`setup.exe`、Inno、NSIS…） | 名字里有 setup/install，**或**文件里有安装器指纹（NSIS/Inno/InstallShield…） | 准备会话（切桌面模式 + 退出 Steam）→ Proton 拉起安装器（你点"下一步"）→ 前后快照对比 → 生成启动脚本 → **自动登记进 Steam** |
| 免安装游戏（**你选中它的主程序 `game.exe`**） | 两条都不成立 | 把**主程序所在的那一层**拷到 Deck（`--root ..` 可以连上一层一起拷）→ 生成启动脚本 → **自动登记进 Steam**（没有安装器，就不切会话、不开窗口、没什么可等） |

```bash
deck games                            # 概览 + 已装的游戏
deck games add '<setup.exe>'          # 装安装包（向导窗口出现在 Deck 上，你点完成）
deck games add '<游戏目录>/game.exe'   # 免安装：**选主程序**（游戏目录按它定位）→ 拷过去 + 登记
deck games add '<主程序>' --root ..     # 主程序在 bin/ 里、数据在上一层：连上一层一起拷
deck games ls                         # 只列已装的
deck games shortcut <名字>             # 补登记（装完会自动做）
deck games rm <名字>                   # 卸载：Steam 条目 + 游戏本体（目录/prefix），一次清掉
deck games dir <名字>                  # 在访达里打开本体目录（游戏文件 + 启动的工作目录）
deck games appdata <名字>              # 在访达里打开 AppData（Windows 侧用户目录）
deck games fonts                       # 汉化游戏中文字形（Wine/Proton 层 + fontconfig 别名）—— 见《中文显示》一节
```

菜单栏点 `games` 走 `pick`：弹文件选择器（安装包 / 游戏主程序 / 整个目录都能选）→ `add`。
判错可以改判：`--portable`、`--installer`；免安装游戏主程序挑错了用 `--exe <相对路径>`。
其它：`protons`（看 Deck 上的 Proton）、`shortcut-check`（`shortcuts.vdf` 无损自检）、
`clean`（清残留记录）、`help-all`（完整用法）。

## 流程（安装包）

| 环节 | 做法 |
|---|---|
| 会话准备 | 不在桌面模式 → `steamosctl switch-to-desktop-mode` 并等 plasmashell；Steam 在跑 → 先 `steam -shutdown`，20 秒不退再强杀（强杀常把 `shortcuts.vdf` 清成 0 字节 → 自动从备份恢复）。幂等 |
| appid / prefix | appid = `crc32('"<启动脚本路径>"+名字) \| 0x80000000`（和 Steam 给非 Steam 快捷方式算的一致）；prefix = `steamapps/compatdata/<appid>`，**先建好再装** |
| 显示会话 | 从桌面会话进程里读出真正的 `DISPLAY` / `XAUTHORITY` —— ssh 里两个都没有，硬写 `DISPLAY=:0` 会 "Authorization required"，窗口根本开不出来 |
| 跑安装器 | `proton run setup.exe`，且**必须关掉 Xalia**（`PROTON_USE_XALIA=0`，否则 `Unhandled exception in Xalia` → 崩溃、窗口从不出现）；输出写日志文件，不继承 ssh 管道 |
| 收尾 | 前后快照 diff → 在 prefix 里挑出主程序 → 写 `run.sh`（内置 prefix + Proton 版本）→ 写 `~/.local/share/applications/deckkit-<slug>.desktop`（名字/图标取自安装器）→ 记录 `store/<slug>/meta.tsv`。**找不到主程序就停手报错**（只落了运行库的更新器式安装器）<br>`find-game-exe` 的排除项只按 **prefix 内部**的路径匹配（例如 `drive_c/Program Files*/Steam/`）—— 不要写 `/Steam/`，那会匹配上 `~/.steam/steam/steamapps/…` 而把所有 exe 滤光（踩过） |
| 拉起安装器 | `gctl run` **是阻塞调用**：它一直等到安装器进程退出（你点完 Finish / 关掉窗口）才返回 → 返回即收尾，**不需要任何"探测安装器状态"的循环**（曾经为此写了一整套判据，纯属多余）。中途 Ctrl-C 只置标志不退出，**照样走收尾**（安装往往已经完成） |
| Steam 条目 | 收尾后**自动**写（`--no-shortcut` 跳过；也可单独跑 `deck games shortcut <名字>`）：写 `userdata/*/config/shortcuts.vdf`（二进制 KeyValues）。写之前做「解析→回写=原文」的**字节级自检** + 备份，并要求 Steam 未运行（命令自动处理会话） |
| 封面 | 紧接着**自动**做（`--no-cover` 跳过，或事后 `deck games cover <名字>`）：取游戏自带图标（`package.json` 的 `window.icon`；没有才抠 exe）→ 在 Mac 上渲染 → 往 Steam 的 grid 目录写全套 5 个文件。见下面《封面》一节 |

## 流程（免安装 / 绿色版）

内核完全一样（appid / prefix / `run.sh` / Steam 条目），去掉的正是"装"那一半：

| 环节 | 做法 |
|---|---|
| 定位游戏目录 | **你选的主程序在哪儿，游戏目录就是哪一层**（不用猜）。一个目录里常有好几个 exe（汉化版/原版/不同版本/`UnityCrashHandler32.exe`），「按体积挑」猜错是必然 —— 实测 轮回电车 就是这么装错的。`--root ..` 可以往上一层（主程序在 `bin/`、数据在外面的情况） |
| 选中就判定 | 名字像 `*CrashHandler*`/`unins*`/`setup*`/redist → **直接拒绝**；同层还有别的 exe → 提示「同目录还有 X，确认跑的是这个」；exe < 32KB（引导器）→ 提醒；上一层看着有 `data/`/`*_Data/`/`*.xp3`/`package.json` → 提示 `--root ..`（都是提醒，不拦你，**你点的就是它**；点到了外壳就去 `deck games fix`，见下） |
| 拷到 Deck | `tar \| ssh tar -x`（rsync 在 mac/Deck 版本不一致时会翻车）。落 `~/.local/share/deckkit/games/<slug>/game/` —— 和 `run.sh` 同一目录，于是 `deck games rm` 里那条 `rm -rf` 就把游戏本体一起删了，不留残渣 |
| 拷完复核 | 用**改进后的排除规则**在拷过去的目录里再挑一遍：挑出来的 ≠ 你选的 → 明确告诉你「按规则会挑 Y，起不来就 `deck games fix <名字> --exe Y`」（这就是「选错了也能救」那一步） |
| macOS 垃圾 | 两个开关都要：`COPYFILE_DISABLE=1`（不加的话 bsdtar 会给每个带 xattr 的文件附一份 AppleDouble `._名字`，.DS_Store 全排除掉也照样落一地）＋ `--no-xattrs`（不加的话 Deck 的 GNU tar 对每个文件刷一行 `Ignoring unknown extended header keyword`，879M 刷出十几万行） |
| dir slug | 目录名允许中日文（`Some Game 5ver1-01`），显示名原样进 Steam |
| 主程序 | `gamectl find-game-exe --dir <游戏目录>`：排除 unins/setup/redist/… 后取最大的 exe；你点的就是 exe 的话直接用它（**点到了外壳**也能救：`deck games fix` 会跳过 HSP3 外壳重挑） |
| prefix | 照旧先建一个**空的**：第一次启动时 Proton 自己初始化（日志 `Upgrading prefix from None to 11.0-100`） |
| 会话 | 只有"写 `shortcuts.vdf`"这一步需要 Steam 不在跑（和 `shortcut` 共用），拷贝、挑主程序都不需要 |
| 封面 | 和安装包那条一样**自动**做（`--no-cover` 跳过）：取游戏自带图标（没有才抠 exe）→ 渲染 → 写 grid 全套 5 个 |

`run.sh` 是**Linux 脚本**，Steam 当原生程序跑，脚本自己带好 `STEAM_COMPAT_DATA_PATH` 和 Proton ——
所以那条快捷方式**不要**设"强制使用 Proton"，也完全不需要写 `config.vdf`。

## 实测

```
OpenTTD 14.1（8MB NSIS 安装包）：
  deck games add ~/Desktop/openttd-14.1-windows-win64.exe --silent --name OpenTTD
    → 名字里没有 setup，靠**指纹**认出是 NSIS 安装包（只按名字会误判成绿色版）
    → prefix compatdata/2329061293 + drive_c/Program Files/OpenTTD/openttd.exe
    → run.sh ✓ 桌面菜单项 ✓ 记录 ✓ Steam 条目 ✓，切回 Gaming Mode 点开始能玩 ✓

Some Game 5 ver1.01（SRPG Studio，878M 免安装目录）：
  deck games add '.../Some Game 5ver1.01/game.exe'
    → 判定"不像安装包" → 按免安装办：879M 走 tar|ssh 到
      ~/.local/share/deckkit/games/Some Game 5ver1-01/game/（2799 个文件，源目录也是 2799，一个不多一个不少）
    → slug Some Game 5ver1-01，appid 3608512011，Proton 11.0，空 prefix，game.exe 自动选中
    → run.sh ✓ meta.tsv（portable=1、size=879M）✓ Steam 条目 ✓
    → 全过程 36 秒（含 879M 拷贝）
  真能跑（按 Steam 的默认环境：不设 PROTON_LOG 即 WINEDEBUG=-all、DXVK_LOG_LEVEL=none）：
    run.sh → game.exe 15.9% CPU + 窗口「Some Game 5ver1.01」1024x768 ✓

Some Game 12 (Some Game 11)（RPG Maker MZ / NW.js，本体在 kdm/ 子目录，1.3G）：
  deck games add '.../Some Game 12 (Some Game 11)/Some Game 12.exe'
    → 挑中的是根目录那个 358KB 的 **HSP3 外壳**（字符串里有 OnionSoftware.hsp3.exe +
      ShellExecuteA/WinExec，它只负责转去启动 kdm\Game.exe；游戏自带的
      启动说明.txt 也写着"在 Wine/Proton 下文字会乱码，不用它也行"）
    → 直接跑 run.sh：只弹出一个 137x82 的 "Error" 小窗，DXVK 一个交换链都不建
    → 在 Steam 里点（04:04 / 04:05 / 04:24 三次）：console-linux.txt 停在
      [Gamescope WSI] Executable name: xalia.exe —— 之后一条 Game: … 都没有，
      7 秒后 Steam 把这一批 tracked process 全移除
  deck games fix 'Some Game 12 (Some Game 11)' --exe kdm/Game.exe
    → run.sh 改成 cd .../game/kdm 再跑 Game.exe；模板这时已带 PROTON_USE_XALIA=0
    → NW.js 的 38 个进程（main + gpu-process + renderer + utility）全部起来，游戏可玩 ✓

  教训：
    1) **"最大的 exe" 在免安装包里也可能是外壳** —— HSP3/启动器就干这个；真正的主程序
       在子目录（kdm/Game.exe），先看游戏目录里的 启动说明.txt / README。
    2) **Xalia 不只是"非 Steam 上下文"会崩** —— 这个全新 prefix 上、在 Steam 里点也一样
       卡住（proton 拉起它之后就没下文）。所以 run.sh 模板现在直接 PROTON_USE_XALIA=0。
    3) 子目录里的 NW.js，package.json 不在 game_dir —— `fix --nwjs-webgl` 以前会报
       "没有 package.json"，现在按「主程序所在目录 → game_dir」找。

Some Game 14（RPG Maker VX Ace，324M 免安装，Game.rgss3a 337M）：
  deck games add '.../Some Game 14/Game.exe'
    → 判定免安装 → 324M 拷过去 → appid 4139396012 → 空 prefix
    → 在 Steam 里点开始：窗口出现 16 秒后整批进程消失，DXVK 一个交换链都不建
      （console-linux.txt 里唯一建过 Vulkan 交换链的是 explorer.exe）—— 典型的「打不开」
    → 取证：XGetImage 抓那个 640x480 的窗口（Gaming 模式下抓根窗口只有黑屏，
      rootless Xwayland），再用 WINEDEBUG=+msgbox 让它把框里的字打出来：
        "File corrupted ! Please run a virus-check, then reinstall the application."
      —— RGSS300.dll 的自校验（Game.ini 的 Title 是 GBK，C.UTF-8 的代码页解不开）
    → 只把 LANG 换成 zh_CN.UTF-8，同一份文件：不弹这个框了，冒出第二个对话框：
        "RPGVXAce RTP is required to run this game."
    → deck games rtp install（从 Mac 的 CrossOver bottle 传 195M 到
      ~/.local/share/deckkit/rtp/RPGVXAce，并登记进这个 prefix）
    → 进标题画面（640x480，中文菜单「新的游戏 / 继续游戏 / 退出游戏」）✓
  教训：
    1) RPG Maker 的「打不开」有两道独立的闸门，而且**都只弹一个框、点掉就退** ——
       所以看起来才像「什么都没发生」。只看 Steam 日志的话，能看到的只有「16 秒后进程消失」。
    2) 取证别急着截图：WINEDEBUG=+msgbox 会把 MessageBox 的文字直接打出来；
       要截图也只能 XGetImage 抓单个窗口（rootless Xwayland 的根窗口是空的）。
    3) 别把 locale 当成「随便给个 UTF-8 就行」—— **代码页必须和 Game.ini 里那些字节对得上**。

```

## RPG Maker：locale 与 RTP（两种「点开始什么都不发生」）

这两样都不是 deckkit 造成的，但都是这类游戏在 Deck 上「打不开」的头号原因；判据全在
游戏目录的 `Game.ini` 里，所以 `deck games add` / `fix` 会自动判、自动处理：

| 现象（点掉就退，所以看着像「没反应」） | 根因 | 处理 |
|---|---|---|
| `File corrupted ! Please run a virus-check, then reinstall the application.` | VX Ace 的 `Game.ini` 是 ANSI 的（汉化版 Title 是 GBK 字节），`RGSS300.dll` 启动时按**当前 ANSI 代码页**读它做自校验。Wine 的代码页跟着 `LANG` 走：`C.UTF-8` → 代码页 65001 → 那串 GBK 字节解不开 → 判「文件被改过」 | 启动脚本按 `Game.ini` 的 Title 定 locale：GBK → `zh_CN.UTF-8`、Shift-JIS → `ja_JP.UTF-8`、合法 UTF-8 → 维持原来的 `C.UTF-8` 兜底 |
| `RPGVXAce RTP is required to run this game.` | `Game.ini` 里写了 `RTP=RPGVXAce`，但 prefix 的注册表里没有这条 RTP（`HKLM\Software\Wow6432Node\Enterbrain\RGSS3\RTP`） | `deck games rtp install`：RTP 传到 Deck 共享一份，再登记进每个要它的 prefix |

- **locale 是「按游戏」写进 `run.sh` 的，而且判出来不是 `C.UTF-8` 时是强制写死** ——
  Steam 在 Gaming 模式下自己会带一个 UTF-8 的 `LANG`（`en_US.UTF-8` 这类），
  `${LANG:-C.UTF-8}` 那种兜底根本兜不到它。这是实测出来的：同一份文件，
  `C.UTF-8` 弹 File corrupted、`zh_CN.UTF-8` 直接进标题画面。
- 判定只看 `Game.ini` 的 `Title=` 那串字节：先试 UTF-8；不是就 GBK / Shift-JIS 各解一遍，
  取「不像乱码」的那个 —— GBK 字节当 Shift-JIS 解会得到满屏半角片假名（`ｱｻﾄﾞ…`），
  这是最好认的乱码特征。判错可以改判：`deck games fix <名字> --lang ja_JP.UTF-8`。
- **RTP 不进 prefix**：文件放 `~/.local/share/deckkit/rtp/<RTP 名>`（VX Ace 那份约 196M），
  注册表写 `Z:\…` 指过去 —— 一份 RTP 供所有 prefix 用，`deck games rm` 删游戏不会删它。
- Mac 上装过官方 RTP 的话（CrossOver bottle 里那个 `drive_c/RPGVXAce_RTP`）
  `rtp install` 会自动找到；没有就用 `--from <目录>` 明说。

```bash
deck games rtp status                     # 哪些游戏要 RTP、各 prefix 登记没登记
deck games rtp install [--from <目录>]    # 传到 Deck 共享一份 + 登记进所有要它的 prefix
deck games fix <名字> --lang zh_CN.UTF-8   # 手动指定 locale（自动判定见上）
```

## 封面（`deck games cover`）

Steam 给「非 Steam 快捷方式」的封面就是往它自己的 grid 目录里丢文件 —— 不用碰 Steam 的任何配置：

一次写全套 5 个（Deck 主页那条**横版卡**用的是 `_hero.png` + `_logo.png`，只写前两个时那条是空的 —— 实测踩过）：

| 文件 | 用途 | 尺寸 |
|---|---|---|
| `userdata/<id>/config/grid/<appid>p.png` | 库里的大封面（Gaming Mode 的网格就是它） | 600×900 |
| `userdata/<id>/config/grid/<appid>.png` | 横版「网格图」 | 920×430 |
| `userdata/<id>/config/grid/<appid>_header.jpg` | 列表头图 | 460×215 |
| `userdata/<id>/config/grid/<appid>_hero.png` | **主页「最近游戏」横版卡的底图**（不写字，留空给 Steam 压字标） | 1920×620 |
| `userdata/<id>/config/grid/<appid>_logo.png` | 压在 hero 上的**透明字标**（游戏名） | 1280×720 |

```bash
deck games cover <名字|all>             # 默认：游戏自带图标居中 + 背景按图标主色上色 + 标题
deck games cover <名字> --icon-fill     # 把图标铺满整张
deck games cover <名字> --image 图.png   # 拿别的图铺满（居中裁切 + 压暗 + 标题）
deck games cover <名字> --image 图.png --image-fit   # 同上，但图「等比装下」+ 模糊底（整张都看得见）
deck games cover <名字> --image 图.png --image-auto  # 按图的比例自动选：比 2:3 宽就装下，竖图才裁切
deck games cover <名字> --image 图.png --no-icon     # 纯用这张图（不放图标）
deck games cover <名字> --find          # 在游戏目录里找像 title/cover/box/package/jacket/logo 的图铺满
deck games cover <名字> --no-icon       # 不要图标，退回纯排版封面（深色渐变 + 标题）
deck games cover <名字> --reicon        # 丢掉缓存的图标，重新取一次
```

- **装完自动做**：`deck games add` 登记完 Steam 条目就顺手写封面（`--no-cover` 跳过）。
- **图标优先用「游戏自己的」，抠 exe 只当兜底**（顺序见下）。原因是一个实测踩到的坑：
  **NW.js 打包的 RPG Maker MV 游戏，`Game.exe` 是引擎的通用启动器**，资源段里嵌的是
  **RPG Maker MV 的官方标志**（戴学士帽拿剑的 Q 版小人），不是这款游戏的美术。
  实测 Some Game 1：exe 抠出 256×256 的引擎标志，而游戏真正的立绘在 `www/icon/icon.png`
  （128×128，角色图），md5 完全不同 —— 封面就挂了个引擎图标上去。
  **所有 NW.js 的 MV 游戏都会中招**（含正常那个 Some Game 23）。
  取图顺序：
  1. `package.json` 的 `window.icon`（NW.js 的官方约定，通常就是 `www/icon/icon.png`）
  2. 兜底约定的 `www/icon/icon.png` / `icon.png`（≥1KB 才算，避开占位小图）
  3. 都没有 → 才走 `deck/peicon.py` 从 exe 资源段抠
- **`deck/peicon.py`**：纯 Python 解析 PE 资源（`RT_GROUP_ICON` 描述 + `RT_ICON` 数据，
  256px 那种直接存 PNG、老的 DIB 自己解位深），取**最大的一张**，缓存在 `store/<slug>/icon.png`。
  Deck 上没有 icoutils 也不用装 —— 不需要。
- **图在 Mac 上渲染**（`mac/cover.swift`，Deck 上没有 AppKit）：背景渐变按图标的主色上色
  （不是一坨灰），图标居中放一枚（小图标不硬拉大，64px 的放到 170px 为止）；短名字
  （OpenTTD）保持一行、长中文标题自动折行放大填满版面。
- `--find` 只认名字里带 `title/cover/box/package/jacket/logo` 的图，**不会**去抓
  `bgimage/` 那种 CG —— 自动挑到不该出现在主界面的图，比没封面更糟。想用哪张，`--image` 明说。
  取到的图不满意就用 `--no-icon`（纯排版）或 `--image <图>` 换掉，就这么简单。
- 换过取图顺序之后，**老封面要重生成**才生效：`deck games cover <名字> --reicon`。
- **`--image` 给的底图会存进 store**（`store/<slug>/art.<ext>`，并记进 meta 的 `cover_image=`）——
  以后再 `deck games cover <名字>`（不带参数）也还是这张图，不会退回图标排版；想换就再给一次 `--image`。
- **`--image` 可以直接给 Deck 上的路径**（`/home/deck/...`）：TUI 的「封面」给的就是这种，
  service 先把它拉回 Mac 再渲染；非 png/jpg 的格式（tiff/bmp/webp…）会先用 `sips` 转成 PNG
  —— 顺带把 CMYK / 16bit / 怪 DPI 这些坑抹平。
- **`--image-auto` 是按图的比例判的**（不是按人眼）：源图比 600×900（2:3）更宽就「等比装下 +
  模糊底」，更窄（竖图，也就是正经封面）就填满裁切。判过的结果和底图一起记进 meta
  （`cover_fit=`），下次不带参数重画还是这套。
- **横版立绘做竖版封面要加 `--image-fit`**：`--image` 默认是「填满裁切」，600×900 的竖版会把
  4:3 / 16:10 的宣传图左右各切掉一大块（实测 Some Game 14：六人立绘只剩中间两位，标题也被切）。
  `--image-fit` 改成「同一张图模糊后铺满当底 + 原图等比装下居中」，标题落在图下面那条留白里，
  四周留白用图自己的模糊版本补（放大 1.15 倍再模糊，半径按源图像素算 —— 否则是一片死灰）。
- 覆盖之前会把**用户自己放过的**封面留一份 `<appid>p.png.deckkit-bak`（靠 store 里的
  `cover.own` 标记区分"是不是 deckkit 写的"，所以重新生成时不会反复备份自己的图）；
  `deck games rm` 会把封面、备份、缓存的图标和标记一起清掉。
- **Steam 正在跑的话，要重启 Steam（或切一次 Gaming/桌面模式）才看得到新封面。**

### 装的时候自动认封面：`cover-<显示名>.<图>`

不想装完再挑图，就把封面图放在**主程序同级**（`deck games add` 你点选的那个 exe 旁边），这样命名：

| 文件名 | 效果 |
|---|---|
| `cover-Some Game 14.png` | 这张图当封面；**装的那一刻** Steam 里显示的名字就是 `Some Game 14` |
| `cover.png` | 只当封面，名字照旧（目录名 / `--name`） |

命名范式（和 `游戏汉化规范` 工作区同一套）：**`汉化名称（原版名称）`**，全角括号、中文在前 ——
库里按中文扫、按中文搜；原版名放括号里照样搜得到，反过来长标题会把中文挤掉。
**封面上的字只取括号前那段**（`cover_title_of`）：原图里通常已经压着原名了，整串再写一遍既挤又重复。

- 前缀认 `cover-` / `封面-`（大小写不敏感），扩展名 `png/jpg/jpeg/webp/tif/tiff/bmp` 都行 ——
  非 png/jpg 会**自动转 PNG**（sips），原图不用你转。
- 名字只在**装机那一刻**从文件名取：那时本来就要写 Steam 条目，取名零成本。
- **事后换封面永远不改名字**：`deck games cover` / TUI 的选择器只写 `grid/<appid>*.png`，
  不碰 `shortcuts.vdf`、不切会话、不动 Steam 条目 —— 封面只是显示效果。
  （Steam 自己要把新图读进去才会显示：重启 Steam 或切一次 Gaming/桌面模式。）
- 安装器装出来的游戏（不是拷目录那种）同样认这个约定：装完在游戏目录里找到它就用。
- **找不到 cover- 就退回默认封面**：渐变底 + 主程序图标 + 游戏名（老逻辑），不会有「没封面」的空白条目。
- **落地的封面文件统一是 PNG**：TUI 选图（`--adopt`）和装机时，给的若是 webp / tiff / bmp，
  会在 Deck 上原地转成 `.png` 并删掉原文件（Deck 自带 ffmpeg），顺带清掉 Finder 走 NFS/SMB
  拷文件留下的 `._同名` 影子文件。你 Mac 上的原件不动。

### 终端里的「封面」：先在游戏目录里选图

列表里按「封面」不再是「用图标重新排版」，而是**先出选择器**：

1. 从游戏目录（3 层以内）列出 png/jpg/jpeg/tif/tiff/bmp/webp，**先浅后深、同层体积大的在前** ——
   宣传图一般就放在根目录、而且最大（实测某作：DLsite 的原图 692 KiB 排第一，
   后面才是 `icon/icon.png`）。
2. `↑↓` 选、回车用这张、Esc 取消。
3. 选中后走 `cmd_cover --image <Deck 上的路径> --image-auto --adopt`：转格式 → 自动排版 → 写封面 → 回列表。
   这里有个**门禁**，和安装器同一套判据 —— 只有带 `cover-` 前缀的图才有改名权：

   | 选中的文件名 | 结果 |
   |---|---|
   | `cover-某名字.png` | 游戏名改成「某名字」（会切一次会话，和 `deck games rename` 同路），再换封面 |
   | `封面图.png`（普通图） | **游戏名一动不动**；把这张图**原地改名**成 `cover-<当前游戏名>.png`，再拿它当封面 |

   所以随手挑一张图不会把游戏名顶掉；想让名字跟着变，就把图命名成 `cover-<新名字>.png`。
   普通图被改名，是为了让游戏目录里始终只有一份「命名规范」的封面 —— 重装时安装器一眼就能认出来。
4. 第一行「不选图 · 用主程序图标重新排版」保留原来的图标排版封面。

想连名字一起定，就用上面那个 `cover-<显示名>.<图>` 约定重装一次（或者单独 `deck games rename`）；
换封面本身不该牵扯名字。

## 改名（`deck games rename`）

```bash
deck games rename <现用名> <新名字>     # Steam 库里的名字 + meta；appid/prefix/存档/游戏目录都不动
```

- **只改「显示名」**。appid 是用 `crc32("启动脚本"+名字)` 算出来的，重算等于把
  `compatdata/<appid>`（存档、prefix）和 `grid/<appid>*.png`（封面）全丢下 —— 所以改名
  不动 appid，只改两处：`meta.tsv` 的 `name=` 和 `shortcuts.vdf` 里的 `AppName`。
- 改完会**顺便重画一次封面**（封面上的字跟着变），并回读 `shortcuts.vdf` 确认。
- 写 `shortcuts.vdf` 必须 Steam 不在跑，所以它会先切到桌面模式、请 Steam 退出（和
  `deck games shortcut` 同一套流程）；完事切回 Gaming Mode 就是新名字。
- 重名会直接被拦住（否则以后的 `deck games <名字>` 会抓错人）。不想切会话就加 `--no-session`
  （那就得自己先完全退出 Steam，否则写进去会被它覆盖）。

## 终端里的游戏管理（方向键操作）

```bash
deck games        # 终端里 = 交互列表，方向键操作（管道/脚本里自动退回概览）
deck games ls     # 永远只列（脚本/管道里用这个）
deck brief        # 精简服务状态（一个服务一行）
deck status       # 完整状态（全量 dump）
```

- **版面**：标题 / 分隔线 / 游戏列表 / 分隔线 / 提示。**不再往列表里塞服务状态** ——
  那是另一件事（`deck brief`），塞进来既占 4 行、每次刷新还要多跑一遍 4 个服务的
  `status`（约 4 秒），想看服务状态直接敲 `deck`。
- **每行 = 安装日期 + 名字 + 游戏 id + 大小**，默认按**安装日期正序**（旧的在上）。
  日期取自 `meta.tsv` 的 `installed_at`，没有就退回 store 目录的 mtime。
  **游戏 id** 就是 `meta.tsv` 的 `appid`（免安装游戏那串 `crc32` 大数，和 Steam 的
  `shortcuts.vdf`、`compatdata/<appid>` 对得上），右对齐显示。
- **列账**（都按显示列算）：

  ```
  ▶ 2026-10-15  Some Game 1                              4091220256   817M
  └ 缩进 2 ┘└ 日期 10 ┘└ 名字 ┘└ 2 格 ┘└ id 10 ┘└ 2 格 ┘└ 体积 7 ┘
  ```

  缩进只占 **2 列**（一个 `▶` 加一个空格），省下来的列给了两个**两格**间隙 ——
  之前 id 和体积之间只有一格，数字挤成一团。体积**右对齐**（数字列右对齐才看得清
  位数差），宽度 7（`4.4G` 这种最多 5 个字符，8 列里有一半是看不见的空格）。
  id 列仍是**可选**的：它固定吃 12 列，**终端窄于 66 列时自动隐藏** ——
  名字才是这屏的识别信息，为了塞 id 把名字挤成一排省略号是倒过来的取舍
  （实测 64 列下退回原来的宽度，仍然对得齐）。
- **`s` 换排序**：日期 → 名称 → 大小 → 日期，当前方式直接写在提示行里。
  排序是**本地**做的（采集和排序分开），所以按 `s` 不会再问一次 Deck。
  三个键里「大小」不能拿 `sort` 排 —— `380M`/`3.1G` 是带单位的字符串，
  按文本比会把 `1.2G` 排在 `380M` 前面；实际换算成字节、大的在前。
  换排序后**选中项会跟住**（按 slug 找新位置），光标不会自己跳到别的游戏上。
- **对齐是按显示列算的**，不是字符数：中日文一个字占 2 列，所以名字用 python
  按 `east_asian_width` 截断+补齐（组合字符算 0 列）——
  不然中日文行会整片错位（这正是以前列表"没对齐"的原因）。
- **展开行里"选中段"和"未选中段"的宽度必须相同**：选中是 ` X `（反显）+ 2 空格，
  未选中是 ` X` + 3 空格，两者都是「字宽 + 4」。差一列时，选中项一移动，**它右边的
  文字就整体横移**（实测那行总宽会在 46/47 之间跳），最明显的是选到最后一条再绕回
  第一条的时候。
- **键位全是方向键**：

  | 键 | 收起时 | 展开时 |
  |---|---|---|
  | `↑`/`↓` | 选条目（循环） | 收起并移到上/下一条 |
  | `←`/`→` | 翻页（一屏） | 选命令 |
  | 回车 | 展开该条目 | 执行选中的命令 |
  | `PageUp`/`PageDown` | 翻页 | — |
  | `Esc` | — | 收起 |
  | `s` | 换排序（日期 → 名称 → 大小） | — |
  | `r` / `q` | 刷新 / 退出 | 同左 |

  另有 `j`/`k`/`h`/`l` 四个 vim 键做同样的移动。
- **展开行缩进到名字列**（宽终端 14 列、窄终端 6 列），放五条命令：
  **本体目录 / AppData / 卸载 / 封面 / 维修**，`←`/`→` 选、回车执行。
  前两条在**最前**：它们无害且最常用，而回车展开后光标默认落在第一条 ——
  老顺序里"回车、回车"就是卸载，手快就没了（卸载仍会再问一次 y/N）。
  两条"目录"就是 `deck games dir|appdata <名字>`，只管两个目录、不判断引擎：
  - **本体目录** = `~/.local/share/deckkit/games/<slug>/game`（游戏文件，也是 `run.sh` 启动时的工作目录）。
  - **AppData** = `compatdata/<appid>/pfx/drive_c/users/steamuser/AppData`（Windows 侧用户目录）。
  存档要么写在"exe 所在那一层"（引擎用相对路径），要么写在 Windows 侧
  （`%APPDATA%`、`%LOCALAPPDATA%`、Unity 的 `LocalLow/<公司>/<产品>` 都在 AppData 下面）
  —— 所以这两条就够覆盖。再往下细分是引擎的事，猜错了会指着个空目录，比多一次点击更糟。
  两者都要在访达里打开，所以先保证家目录挂着：挂载点问 `mount` 表（Finder 撞名会挂成
  `/Volumes/deck-1`，按配置里的 `MOUNT_POINT` 拼就会指着一个空目录），导出根读 files 的
  `DECK_NFS_DIR`（改了也照样对）。没挂就先调 `deck files ensure`（挂载是 files 的活，
  这里不重写一份）。
- **像 htop 那样在"备用屏"里画**：每帧先 `\033[H\033[J` 回左上清屏再整屏重画 ——
  **顺序不能反**，反了的话 `\033[J` 是从旧光标位置清到屏尾，清不掉上一帧多出来的行，
  画面一变矮（收起展开行、列表变短）就会留下几行残影。
- 交互期间**全程关回显**（问 y/N 时也关着、把按的键自己显示出来），等按键都带超时 ——
  方向键不会变成 `^[[A`，也不会卡在某个提示上出不来。跑外部命令时先退出备用屏、按任意键回来。
- 异常退出（`q` / Ctrl-C / 中途报错）都会把**回显 + 光标 + 备用屏**还原（EXIT/INT/TERM 三个 trap，
  状态放全局变量，避免 `set -u` 把还原那步打断）。真被外部因素搞乱了：敲 `reset` 回车即可。
- stdin/stdout 不是终端时（`deck games | cat`、脚本里）自动退回原来的概览，不会画界面。
- 菜单栏那条「游戏管理（终端）」调的就是它；「完整状态（终端）」是另一条。

## 点开始没反应 / 起不来？先跑 `deck games fix`

实测六个坑，`fix` 一次全查（前三个是"点了开始什么都没发生"，后三个是"窗口起来了但用不了"）：

| 坑 | 症状 / 证据 | fix 做什么 |
|---|---|---|
| **主程序挑错了**：`find-game-exe` 按"最大的 exe"挑，而 Unity 游戏目录里的 `UnityCrashHandler32.exe`（923KB）比真主程序（640KB）还大 | 启动的是崩溃处理器 → 点开始**彻底没反应**（进程一闪而过） | 排除表加了 `crashhandler / crashreport / steamerrorreporter` 等；`fix` 重挑并重写 `run.sh` + `meta.tsv` |
| **主程序挑成了"外壳"**：打包者放在根目录的 HSP3 / 启动器（几十～几百 KB，PE 里能看到 `OnionSoftware.hsp3.exe` + `ShellExecuteA`），只负责转去启动子目录里的真游戏 | 点开始什么都不发生，或只弹一个标题为 `Error` 的小窗（实测 137×82，`xwininfo` 抓得到） | `fix` 重挑主程序时**先跳过 HSP3 外壳**（`gamectl find-game-exe --skip-shell`），挑真主程序并明确告诉你换成了谁；整棵树里只有外壳时才退回原规则（别把真正的 HSP3 游戏判没） |
| **Xalia 卡在启动路径**：Proton 11 的 `.NET` 无障碍桥，先于游戏被拉起，在这个 prefix 上崩 | Steam 日志 `~/.steam/steam/logs/console-linux.txt` 只有 `[Gamescope WSI] … explorer.exe` 和 `… xalia.exe`，之后一条 `Game: …` 都没有（DXVK 交换链一个都没建），几秒后 tracked process 全被移除；xalia 自己刷 `System.Runtime.InteropServices.COMException` | `run.sh` 里 `PROTON_USE_XALIA=0`（模板已自带，见 `write_launcher`）；安装器那条路径早就这么做 |
| **repack 自带 Windows 版 DXVK**：游戏目录里的 `d3d11.dll`（2.6MB，配 `ShaderFixes/`） | Wine 的 dll 搜索顺序是"程序目录优先" → 这份 Windows dll 被加载 → Proton 下必崩（`Player.log`：`GfxDevice: creating device client` 之后 `Crash!!!` + 访问违例） | 把 `d3d11/dxgi/d3d10core/d3d12/d3d9.dll` 里 **>200KB 的**改名成 `<名字>.deckkit-off`（可逆），让 Proton 自带 DXVK 接管 |
| **NW.js 关了 GPU**：MZ 官方默认的 `chromium-args` 就有 `--disable-gpu`，再叠一个 `--disable-software-rasterizer`（实测见到的写法还是畸形的 `=0`）之后，Chromium 连**软件 WebGL 都没了** | 窗口正常打开，正中显示 `Error / Your browser does not support WebGL.`（RPG Maker MZ 用 PixiJS，硬要 WebGL，没有就只给这一行） | 从 `package.json` 的 `chromium-args` 里**只摘掉** `--disable-gpu` / `--disable-gpu-compositing` / `--disable-software-rasterizer*`，其余（含 `--no-sandbox`）一行不动；原文件备份 `package.json.deckkit-orig`。摘掉后走 ANGLE → Wine 的 D3D11 → DXVK |
| **macOS 中转留下的 NFD 文件名**：macOS 文件系统把名字存成 NFD（`ゾ` = `U+30BD` + `U+3099`），而游戏数据（`data/*.json`）里写的是 NFC（`U+30BE`） | 引擎按数据拼路径 → 404 → MZ 停在 `Failed to load audio/bgm/…`（实测：磁盘上叫 `Some Game 2BGM/A.D.END…`，数据要 `Some Game 2BGM/A.D.END…`）。**纯 ASCII 名字不受影响**，所以只挑带浊点的日文名犯，不看字节根本发现不了 | 跑 `deck/nfc-names.py` 把**整棵游戏目录**的名字规范化成 NFC（从最深的层往上改，先文件后目录），只改名字形式、不动内容；undo 表写在 deck 的 `/tmp/deckkit-nfc-undo.tsv` |

只想单独跑某一项：

```bash
deck games fix <名字> --nwjs-webgl   # 只查/修 WebGL 参数
deck games fix <名字> --nfc-names    # 只查/修 NFD 文件名
```

另外，**免安装游戏从 macOS 拷过来时，上传流程本身就会自动做一次 NFD→NFC**
（`tar` 解包后立刻规范化，报 `规范化 N 个文件名`）—— 上面那条 `--nfc-names` 是给
"早就装好、后来才发现"的游戏补的。踩过的具体案例：`source_dir` 是
`~/Desktop/…` 的那款 MZ 汉化版，磁盘上 135 个名字是 NFD，标题 BGM 直接 404。
（`patches` 服务的目录上传没有这一步。）

```bash
deck games fix <名字>              # 也支持 all
deck games fix <名字> --exe 子目录/主程序.exe   # 自己指定主程序
deck games fix <名字> --nwjs-canvas            # 老 NW.js 黑屏（有声无画）—— 见下一节
deck games fix <名字> --nwjs-canvas-undo       # 撤销上一条
```

- **`WINEDLLOVERRIDES=d3d11=b` 没用** —— Proton 会自己重写这个环境变量（实测），所以只能挪文件。
- 挪开的是文件、不是删除；想改回来把 `.deckkit-off` 后缀去掉即可。
- 主程序变了的话，图标/封面会**自动重做**（`--no-cover` 跳过）。

## 有声无画（黑屏）？RPG Maker MV + 老 NW.js

**症状**：音乐在放、按键有反应，**画面全黑**。最典型的形态是**开头出一帧封面，之后就黑**。

**原因**（实测 Some Game 1 坐实的）：**游戏本身没问题**。注入探针读页面内部状态，得到

```
SceneManager._scene = Scene_Map        ← 已进地图，不是卡在标题
SceneManager.isCurrentSceneStarted = true
$dataMap ok / $gamePlayer ok           ← 地图和玩家都正常
GameCanvas 1280x720，非黑像素 8.84%，中心像素 RGBA(69,57,82)  ← canvas 里画的是真画面
```

也就是 **canvas 渲染完全正常，但那一帧送不到窗口/合成器** → 屏幕黑，而音频/按键
（不走渲染路径）照常。第一帧偶尔能提交成功，于是表现为"封面闪一下然后全黑"。

**装的时候就能查出来**（判据全在文件布局上，零成本）：

| 判据 | 老 NW.js（危险） | 新 NW.js（正常） |
|---|---|---|
| `nw.pak` | 有 | 无 |
| `nw.dll` | **无** | 有 |
| `nw_100_percent.pak` | **无** | 有 |
| `ffmpegsumo.dll` | **有** | 无（并进 nw.dll 了） |
| `www/js/rpg_core.js` | 有（RPG Maker MV） | 有 |

实测对照：`Some Game 1`（老，黑屏）vs `Some Game 23`（新，正常）判据完全相反。
`deck games add` 装完会**自动检测并提示**（只提示，不拦、不改参数）：

> ⚠ 检测到「RPG Maker MV、老 NW.js、ffmpegsumo」—— 这类在 Proton 下有黑屏先例

**注意分寸**：这是**风险标签，不是结论** —— 老 NW.js 不一定黑屏（deckkit 里别的老引擎游戏就没事），
黑不黑是「老 NW.js × Proton × 合成路径」的组合结果。所以先跑一次看看，中招了再修：

```bash
deck games fix <名字> --nwjs-canvas
```

它**只改这一款游戏的** `package.json`（每游戏 play 目录独立，不动别人的 `run.sh`）：

| 改动 | 作用 |
|---|---|
| `main` 加 `?canvas` | RPG Maker MV 自己读（`rpg_core.js` 的 `isOptionValid`）→ 走 Canvas 渲染 |
| `chromium-args: --in-process-gpu --disable-gpu-vsync --ignore-gpu-blacklist` | 渲染与窗口同进程，少一次跨进程合成交接（卡住的就是这个交接） |

- **幂等**：重复跑不会把 `?canvas` 变成 `?canvas&canvas`。
- **可撤销**：改前留 `package.json.deckkit-orig`，`--nwjs-canvas-undo` 还原。
  只有当文件**确实是原版**时才留这份备份 —— 若 `package.json` 事先已被手改过，
  会明确告诉你"没有干净原版可备份"，而不是留一份假原版让 undo 假装能还原。
- **反例留档**（别把它们当成"修好了的原因"）：`--use-angle=d3d11` 和
  `--disable-frame-rate-limit` **这版 Chromium 41 不认**（binary 里搜不到，会被静默吞掉）；
  `--use-gl=swiftshader`（纯软件渲染）也**无效** —— 这恰好证明问题不在 GPU 路径。

## 中文显示不正常（方块 / 缺字 / 字距错乱）

**症状**：中文显示成空白或空心方块，被吃掉的往往是**简体特有字**
（头 / 开 / 结 / 戏 / 环 / 继 / 续 / 设）。日语部分正常、英文正常 —— 所以一眼看不出是字体问题。

实测（`Some Game 2 三重奏/交響曲/協奏曲/終曲`、`RJ00000000 鎮魂歌`）：

| 应当显示 | 实际显示 | 缺的字 |
|---|---|---|
| 从头开始 | `从 始`（中间两个空位） | 头 开 |
| 从继续开始 | `从 始` | 继 续 开 |
| 环境 | `境` | 环 |
| 结束游戏 | `束游` | 结 戏 |

**原因（一层压一层，实测链路）**

1. 这些游戏把字体名**写死在数据里**。SRPG Studio 系在 `data.dts` 的项目段里有一张
   UI 字体表（默认/标题/消息显示/… 全是 `MS Gothic`）；`終曲` 那张表是空的，引擎就退回
   **写死在 `game.exe` 里的 `Meiryo UI`**。
2. Proton 自带的 `files/share/fonts/msgothic.ttc` **不是 MS Gothic，而是 Ume-Gothic**
   —— 14963 个字形、只有 JIS，简体特有字一个都没有：
   ```
   $ python3 -c '…'-f 从新开始境束游戏结环设置头存档   →  从新·始境束游····置·存档
   ```
   prefix 里又完全没有 `Meiryo UI` 这个 family → 引擎拿不到字体，退到拉丁字体画豆腐块。
3. Wine 的 SystemLink 兜底链（`Tahoma` / `System` / `MS Shell Dlg` → `MSGOTHIC.TTC,MS UI
   Gothic`）指向同一个 Ume-Gothic；链里那条 `MSYH.TTC,Microsoft YaHei UI` 是**断的**
   （Proton 只放了 `msyh.ttf`，文件名对不上）→ 兜底也接不上。
4. **fontconfig 别名对这一类游戏没用**（下面的第一版修复就是踩了这个坑）：
   Deck 上 `fc-match "MS Gothic"` 明明已经指向 Noto CJK，游戏里照旧缺字 —— Wine 优先命中
   prefix 里**按文件名注册**的 `msgothic.ttc`，根本不走 fontconfig 的 pattern 匹配。
5. **改 prefix 里的字体文件也没用**：Proton **每次启动**都会重建 prefix 里的字体符号链接
   （实测把 `…/compatdata/<id>/pfx/drive_c/windows/Fonts/msgothic.ttc` 换成自己的，下次启动
   就变回 Proton 的）→ 只能改**源头**，或者用 Proton 不管的文件名。

**修法**

```bash
deck games fonts            # 装（默认 = install）
deck games fonts status     # 看 Proton 源文件 + 每个 prefix 是否就位
deck games fonts rebuild    # 源字体变了/想重新生成 TTC 时用
deck games fonts remove     # 整体还原
```

两层，**第一层才是管用的那层**：

1. **Wine / Proton 层**（`deck/winfonts.sh`）
   - 用一份改名过的中文 TTC 换掉 **Proton 的 `msgothic.ttc`**（原件备份成
     `msgothic.ttc.deckkit-orig`）→ `MS Gothic` / `MS PGothic` / `MS UI Gothic` 全部变成
     全字形的中文。这是唯一活得过"Proton 启动时重建符号链接"的位置。
   - 往每个 prefix 的 `drive_c/windows/Fonts/` 补 `meiryo.ttc`、`msyh.ttc`
     **符号链接**（这两个文件名 Proton 不管，能活下来）→ 补上 `Meiryo` / `Meiryo UI` /
     `Microsoft YaHei UI` 这几个 family，顺带把 Wine 那条断掉的兜底链接上。
   - TTC 由 `mac/mkfont.py` 生成：拿 Proton 自带的 `msyh.ttf`（内部其实是
     **Source Han Sans SC**，glyf 轮廓、44,812 码位），把 name 表改成 7 个 Windows 字体名
     （MS Gothic / MS PGothic / MS UI Gothic / Meiryo / Meiryo UI / Microsoft YaHei /
     Microsoft YaHei UI），做成 TTC —— 大表共享，19 MB。**不用下载任何字体。**
   - 每个 `run.sh` 启动前会后台跑一次 `winfonts.sh ensure --prefix <appid> --quiet`
     （0.4 秒，失败不影响游戏）：Proton 更新/校验把文件换回去之后**下次启动游戏自动复位**；
     新游戏第一次启动才建 prefix，它也会等到 `Fonts` 目录出现再补。
2. **fontconfig 别名**（`deck/fonts.conf` → `~/.config/fontconfig/fonts.conf`）
   对 Proton 游戏没用（见上），留着是因为它对**Linux 原生**程序有效，成本接近零：
   黑体系（`Meiryo UI` `MS Gothic` `SimSun` `微软雅黑`…）→ `Noto Sans CJK SC`，
   衬线系（`MS Mincho` `宋体`…）→ `Noto Serif CJK SC`，外加"任何请求都追加
   Noto Sans CJK SC"的兜底规则。

**几个要点**

- **不碰任何游戏文件**；只动 Proton 的字体文件和 prefix 的 `windows\Fonts` 目录，
  `remove` 可整体还原。卸载游戏不受影响。
- **游戏要重启才生效**（字体在进程启动时枚举）。
- 覆盖前的备份：Proton 原件 `.deckkit-orig`、fontconfig `fonts.conf.deckkit-bak`。
- **Proton 更新后**（Steam 会换掉 `msgothic.ttc`）跑一次 `deck games fonts install`，
  或者直接启动一次游戏让它自愈；`status` 会明确标出哪个 Proton 掉队了。
- 这是**通用修复**：所有"写死 Windows 字体"的汉化游戏都一起吃，不用逐个游戏改。
  副作用只有一个：这些 Windows 字体名现在指向中文（SC）字形，纯日文游戏看到的是
  同字不同形（源氏 vs 简体），不影响阅读。

## 游戏信息存在哪（唯一事实源）

**每个游戏一条记录：Deck 上 `~/deckkit/services/games/store/<slug>/meta.tsv`（key=value，
一行一个键）**。这就是 deckkit 对这款游戏知道的全部 —— TUI 列表、`deck games ls`、
`dir`/`appdata`/`cover`/`fix`/`rm` 全读它，装的时候一次写全。

| 键 | 含义 |
|---|---|
| `name` | 显示名（安装器/主程序里读出来的，`deck games <名字>` 用它匹配） |
| `slug` | 目录名与识别键（`slugify` 截断到 40 字符；**长度一变就会出现"同一个游戏两个目录"**） |
| `appid` | Steam AppID：安装包式游戏由 Steam 算，免安装游戏是 `crc32(启动脚本路径+名字) \| 0x80000000`；它同时是 `compatdata/<appid>`、Steam 条目、封面文件名的锚点 |
| `proton` | 用的 Proton 版本（`run.sh` 里写死，不靠 Steam 设置） |
| `prefix` | `compatdata/<appid>`（**注意不是 `pfx` 子目录**；它走的是 `.steam/steam` 那个绝对符号链接，从 Mac 侧看是断的 → 要拼 Mac 路径就用 appid 现拼） |
| `launcher` | `~/.local/share/deckkit/games/<slug>/run.sh` |
| `game_exe` / `game_dir` | 主程序 / 本体目录（`deck games dir` 打开的那个；免安装游戏卸载时删的对象） |
| `portable` | `1` = 免安装（拷进去的），装安装器的记录没有这个键 |
| `source_dir` | 装的时候从 Mac 哪个目录拷来的（排查"装错版本"用） |
| `size` / `prefix_size` | 体积（TUI 那一列；免安装游戏看 `size`，装安装器的看 `prefix_size`） |
| `installed_at` | 安装时间（TUI 默认排序的键） |

**没有** `engine=` 之类的字段，也不打算加：两个目录（本体、AppData）都能从
`game_dir` 和 `appid` 直接拼出来，多存一个"引擎"只是多一份会过期的信息（见《两个目录》）。

**TUI 之外还有两处改动**（`deck games add` 的收尾）：`~/.local/share/applications/deckkit-<slug>.desktop`
与 `userdata/*/config/shortcuts.vdf`（Steam 条目）。改 slug 或删游戏时三处要一起动 ——
`deck games rm` 就是这么做的。

## 两个目录（本体 / AppData）

存档位置**只分两大类**，所以路径也就两个，不需要判断引擎：

| 目录 | 路径 | 什么时候用 |
|---|---|---|
| **本体目录** | `~/.local/share/deckkit/games/<slug>/game` | 引擎用**相对路径**写存档时（SRPG Studio 的 `Save/`、RPG Maker MV 的 `www/save/`、WOLF 的 `SaveData/`…），文件就在 exe 旁边 |
| **AppData** | `compatdata/<appid>/pfx/drive_c/users/steamuser/AppData` | 引擎写 **Windows 侧**时（`%APPDATA%`＝`AppData/Roaming`、`%LOCALAPPDATA%`＝`AppData/Local`、Unity 的 `AppData/LocalLow/<公司>/<产品>`） |

```bash
deck games dir <名字>        # 打开本体目录
deck games appdata <名字>    # 打开 AppData
```

为什么**不**做"引擎 → 存档具体位置"的细分表：那要多认十几种引擎，而且判错了会
把你指到一个空目录上 —— 比"多点一层"更糟。这两条路的上一层都是确定的，剩下的一层
（`LocalLow/<公司>/<产品>`、`www/save`…）在访达里点一下就进去了。
`--engine` 之类的东西一律不做；真要细分，就在访达里往下点。

拼路径的两个注意点：

- **prefix 用 `appid` 现拼，不读 `meta.tsv` 的 `prefix`** —— 那里记的是 `.steam/steam/...`，
  那是个**绝对符号链接**，从 Mac 侧看是断的（指向 Mac 上不存在的 `/home/deck`）。
- **还没启动过的游戏没有 `AppData`**（Proton 第一次跑才建 prefix）。这时会明说
  "这款游戏没启动过"，而不是给你一个不存在的路径。

## 已知边界

- **Deck 要在桌面模式**才能看到安装向导 —— 服务会自动切过去，不用你手动切。
- **更新器式安装器**：有的安装器只落 .NET/运行库 + 它自己的 updater（实测 GameSir Connect
  就是这样：595 个新文件里没有主程序）。`finish` 会报"没找到主程序"并停手 —— 这时别登记 Steam 条目。
- **免安装拷的是「主程序所在那一层」**：数据在上一层（比如 exe 在 `bin/` 里、资源在 `bin/..`）
  时加 `--root ..`，或者干脆选上层那个 exe。现在选**文件夹**会被拒绝（除非显式 `--from-dir`）——
  一个目录里可能有好几个版本，让程序猜不如你指。
- **卸载会把 Steam grid 里的封面也清掉**（`<appid>p.png` / `.png` / `_header.jpg` /
  `_hero.png` / `_logo.png`，连用户自己的 `.deckkit-bak` 一起）—— 不然会留一堆 appid 已经不存在的
  孤儿图；要留封面就先 `cp` 出来。
- **卸载会连游戏目录一起删** —— 免安装游戏的存档常在游戏目录里（SRPG Studio 是 `Save/`），
  要留就先自己拷出来。装 exe 的游戏存档在 prefix 里，同理。
- **别用日志行数判断"游戏起没起来"**：不设 `PROTON_LOG` 时 Proton 会把 `DXVK_LOG_LEVEL` 设成
  `none`，DXVK 一行都不打（实测：明明已经渲染出窗口、15% CPU，日志里只有 2 行）。要看窗口/CPU。
- **`steam -applaunch <非 Steam 快捷方式的 appid>` 在本机不工作**（`AppError_9`，连已知能玩的
  OpenTTD 也一样）—— 别拿它当验证手段，验证就直接跑 `run.sh`，或去库里点。
- **`open` 打不开「NFC 形态」的目录名 —— macOS + NFS 的硬限制**（实测：Some Game 2 系列那
  6 个游戏目录）。macOS 的 `open`/LaunchServices 会把路径**正规化成 NFD** 再去查，而这个
  NFS 挂载是**逐字节**比较的：磁盘上存 NFC（`終曲` 里的 `ゾ` 是一个码位）时 `open` 直接报
  `does not exist`，而 `[ -d ]`/`ls`/`rsync` 全都正常（它们按字节找，所以看不出问题）。
  file URL、符号链接、AppleScript 的 `POSIX file` 都试过 —— 全走同一条正规化，绕不过去
  （在挂载点上造一个 NFD 名字的目录，`open` 就成功了，这是判据）。所以 `deck games dir`
  遇到这种情况会**退到最深的纯 ASCII 祖先**并告诉你点进哪一层，而不是留一句"打不开"
  （`deck games appdata` 不受影响：那条路全是 ASCII）。
  **这段是"防御性补丁"，按 §8《根因优先》登记为"决定不修"**：根治要把这些目录名改成 NFD
   形态，但那是一次数据迁移（`games/<slug>`、`store/<slug>`、`meta.tsv` 的 4 个路径键、
   `run.sh` 里两处绝对路径、`store` 的桌面项、Steam 条目的 `Exe`/`StartDir` 全要跟着动），
   做错会点不开游戏 —— 而现在的代价只是**多点一层**。收益不值这个风险，故不做。
   （真要做的话步骤是：备份 `shortcuts.vdf` → 改名 → 重写 meta/run.sh → 重登记条目 →
   `deck games dir` 必须**直接**打开 → 启动一次确认。）
- **从 ssh 手工拉起 `run.sh` 要带桌面会话的环境**（`LANG`、`WAYLAND_DISPLAY`、`DISPLAY`、
  `XAUTHORITY`…；从 plasmashell 的 `/proc/<pid>/environ` 里取）。Steam 拉起时天然就有，
  `run.sh` 里还给 `LANG` 兜了个底。
- **反作弊类游戏（米哈游等）**：装的部分一样，但官方客户端的反作弊在 Proton 下跑不起来 ——
  社区方案是打反作弊补丁的启动器（`an-anime-team` 那套：原神 An Anime Game Launcher、
  星铁 the-honkers-railway-launcher、绝区零 sleepy-launcher），且每次游戏更新后要重打，
  涉及厂商 ToS/封号风险。本服务目前只做"装 + 配置 + 登记"。
