<h1 align="center">⚠️ 不提供教学 · 所有项目都自己研究 · 也不要问 · 再这样下去停更了 · 没有什么义务了 ⚠️</h1>

# Tesla 远程控制（macOS）

[![Platform](https://img.shields.io/badge/platform-macOS%2011%2B-blue)](https://www.apple.com/macos/)
[![Language](https://img.shields.io/badge/language-Swift%20%2F%20Python%20%2F%20C-orange)]()
[![License](https://img.shields.io/badge/license-MIT-green)](LICENSE)

一款**原生 macOS 桌面应用**，让你在电脑上**实时观看并操作特斯拉车机（MCU2）中控屏**：点击、拖动、滑动、点亮黑屏，虚拟鼠标指示，画面动态低清 + 静止高清自适应。

> ⚠️ **使用前提（请先读完）**
> 1. **车机需要先 root**（例如通过 Tesla USB Root / Mark Panel 等 root 方案）。
> 2. **车机上要打开「异地组网」（Tailscale）**，并与你的 Mac 登录同一个 Tailscale 账号，确认车机节点在线。
> 3. 满足以上两点后，再打开本软件即可连通；本软件还可以和你的 **root 工具（SSH / 面板 / 离线包安装工具）搭配使用**，方便一边远控车机界面一边调试车机软件。

---

## ✨ 功能

- 📺 **观看车机主屏**：通过 Tailscale 经 SSH 连接车机，抓取 QtCar 合成窗口画面（XComposite → JPEG）。
- 🖱️ **虚拟鼠标 + 点击 / 滑动**：窗口内显示虚拟指针；单击 = 点击，按住拖动 = 滑动，坐标自动换算到车机 1920×1200 触摸屏（evdev 注入 `/dev/input/touch`）。
- 💡 **点亮屏幕**：车机驻车仅开空调、中控黑屏（DisplayStateOff）时，软件内一键唤醒（写 `CD_displayState=2` + 背光）。
- 🎚️ **分辨率可设置**：设置里可选 960×600 / 1024×640（推荐）/ 1152×720 / 1280×800 / 1600×1000 / 1920×1200，决定**静止高清帧**的清晰度。
- ⚡ **自适应码率**：中继链路带宽有限时，画面变化期间自动使用 448×280 低码率小帧连续推送（约 7–9 KB/帧），静止约 1.2 秒后自动补一张所设分辨率的高清帧。
- 🧠 **变化才发帧**：车机端逐字节比对原始像素，画面不变只回 4 字节心跳，不浪费带宽。
- 🔌 **自动发现车机**：自动从 `tailscale status` 找在线的特斯拉节点，也可在设置里手动填写车机 Tailscale IP。
- 📦 **零依赖部署**：车机端工具（`carview` / `carview-run.sh` / `carwake.sh`）由软件自动通过 SSH 同步到 `/home/tesla/`，车机无需装 Python。

## 📥 安装

1. 打开 [Releases](../../releases) 下载最新版 `Tesla-Remote-Control-Mac-v1.0.0.zip`。
2. 解压后把 **Tesla 远程控制.app** 拖到「应用程序」。
3. 首次打开若提示未签名：右键 App → **打开**，或终端执行：
   ```bash
   xattr -dr com.apple.quarantine "/Applications/Tesla 远程控制.app"
   ```
4. 本机需要安装 **Tailscale**（并登录与车机相同的账号），以及可用的 `ssh`（macOS 自带）。

## 🚗 使用教程

### 第一步：车机 root 并开启异地组网（Tailscale）

1. 先用你熟悉的 root 工具完成车机 root（本软件不提供 root，也不会替你越狱）。
2. 在**车机上**开启异地组网：确认车机上的 Tailscale 已登录你的账号并处于连接状态（例如在 root shell 中执行 `tailscale status` 可见本机与 Mac 节点）。
   - 车机节点通常是 `tesla-car` / `100.x.x.x`。
3. 在 **Mac 上**打开 Tailscale，确认能看到车机节点在线（`tailscale status` 中车机一行显示在线）。
4. 在 Mac 上确认能用 root 免密 SSH 登录车机：
   ```bash
   ssh root@<车机的 Tailscale IP>
   ```
   若提示输入密码或 `Permission denied (publickey)`，请先把 Mac 的公钥（`~/.ssh/id_ed25519.pub` 或 `id_rsa.pub`）加到车机 `/root/.ssh/authorized_keys`，或使用 root 工具自带的 SSH 密钥配置。

### 第二步：打开远程控制软件

1. 打开 **Tesla 远程控制**。软件会自动启动本机服务并检测车机。
2. 状态栏显示绿色 **「已连接 · 100.x.x.x」** 即成功；若显示红色，点右上角「设置」手动填写车机 Tailscale IP，并检查上面第 3、4 步。
3. 若车机是黑屏（驻车只开空调状态），点 **「点亮屏幕」**。
4. 等待画面出现后即可：
   - **单击**画面 = 点击车机对应位置；
   - **按住拖动** = 滑动（返回、滚动列表、拖动地图等）；
   - 画面内会出现**虚拟鼠标指针**跟随你移动；
   - 右上角「全屏」可放大窗口。

> 提示：经 Tailscale **中继（DERP）** 时带宽约 60–100 KB/s，软件已自动采用「动态低清 + 静止高清」策略，拖动操作流畅、松手后画面变清晰；如果车机与 Mac 能打洞建立**直连**，帧率会更高。

### 第三步：与 root 工具搭配调试车机软件

本软件只做「看 + 点」，你的 root 工具负责装应用、改文件、看日志，两者可以同时开着配合用：

- 用 root 工具 / 面板把车机 App 安装或更新 → 在远程控制界面里直接点开该 App 操作验证。
- 远程界面点开车机的「车辆模型」等应用调参数 → 同时用 SSH 调试。常用命令示例：
  ```bash
  # 查看进程与启动参数
  ssh root@<车机IP> 'ps aux | grep -E "QtCar|apviz|car"'

  # 找车机上的应用与服务
  ssh root@<车机IP> 'ls /home/thirdparty /var/car-menu 2>/dev/null'

  # 看某个服务日志（示例路径，按实际服务调整）
  ssh root@<车机IP> 'tail -n 80 /run/thirdparty/*/log 2>/dev/null'

  # 拷文件进/出车机
  scp local.apk root@<车机IP>:/tmp/
  ```
- 车机端自带的 `carview` 也可以单独当调试工具用（车机 shell 中）：
  ```bash
  export DISPLAY=:0
  sh /home/tesla/carview-run.sh grab - 70 > /tmp/screen.jpg   # 抓一帧到文件/标准输出
  sh /home/tesla/carview-run.sh tap 960 600 /dev/input/touch   # 点击车机坐标 (1920x1200)
  sh /home/tesla/carview-run.sh swipe 1100 310 1380 310 /dev/input/touch
  sh /home/tesla/carview-run.sh info                           # 窗口列表 + 触摸设备量程
  sh /home/tesla/carview-run.sh serve                          # 常驻：stdin 收 grab/tap/swipe，stdout 带长度前缀的 JPEG
  ```
- 电脑本机也可以直接用浏览器打开回退界面：`python3 app/server.py`（默认只监听 127.0.0.1，自动开独立窗口/浏览器），与原生 App 功能一致。

## 🧠 工作原理

```
┌────────────────────── Mac ──────────────────────┐        Tailscale（异地组网）       ┌──────── 车机 MCU2 ────────┐
│  Tesla 远程控制.app (Swift Cocoa 原生界面)        │                              │                            │
│    ├─ 显示画面 / 虚拟鼠标 / 点击拖动               │  SSH (root)  ──────────────▶  │  /home/tesla/carview       │
│    ├─ 设置（车机 IP、分辨率）                     │  流水线抓屏 + 触摸注入         │   XComposite → JPEG (400–1920px) │
│    └─ 内置本机服务 server.py (127.0.0.1:8760+)    │                              │  /home/tesla/carwake.sh    │
│          ├─ /api/screen  取帧                     │  ◀───────────────  常驻 serve  │   D-Bus 点亮屏幕 / 背光      │
│          ├─ /api/tap     点击/滑动                 │      长度前缀 JPEG + 4字节心跳 │  evdev: /dev/input/touch   │
│          ├─ /api/wake    点亮屏幕                  │                              │                            │
│          └─ /api/config  设置车机IP/分辨率         │                              │                            │
└──────────────────────────────────────────────────┘                              └────────────────────────────┘
```

- **抓屏**：车机端 `carview` 通过 `libXcomposite` 的 `XCompositeNameWindowPixmap` 拿到 QtCar 合成窗口的 Pixmap，`XGetImage` 读取后缩放 + libjpeg 编码。全分辨率原始像素与上次逐字节比较，未变化直接发 4 字节零长度心跳。
- **自适应**：本机服务在画面变化期间请求 448×280 / q22 小帧（约 7–9 KB），静止 1.2 秒后发一次 `force` 请求所配置分辨率的高清帧；触摸按下/滑动会立即切到动态档。
- **点击/滑动**：`carview` 写 `/dev/input/touch` 的 evdev 事件（MT 坐标按设备 ABS 量程换算 1920×1200 → 设备范围），支持触摸按下、多点槽位、BTN_TOUCH 以及 8 步插值滑动。
- **点亮屏幕**：`carwake.sh` 通过系统 D-Bus 写 `com.tesla.CenterDisplay` 的 `CD_displayState="2"`（Accessory）并设置 `DisplayManager.BacklightControl`。
- **自动部署**：本机服务首次连接时把 `deploy/` 下三个文件按大小比对同步到车机 `/home/tesla/`；因为车机 `/home`、`/var` 为 noexec，`carview-run.sh` 每次运行时把二进制复制到可执行的 `/run/car-menu/bin/carview` 再 `exec`。

## 📁 仓库结构

```
.
├── app/
│   ├── main.swift          # 原生 macOS 应用（Cocoa 窗口、虚拟鼠标、手势、设置、取帧）
│   ├── server.py           # 本机 HTTP 服务：SSH 通道、CarStream 流水线、自适应抓屏、触摸/唤醒
│   └── index.html          # 浏览器版回退界面（也是 server.py 的默认页面）
├── deploy/
│   ├── carview.c           # 车机端抓屏/触摸注入源码（C，dlopen XComposite + libjpeg）
│   ├── carview.gz.b64      # 已编译二进制（x86_64 Linux）的 gzip+base64 文本，构建时自动还原为 carview
│   ├── carview-run.sh      # 车机端启动包装（noexec 规避）
│   └── carwake.sh          # 车机端点亮屏幕脚本（D-Bus）
├── .github/workflows/      # GitHub Actions：打标签/手动触发时自动编译并发布 Release
├── scripts/
│   ├── build_app.sh        # 在 Mac 上编译并打包 Tesla 远程控制.app
│   └── build_carview.sh    # 在车机上重新编译 carview（说明与命令）
├── assets/                 # Info.plist 模板、图标（icon256.png.b64，构建时生成 icns）
├── LICENSE
└── README.md
```

## 🛠️ 构建

### 1) 编译 macOS App

需要 macOS 11+ 与 Xcode Command Line Tools（`swiftc`）：

```bash
bash scripts/build_app.sh
# 产物：build/Tesla 远程控制.app（ad-hoc 签名），可 cp -R 到 /Applications
```

`build_app.sh` 会编译 `app/main.swift` 为 `TeslaRemote`，生成 App bundle（Info.plist、icon.icns、内嵌 `server.py`、`index.html`、`deploy/`）并做 ad-hoc `codesign --force --deep --sign -`。

### 2) 重新编译车机端 `carview`（可选）

`deploy/carview` 已是可用的 x86_64 二进制（仓库以 `deploy/carview.gz.b64` 存放，`build_app.sh` 会自动还原）；如需改源码重编，在车机上（需要 gcc-13 与 X11/jpeg 头文件，或使用带 sysroot 的工具链）执行 `scripts/build_carview.sh` 中的命令，再将产物复制到 `/home/tesla/carview` 并 `chmod 755`。

### 3) 自动发布（GitHub Actions）

仓库包含 `.github/workflows/build-release.yml`：推送 `v*` 标签（或手动触发 workflow）时，会在 macOS runner 上重新编译 App 并自动创建 Release、上传 `Tesla-Remote-Control-Mac-<tag>.zip`。

## ❓ 常见问题

- **一直显示「车机离线」/红色**：确认车机已 root、车机上 Tailscale 在线（异地组网已开）、Mac 与车机同一账号；在 Mac 终端 `ssh root@<车机IP> echo ok` 是否免密成功。
- **连上了但黑屏**：点「点亮屏幕」；若仍黑屏，确认车机没有完全下电/休眠，必要时在 root shell 执行 `sh /home/tesla/carwake.sh`。
- **点击没反应**：确认 `carview tap` 默认设备 `/dev/input/touch` 存在（`sh /home/tesla/carview-run.sh info` 查看窗口与触摸量程）。
- **画面卡顿**：多半是走 Tailscale 中继；尽量让车机与 Mac 建立直连（同一局域网 / 手机热点与电脑同一网络时更容易直连），或在设置里调低静止分辨率。
- **首次安装提示「已损坏」**：`xattr -dr com.apple.quarantine "/Applications/Tesla 远程控制.app"`。

## ⚠️ 免责声明

- 本项目仅供**个人学习研究、调试验证自己的车辆**使用；车机 root、修改系统组件存在风险（可能影响质保、系统稳定性等），请自行评估并承担后果。
- 本项目不包含任何 root 工具或越狱方法，也不绕过特斯拉的安全/权限机制；所有操作都要求你**已经拥有车机 root 权限**并在车机上自行开启异地组网。
- 请遵守当地法律法规与车辆使用规范，**驾驶过程中请勿操作**本软件。

## 📄 许可证

[MIT](LICENSE)
