# Soft Porcelain MPV

面向本地追番定制的 Windows MPV 播放器配置，基于 [`mpv-lazy`](https://github.com/hooke007/mpv_PlayKit)。

> 手机端应用：[瓷白 MPV（Android）](https://github.com/CWINDOWX/mpv-soft-porcelain-android)

> [!NOTE]
> 本仓库仅包含配置与脚本，不含 MPV 程序本体。请先下载 `mpv-lazy`，再替换其中的 `portable_config` 目录。

---

## 预览

![主界面](docs/screenshots/player-overview.png)

| 画质预设 | 弹幕样式面板 |
| :---: | :---: |
| ![画质预设](docs/screenshots/shader-menu.png) | ![弹幕样式面板](docs/screenshots/style-panel.png) |

---

## 功能

- **界面与主题**：6 套浅/暗色柔和主题、圆角边框与常驻标题栏、居中双栏设置中心 `Ctrl+,`、自定义界面与弹幕字体。
- **本地番剧弹幕**：自动哈希与番名匹配、手动搜索、外部 XML 导入、时间延迟、右侧实时样式面板 `Ctrl+Shift+D`。
- **画质预设**：原画 / Anime4K 轻量 / Anime4K 高清 / 老番修复，支持叠加去色带与 60fps 补帧并自动记住。
- **跳过 OP / ED**：章节自动识别片头、片尾、预告，支持询问、自动或关闭。
- **Bangumi 同步**：识别番剧与集数、一键标记已看、片尾提醒或自动同步、自定义反向代理地址。

---

## 安装与使用

1. 下载并解压 Windows 版 [`mpv-lazy`](https://github.com/hooke007/mpv_PlayKit)。
2. 备份原 `portable_config`，将本仓库克隆为 `mpv-lazy\portable_config`：
   ```bash
   git clone https://github.com/CWINDOWX/mpv-soft-porcelain.git portable_config
   ```
3. 将视频拖入 `mpv.exe` 即可播放。

- **配置入口**：按 `Ctrl+,` 或点底栏设置图标打开设置中心，统一管理主题、字体、画质、弹幕 API 与 Bangumi 账号。
- **弹幕接口**：留空不内置公共中继，请在「设置 → 弹幕」填入兼容弹弹play v2 的 API 地址。

---

## 常用快捷键

| 功能 | 快捷键 |
| :--- | :--- |
| 设置 | `Ctrl+,` |
| 右键菜单 | 鼠标右键 / 中键 |
| 播放列表 | `Tab` |
| 弹幕开关 | `Z` |
| 弹幕样式面板 | `Ctrl+Shift+D` |
| 搜索弹幕 / 弹幕菜单 | `Ctrl+D` / `Shift+D` |
| 画质预设菜单 | `Shift+A` |
| 切换上 / 下一个画质预设 | `A` / `D` |
| 跳过片头 / 片尾 | `S` |
| 撤销自动跳过 | `Alt+Backspace` |
| Bangumi 菜单 | `Ctrl+B` |
| 画面截图 / 窗口截图 | `Ctrl+S` / `Ctrl+Shift+S` |
| 倍速 | `[` / `]` 或 `{` / `}` |
| 快捷键 | `Ctrl+I` |

---

## 致谢与协议

原创脚本与主题修改采用 **MIT License**，第三方组件保留原协议（见 [LICENSE.md](LICENSE.md)）：

| 组件 | 来源 | 协议 |
| :--- | :--- | :--- |
| mpv-lazy / mpv_PlayKit | [hooke007/mpv_PlayKit](https://github.com/hooke007/mpv_PlayKit) | CC BY-NC-SA 4.0 / 混合协议 |
| uosc | [tomasklaen/uosc](https://github.com/tomasklaen/uosc) | LGPL-2.1 |
| uosc_danmaku | [Tony15246/uosc_danmaku](https://github.com/Tony15246/uosc_danmaku) | MIT |
| thumbfast | [po5/thumbfast](https://github.com/po5/thumbfast) | MPL-2.0 |
| Anime4K / hdeband 着色器 | 见各 `.glsl` 文件头 | MIT / LGPL |
| Material Icons | Google Material Icons | Apache-2.0 |

> [!IMPORTANT]
> 本整合配置仅供个人非商业使用。
