<p align="center">
  <img src="assets/icon.png" width="96" height="96" alt="Veil Icon" />
</p>

<h1 align="center">Veil</h1>

<p align="center">
  <strong>Zero-permission, whisper-quiet macOS menu bar manager.</strong><br/>
  Keep your favorite icons always visible, tuck away the clutter, auto-hide when returning to work, and lock clean for demos — zero Screen Recording, zero Accessibility permissions.<br/>
  <sub>零敏感权限的极简 macOS 菜单栏整理工具 · 常驻常用图标、一键折叠杂项、切回窗口自动收起、演示净屏模式、原生深浅色与中英文跟随</sub>
</p>

<p align="center">
  <a href="https://github.com/ashenray/Veil/releases/latest"><img src="https://img.shields.io/github/v/release/ashenray/Veil?style=flat-square" alt="Latest Release" /></a>
  <img src="https://img.shields.io/badge/macOS-12%2B%20(Universal)-000000?style=flat-square&logo=apple" alt="macOS 12+ Universal" />
  <img src="https://img.shields.io/badge/Permissions-None-2da44e?style=flat-square" alt="Zero Permissions" />
  <a href="LICENSE"><img src="https://img.shields.io/github/license/ashenray/Veil?style=flat-square" alt="MIT License" /></a>
</p>

---

## Preview / 界面预览

| Dark Mode (EN) | Light Mode (EN) | Dark Mode (简体中文) |
| :---: | :---: | :---: |
| <img src="assets/preview-dark.png" width="240" alt="Veil Dark Mode" /> | <img src="assets/preview-light.png" width="240" alt="Veil Light Mode" /> | <img src="assets/preview-zh-dark.png" width="240" alt="Veil Chinese Dark Mode" /> |

---

## Why Veil? / 核心亮点

- **Zero Sensitive Permissions / 零敏感权限**
  - Requires **no Screen Recording** (never triggers macOS's purple recording indicator), **no Accessibility access**, and **no background polling**. Built purely on standard AppKit `NSStatusItem` mechanics verified on **macOS 12 through macOS 26 (Tahoe)**.
- **Two-Zone Partition with Inversion Guard / 常用区与折叠区清晰分离**
  - Hold `⌘` and place favorite icons (e.g. [Vesper](https://github.com/ashenray/Vesper), Wi-Fi, Battery) to the **right** of `‹` to keep them always visible, and infrequent clutter to the **left** of the `│` hairline divider.
  - Built-in order verification guarantees Veil will never accidentally swallow your favorite icons on the right.
- **Auto-Hide on App Switch + Scroll Gesture / 切回工作窗口自动秒收起 & 滚轮手势**
  - Expand, click a hidden icon, and return to your app — Veil automatically tucks clutter back away without waiting for a timer (and stays open while your cursor is still in the menu bar).
  - Scroll over the Veil icon (or press `⌃⌥M`) to expand or collapse effortlessly.
- **Clean Presentation Mode (`⌃⌥H`) / 演示与录屏净屏模式**
  - Locks the menu bar collapsed even on external displays/projectors, ghosts Veil's own icon (`24%` subtle dot), and disables hover-to-expand so stray mouse movement never spills private icons during demos or screen recordings.
- **Display-Aware for Notched MacBooks / 刘海屏与外接大屏智能感知**
  - Automatically expands when docked to a wide external display and collapses when unplugged onto your built-in notched MacBook screen.
- **Calm Optical Aesthetics & Silent Updates / 苹果控制中心美学与静默更新**
  - Sister app to [**Vesper**](https://github.com/ashenray/Vesper): follows macOS Light/Dark Mode, System Accent Color, and language (**English**, **简体中文**, **繁體中文**), with a direct shortcut to macOS System Menu Bar Settings and a zero-popup 24h GitHub Releases update badge.

---

## Download & Install / 下载安装

### Homebrew (Recommended / 推荐，一行安装且自动跳过未签名弹窗)
```zsh
brew install --cask --no-quarantine ashenray/tap/veil
```

### Manual Download (`Veil-v*-macOS-Universal.dmg`)
- Download from [**GitHub Releases**](https://github.com/ashenray/Veil/releases/latest) (Universal Binary for Apple Silicon M1–M4 & Intel, macOS 12+).
- Open the `.dmg` and drag **Veil.app** into **Applications**.
- **First launch (unsigned open-source build — macOS 15+ Gatekeeper)**:
  - **GUI**: Click **Done** → open **System Settings → Privacy & Security** → click **Open Anyway** (**系统设置 → 隐私与安全性 → 仍要打开**).
  - **Terminal** (fastest):
    ```zsh
    xattr -cr /Applications/Veil.app
    ```

---

## Controls & Shortcuts / 快捷操作

| Action | Gesture / Shortcut |
| :--- | :--- |
| Expand / Collapse Hidden Zone | Left-click icon · Scroll over icon · `⌃⌥M` |
| Open Veil Settings | Right-click icon (`‹` or `│`) |
| Toggle Clean Presentation Mode | `⌃⌥H` |
| Rearrange Favorites vs. Hidden | Hold `⌘` and drag icons across `│` `‹` |

---

## Build from Source / 从源码编译

Requires Xcode Command Line Tools (`xcode-select --install`):
```zsh
./build.sh
```

---

## Sister Project / 同系列作品

- [**Vesper**](https://github.com/ashenray/Vesper) — Native, lightweight display controller for macOS & Windows (zero-permission ambient light adaptation, hardware DDC/CI, multi-monitor sync, dynamic HiDPI, Sunset auto-dim).

---

## License

[MIT](LICENSE) © 2026 [ashenray](https://github.com/ashenray)
