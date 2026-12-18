# ArborTab 开发指南

ArborTab 让 Chrome 原生的**垂直标签栏**变成树状标签（Windows x64）。由两部分组成：

- **扩展**（`extension/`，MV3）：维护标签树（父子、折叠），执行所有结构操作（`chrome.tabs.move` 等），并把显示状态推给原生模块。
- **原生模块**（`native/`，`version.dll` 代理）：放在 `chrome.exe` 同目录，被浏览器进程加载后用 MinHook 接管标签栏的布局、绘制、鼠标和拖拽，实现缩进、隐藏、折叠标记、拖放落点。扩展经 Native Messaging 桥（`arbortab-bridge.exe`）连到本浏览器的命名管道；WebSocket 仅供开发工具使用（见“通信协议”）。
- **偏移量**：原生模块所需的函数 RVA、字段偏移、vtable 等按 Chrome 版本由 `resolver/` 从官方 PDB 生成，CI 签名后发布到 `offsets` 分支，运行时按 PDB key 下载、验签并永久缓存（见“偏移量”）。

## 目录结构

```
VERSION             发布版本号的唯一来源（MAJOR.MINOR.PATCH）
extension/          MV3 扩展；src/background/tree.js 是纯树模型，test/ 是单元测试；icons/ 由 assets/logo/make.py 生成
native/             version.dll 与 arbortab-bridge.exe（CMake + MSVC）
  src/core          基础设施：偏移量（offsets、offsets_trust 验签/撤回、offsets_key.h 公钥）、crash_guard（安全模式）、日志、路径
  src/features      各功能的 hook
  src/link          通信：server（与传输无关的消息处理）、pipe_server、ws_server、pipe_io（与桥共用）、protocol.h 协议号
  bridge/           arbortab-bridge.exe（Native Messaging 宿主，只转发字节）
  third_party/      vendored MinHook、nlohmann/json
resolver/           resolve.py + spec.yaml：从 chrome.dll + PDB 生成偏移量 JSON（缺任何一项即失败）；spec.yaml 的 schema 即偏移量 schema
offsets/            offsets 分支的样例副本（运行时实际从 GitHub 下载）：index.json + win64/s<schema>/<key>.json
packaging/windows/  随原生包发给用户的 install/uninstall 脚本（.cmd 包装 .ps1，兼容 Windows PowerShell 5.1）与桥的宿主清单 com.arbortab.bridge.json
assets/             logo（logo/make.py 生成）、README 截图
tools/
  ci/               CI 用：query-chrome.py、extract-chrome.ps1、offsets_index.py（offsets 分支布局）、offsets_diff.py（新旧偏移量对比）、offsets_sign.py（签名/撤回）、check_repo.py（一致性检查）、package.py（打包）
  dev/              本地开发：build-native.ps1、dev.py/dev.ps1（一键重建+重启沙盒）、sandbox.py、nativecheck.py
  re/               逆向/符号：pdbinfo.py、symq.py、dis.py
  test/             e2e.py（沙盒 Chrome 中的端到端检查）
.github/workflows/  ci.yml（检查+构建）、release.yml（tag → 正式 Release）、offsets.yml（每 6 小时发布新版 Chrome 的偏移量）
artifacts/ build/   本地产物（已 gitignore）
```

## 常用命令

```sh
# 构建原生模块 → artifacts/native/version.dll、arbortab-bridge.exe
pwsh -File tools/dev/build-native.ps1 [-Configuration Debug]

# 一键开发循环：构建 → 停沙盒 → 生成沙盒扩展副本 → 装 DLL、注册开发桥 → 启动 → 加载并重载扩展（核对运行标记）→ 从 native.log 核对构建与桥连接
pwsh -File tools/dev/dev.ps1 [-NoBuild]

# 停沙盒；--as-crash 让下次启动把这次当作异常退出（测安全模式）
uv run python tools/dev/sandbox.py kill [--as-crash]

# 扩展单元测试（树模型、协议检查）
node --test extension/test/*.test.mjs

# 版本号 / 多语言文案 / offsets 样例一致性（CI 同款）
uv run python tools/ci/check_repo.py

# 本地打包（与 release.yml 相同）
uv run python tools/ci/package.py --dll artifacts/native/version.dll --out dist

# 端到端（需沙盒 Chrome 已运行）
uv run --with websocket-client python tools/test/e2e.py tree|drop|drag-out|boundary-snap|tree-visual

# 直接驱动原生端点（不经扩展）/ 查看布局快照
uv run --with websocket-client python tools/dev/nativecheck.py --layout

# 生成偏移量
uv run --with pefile --with pyyaml python resolver/resolve.py --dll <chrome.dll> --pdb <chrome.dll.pdb> --out <key>.json

# 对比两份偏移量（只列字段/大小/常量等布局变化）
uv run python tools/ci/offsets_diff.py <old.json> <new.json>

# 偏移量签名 / 校验 / 撤回（sign、revoke 需要 OFFSETS_SIGNING_KEY）
uv run --with cryptography python tools/ci/offsets_sign.py sign|verify <root>
uv run --with cryptography python tools/ci/offsets_sign.py revoke <root> <文件或 sha256>
```

原生模块日志：`%LOCALAPPDATA%\ArborTab\logs\native.log`。

## 工作约定

- **只动沙盒 Chrome，不碰本机安装的 Chrome**。沙盒目录由环境变量 `ARBORTAB_SANDBOX` 指定（必填，未设置时 `sandbox.py` 直接报错），CDP 端口 9334（`ARBORTAB_CDP_PORT`）。
- 新版本 Chrome 需要新符号/字段时，改 `resolver/spec.yaml`，不要在原生代码里硬编码偏移（同时看“偏移量”里的 schema 规则）。
- **失败即不改动**：偏移量、协议、身份任一校验不通过，原生功能整体关闭、标签栏保持原样，并通过 `status` 让设置页说明原因。不要为了“能用”放宽校验。
- 用户可见文案改动要同步 `extension/_locales/` 全部 8 种语言，`check_repo.py` 会检查键是否一致。
- 代码与注释用英文；文档用中文。
- 涉及标签栏坐标、真实鼠标拖拽的行为无法可靠自动化（见踩坑 13）；可按需在沙盒里人工验证，其余逻辑用 `e2e.py` 的测试钩子（`arbortab.__testDrop` 等）覆盖。

## 版本与兼容

扩展由商店自动更新，DLL 靠用户手动替换，两者必然长期错开。因此**兼容性只看契约号，从不要求两边版本号相同**。

- **发布版本**：唯一来源是根目录 `VERSION`。CMake 读取它生成 `ARBORTAB_VERSION` 和 DLL 版本资源；`extension/manifest.json` 的 `version` 必须与之相同（`check_repo.py` 检查）。发版时同时改这两处，再打 `vX.Y.Z` tag。
- **通信协议号**：`native/src/link/protocol.h` 的 `kProtocolMin/kProtocolMax` 与 `extension/src/background/native-link.js` 的 `PROTOCOL`。
  - 对已有消息做**不兼容**修改（改字段含义、删字段、改必需字段）：`kProtocolMax` +1，扩展的 `PROTOCOL` 随之 +1。
  - 只**新增**旧端可忽略的字段或消息：不升号。
  - 只有原生模块确定不再支持某个旧协议时，才提高 `kProtocolMin`。
  - 扩展握手时检查 `PROTOCOL ∈ [protocolMin, protocolMax]`；不在范围内就停止向 DLL 发送任何业务消息，设置页提示更新哪一边。
- **偏移量 schema**：当前为 **6**；`resolver/spec.yaml` 的 `schema` 与 `native/src/core/offsets.h` 的 `kOffsetsSchema` 必须相等。规则见下一节。
- **更新提醒**（只提醒，不参与兼容判断）：DLL 的 `nativeVersion` 低于扩展版本时（`native-link.js` 的 `nativeOutdated()`），设置页显示“有可用更新”和安装命令，功能照常工作。只比较这一个方向：扩展比 DLL 旧时用户无法自己推进商店更新，提醒没有意义。代价是只改扩展的发版也会提醒用户重装 DLL；这是有意的取舍，换来不用维护“哪个版本改了 DLL”。安全模式、偏移量异常等状态的提示优先，此时只额外显示安装命令。扩展收到较旧 DLL 的握手后，会按“扩展版本 + DLL 版本”组合去重并只自动打开一次设置页；这里不用 `notifications`，以免新增带警告的权限导致自动更新后的扩展被 Chrome 停用。

## 偏移量

- **生成**：`offsets.yml` 每 6 小时运行：`plan` 用 `query-chrome.py` 找出 Omaha 当前分发、但当前 schema 下还没有偏移量的全部 stable 构建（最新两个大版本，每次最多 4 个），`resolve` 按版本逐个（串行）在 PDB 上线后运行 resolver 并发布到 `offsets` 分支，最后 `sign` 补签。
  - **stable 同时有多个构建**：全新安装拿到最新版，升级的客户端按分批推送随机拿到其中一个（如 157 同时有 .79 与 .51/.52/.78）。只问“全新安装”会漏掉多数用户实际在用的版本，所以 `query-chrome.py` 会模拟多个已装版本反复做定时更新检查来采样，再用 chromiumdash 的发布列表按 `targetversionprefix` 补查。更新检查**不能带 `installsource="ondemandcheckforupdate"`**：手动检查会绕过分批推送，永远只返回最新版。
  - **offsets issue 降噪**：同一 Chrome 版本发布 offsets 后，工作流自动关闭对应的 `Offsets failed...` / `PDB missing...` issue 并说明已发布；失败 issue 按错误签名去重，相同错误不重复评论，错误变化才更新。PDB missing issue 提示检查同主版本的后续构建，PDB 可能从未发布。
  - Chrome 安装器外层 PE 在 7-Zip 解包时可能产生 benign checksum warning（7-Zip 返回码 1）；`extract-chrome.ps1` 继续解包，并通过后续 `chrome.dll` 定位、PDB key 与 offsets 校验确认实际载荷。仅返回码大于 1 才视为解包失败。

  ```
  index.json                       {"format": 2, "schemas": {"<schema>": {"<chrome 版本>": "<pdb key>"}}}
  win64/s<schema>/<pdb key>.json
  ```

- **签名**：分支上每个文件都有同名 `.sig`（ECDSA P-256 对文件原始字节签名，base64 的 r‖s），由 `tools/ci/offsets_sign.py` 生成；公钥编在 `native/src/core/offsets_key.h`，私钥只在仓库 secret `OFFSETS_SIGNING_KEY` 里（维护者另有离线备份）。offsets 工作流每次运行都会给尚未签名的文件补签。**DLL 拒绝没有签名或签名不对的下载**（报 `error`），`config.ini` 的 `offsetsMirror` 可加一个优先镜像（测试、自建），同样要验签。换密钥 = 发新版 DLL 并重签全部文件。
- **撤回**：分支根目录的 `revoked.json`（同样签名）列出不得使用的文件的 SHA-256。按内容而不是按 key 撤回，所以修正后的表可以用同一个 key 重新发布。操作：手动运行 offsets 工作流并填 `revoke` 输入（文件的 sha256）。DLL 本地保存撤回表（`offsets\revoked.json`），启动时用已存的表检查缓存、后台每天最多刷新一次（新撤回下次启动生效）；下载前会先同步刷新。命中撤回的缓存会被删除并重新下载。
- **运行时**：DLL 按 `(kOffsetsSchema, pdbKey)` 查缓存 `%LOCALAPPDATA%\ArborTab\offsets\s<schema>\<key>.json`。没有缓存就依次从 GitHub raw、jsDelivr 下载，验签、查撤回、校验通过后原子写入缓存；都失败则每 30 分钟重试。同一个 PDB key 的二进制事实永不改变，所以**缓存永久有效、不做定期刷新**，只有撤回表会刷新。
- **运行时绘制**：`cc::PaintFlags` 由原生侧在 0x80 字节对齐缓冲中构造；resolver 不再钉死其 `sizeof`。使用前按 offsets 表中的字段偏移逐一确认落在缓冲范围内，因此 Chrome 160 的 0x58 大小不会因旧的 0x48 假设而关闭绘制或越界。偏移表 schema 6 还为拖拽增加 View 屏幕 bounds 与 `HWNDForView` 映射函数，旧 schema 文件不得被新 DLL 接受。
- **什么时候必须升 schema**：DLL 开始依赖旧文件里没有的条目（新增 hook、字段、vtable 等），或文件格式变化。做法：
  1. `spec.yaml` 的 `schema` 与 `kOffsetsSchema` 同时 +1；
  2. 手动触发 offsets 工作流，为仍在使用的 Chrome 版本（当前 stable 及前两个）重新生成；新 schema 的文件到位之前，新 DLL 会显示“等待适配”；
  3. 旧 schema 的文件保留，供旧 DLL 继续使用。
  只给 spec 增加旧 DLL 用不到的条目时不必升号，但新条目对旧版本缺失，所以**新 DLL 不能依赖未升 schema 的新条目**。
- **状态上报**：偏移量管线把状态（`resolving`、`waiting`、`ready`、`disabled`、`error`）通过 `hello`/`status` 报给扩展；设置页据此区分“未安装”“等待适配”“校验失败”等情况。

## 通信协议

DLL 在 `chrome.dll` 映射后**立即**启动两个传输，不等偏移量，这样扩展才能区分“未安装”和“等待偏移量”。两者承载完全相同的 JSON 消息，由 `link/server.cpp` 统一处理。

- **主传输：Native Messaging 桥 + 命名管道**。
  - 扩展 `chrome.runtime.connectNative('com.arbortab.bridge')`，Chrome 启动 `arbortab-bridge.exe`（通常经 `cmd /c`），第一个参数是调用方 origin。宿主清单的 `allowed_origins` 决定哪些扩展能启动它。
  - 桥沿父进程链找到启动它的浏览器，连 `\\.\pipe\arbortab-<浏览器 PID>`，先发 `bridge.hello {origin, bridgeVersion}`，之后只转发字节（管道与 Native Messaging 的分帧相同：32 位小端长度 + JSON）。找不到管道就回一条 `bridge.unavailable` 后退出。
  - DLL 侧：管道用 `FILE_FLAG_FIRST_PIPE_INSTANCE` 防抢注，DACL 只允许当前用户和 SYSTEM，拒绝远程；连上后用 `GetNamedPipeClientProcessId` 确认对方的祖先进程里有本浏览器，否则断开。
  - 两端都用 overlapped I/O：同步句柄上一个线程挂着读时，另一个线程的写会被串行化卡住。
  - 每个浏览器实例只和自己的扩展配对，不占端口，Native Messaging 端口还能让 service worker 保持存活。
- **开发端点：WebSocket** `ws://127.0.0.1:47821–47825/arbortab`，只供 `nativecheck.py`、`e2e.py` 等开发工具使用；商店扩展不连接它，也不声明本地主机权限。服务端仍校验 `Origin`。
- **扩展连接**（`native-link.js`）：只连桥；桥未注册（`missing`）、浏览器里没有模块（`module-not-loaded`）或其它失败时退避重试（最长 30 秒）。当前传输和桥的状态会出现在设置页“关于与诊断”和调试信息里。
- **来源限制**：`config.ini` 的 `extensions` 可限定扩展 ID，两个传输都适用；为空时放行任意扩展（桥本身已受 `allowed_origins` 限制）。
- **握手**：扩展发 `hello {protocol, extVersion}`；DLL 回 `hello {protocolMin, protocolMax, nativeVersion, features, offsets {status, schema, chromeVersion}, safeMode {active, crashes, limit}}`。状态变化时（偏移量到位、功能启用）DLL 主动推送同样结构的 `status`。
- **业务消息**：扩展 → DLL：`state`（窗口标签顺序、每个标签的 depth/hidden/collapsed/hasChildren/hiddenCount/descendantCount/treeTab/title 及可选内联位图 `favIconData`、外观配置），DLL 只负责照着画、不保存树；`safeMode.reset`（用户在设置页点“重新启用”）。DLL → 扩展：折叠点击、`dragBegin`/`dropOnto`/`dragOut`/`dragEnd`。`dragOut` 带相对浏览器窗口的 DIP 坐标，扩展新建窗口并按前序一次迁移整棵子树。
- **诊断**：`debug.report`（版本、构建、PID、传输、偏移量来源、安全模式、config、计数器、`native.log` 末尾 120 行；协议不兼容时也允许）、`debug.layout`（布局快照，测试用）。

## 安全模式（崩溃保护）

`core/crash_guard`：hook 装上前在 `%LOCALAPPDATA%\ArborTab\sessions\<pid>.session` 写会话文件，正常退出（`DLL_PROCESS_DETACH` 且进程在退出）时删除并清零计数。下次启动时，进程已不存在的会话文件算一次异常退出（被强杀也算，与 Chrome 自己的判断一致）。同一 `(模块版本, chrome.dll key)` **连续 2 次**后不再安装 hook，状态里 `safeMode.active=true`，设置页显示“已暂停”和“重新启用”按钮（立即重装 hook，不用重启）。换 Chrome 版本或模块版本自动从零计。`config.ini` 的 `safeMode=0` 可关闭。
- 开发时 `sandbox.py kill`（`dev.ps1` 会调用）会删掉被杀进程的会话文件，否则两次重启就会进安全模式；要测安全模式用 `kill --as-crash`。

## 发布与分发

- **流程**：改 `VERSION` 与 manifest → 合入 main（`ci.yml` 通过）→ 推 `vX.Y.Z` tag → `release.yml` 构建并直接发布正式 Release（扩展 zip、原生 zip、单独的 install.ps1/uninstall.ps1、SHA256SUMS）。
- **前提**：仓库 secret `OFFSETS_SIGNING_KEY` 已设置（没有它 offsets 工作流会失败，DLL 也拿不到可用的偏移量）。
- **用户安装方式**：设置页（未连接或需要更新时）给出一行命令，README 里也有同一行：

  ```
  powershell -NoExit -NoProfile -ExecutionPolicy Bypass -Command "irm https://github.com/EvATive7/chrome-plugin-arbortab/releases/latest/download/install.ps1 | iex"
  ```

  - 因此每个 Release 除了 zip，还必须单独上传 `install.ps1`、`uninstall.ps1` 作为资产（`package.py` 已处理）。**资产名不要改**，否则已发出去的命令会失效。
  - 安全取舍只在设置页、README 这些给出命令的地方说明，运行命令即视为同意；脚本里不再询问。
  - `install.ps1` 发现身边没有 `version.dll`（即一行命令模式），就通过 GitHub API 下载最新 Release 的 `arbortab-native-*-win64.zip`，解压后运行包内的 `install.ps1`。提权重启必须基于文件，所以要先落盘再运行；`uninstall.ps1` 同理，会先把自己下载到临时目录。
  - 在 `irm | iex` 下**绝不能调用 `exit`**（会关掉用户的控制台），只能 `return`/`throw`；Windows PowerShell 5.1 要显式启用 TLS 1.2 才能访问 GitHub。
  - `install.ps1` 和 `uninstall.ps1` 必须是纯 ASCII 且无 BOM：`irm | iex` 在 PowerShell 5.1 下会按 Latin-1 解码；非 ASCII 文案应在 JSON catalog 中使用 `\uXXXX` 转义，`check_repo.py` 会检查。
  - 测试时用环境变量 `ARBORTAB_PACKAGE`（本地 zip，代替下载）和 `ARBORTAB_CHROME_DIR`（目标目录，如沙盒）。`iex` 无法传参，便携版 Chrome 也只能用 `ARBORTAB_CHROME_DIR` 指定，**测试时务必设置它，否则会装进本机 Chrome**。
- **原生包**：`version.dll` + `arbortab-bridge.exe` + `com.arbortab.bridge.json` + `install.cmd`/`install.ps1` + `uninstall.cmd`/`uninstall.ps1` + LICENSE，供想先检查文件再安装的用户使用。安装脚本会：
  - 找到系统级和用户级 Chrome，并要求 Chrome 已退出；
  - 在**提权之前**以当前用户身份装桥：复制到 `%LOCALAPPDATA%\ArborTab\bridge\`，并在 `HKCU\Software\Google\Chrome\NativeMessagingHosts\com.arbortab.bridge` 注册（提权后的重跑带 `-SkipBridge`，因为 HKCU 属于原用户）；卸载同理，先注销再删除；
  - 只在目录不可写时才请求管理员权限；
  - 拒绝覆盖不是 ArborTab 的 `version.dll`，也不安装不是 ArborTab 的桥（按版本资源的 ProductName 判断，两个二进制共用 `version.rc.in`）；
  - 把安装位置记录到 `%LOCALAPPDATA%\ArborTab\install.json`，供卸载使用。
- **扩展包分两种**：
  - `arbortab-extension-<version>.zip` 是 GitHub 解压版，保留 manifest 的 `key`，当前 ID 为 `egjpjafmlomkpnncliaigklbdbflface`，与桥的 `allowed_origins` 一致；
  - `cws/arbortab-extension-store-<version>.zip` 是普通 Chrome Web Store 上传包，去掉 manifest 的 `key` 且不含私钥；首次上传时可在本机用 `--store-key extension/key.pem` 额外生成 `cws/arbortab-extension-store-initial-<version>.zip`，它在 zip 根目录含 `key.pem`，用于尝试保留现有 ID。Chromium 旧官方文档明确支持这个机制，2023 年社区仍报告可用，但现行官方文档已不再记载，所以必须先上传草稿核对 ID。一次性初始包绝不能进入 Git、Release、CI、workflow artifact 或任何公开位置；上传后删除。若商店没有沿用旧 ID，则迁移桥白名单、manifest 公钥和 `dev.py`，并发新原生包。
  普通两种包都去掉测试和签名材料；`check_repo.py` 会核对 manifest 公钥推出的开发 ID、宿主清单、`native-link.js` 的宿主名和 `dev.py` 的 `EXTENSION_ID` 一致。`extension/key.pem` gitignore 且必须离线备份。
- **商店上架**：隐私政策在 `PRIVACY.md`，八种商店描述和审核说明在 `store-listing/`，素材在 `assets/store/`。商店 ID 确定并完成桥迁移前不能提交正式审核。后续再接商店 API 自动上传；OAuth 凭据只放仓库 secrets。
- **后续计划**：DLL 与桥的代码签名；商店自动上传；extended-stable 等更多渠道。实测待办：Chrome 自动更新后 `Application\version.dll` 是否保留；SmartScreen/Defender 对未签名 DLL 与桥的反应。

## 环境

- Windows x64，VS 2022 Build Tools（MSVC，`vcvars64.bat`）、Windows SDK、cmake + Ninja、uv、node；崩溃分析要用 Windows SDK 的 Debugging Tools（cdb）。
- **本机信息**（沙盒路径、本地 PDB 缓存、工具链的具体位置和版本）写在根目录的 `AGENTS.md.local`。它被 gitignore、不提交，`CLAUDE.md` 会一并引用；换机器时参照本节自建一份。
- 当前对照版本：Chrome 稳定版 156.0.8078.80，PDB key `B2C7C3B72F30D3ED4C4C44205044422E1`。`offsets/win64/s2/B2C7C3B72F30D3ED4C4C44205044422E1.json` 是供旧 DLL 使用的历史样例；当前 schema 6 表需用 resolver 本地生成或从 offsets 分支取得。

### Chromium 源码取用

浅克隆 + sparse checkout（远端 `https://github.com/chromium/chromium.git`）：

```sh
git fetch --depth 1 --filter=blob:none origin refs/tags/<version>
git sparse-checkout set --no-cone <目录...>
```

值得取的目录：`chrome/browser/ui/views/tabs/`、`chrome/browser/ui/tabs/`、`chrome/browser/ui/views/frame/`、`components/tabs/`、`ui/views/layout/`、`components/sessions/content/`。

关键文件：

- `.../tabs/common/unpinned_tab_container_view_layout.cc`：垂直布局，含“不可见子项高度为 0”的分支
- `.../common/tab_view.{h,cc}`：`OnMousePressed`、`GetTabInterface`、`icon_`、`collapsed_`
- `.../common/tab_view_vertical_layout.cc`：标签内部布局
- `.../common/dragged_tabs_container.cc`：`HandleTabDragInContainer`、`GetTargetForTabDrag`；原生拖拽是“跨过中线即重排”的实时重排
- `.../common/tab_drag_handler.{h,cc}`：`InitializeDrag`、`HandleDraggedTabsIntoPosition`、`EndDrag`
- `ui/views/layout/proposed_layout.h`：`ChildLayoutList` = `absl::InlinedVector`
- `components/sessions/content/session_tab_helper.h`：`IdForTab`

垂直标签的偏好设置键是 `vertical_tabs.enabled`（在 Preferences 里）。

### 逆向小工具（`tools/re/`）

- `pdbinfo.py`：读 chrome.dll 的 PDB key。`uv run --with pefile python -I tools/re/pdbinfo.py <chrome.dll>`
- `symq.py`：dbghelp 查询。`sym <通配名>` 查符号（设 `RAW=1` 时按修饰名查）、`type <类型名>` 查字段偏移、`addr <RVA>` 把 chrome.dll RVA 反查成函数名（如风暴报告里的调用栈）。`uv run python -I tools/re/symq.py <pdb> sym|type|addr ...`
- `dis.py`：查看指定 RVA 的机器指令。`uv run --with pefile --with capstone python -I tools/re/dis.py <dll> 0xRVA:len`

## 已实测的事实

- `chrome.exe` 的导入表含 `VERSION.dll`（`GetFileVersionInfoSizeW`、`GetFileVersionInfoW`、`VerQueryValueW`），因此同目录的 `version.dll` 会被加载进浏览器进程。
- 在 `chrome.dll` 的加载完成通知（`LdrRegisterDllNotification`）里安装 MinHook 接管可行；网络、下载这类重操作必须挪到后台线程。
- 原生 WebSocket 开发端点会收到客户端 `Origin` 并做来源校验；正式扩展只走 Native Messaging，不再请求 `127.0.0.1` 的 `host_permissions`。
- Chrome 符号服务器上有正式版 `chrome.dll` 的完整私有 PDB，含类型信息。
- PDB key = PE 调试目录里 CodeView 记录的 GUID（32 位十六进制）+ Age（十六进制），无分隔符。
- 符号服务器：`https://chromium-browser-symsrv.commondatastorage.googleapis.com/chrome.dll.pdb/<key>/chrome.dll.pdb`，gzip 传输编码（约 1.08GB，**curl 要加 `--compressed`**），解压后约 5.7GB。新版本发布后 PDB 常要数小时甚至数天才上线。

## 踩坑记录

1. **系统 `version.dll` 必须在 `DllMain(DLL_PROCESS_ATTACH)` 里立即加载**。子进程进入沙箱后再加载会失败，之后调用就是空指针崩溃。
2. **`views::ProposedLayout::child_layouts` 是 `absl::InlinedVector<ChildLayout, 8>`，不是 `std::vector`**，按 `std::vector` 读会崩溃。
3. **bash heredoc 写 C 字符串会被错误转义**：`L"\\version.dll"` 变成 `L"\version.dll"`。生成文件后要检查。
4. **未签名的 `version.dll` 会让所有子进程创建失败**：Chrome 对渲染/GPU/ServiceWithJit 等子进程设置 `MITIGATION_FORCE_MS_SIGNED_BINS`（即 `PROCESS_CREATION_MITIGATION_POLICY_BLOCK_NON_MICROSOFT_BINARIES_ALWAYS_ON`），只放行 MS 签名 DLL 与 `chrome.dll`/`chrome_elf.dll`。后果是 `CreateProcessAsUserW` 返回 `ERROR_INVALID_PARAMETER`，页面全部 `Aw, Snap! (STATUS_INVALID_IMAGE_HASH)`，一个页面都打不开。
   - 做法（`native/src/core/cig.cpp`）：在浏览器进程里接管 `kernelbase!UpdateProcThreadAttribute`，只在 `Attribute == PROC_THREAD_ATTRIBUTE_MITIGATION_POLICY` 时把这一位清掉。
   - 只清这一位；不要顺手清 `PROC_THREAD_ATTRIBUTE_HANDLE_LIST`（131074）等其它属性，否则同样返回 `ERROR_INVALID_PARAMETER`。
   - 安全影响：这等于降低了渲染进程的代码完整性防护，属于必须向用户说明的取舍。
5. **ICF 同址折叠**：`DraggedTabsContainer::OnTabDragEnded` 与 `OnTabDragExited` 在 156 中共用同一地址，不能作为接管点；`tabs::TabModel::GetContents` 也与 `v8::internal::LargeObjectSpace::Size` 折叠，但它只被调用、不被接管，属于正常现象。用 `SymEnumSymbolsForAddr` 检查同址情况，只对真正要接管的函数做同址检查。
6. **静态存储期的 `std::thread` 会让 DLL 卸载时 abort**（0xC0000409，栈落在 `VERSION!abort`）：卸载时 atexit 析构器发现 `std::thread` 仍 joinable → `std::terminate`。WebSocket 的 accept 线程必须 `detach()`。
7. **布局刷新不能同步调 `LayoutManagerBase::Layout`**：在消息回调里同步跑布局会重入并进入重布局风暴。正确做法是 `InvalidateLayout(host_view)` + `InvalidateManager(layout)` + `SchedulePaint(host_view)`，让 Chrome 自己的帧跑一次布局。
   - `CalculateProposedLayout` 的 `this` 是 **LayoutManagerBase，不是 view**；要刷新的容器 view 在 `views::LayoutManagerBase::host_view_`。拿错指针调 `InvalidateLayout` 会直接搞崩浏览器。
   - 记录过的 host view 随时可能被销毁，刷新前要校验 vtable、设 TTL（60s），并用 `__try/__except` 包住每次调用。SEH 不能和需要 C++ 对象展开的函数混用，必须拆成独立函数。
8. **`chrome.tabs.onCreated` 的 payload 不含 `openerTabId`**（156 实测，虽然文档列出该字段）。必须再 `chrome.tabs.get(tab.id)` 读一次才能拿到 opener。
9. **窗口的最后一个标签关掉后 Chrome 正常退出（exit code 0）**，测试要留一个无关标签，否则会把“关完子树后浏览器消失”误判成崩溃。
10. **消息专用窗口只能由 UI 线程创建**：`UiThreadEnsureWindow()` 若被偏移量解析线程（或任何非 UI 线程）先调用，窗口就挂在没有消息循环的线程上，之后所有 `PostMessage` 刷新都静默失效（表现为“缩进/折叠不生效”）。只从布局接管入口创建，并用原子标志防止并发创建。
11. **`TabView::OnMousePressed` 的命中测试坐标不能相加**：`ui::LocatedEvent::location_` 已经是 TabView 局部坐标，`icon_->bounds_` 也是相对父视图的，两者相加会整体偏移一个标签原点，永远点不中。
12. **调用 `gfx::Canvas::DrawStringRect` 等文字 API 时注意 ABI**：`std::u16string_view` 按指针传 `{ptr, len}` 结构，`FontList` 取 `views::Label::GetDefaultFontList()`（或其 `DeriveWithSizeDelta`）。这些签名跨版本容易变，出错时会被 SEH 静默吞掉——文字不出现时先怀疑签名，再核对 PDB。
13. **自动化点击浏览器 UI 不可靠**：本机终端与沙盒窗口共享桌面，`PostMessage`/`SendInput` 都很难稳定命中标签栏，也起不了标签拖拽。涉及标签栏坐标、拖拽的验证只能人工做。
14. **读 `host_view_` 的 `views::View::children_` 拿不到子 view**（读到空集合）。落点判定改用布局自己产出的快照：上一轮布局里每行可见 TabView 的矩形（容器坐标，已含缩进与隐藏处理）。
15. **树标签拖拽必须在 `InitializeDrag` 处阻止原生会话启动**：原生 handler 每次移动都会改 tab model，触发“其他标签让位”的实时重排，后置吞掉压不住。现在保留 `TabView::OnMousePressed` 的选择/激活逻辑，只让其中的 `TabDragHandler[Impl]::InitializeDrag` 对扩展明确标记的 `treeTab` no-op；`OnMouseDragged`/`OnMouseReleased` 和 capture loss 由 ArborTab 接管。固定、成组、分屏、触摸、合成事件以及没有布局快照的标签必须继续走原生路径。
16. **快捷键：Chrome 会拒绝部分字母组合**（如 `Alt+Shift+KeyW`），可用的组合是 `Alt+Shift+Comma` / `Alt+Shift+Up` / `Alt+Shift+Down`。
17. **沙盒重启后扩展可能还在跑旧代码**：版本号不变时，Chrome 会沿用缓存的 service worker 脚本，`Extensions.loadUnpacked` 同一路径也不会刷新。改了扩展代码后，先在 service worker 里执行 `chrome.runtime.reload()` 再测；否则测试可能对着旧代码通过。`dev.py` 已自动处理：给每次生成的扩展副本注入一次性运行标记，重载到 worker 报出本次标记才算成功，否则报错；手动在沙盒里测试时仍要注意。
18. **spec 加了 DLL 依赖的条目却没升 schema，旧文件会被“合法地”接受**：schema 1 时期发布的 156 文件缺少后来加的字段，新 DLL 照样加载，结果 layout/twisty 静默关闭；本机缓存是新生成的，开发时完全看不出来。已因此升到 schema 2。改 spec 时按“偏移量”一节判断是否升号，并用一次真实下载（删掉本地缓存）验证。
19. **签名要覆盖 git 存储的字节**：Windows runner 默认 `core.autocrlf=true`，签的是 CRLF 的工作区副本，GitHub 发的却是 LF，于是全部验签失败。offsets 工作流已关掉 autocrlf，分支上有 `* -text`；在本机操作 offsets 分支时同样用 `git -c core.autocrlf=false`。另外 raw.githubusercontent.com 有约 5 分钟缓存，刚推送的文件要等一会儿才能下到。
20. **CDP `Extensions.loadUnpacked` 加载的扩展不会跨重启保留**：不经 `dev.ps1` 直接重启沙盒（比如测安装脚本后），浏览器里根本没有扩展，看起来像“连不上”。这种测试要在启动后再加载一次扩展。
21. **绘制回调里的“变化检测”不能用全局单值**：`TabView::active_` 来自 `IsTabInForeground`，每个窗口各有一个、分屏时同一窗口有两个。0.2.0 用一个全局“上次激活的标签”判断变化，两个激活标签交替绘制时它每帧都在变，每次变化又刷新所有标签栏 → 布局风暴（约 1500 次/秒），表现为标签栏抖动、浏览器卡死。状态要按标签（或按容器）记录。另外沙盒窗口被完全遮挡时 Chrome 不绘制，这类问题测不出来：测绘制相关的循环前先让窗口可见（`document.visibilityState`），再用 `debug.report` 的 `stats.layoutCalls` 看空闲时的调用速率是否归零。
22. **原生端看不到顺序变化**：`StateStore::ReplaceAll` 只比较每个标签的 depth/hidden 等显示状态，不比较顺序。扩展与 Chrome（或其它扩展）来回 `tabs.move` 时，`native.log` 里一条 `state update` 都没有，但 Chrome 在不停移动、动画，标签栏乱跳。现在 `debug.report` 有 `stats.stateReorders`（只改了顺序的快照数），扩展的调试信息有 `order` 计数。0.3.0 的用户日志里出现过这种无状态变化、持续到强杀浏览器的布局风暴（窗口满 14 个标签后开始，每秒数百次），根因未确认，因此加了风暴检测（见“开发与测试方法”）。
23. **`tabs.move` 把标签移进分屏中间会直接拆掉分屏**（156 实测）；移进标签组中间同理会改变组成员。固定、成组、分屏的标签都不在树里（`isTreeTab`），没有父也没有子，扩展从不移动它们；树里还不认识的新标签按它在标签栏里的实际位置成为根，而不是追加到末尾（否则从组里打开的标签会被拖出组）。原生拖动这些非树块时允许 Chrome 自己完成拖拽，松手 300ms 后再把块吸附到最近的顶层子树边界；只移动被劈开的树标签短边，并列时块放在子树后。
24. **短时突发不等于风暴**：开一个标签时 Chrome 每帧要算几十次布局，加上动画，调用速率会到约 2000 次/秒，持续 0.3–2 秒后归零，这是正常的。风暴检测因此要求连续 5 秒超过 300 次/秒。
25. **布局调用栈可以跨进程比对**：同一调用路径的栈帧布局固定，`result=` 地址的低 16 位、以及两条路径之间的地址差在不同进程里都一样，可用来在沙盒里认出用户日志里的调用路径。
26. **PDB key 不要用 pefile 的 `Signature_String` 拼**：新版 pefile 的 `Signature_String` 已经带了 Age，再拼一次就成了 34 位的 key（157 的 `...2E1` 变成 `...2E11`）。符号服务器对它返回 404，看起来和“PDB 还没上线”一模一样，CI 因此空等了好几天。现在 `pdbinfo.py` 与 `resolve.py` 都直接解析 RSDS 原始记录，与 DLL 的 `PdbKeyFromModule` 一致；offsets 工作流在安装包发布 48 小时后仍拿不到 PDB 时会开 issue。遇到 404，先拿 `native.log` 里 `downloading offsets for key` 的 key 核对。
27. **`GetCursorPos` 是物理像素，`chrome.windows.create` 的 bounds 是 DIP**：高 DPI 下直接传屏幕坐标会让 Chrome 报 `Bounds must be at least 50% within visible screen space`，拖出消息看似发送成功却没有窗口。原生端要用捕获窗口的 `GetDpiForWindow` 把坐标转换成窗口相对 DIP；扩展结合源窗口 DIP bounds 后再夹取，并在带 bounds 的 `windows.create` 失败时去掉 `left/top` 重试。
28. **校验过期 host view 时，连读 vtable 本身也必须在 SEH 里**：多窗口关闭或迁移标签后，记录的 strip host 可能已经释放；在 `RefreshViewsOnUiThread` 里先裸读 `*view` 再进入带 `__try` 的刷新函数仍会让浏览器崩溃。把单次指针读取拆进不需要 C++ 展开的 SEH helper，读取失败就跳过该 host。
29. **159 的标签组“聚焦模式”改了布局函数签名**：`CalculateProposedLayout(const SizeBounds&)` 挪到横竖共用的基类 `UnpinnedTabContainerView::LayoutManager`（`final`），由它带上聚焦的组再调用竖向类的 `CalculateProposedLayout(const SizeBounds&, std::optional<TabGroupId>)`（过渡动画时调两次再混合）。现在接管的是竖向类的两参版本：optional 超过 8 字节，按值传递实际是 r9 里的临时副本指针，钩子统一按 4 个参数原样转发（旧版一参目标不读 r9，转发无害）。spec 的 key 用 `(focused_group)` 后缀区分重载；resolver 做同址检查时会去掉 `(…)` 再与去修饰名比较。
30. **外部链接在 `onCreated` 里也会带 `openerTabId`（指向当前激活标签），不能靠缺 `openerTabId` 识别**：从其他应用打开链接时，Chrome 把新标签放在标签栏末尾（`index === siblings.length - 1`）、设 `active === true`，且 `onCreated` 同步 payload 已有非空 `pendingUrl`（`status === 'loading'`）；而页面内 `<a target="_blank">` / `window.open` 的同步 payload 此时没有 `pendingUrl`（`status === 'complete'`，即使随后的 `tabs.get()` 已能看到 `pendingUrl`），中键 / `Ctrl+左键` / 右键新标签则为 `active === false`。因此判据必须在 `tabs.get()` 之前保留 `createdTab.pendingUrl`，以 `hasOpener && !isNewTab && !isExtensionRoot && tab.active && Boolean(createdTab.pendingUrl) && tab.index === siblings.length - 1` 识别外部链接（唯一无差别边界是当前激活标签本身就是末尾标签且用户对普通链接做 `Ctrl+Shift+左键` 前台打开）。

## 符号与偏移核对经验

- 用 dbghelp：`SymLoadModuleExW` 直接加载 `.pdb`、`SymEnumSymbolsW`、`SymEnumTypesByNameW` + `SymGetTypeInfo`。`SymLoadModuleExW` 本身约 1 秒（延迟加载），代价落在查询上。大头是 dbghelp 第一次遍历整个符号流（冷时 100 秒以上，本机负载高时可到 4 分钟），和 Python 回调里做什么基本无关；`SymEnumSymbolsForAddrW` 每个地址也要 30 秒以上，不能拿来提速。所以 resolver 不再逐个函数查询，而是只遍历两遍：只含 public 符号的一遍（`SYMOPT_PUBLICS_ONLY`，约 10 秒）按修饰名查 `symbol:`，再遍历全部符号一遍（去修饰名），查 `private:` 并做同址检查。注意 `*` 全量遍历**不会**返回与私有函数符号同址的 public 符号，所以修饰名必须在 publics-only 那一遍里查。resolver 会逐阶段、逐条带时间戳输出，CI 上按阶段折叠；offsets 工作流把与上一版的对比（字段、大小、常量等变化）写进运行摘要页。
- **重载函数用修饰名（mangled name）精确匹配**（关闭 `SYMOPT_UNDNAME` 后枚举 public 符号），例如 `?FillRect@Canvas@gfx@@QEAAXAEBVRect@2@I@Z`。
- 部分函数只有私有符号、没有 public 符号（如 `TabView::GetTabInterface`）。此时用去修饰名匹配，并要求结果唯一（`spec.yaml` 里写 `private:`）。
- prologue 从 chrome.dll 文件里读（RVA → 文件偏移用 pefile），运行时先比对前若干字节再启用功能。
- 拿到 RVA 后要回到机器指令上核对行为，例如 `UnpinnedTabContainerViewLayout::orientation_` 非 0 时才会走 `CalculateVerticalLayout`——这类判断靠符号表看不出来。

## 运行时数据访问经验

- **成员函数返回结构体的调用约定**（MSVC x64 / clang-cl）：`rcx`=this，`rdx`=返回值缓冲区，`r8` 起才是参数，返回 `rax`=返回值缓冲区。
- **`views::ProposedLayout`**（156：size 0x190）：`+0x00 host_size`（`gfx::Size`）、`+0x08 child_layouts`（`absl::InlinedVector<ChildLayout, 8>`）：
  - `+0x08` metadata = `(size << 1) | is_allocated`
  - `+0x10` `is_allocated == 0` 时是内联数组起点；否则是 `{ ChildLayout* data; size_t capacity; }`
- **`views::ChildLayout`**（size 0x30）：`+0x00 child_view (View*)`、`+0x08 visible (bool)`、`+0x0c bounds (gfx::Rect)`、`+0x1c available_size`。
- Chromium 用 libc++（`std::__Cr`），**不要在接口上传递 MSVC STL 的 `std::string`/`std::vector`**；字符串只用 `{ptr, len}` 结构。
- **识别 TabView**：读 view 对象首 8 字节（vtable 指针），与 PDB 里 `TabView` 的各 vtable 地址比较。
- **取 tabId**：`TabView::GetTabInterface(view)` → `TabInterface*` → 虚函数 `GetContents()`（槽位号由 vtable 反查）→ `sessions::SessionTabHelper::IdForTab(out, contents)`。`IdForTab` 是静态函数，通过隐藏指针返回：`rcx` = 输出 `SessionID*`（4 字节 int），`rdx` = `const WebContents*`，得到的值就是扩展里的 `tab.id`。
- 隐藏标签用“`visible=false` + `bounds.height=0`”表达即可：原生实现里 `IsChildVisibleInContainer` 返回 false 时本来就不占位。
- 不要改标签标题文本：标题是 libc++ 布局的字符串，且会被页面标题更新覆盖。

## 开发与测试方法

- **沙盒 Chrome**（`tools/dev/sandbox.py`、`dev.py` 已封装）：把 `Application\chrome.exe` 与 `<version>\` 目录复制到独立目录（约 500MB），放入开发中的 `version.dll`，启动参数：

  ```
  --user-data-dir=<临时目录> --no-first-run --no-default-browser-check
  --remote-debugging-port=9334 --enable-unsafe-extension-debugging
  ```

  预先在 `Default\Preferences` 写入 `{"vertical_tabs":{"enabled":true,"collapsed_state":false,"uncollapsed_width":240}}`，启动后直接显示垂直标签。
- **加载扩展**：通过 CDP 浏览器级 WebSocket 发送 `Extensions.loadUnpacked {path}`。Chrome 137+ 正式版已不支持 `--load-extension`；Chrome 158+ 还会在 profile 的开发者模式关闭时以 `DISABLE_UNSUPPORTED_DEVELOPER_EXTENSION` 禁用加载结果。该设置存在带哈希保护的 `Secure Preferences`，不能可靠地直接改 JSON；`dev.py` 会先通过沙盒自己的 `chrome://extensions` 页面打开开发者模式，再加载扩展。
- **沙盒扩展副本与开发桥**：`dev.py` 不直接加载 `extension/`，而是每次复制到 `<ARBORTAB_SANDBOX>\extension` 再加载，并注册独立的开发宿主 `com.arbortab.bridge.dev`（`HKCU\...\NativeMessagingHosts\com.arbortab.bridge.dev`，清单在 `<ARBORTAB_SANDBOX>\bridge\`），从不改写正式宿主 `com.arbortab.bridge`，所以本机装的 Chrome 不受影响。
  - 副本相对源码**只有两处替换**：`native-link.js` 的宿主名改为开发宿主，`service-worker.js` 多一行运行标记（`globalThis.__arbortabDevBuild`）。不要在 `prepare_extension()` 里加别的改动，否则沙盒测的和发布的就不是同一份代码。
  - 改了 `extension/` 后要重跑 `dev.ps1`（可加 `-NoBuild`）；在 `chrome://extensions` 里点“重新加载”只会重载旧副本。
  - 旧版 `dev.ps1` 会把正式宿主项改指向沙盒；从旧版升级的开发机要把它改回 `%LOCALAPPDATA%\ArborTab\bridge\com.arbortab.bridge.json`（或重新运行安装脚本）。
- **用户侧诊断**：扩展在 service worker 内存里保留最近 200 条事件（`diagnostics.js`：连接、断开、hello/status、消息处理失败），设置页“关于与诊断”可复制或下载调试信息：扩展侧（版本、连接方式与偏移量状态、设置、树的规模、事件）加上原生侧的 `debug.report`（含 `native.log` 末尾 120 行），**不含网址和标题**。新增事件或字段时保持这一点。`native.log` 超过 1MB 轮转，保留 3 份旧文件。
  - 本机所有装了 DLL 的浏览器进程（正式 Chrome、沙盒、打开链接时一闪而过的 chrome.exe）写同一个 `native.log`，看日志时按 `attached to browser process <pid>` 分段。开发工具按端口顺序连 WebSocket 端点，本机正式 Chrome 开着时 47821 往往是它：要断言沙盒就先核对 `debug.report` 的 `pid`。
  - **布局风暴**：布局回调连续 5 秒超过 300 次/秒时，`native.log` 记一条 `layout storm`（当时自己的动画是否在跑、是否在拖拽、只改顺序的快照数）和最多 4 条不同的调用栈（chrome.dll RVA），结束时再记一条；`debug.report` 的 `stats.layoutStorms` 计次，`lastLayoutStorm` 保存最近一次（时长、调用数、峰值、调用栈）。调用栈用 `symq.py addr` 反查。
  - **顺序收敛**：调试信息的 `order` 是扩展重排的计数（请求、移动、被 Chrome 改位、onMoved 次数、暂停次数）；事件 `orderLoopPaused`（附窗口里固定/成组/分屏标签数）、`orderMoveRefused`。
- **自动化断言**：CDP 附加到扩展 service worker，调用 `arbortab.getState()` 读树（`windows[id] = {order, parents, collapsed}`）；原生侧用 `debug.layout` 取布局快照，回复里的 `stats.dropTarget` / `stats.dropZone` 可直接断言落点，不必截图。
- **截图核对**：`sandbox.py shot <png>` 按窗口矩形截图，人工核对。
- **崩溃分析**：沙盒配置目录下 `Crashpad\reports\*.dmp` 用 `cdb -z <dmp> -c ".ecxr; r; kn"` 查看；旧版 cdb 读不了新 PDB，地址可用 `symq.py` 反查。事件查看器的 Application 日志里也有崩溃记录。
- **WebSocket 报文**：单帧文本即可（状态 JSON 通常 < 64KB），但仍要支持扩展长度字段。

## 树模型（扩展侧）

- 顺序 = 树的前序遍历，不单独存顺序，所以永远自洽、不需要 `normalize()` 之类的修复。
- 结构操作只有两种，都由扩展执行：改父（`attachAsLastChild`）、换兄弟位置（`insertSibling`，父节点不变）。
- **不要**让 Chrome 自由重排后再从落点索引反推父节点——这是旧方案树错乱的来源。`tabs.onMoved` 只重算兄弟顺序（`adoptOrder`）、父关系不动，再用 `tabs.move` 把前序顺序收敛回来。
- **收敛（`applyOrder`）**：每个窗口同时只跑一轮，期间的新请求合并成再跑一轮；树标签保持前序，单棵顶层子树内部必须连续，非树块可以留在不同顶层子树之间。扩展从不移动固定/成组/分屏标签。原生拖拽把非树块落进子树中间时，`planTopLevelBoundarySnaps` 纯函数比较块两侧属于该子树的标签数，只把较短侧的树标签跨过块（并列时块吸附到子树后）；`onMoved` 静默 300ms 后执行。Chrome 在原生拖拽尚未结束时会让 `tabs.move` 报 `Tabs cannot be edited right now`，对此最多退避重试 10 秒，其他拒绝仍立即停止。10 秒内超过 150 次移动说明有别的东西在反向移动，暂停该窗口 30 秒。
- **拖拽落点**：只按松手时光标位置决定结果。源或目标 ArborTab 侧边栏上的树标签产生 nest/before/after；nest 绘制整行圆角填充（alpha 0x2E）+ 圆角描边，before/after 绘制沿垂直方向向行中线渐隐的半框圆角描边（无填充），侧边栏空白（含按钮区和行间）回源标签原位并显示同款上半渐隐圆角描边；不在任何 ArborTab 侧边栏内才执行 dragOut。`end` 落点已删除，末尾位置用最后一个标签的 after 区域。侧边栏区域按列判定：x 使用 host view 屏幕矩形的左右边界，y 覆盖该浏览器窗口客户区全高；因此顶部按钮区、固定标签区和标签列表下方空白仍属于侧边栏空白。折叠态按窄栏自己的 x 范围处理。跨窗口命中通过 View::GetBoundsInScreen + HWNDForView 映射到对应布局快照，拖拽整棵子树后依目标树关系挂接。固定、成组、分屏标签继续走 Chrome 原生拖拽。
- 拖拽期间临时折叠被拖的展开父标签，`dragEnd` 后恢复；原位源标签半透明（ghost），同时在 UI 线程创建置顶穿透分层窗口（`drag_preview`，含 favicon 或默认图标 + 单行标题 + `+N` 后代角标）跟随光标移动，跨窗口与拖出窗口外均可见，结束/取消/丢失捕获时销毁。`dropOnto` 拒绝把父节点放进自己的后代。指针不在任何 ArborTab 侧边栏内松手时，`dragOut` 发送光标所在窗口的 DIP 坐标，扩展创建窗口并一次迁移整棵子树；空白处松手不改动树。坐标越界时夹取，带 bounds 创建仍失败则去掉 `left/top` 重试。attached/detached 事件在迁移事务里不得提前同步或压平子树。
