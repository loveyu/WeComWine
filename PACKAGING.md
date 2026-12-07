# 独立包准备说明

## 建议交付物

项目最终区分三个独立层：

1. `io.github.loveyu.WeComWine` Flatpak runner：包含 Wine 11.16、传统 WoW64
   32/64 位运行库、Portal 补丁和 smoke test，不包含腾讯二进制。
2. `io.github.loveyu.WeComWine.RichEdit` 可选 Flatpak 扩展：只接受固定摘要的
   用户自备 Win2k 32 位 `riched20.dll`，仅在私有 CI 和用户自有机器之间分发。
3. `wecom-wine-flatpak` 用户级集成层：包含下载校验、前缀初始化、systemd
   单元、桌面入口、切换/回滚和诊断脚本。

当前 Deepin 交付拆成共享基础包和应用层两个 Flatpak：

- `runtime/io.github.loveyu.Wine.Deepin//10.14deepin11-25.08`：独立 Wine 扩展，供企业微信、
  微信开发者工具和支付宝开发者工具通过 `/app/shared-wine` 共用。包含引擎、ABI 匹配的适配 DLL、原生
  依赖、Wine 辅助资源和常用字体；来源 commit、模块摘要保存在 `share/shared-wine/source.txt`。
- `app/io.github.loveyu.WeComWine.Deepin//stable-25.08`：企业微信应用层，通过兼容链接保持
  既有 `/app/deepin-wine10-stable` 等路径有效，前缀和登录态不需要随拆包迁移。

应用层完整携带 Deepin/统信官方企业微信包
`5.0.7.6005deepin11` 的适配目录、`files.7z`、企业微信 5.0.7.6005 预制前缀、
匹配 Wine 10 的图片粘贴 RichEdit、注册表和辅助文件。该单包不下载、封装或安装腾讯官方
5.0.10.6025。企业微信运行路径使用完整 Deepin Wine 10.14 和匹配的
`WINEPREDLL` 适配层；Wine 11 文件仍保留在基础包中供 Portal 辅助路径使用，但不与
Wine 10 的窗口栈混合加载。

Flatpak 同时封装文泉驿微米黑字体、轮廓版 Noto Emoji、`deepin-wine-helper`
资源、7z 与所需原生库 ABI；启动时把 Noto Emoji 注册到独立 Wine 前缀，追加为
Tahoma 的字体回退，并将 `Segoe UI Emoji` 替换为该字体，避免 emoji 缺字显示为空白
或方块。所有 WineDbg 入口在构建和
前缀迁移时移除，禁止以调试模式运行。HTTP/HTTPS
链接仍由 `winebrowser.exe` 和 Flatpak OpenURI Portal 交给系统默认浏览器。
收到的常见非可执行附件也通过前缀内的 `WeCom.HostOpen` 关联交给同一 OpenURI
Portal；专用前缀的用户/机器 Classes 视图保持一致，避免 Wine 11 预置关联覆盖后
无响应或弹出 Wine 的“打开方式”窗口。
包内保留的 Wine 11 32/64 位 `explorer.exe` 对 `/select` 增加宿主 FileManager1 转发，
支持前缀 `C:` 附件，并将 Document Portal `Z:` 路径还原为宿主原文件，使文件
管理器能够显示完整目录；其他参数保留 Wine 原行为。
独立 Portal runner 使用固定摘要校验的 Wine 11.16 `comdlg32` 32/64 位 PE 与 Unix
模块；Deepin 单包另行从 Wine 10.14 源码构建同一 Portal 补丁的 32/64 位 PE 与
64 位 Unix 模块，按 Deepin 新 WoW64 布局覆盖 Wine 10 引擎目录和包内
`WINEPREDLL` 适配副本。
Deepin 的原生 `msftedit.dll` 不经过内置 RichEdit 的 DIB 兼容路径；
两种架构的 `ole32.dll` 也必须同时覆盖引擎和适配目录，使 OLE 消费者能取得
`CF_DIB/CF_DIBV5` 的全局内存数据。仅检查 `QueryGetData` 成功不足以验证粘贴，
须运行剪贴板探针确认 `GetData` 返回成功且图像头有效。
64 位 `comdlg32.so` 必须导出 `__wine_unix_call_wow64_funcs`，构建时检查该符号，
否则 32 位企业微信在强制 Portal 模式下仍会因后端句柄为空退回 Wine 对话框。
两套构建缓存、构建清单和加载路径相互独立，不把 Wine 11 模块装入企业微信进程。
Deepin 单包声明 `--filesystem=home`，使企业微信能够直接浏览完整用户目录；这是
本地受信任部署的显式宽权限配置，不假定其他机器存在 `/data`。未开放位置仍由
XDG Desktop Portal 系统选择器按次授权，不回退到 Wine 文件选择器；打开所在
文件夹使用标准 FileManager1 接口，不绑定特定文件管理器。
首次启动会迁移既有 Deepin 前缀，保留登录数据并将旧 Wine 系统目录留作可恢复
备份。完整 Deepin 企业微信代码只进入本机私有包，不进入 Git。
包内企业微信 5.0.7 使用窄匹配 CEF 兼容补丁；启动环境固定
`WINE_WMCLASS=com.qq.weixin.work.deepin`。独立的宿主顶栏服务也兼容既有
`WM_CLASS=Wine` 窗口，仅在最大化主窗口失去焦点时隐藏其独立 ARGB 自绘顶栏，
避免覆盖其他应用右上角；若最大化主窗口同时带有错误的全屏标记，则仅撤销全屏，
使 KWin 按工作区边界保留桌面底部面板。

预制前缀中指向 `/opt/deepin-wine10-stable` 的 Wine 内置模块链接会映射到
`/app/deepin-wine10-stable`；从旧 Wine 11 单包切回时也只重写这些生成的符号链接，
不修改腾讯程序或用户数据。Flatpak 沙箱仍声明 `--allow=multiarch` 并启用 i386
兼容/GL 扩展，供企业微信 32 位主程序与 64 位辅助组件共同运行。

独立 Portal runner 所需的腾讯企业微信安装包由目标机器根据固定 HTTPS URL 下载
并校验 SHA-256，不能进入 Git、源码归档、公开 Flatpak 仓库或公开发行附件。
Deepin 单包不叠加该安装包，只使用 Deepin 包内的匹配客户端；上述本机私有包仅限
用户自有机器使用，不得上传或再分发。

独立 Portal runner 的企业微信外部图片粘贴还需要上述可选 RichEdit 扩展。DLL 不得
进入 Git、源码归档、公开 Flatpak 仓库或公开发行附件；私有 CI 通过受控文件路径
注入并在构建前校验固定 SHA-256。Deepin 应用层使用共享包内按 Wine 10 ABI 构建的
RichEdit，不依赖该用户自备扩展。

## 当前可用入口

```bash
make check
make install-user
make dist SOURCE_DATE_EPOCH=0
make flatpak-bundles
make shared-wine-runtime
make shared-wecom-app
make deepin-flatpak-local
```

- `make check` 校验 shell 语法、补丁数量，并阻止 EXE/MSI/Flatpak 二进制进入仓库。
- `make install-user` 安装到 `~/.local/share/wecom-wine-flatpak`，部署用户级
  systemd 和桌面入口，启用并立即启动独立的 X11 顶栏兼容和宿主生命周期服务，使直接启动
  Flatpak 也能获得兼容处理；企业微信本身需手动启动，不安装专用 KWin 窗口规则。
  离线部署可设置 `WECOM_SKIP_SYSTEMD_RELOAD=1` 跳过 systemd 重载及服务启用。
- 新版 Deepin 应用层在 `/app/share/wecom-host-integration` 携带同一份集成层，
  首次启动用 `flatpak-spawn --host` 自动安装，升级后按 payload 摘要检查并同步；
  为此新增 `org.freedesktop.Flatpak` 会话总线权限。该能力不依赖宿主 MinGW，
  `inspect-wecom-shadow.exe` 由打包机编译；其他宿主可选依赖仍按功能检查。
- 卸载监视器使用本机 `flatpak list` 判断用户级和系统级的所有企业微信应用；
  最后一个引用移除后按 `.installed-files.json` 删除集成文件，停止并禁用项目服务，
  保留用户新增文件及运行数据。它和安装器共用锁，并在清理前复查重装状态。
  `make uninstall-user` 提供相同的手动卸载入口；不使用 `--delete-data`。
- `scripts/install-native-richedit.sh /path/to/riched20.dll` 校验并安装用户自备
  RichEdit 到独立数据目录，不修改正式 Wine 前缀。
- `make dist` 生成排序、固定时间戳和固定 owner 的源码归档及 SHA-256 文件。
- `make flatpak-bundles` 从已构建 OSTree 仓库导出主 Flatpak；设置
  `WECOM_RICHEDIT_DLL=/secure/path/riched20.dll` 时同时生成私有 RichEdit 扩展。
- `make deepin-flatpak-local` 从 Deepin/统信官方应用商店下载并校验 Deepin 来源
  `5.0.7.6005deepin11` 包，携带固定摘要的企业微信 5.0.7.6005 预制前缀、完整
  Deepin Wine 10.14 引擎和匹配适配层，生成并安装独立应用 ID 的本地测试
  Flatpak。构建过程不再获取腾讯 5.0.10 安装包。生成物位于
  `artifacts/deepin-private/`，含官方适配二进制，仅限本机测试，不进入公开 CI、
  GitHub Release 或项目 Flatpak 仓库。
- `make shared-wine-runtime` 从本机现有完整 Deepin 包提取共享底层，或基于已安装基础包更新
  公共资源。字体取自本机 Windows 字体目录及 Noto/DejaVu，并记录 `fonts.sha256`，字体二进制
  只进入本机私有包。Wine 10 Portal 同时构建并安装 `comdlg32` 和 `shell32`，覆盖旧式目录选择；
  `make shared-wecom-app`
  复用已安装基础包、重新封装已安装的企业微信并更新宿主集成，不下载或升级客户端；
  基础包缺失时才先构建基础包，并导出带 commit 标识的新应用 bundle。
  重新封装只读取 Flatpak 应用部署中的模板，不读取用户运行前缀或聊天数据；
  使用当前源码的 AppStream 版本和宿主脚本，包括 Deepin 专用 bootstrap。
  完整构建同时导出基础包和应用层，
  基础包私有仓库默认位于 `~/.local/share/shared-wine-flatpak/repo`。跨机安装须先安装
  基础包，再安装应用层；完整构建在 `artifacts/deepin-private/` 同时生成两个 bundle
  及各自 SHA-256。卸载任一应用不会自动删除基础包，另一应用可继续使用。

- `make deepin-wine10-portal` 只在企业微信仓库的独立缓存中构建 Wine 10.14
  Portal `comdlg32` 模块；`make deepin-flatpak-local` 会自动执行同一检查。它不读取、
  修改或复用微信/支付宝开发者工具的 Wine 11.17 构建目录。
- `scripts/switch-to-deepin-runner.sh` 停止当前 runner，直接从 Flatpak 内置的
  Deepin 官方代码包初始化独立前缀并切换集成层；默认只准备、不启动，加
  `--start` 才会以正常模式启动。该入口不会运行 5.0.10 安装器；Deepin 模式启用
  适用于包内 5.0.7 的 CEF 补丁、
  OpenURI Portal 和宿主顶栏管理；不依赖独立 RichEdit Flatpak。
- `scripts/install-flatpak-bundles.sh MAIN.flatpak [RICHEDIT.flatpak]` 以用户级
  Flatpak 模式安装制品和集成层，但不自动安装企业微信程序。
- GitHub CI 把版本化 `install-wecomwine-VERSION.sh`、主 Runner、源码归档及统一
  `RELEASE_SHA256SUMS` 一起输出。安装脚本下载并校验 Release 制品；若用户传入
  自己合法持有的 `riched20.dll`，则仅在用户机器上生成并安装可选扩展。
- `scripts/package-richedit-extension.sh DLL OUTPUT.flatpak` 是上述用户侧扩展打包
  入口，固定校验摘要；它不负责获取微软文件。
- 自建 runner 模式下 bootstrap 只安装 Gecko/Mono 扩展，不安装完整的
  `org.winehq.Wine` 应用；企业微信前缀落在新应用的用户级 Flatpak 数据目录。

仅更新宿主集成可运行 `make shared-wecom-app`，无需重建历史 Wine 11 缓存。
如果目标机器尚未安装包含图片粘贴修复的基础包，应同时导出并安装基础包：

```bash
flatpak build-bundle --runtime \
  ~/.local/share/shared-wine-flatpak/repo Wine.Deepin.flatpak \
  io.github.loveyu.Wine.Deepin 10.14deepin11-25.08
flatpak install --user ./Wine.Deepin.flatpak
flatpak install --user ./io.github.loveyu.WeComWine.Deepin-host-integration-COMMIT-x86_64.flatpak
flatpak run --user io.github.loveyu.WeComWine.Deepin
```

最后一步在启动前校验并同步包内宿主脚本。后续客户端内置升级保留现有前缀，
bootstrap 不调用通用 Wine 11；Flatpak 升级沿用同一 App ID 和共享运行时分支。
升级后需复验实际加载的 Deepin Wine 10 模块与真实图片粘贴预览。

Flatpak runner 的权威构建实现是 `scripts/build-portal-wine.sh`；
`scripts/ci-package-flatpaks.sh` 在 CI 节点完成传统 WoW64 配对构建并调用
`scripts/package-flatpaks.sh` 生成多个单文件 Flatpak 和 `SHA256SUMS`。GitHub
Actions 入口为 `.github/workflows/package-flatpaks.yml`，全部公开制品在 GitHub
托管的 `ubuntu-24.04` Runner 构建。线上工作流不读取或生成微软 RichEdit DLL；
用户侧安装脚本只读取用户明确提供的本地路径。

用户级集成包不写入或维护 KWin 窗口规则；安装升级时仅迁移并清理本项目旧版本遗留的
`wecom-wine-system-frame` 规则。任务栏图标管理依赖宿主 `python3`、ImageMagick
`magick` 和 X11 `libX11`，依赖缺失时安全降级；它仅规范化企业微信任务窗口的
标准 X11 图标和 KDE 桌面文件关联。

公开制品不包含腾讯安装包、企业微信私有 `libcef.dll` 或其修改副本。CEF
兼容处理只分发指令特征校验与本地修补脚本，由用户从腾讯官方渠道安装或更新
企业微信后在自己的可写前缀中执行；原文件按摘要备份，未知布局不修改、不阻止
启动。上游官方 CEF 二进制若另行分发，必须同时满足 CEF/Chromium 及第三方
许可证通知要求，不能据此推定腾讯私有构建也可再分发。

## 正式发布前阻塞项

- [ ] 明确本项目自有脚本、测试和文档的许可证；第三方补丁继续遵守 Wine 许可。
- [x] 增加自托管 CI 的传统 WoW64 构建、多 Flatpak 导出、摘要和 artifact 上传流程。
- [ ] 将传统 WoW64 构建进一步转换为纯 flatpak-builder manifest。
- [ ] 增加 AppStream metadata、截图、版本和发行说明。
- [ ] 使用独立 GPG key 签名 Flatpak OSTree 仓库或生成受信任的 single-file bundle。
- [ ] 设计从 `wecom-flatpak-poc.*` 服务名和 XDG 数据目录迁移到正式名称的兼容策略。
- [x] 正式前缀保持可写，允许企业微信内置更新器升级；已验证版本只作为回归记录，
  不作为运行上限。
- [ ] 在干净用户账户执行安装、升级、回滚、卸载和数据保留测试。
- [x] 在本机完成两个 bundle 的用户级安装和全新企业微信独立安装，并在远程机
  完成旧应用 ID 到 `io.github.loveyu.WeComWine` 的原地前缀迁移。
- [ ] 扫码后完成企业微信真实输入框、收发文件、托盘、外部链接和内置网页验收。

## 发布安全边界

- 不把 Wine 前缀、聊天数据、二维码、Cookie、Token、日志或崩溃转储打包。
- 不默认开放整个 home、host、摄像头、系统总线或容器管理 socket。
- 只开放 `~/Downloads/WeCom` 作为文件交换目录。
- Portal 补丁仍是上游草案；每次 Wine 或企业微信升级必须重跑 Portal 和 Fcitx5
  自动测试，并进行一次登录后业务验收。
