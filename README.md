# WeComWine

为 Windows 企业微信提供用户级 Wine/Flatpak 隔离运行、KDE Portal 文件选择器、
Fcitx5 输入法和 systemd 无人值守管理。本仓库是后续生成独立包的源码项目，
不包含企业微信安装包、Wine 前缀、用户数据或构建缓存。

现有部署已在 Debian 13、KDE Plasma 6 Wayland/XWayland 和 Fcitx5 环境验证；
本地 Deepin 单包固定使用互相匹配的 Deepin Wine 10.14、
`5.0.7.6005deepin11` 适配层和包内企业微信 5.0.7.6005，不再叠加
腾讯的更新版安装包。独立 Portal runner 继续使用 Wine 11，企业微信首次
安装版本同样固定为 5.0.7.6005；5.0.10.6015 到 5.0.10.6025 的内置升级结果
保留为历史兼容性验证记录。
仓库构建目标已跟进 Wine 11.16，完整 runner 构建和登录态回归仍单独记录。

企业微信、微信开发者工具和支付宝开发者工具现可共用独立基础包
`io.github.loveyu.Wine.Deepin//10.14deepin11-25.08`。它以 Flatpak 扩展挂载到各自的
`/app/shared-wine`，包含匹配的 Deepin 引擎、wineserver、Portal 模块、适配驱动和原生
运行库和常用字体；不包含企业微信客户端、预制前缀或账号。三个应用仍使用不同 App ID、前缀、
用户数据和进程，分别更新应用层。底层 ABI 升级时使用新版本分支，回归后再切换应用引用。

```bash
make shared-wine-runtime  # 从当前完整企业微信包提取并安装共享基础包
make shared-wecom-app    # 将已安装企业微信重新封装为引用基础包的应用层
```

`make deepin-flatpak-local` 的完整构建也会自动生成同一基础包和企业微信应用层，保留完整
构建缓存供后续增量编译。正在运行的企业微信实例继续使用原部署，下次启动加载共享包。
两个开发者工具在各自仓库运行 `make build-deepin-runner` 引用同一基础包。

共享包直接在 Wine 的字体目录中提供 Arial、Segoe UI、微软雅黑、宋体、Consolas、
Times New Roman、符号和 emoji 等常见字体，并补充 Noto CJK 与 DejaVu 回退。
默认从本机 `/usr/share/fonts/win10-fonts` 读取 Windows 字体，也可设置
`SHARED_WINE_WINDOWS_FONTS=/path/to/Fonts`；附加字体目录使用
`SHARED_WINE_EXTRA_FONTS=/path/to/fonts`。字体只进入本机基础包，源码仓库不保存字体文件。
每次构建在 `share/shared-wine/fonts.sha256` 中记录实际字体及摘要；应用前缀直接引用
基础包中的文件。已有瘦应用层也可以再次运行 `make shared-wine-runtime` 更新公共资源。

## 已验证能力

- Wine 11.16 传统 WoW64 构建配置，支持企业微信 32 位主程序和 64 位辅助组件；
  现有 16 个补丁已完成源码应用检查，构建时跳过已被上游合入的提交，真实冲突
  仍会使构建失败。
- Wine MR10060 Portal 补丁：兼容的打开、保存和目录对话框交给
  `xdg-desktop-portal-kde`。企业微信启动入口默认强制使用 Portal，即使应用注册
  Win32 hook/事件监听器也不回退 Wine 选择器；其他测试程序仍保留兼容的自动
  回退策略。
- 受限沙箱内不可访问的 Wine 用户目录链接会转换为前缀内部目录，避免
  `IFileDialog` 初始化崩溃；宿主文件仍按文件选择结果通过文档 Portal 授权。
- 回移 Wine 11.3 的 X11 剪贴板格式注册修复，并补齐 RichEdit 静态图片 OLE
  存储路径；32 位自动探针已覆盖 `CF_DIB`、`CF_DIBV5`、`CF_BITMAP` 和
  `CF_ENHMETAFILE`。已安装且校验通过时，默认使用用户自备的 Win2k 原生
  RichEdit 以保留图片粘贴能力；组件缺失或无效时自动回退 Wine 内置实现。
- KDE Wayland 下通过 CopyQ 观测新图片，将 `image/png` 私密临时转换为
  X11 `image/bmp`，使 Wine 可继续合成 `CF_DIB` 和 `CF_ENHMETAFILE`；
  文本剪贴板不受影响。
- Deepin Wine 10 保留厂商 wineserver，通过内置 RichEdit 直接读取桥接的
  `CF_DIB/CF_DIBV5`，再按企业微信兼容 CLSID 创建 OLE 图片对象。
- Deepin 的原生 `msftedit.dll` 使用 OLE 剪贴板取图；`ole32` 为
  `CF_DIB/CF_DIBV5` 提供有效数据介质，避免格式查询成功但实际取图返回
  `DV_E_TYMED (0x80040069)`。剪贴板探针同时校验实际取得的图片数据。
  修复通过共享运行时正式安装并由应用固定的扩展配置加载，系统重启后仍然有效；
  更新运行时后需要完整退出并重新启动企业微信。
- Fcitx5/XIM 预编辑、候选和中文上屏；候选框模式为 `overthespot`。
- Deepin 共享包内置常用字体，独立 Wine 11 runner 继续只读复用宿主 Noto Sans CJK SC。
- 每次启动读取 KDE/X11 的 `Xft.dpi` 并设置 Wine `LogPixels`，跟随系统缩放。
- 企业微信自绘阴影由应用管理，已移除宿主阴影抑制脚本和定时服务，避免外部
  窗口属性写入和隐藏操作干扰重绘。
- 不安装企业微信专用 KWin 强制系统边框规则，边框交由企业微信与 KWin 正常协商，
  避免强制边框残留导致窗口持续位于最顶层；宿主集成会配置仅放宽焦点防抢占的
  `wecom-wine-allow-focus` 规则（`fsplevel=0`），避免聊天图片预览等弹窗打开在
  最大化主窗口后方，卸载企业微信时自动移除。
- 安装或原地升级时自动备份并清理旧版本遗留的
  `wecom-wine-system-frame` KWin 规则，不修改用户的其他窗口规则。
- 最大化时仅在企业微信主窗口位于前台才映射其自绘顶栏。该顶栏是绕过 KWin
  管理的 X11 窗口；前台切换时同步隐藏/恢复，避免它覆盖其他应用的窗口按钮并
  截获点击。
- 将企业微信主窗口仅有的 48×48 低清图标替换为随包提供的 16～256 像素多尺寸
  图标，并在消息提醒期间持续校正应用重新提交的异常图标，避免任务栏图标锯齿
  或闪成黑色方块。
- 用户级 systemd 启动管理和官方 Wine runner 回滚；企业微信退出后保持停止。
- 默认给企业微信内置 Chromium 禁用 GPU 加速，避免 ANGLE 无法创建设备时持续
  重启 GPU 子进程并最终触发栈溢出；每次启动记录并只清理自己的 Flatpak 实例。
- Flatpak 默认不开放整个 home、host、摄像头、系统总线和容器 socket。

摄像头和屏幕共享不在范围内。企业微信 5.0.10.6025 的真实输入框图片粘贴、
Portal 文件入口、外部浏览器和内置 CEF 网页已完成当前 Wine 11.0 runner 验收；
托盘及 Wine 11.16 新 runner 仍需回归。

## 仓库结构

| 路径 | 用途 |
| --- | --- |
| `patches/wine-portal/` | Wine Portal 补丁及长路径修正 |
| `patches/wine10-portal/` | Wine 10.14 回移所需的最小兼容补丁 |
| `scripts/` | 构建、安装、切换、回滚、运行和验证 |
| `tests/` | Win32 Portal/IME smoke test 和 X11 输入驱动 |
| `flatpak/` | Flatpak 依赖与补丁来源记录 |
| `systemd/` | 用户级无人值守单元 |
| `desktop/` | KDE/桌面环境启动入口 |
| `icons/` | 企业微信桌面图标 |
| `PACKAGING.md` | 独立包拆分、发布阻塞项和安全边界 |
| `LAN_REPO.md` | 局域网 Flatpak 仓库发布、安装、更新和验证手册 |
| `THIRD_PARTY.md` | 第三方来源、摘要和再分发边界 |

## 开发检查与安装

新版 Deepin Flatpak 已携带完整宿主集成，首次启动会自动安装到
`~/.local/share/wecom-wine-flatpak` 并启用用户服务；以后更新应用，在新版应用
下次启动时同步包内脚本，不必另外下载源码。包含顶栏/工作区修正、残留阴影
清理、窗口图标和图片剪贴板桥接，也携带其他安装、诊断和维护脚本。
Flatpak 安装事务本身不执行宿主脚本，因此这一步发生在首次启动时。

宿主仍需提供 `python3`、X11 `libX11` 和 `xprop`/`xwininfo`/`xdotool`，工作区
修正另需 `wmctrl`，图标规范化另需 ImageMagick `magick`，图片剪贴板桥接另需
`magick` 与 `wl-paste`（Wayland，无 `wl-paste` 时回退 `copyq`）；缺少某项时对应功能记录日志并跳过，不自动用 sudo
安装系统软件。阴影查询的 Win32 程序已在包内编译，目标机器不需要 MinGW。

源码部署仍可使用：

```bash
make check
make install-user
systemctl --user enable --now wecom-flatpak-poc.target
```

卸载最后一个企业微信 Flatpak 后，用户服务在约 5 秒内自动停止辅助程序并按
安装清单删除脚本、用户服务、项目桌面入口及图标；如果服务当时未运行，则在
下次登录时清理。Wine 前缀、账号、聊天数据、日志、缓存、其他应用和共享 Wine
基础包均保留；安装目录中用户自行添加的文件也保留。仍安装另一个企业微信
应用 ID 或分支时，继续保留共用集成。需要手动只卸载宿主集成，可在源码目录
执行 `make uninstall-user`；若 Flatpak 仍安装，下次启动会重新部署。

## Flatpak 多包构建与安装

新制品统一使用 `io.github.loveyu` 命名空间。主 runner 与可选 RichEdit 兼容层
分别打包，腾讯企业微信安装程序始终单独下载和安装：

```bash
# 从已经构建的本地 OSTree 仓库只导出主包
make flatpak-bundles

# 私有 CI/自有机器同时导出 RichEdit 扩展
WECOM_RICHEDIT_DLL=/secure/path/riched20.dll make flatpak-bundles

# 用户级安装，不写入 /usr，也不自动安装企业微信
scripts/install-flatpak-bundles.sh \
  artifacts/flatpak/io.github.loveyu.WeComWine-0.1.0-x86_64.flatpak \
  artifacts/flatpak/io.github.loveyu.WeComWine.RichEdit-0.1.0-x86_64.flatpak

# 之后单独下载、校验并安装企业微信
systemctl --user start wecom-flatpak-poc-bootstrap.service
```

CI 入口为 `.github/workflows/package-flatpaks.yml`。公开主包由 GitHub 托管的
Ubuntu Runner 独立构建；线上工作流不接触微软 DLL，RichEdit 扩展只由 Release
安装脚本根据用户提供的本地文件生成。Flatpak、摘要和企业微信用户数据彼此独立。使用
自建 runner 引导安装时只补充 Wine Gecko/Mono 扩展，不再安装完整的
`org.winehq.Wine` 应用；全新安装的 Wine 前缀位于自建应用自己的 Flatpak 数据
目录，已有共享前缀则继续原地使用。

正式 Release 同时提供 `install-wecomwine-VERSION.sh`。用户下载这个脚本后，
它会继续下载并校验 CI 生成的 Wine Runner 与源码集成层；如需原生 RichEdit，
必须从用户合法持有的介质取得 DLL，再由脚本在用户机器上打包扩展：

```bash
curl -fLO \
  https://github.com/loveyu/WeComWine/releases/download/v0.1.0/install-wecomwine-0.1.0.sh

# 使用 Wine 内置 RichEdit 安装
bash install-wecomwine-0.1.0.sh

# 或在本机生成、安装用户自备 RichEdit 扩展
bash install-wecomwine-0.1.0.sh --richedit-dll /path/to/riched20.dll
```

安装脚本不会下载、缓存到源码树或公开分发微软 DLL。默认还会通过 bootstrap
独立下载、校验、安装并启动企业微信；传入 `--skip-wecom` 可只安装 Runner。

安装根目录默认为 `~/.local/share/wecom-wine-flatpak`。运行数据继续使用已验证的
兼容命名空间：

| 内容 | 位置 |
| --- | --- |
| Wine 前缀和本地 Flatpak 仓库 | `~/.local/share/wecom-flatpak-poc/` |
| 下载缓存 | `~/.cache/wecom-flatpak-poc/` |
| 状态和日志 | `~/.local/state/wecom-flatpak-poc/` |

保留旧命名空间是为了以后独立包可以原地接管现有 POC 部署，不复制 2 GB 以上
Wine 前缀。正式更名和迁移策略列在 `PACKAGING.md`。

## 日常维护

```bash
~/.local/share/wecom-wine-flatpak/scripts/status.sh
systemctl --user stop wecom-flatpak-poc.target
systemctl --user start wecom-flatpak-poc.target
journalctl --user -u wecom-flatpak-poc-app.service -f
```

企业微信内选择“退出”后服务保持停止，不会由 systemd 自动拉起；需要再次运行时，
启动 `wecom-flatpak-poc.target`。

正式前缀允许企业微信内置更新和组件安装。检测到内置更新包时，启动入口会在主
进程退出后继续等待更新器完成（最长 15 分钟），再清理本次 Flatpak 实例。

Deepin 模式的 bootstrap 使用包内前缀初始化器，不下载腾讯安装器或调用通用
Wine 11 的 `wineboot`、`winecfg`。已有 Deepin 前缀会保留内置升级后的客户端，
启动仍使用共享 Deepin Wine 10 的 `ole32` 图片粘贴修复。更新 Flatpak 后先完整
退出客户端，再从 Deepin 桌面入口启动一次，以自动同步新版宿主脚本；更新共享
基础包时也需完整重启客户端。客户端升级与 Wine/适配层升级分别进行，新客户端
版本仍须复验真实输入框的图片预览，不能仅凭包安装成功认定兼容。

独立的 `wecom-flatpak-poc-window-integration.service` 默认管理最大化自绘顶栏，
`make install-user` 会启用并立即启动该服务，后续登录时自动运行；它随图形会话
停止，独立于企业微信主服务，即使停止主服务后从 Flatpak 桌面图标直接启动
企业微信也会生效。它只匹配属于最大化企业微信
主窗口、宽度与主窗口相同且高度为 24～96 像素的 ARGB `override-redirect`
对话框；菜单、普通对话框和其他应用不会命中。切走企业微信时取消映射，重新
激活时恢复映射，因而不会用透明度掩盖仍可截获点击的窗口。若自绘最大化按钮同时错误设置了全屏状态，服务会仅撤销全屏标记，保留最大化
并让 KWin 按工作区重新布局，避免覆盖桌面底部面板；若企业微信的图片预览等
已获焦点子窗口因 Wine `XSetInputFocus` 异步时序仍被最大化主窗口压在后方，
服务会自动通过 `xdotool windowraise` 将其连同阴影抬回主窗口上方。可在该用户
服务的 systemd override 中设置 `WECOM_MANAGE_TITLEBAR_OVERLAY=0` 关闭兼容处理。该功能
依赖宿主已有的 `xdotool`、`xprop`、`xwininfo` 和 coreutils `stdbuf`，工作区修正
另需 `wmctrl`；缺失时自动降级，不阻止企业微信启动。

当受管无标题阴影对话框的 owner 窗口已不可见，或在存在受管无标题阴影候选时
打开/切回企业微信主窗口或切离至外部应用，窗口集成服务会异步检查一次残留阴影，
只对 owner 句柄已经失效的 `PerryShadowWnd` 发送正常关闭请求 `WM_CLOSE`；当屏幕
不存在受管无标题阴影候选时跳过 Wine 探针，避免普通切窗与关窗抢占 `wineserver`。
关闭前重新核对 HWND、XID、进程和 owner 状态；同一次前台停留不反复触发，
同一孤儿窗口在冷却期内不反复触发，检查不阻塞顶栏同步，最长运行 15 秒。
自动清理依赖下面的查询工具和 coreutils `timeout`，缺失时跳过；设置
`WECOM_CLEANUP_SHADOW=0` 可关闭自动清理。

残留阴影也可通过 `scripts/inspect-wecom-shadow.sh` 只读识别，依赖宿主
`flatpak`、`xwininfo` 和当前 X11 `DISPLAY`；从源码直接运行时另需
`i686-w64-mingw32-gcc`，从包内安装时复用预编译程序。脚本在
已运行的 Deepin Flatpak 内查询企业微信 `PerryShadowWnd`：阴影仍可见，而
owner 已失效（`reason=owner-invalid`）或隐藏（`reason=owner-hidden`），300 毫秒
后再次确认，并核对 X11 窗口仍映射。输出包含动态读取的 XID、HWND、进程 ID、
owner 和位置尺寸，默认不修改窗口。手动清理使用
`scripts/inspect-wecom-shadow.sh --cleanup`，也只关闭 owner 已失效的阴影；
owner 仍有效但隐藏的窗口继续只报告。退出码为 0（未发现或清理请求完成）、
1（只读模式发现残留）或 2（检查/清理失败）；查询时使用的临时文件结束后
清理，不终止企业微信进程。

Deepin Flatpak 的启动入口在独立前缀内持有非阻塞文件锁；重复点击桌面图标会
直接复用当前运行状态，不会再次启动 `WXWork.exe`。Deepin runner 生效时，用户
集成安装器也会移除旧的“企业微信（Wine Flatpak）”入口，只保留 Deepin 官方包
导出的桌面入口。

当前本机 Deepin Flatpak 完整携带 Deepin Wine 10.14、官方企业微信代码包、
`WINEPREDLL` 适配目录、中文字体、轮廓版 Noto Emoji 和所需
`deepin-wine-helper` 资源。启动入口会把 Noto Emoji 安装到独立 Wine 前缀，并将
它加入 Tahoma 回退链，同时把 `Segoe UI Emoji` 映射到该字体；企业微信的
DirectWrite/Skia 文本路径因此能取得 emoji 字形，不依赖宿主的微软字体。企业微信进程使用
整套 ABI 匹配的 Deepin 引擎和适配模块；包内仍保留 Wine 11 文件，但不把两代
`user32`、`win32u` 或 `winex11` 模块混合加载。实测混合窗口栈会触发 Wine
user-driver 版本不匹配或 USER 锁断言，而完整 Deepin 引擎可将
`SearchResultWindow2` 从 1×1 未映射状态正确映射为搜索结果窗口。

企业微信 CEF 继续传入 `--disable-gpu` 使用软件渲染。独立 Wine 11 Portal runner
仍保留固定摘要校验的 32/64 位 `comdlg32` 和 Explorer 补丁；Deepin 单包使用独立
Wine 10.14 源码构建的 32/64 位 Portal `comdlg32` PE 和 64 位 Unix 模块，并覆盖包内
`WINEPREDLL` 的同名 PE 模块，避免企业微信误载 Wine 11 ABI。两个开发者工具的
Wine 11.17 构建目录不参与该构建。

64 位 Unix 模块同时导出原生和 WoW64 调用表，使 32 位企业微信的发送文件、
文件夹选择也能进入系统 Portal。缺少 WoW64 表时，即使已设置
`WINE_FORCE_PORTAL=1`，后端句柄仍为空并退回 Wine 选择器；这类问题需更新
共享 Wine 基础包并重新启动客户端，仅更新宿主脚本不会生效。

企业微信具有独立的代理配置和连接路由，正式启动入口默认清除继承自宿主的
`HTTP_PROXY`、`HTTPS_PROXY`、`ALL_PROXY`、`NO_PROXY` 等大小写环境变量，避免
环境代理干扰消息长连接。确需让企业微信继承这些变量时，可设置
`FORCE_ENABLE_PROXY_WECOM=1`；同时接受 `true`、`yes` 或 `on`。

本地 Deepin 包显式开放宿主 `home`，用于在文件选择器和文件管理器中浏览完整的
用户目录；该路径中的文件不再受 Document Portal 单文件授权隔离。
该权限范围较大，仅适用于当前受信任的企业微信专用包。访问其他未开放目录时，
文件和文件夹选择仍强制使用 XDG Desktop Portal 提供的系统选择器，而不是 Wine
选择器。

点击收到的常见办公文档、压缩包、图片、音视频或文本附件时，前缀中的
`WeCom.HostOpen` 文件关联会把文件交给 `winebrowser.exe`，再经 Flatpak
OpenURI Portal 使用宿主系统默认应用打开。关联同时写入该专用前缀的用户和
机器 Classes 视图，避免预置的 `pngfile` 或空 ZIP ProgID 覆盖用户关联。
可执行文件和脚本类型不会注册到
该关联。

Deepin 单包与独立 Wine 11 Portal runner 均携带 `explorer.exe /select` 宿主路由补丁：
处理 `explorer.exe /select` 时，定制分支会把前缀内的 `C:` 路径映射到宿主可见的 Flatpak
数据目录，并将 `Z:` 路径中的 Document Portal 授权 ID 反查为原始宿主文件，再交给
`org.freedesktop.FileManager1.ShowItems`；由当前桌面的默认文件管理器打开目录并
选中附件，因此可以浏览原目录中的其他文件，并不依赖 Dolphin。无法取得门户
元数据或 FileManager1 服务时，使用 `xdg-open` 回退。
`/desktop` 和其他 Explorer 参数仍使用 Wine 原实现。

Deepin 单包启动时只把 Wine 迁移生成的内置模块链接切回包内
`/app/deepin-wine10-stable`，保留登录数据、注册表和历史
`system32`/`syswow64` 备份。迁移和正常启动均不调用 WineDbg，也不会自动打开
聊天或链接。

### Deepin 稳定基线与恢复检查

Deepin 模式的稳定基线是一个不可拆分的组合：企业微信 `5.0.7.6005`、适配包
`5.0.7.6005deepin11` 和 Deepin Wine `10.14deepin11`。不要在该前缀中运行官方
5.0.10 安装器，也不要用普通 Wine 11 启动其 32 位主程序。每次源码升级、Runner
切换或故障恢复前，先重新部署用户级脚本并检查状态：

```bash
make install-user
~/.local/share/wecom-wine-flatpak/scripts/status.sh
```

状态输出中的 `package` 应为 `5.0.7.6005deepin11`，`engine` 应为
`deepin-wine-10.14`，`verified` 应为 `yes`。若已知稳定 Bundle 仍在本地，可按
以下顺序恢复应用而不删除登录数据：

```bash
systemctl --user stop wecom-flatpak-poc.target
flatpak install --user --reinstall \
  artifacts/deepin-private/io.github.loveyu.WeComWine.Deepin-\
20260908.3-5.0.7.6005deepin11-x86_64.flatpak
scripts/switch-to-deepin-runner.sh --start
```

遇到状态 73 和 `.wine10-migration-backup` 时，不要执行
`flatpak uninstall --delete-data`，也不要删除整个 Wine 前缀。新版迁移脚本会复用
内容完整且标记为 Wine 11 的既有备份；其他情况应先停止服务、保留并检查备份，
再处理。版本判断必须同时核对 `.deepin-wecom-package` 与 `.wine-engine`，不能只看
Flatpak 名称或企业微信窗口。

默认启用任务栏窗口图标管理，只处理 KWin `_NET_CLIENT_LIST` 中 `WM_CLASS` 为
`wxwork.exe` 的受管窗口，不修改托盘图标，也不清除企业微信用于消息提醒的
`WM_HINTS`。管理器从随包图标生成标准 X11 多尺寸 `_NET_WM_ICON`，并写入 KDE
桌面文件关联；设置 `WECOM_MANAGE_WINDOW_ICON=0` 可临时关闭。该功能依赖宿主
已有的 `python3`、ImageMagick `magick` 和 X11 `libX11`，缺失时自动降级，不
阻止企业微信启动。

在 Wayland 会话下默认启用托盘容器归位助手（`park-wecom-tray-container.py`），
由宿主集成服务在企业微信运行期间事件驱动运行：KDE `xembedsniproxy` 每次转发
托盘点击后会把透明 X11 `override-redirect` 容器停留在系统托盘图标正上方，在
KWin Wayland 的 `UnmanagedLayer` 拦截后续点击导致打不开企业微信。助手仅精准
匹配包裹企业微信 `explorer.exe` 托盘窗口的零透明度容器，在点击转发完成且
`ShapeInput` 清空后将其移至屏幕外（`(-256, -256)`），不影响图标绘制和未读
消息闪烁；非 Wayland 会话自动跳过，设置 `WECOM_PARK_TRAY_CONTAINER=0` 可关闭。

默认启用图片剪贴板桥接：在 Wayland 会话下通过 `wl-paste --watch` 事件驱动监听
常见图片格式（`image/png`、`image/webp`、`image/jpeg`、`image/tiff`、`image/bmp`），
无 `wl-paste` 时自动回退 `copyq`；桥接进程通过 `libX11` 直接托管 X11 `CLIPBOARD`
选区，以 `PropModeAppend` 方式交付标准 `image/bmp`（避开 `xclip` 与 XWayland 的
`INCR` 分块在 Deepin Wine 10 中超时卡死的问题），同时保留原图格式供 Wayland
应用继续使用。宿主缺少 `python3`、`magick` 或 `wl-paste`/`copyq` 时自动降级，不
阻止企业微信启动。设置 `WECOM_IMAGE_CLIPBOARD_BRIDGE=0` 可显式关闭。

缩放检测优先使用 `Xft.dpi / 96`，其次使用 KScreen 输出倍率，无法读取时回退
到 100%。可用 `WECOM_SCALE_FACTOR=1.5` 显式覆盖；允许范围为 0.5～4。
Wine DPI 写入和企业微信启动位于同一个 Flatpak/wineserver 生命周期，避免共享
前缀的注册表写入竞争。

默认启用 `--disable-gpu`，让企业微信内置 Chromium 使用软件合成。在隔离测试
新版 Wine 图形栈时，可给运行服务设置 `WECOM_DISABLE_GPU=0` 临时恢复 GPU
路径。异常退出后的清理由 Flatpak instance ID 精确定位，不会终止使用同一
应用 ID 的构建或冒烟测试实例。

启动入口会检查当前企业微信版本的 `compatible_web/libcef.dll`。CEF 107 在
Wine 映像映射上可能得到 `PAGE_WRITECOPY`，却强制断言旧保护属性必须为
`PAGE_READWRITE`，导致 renderer 以 `EXCEPTION_BREAKPOINT` 在
`libcef.dll+0x16a59ac` 退出。兼容脚本按完整指令结构唯一匹配，只跳过这个旧
保护属性断言，并在修改前按原文件摘要生成备份；`VirtualProtect` 失败分支和
CEF 沙箱保持不变。企业微信升级不受版本或摘要上限约束：未知指令布局只记录
`cef-compat.status` 并安全跳过，不会阻止新版本启动。可设置
`WECOM_CEF_COMPAT_PATCH=0` 禁用该兼容处理。

企业微信默认设置 `WECOM_FORCE_PORTAL=1`，将兼容的 Win32 文件打开、保存和
目录选择请求强制交给 `xdg-desktop-portal`；KDE 会由
`xdg-desktop-portal-kde` 显示系统原生选择窗口。Dolphin 是文件管理器而不是
Portal chooser，但两者使用同一套 KDE 文件组件和位置/书签集成。临时诊断 Wine
原生对话框时可设置 `WECOM_FORCE_PORTAL=0` 回退自动策略。企业微信真实入口
已捕获到 `FileChooser.OpenFile`，主 Portal 明确转发到 KDE 后端；选择完成后
Document Portal 只向本 Flatpak 应用授权所选对象，没有开放整个宿主 Home。
企业微信不会直接读取标准 `IFileOpenDialog` 结果，而是在 `OnFolderChange` 中经
`SID_STopLevelBrowser` 获取 `IFolderView2`，再于 `OnFileOk` 读取 Shell View
选择。Portal 没有 ExplorerBrowser 时这条链原本为空；定制 Wine 现仅在 Portal
已返回结果时提供只读 Shell View 代理，将 Document Portal 授权后的
`IShellItemArray` 交给应用。已登录真实入口完成文本文件选择并进入发送流程，
服务未重启；保存和纯目录模式继续由自动 Portal 探针覆盖。

可选原生 RichEdit 运行入口把 DLL 和注册表覆盖持久写入正式前缀；整个前缀保持可写，
企业微信内置更新器和组件安装器对 `Program Files`、注册表及用户目录的修改均会
保留。Win2k `riched20.dll` 单 DLL 已确认可被企业微信加载并完成启动，但会
增加约 14 秒冷启动时间；微软 DLL 只允许从用户持有的合法介质提取，不进入
仓库或发行包。配置用户自备 DLL：

```bash
~/.local/share/wecom-wine-flatpak/scripts/install-native-richedit.sh \
  /path/to/riched20.dll
```

安装器只接受已验证的 Win2k 32 位 DLL 摘要。有效组件默认启用，并在
`native-richedit.status` 中记录状态；设置 `WECOM_NATIVE_RICHEDIT=0`
可临时恢复 Wine 内置 RichEdit，设置 `WECOM_REQUIRE_NATIVE_RICHEDIT=1`
可在原生组件缺失或非法时拒绝降级启动。

企业微信 5.0.10.6025 在原生 RichEdit 启用时产生的三次新转储均为
`0xc00000fd`，异常入口固定在 Wine `ntdll.dll+0x44c2c`；可恢复栈主要属于
`WXWork.exe`、`client_extension.dll` 和 Wine 系统模块，没有直接捕获到
`riched20.dll` 栈帧。切换到 Wine 内置 RichEdit 后，相同含图片聊天仍产生同样
异常的第四次转储，因此可排除“必须加载原生 RichEdit 才会崩溃”，但尚不能排除
RichEdit 调用路径或企业微信自身的布局递归。此前两次转储生成时
阴影抑制器都写入了同一类 X11 opacity 属性，与企业微信周期性移除属性
形成 PropertyNotify 争抢。暂停阴影抑制器后，群公告、内置网页、企业微信文档
和邮件路径均未复现这类主进程栈溢出；该问题的根因仍未查明，且与已经确认并
修复的 CEF renderer `EXCEPTION_BREAKPOINT` 是两个独立故障。后续仅在主进程
再次出现 `0xc00000fd` 时结合新转储和当时操作继续定位。

定时取消映射阴影的方案也会被企业微信自动恢复，因此已删除阴影抑制脚本、
启动诊断开关和定时服务。

## 常见问题

**主屏右上角出现无法隐藏的“关闭”白框，挡住其他窗口的点击。**
企业微信 tooltip 未随指针离开而隐藏并残留（触发路径疑似为指针经屏幕边缘
离开主屏）。窗口表现为 `com.qq.weixin.work.deepin` / `wxwork.exe` 名下无标题、
约 27×18 逻辑像素的非普通小窗，可在 KWin 窗口列表中看到。`wecom-flatpak-poc-window-integration.service`
会在切走企业微信主窗口时自动调用 `scripts/cleanup-wecom-stuck-tooltip.sh` 清理
（可通过 `WECOM_CLEANUP_STUCK_TOOLTIP=0` 关闭），也可手动执行一键清理：

```bash
~/.local/share/wecom-wine-flatpak/scripts/cleanup-wecom-stuck-tooltip.sh
```

**最大化企业微信切到后台后，右上角自绘按钮仍挡住前台应用点击。**
确认 `wecom-flatpak-poc-window-integration.service` 正常运行，必要时重启
`wecom-flatpak-poc.target`；服务命中条件与关闭方式见「日常维护」。

**主窗口已关闭但屏幕残留灰色阴影框。**
owner 已失效的 `PerryShadowWnd` 残留。用 `scripts/inspect-wecom-shadow.sh`
只读确认，加 `--cleanup` 清理；主窗口重新激活时也会自动清理一次。

**内置网页、企业微信文档或邮件白屏，renderer 以 `EXCEPTION_BREAKPOINT`
退出。**
CEF 107 对 Wine `VirtualProtect` 返回 `PAGE_WRITECOPY` 的旧断言所致，启动
入口会定点修补并保留摘要备份；检查前缀内 `cef-compat.status`，不要手工
替换 `libcef.dll`。

**含图片聊天触发主进程 `0xc00000fd` 栈溢出。**
历史转储与已删除的阴影抑制器存在时序关联，删除后未复现，根因未查明；再次
出现时采集转储与触发前操作继续定位，不要预先归因原生 RichEdit。

**搜索面板打开后无结果显示。**
多因跨版本混用 Deepin `user32`/`win32u`/`winex11` 与 Wine 11 引发
user-driver ABI 不匹配；保持企业微信 5.0.7.6005、适配层与 Deepin Wine
10.14 的固定组合，不单独替换引擎模块。

**emoji 显示为方块或空白。**
包内 Noto Emoji 注入在更新后未同步；完整退出客户端，再从桌面入口启动一次
重新注入字体。

**文件选择弹出 Wine 原生对话框而非 KDE 选择器。**
确认没有设置 `WECOM_FORCE_PORTAL=0`；强制策略仍退回 Wine 选择器时，多为
共享基础包缺少 WoW64 Portal 调用表，更新共享基础包并完整重启客户端，仅更新
宿主脚本无效。

**桌面代理开启后企业微信消息连不上。**
启动入口默认清除 `HTTP_PROXY`、`HTTPS_PROXY` 等变量以保护消息长连接；确需
继承宿主代理时设置 `FORCE_ENABLE_PROXY_WECOM=1`。

**状态检查提示 `package`/`engine`/`verified` 与基线不符，或出现状态 73 与
`.wine10-migration-backup`。**
先 `make install-user` 重新部署脚本再核对；恢复时不要执行
`flatpak uninstall --delete-data`，也不要删除整个 Wine 前缀，步骤见
「Deepin 稳定基线与恢复检查」。

**冷启动比以往慢约 14 秒。**
原生 Win2k `riched20.dll` 的已知开销；不需要原生图片粘贴路径时可用
`WECOM_NATIVE_RICHEDIT=0` 回退内置 RichEdit。

**界面缩放与桌面不一致。**
缩放自动检测失败时回退 100%；用 `WECOM_SCALE_FACTOR` 显式覆盖，允许
0.5～4。

## 构建定制 runner

```bash
systemctl --user restart wecom-flatpak-poc-build.service
systemctl --user restart wecom-flatpak-poc-switch.service
systemctl --user restart wecom-flatpak-poc-portal-test.service
```

权威构建入口是 `scripts/build-portal-wine.sh`。它按需安装用户级 Freedesktop
SDK、配对编译 Wine 64/32 位、导出本地 OSTree 仓库并安装 runner。构建完成后
可清理 SDK 和中间目录；运行所需 Platform 扩展必须保留。

回到官方 Wine runner：

```bash
~/.local/share/wecom-wine-flatpak/scripts/rollback-runner.sh
```

## 生成源码归档

```bash
make dist SOURCE_DATE_EPOCH=0
```

输出位于 `dist/`，包含固定顺序、时间戳和 owner 的源码压缩包及 SHA-256 文件。
该归档不是最终 Flatpak bundle，也不包含腾讯二进制。正式发行要求见
`PACKAGING.md`。
