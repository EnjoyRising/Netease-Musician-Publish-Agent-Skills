# CDP 通道（automation.input = cdp）

第三条通道：不用截图点坐标，也不是 UIA 补刀，而是直接连浏览器调试端口，用 `Runtime.evaluate` 读页面、用 `Input.dispatchMouseEvent` 发真实鼠标事件。**本轮实测（2026-12-29，Edge 159）一次发歌全程可用**，是目前最稳的一条，但启动姿势错了会白折腾很久。

适用：Windows/macOS 本机、浏览器已登录、允许开调试端口。
不适用：不想让 Agent 连调试端口的宿主机；账号必须重新扫码时不接受者（见 §2 的死路）。

## 1. 工具（scripts/cdp/）

| 文件 | 作用 |
| --- | --- |
| `CdpSession.ps1` | 共享管道：**开/挑 target 并按 id 锁定**、开一条 WebSocket、发命令、按 id 收回复 |
| `launch.ps1` | **启动浏览器**：独立 profile + 调试端口 + 按当前屏幕工作区算窗口尺寸，参数集中在这一处；端口已在跑就只报告不重开 |
| `profile-bootstrap.ps1` | **首次启动前**把 profile 标成「已见过首次运行」：只写 `<profile>\Preferences`、`<profile>\Local State`，不碰注册表与机器 |
| `open-page.ps1` | 一次做完「接管/开标签 → 跳页 → 截图（页面图 + 可选整屏图）→ 报落点」：`-ReuseBlank` 接管首屏空白页，`-NewTab` 建新页，两者都按 id 锁定；`-OsShot` 抓整屏，`-Raise` 置前；同时给出 `qr_in_viewport` 与 `cache\cdp\device.json` |
| `cdp.ps1` | 只读：`-Eval` / `-EvalFile` / `-Navigate` / `-Shot`，`-NewTab` / `-TargetId` 指定标签，输出 JSON |
| `click.ps1` | 写：`-Selector` / `-Text .. -Scope ..` / **`-Anchor .. -Fx -Fy`（按锚点比例）**；`-AtX -AtY` 必须显式 `-AllowViewport` |
| `type.ps1` | 写：往 `input` / `textarea` / contenteditable 里**打字并回读校验**。`-Selector`（推荐）或 `-Text`，`-Value` 或 `-File`（歌词等 UTF-8 文本）；默认**先全选再插**（等于替换），`-NoClear` 追加；`-File` 自动去 BOM、`\r\n` 转 `\n`；`type=file` 会被拒（那是 `setfile.ps1`） |
| `setfile.ps1` | 把本地文件塞进 `<input type=file>`，绕开系统「打开」对话框 |
| `extract-form.js` | 页面侧提取器，产出 form-dump 的字段值（由 `scripts/dump-form.ps1` 调用） |

配套：`scripts/dump-form.ps1` 一条命令产出 checkpoint，不再手抄页面。

## 2. 启动调试端口：默认 profile 是死路

**新版 Edge/Chrome 拒绝在默认 profile 上开 `--remote-debugging-port`**（端口直接不监听，报连接被拒），这是预期行为不是 bug。

唯一可行姿势是指定一个**独立 user-data-dir**：

```powershell
& 'C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe' `
  --user-data-dir="<技能目录>\cdp-profile" `
  --remote-debugging-port=9222 `
  --no-first-run --no-default-browser-check
```

然后验活：`Invoke-WebRequest http://127.0.0.1:9222/json/version`。

**目录位置：和 `cache\` 同级，但不属于 `cache\`。** `cache\` 是可以整片删掉的暂存区（`prune-workdir -IncludeCache` 会扫它）；`cdp-profile` 里是登录凭据，删一次就得重新扫码。同级是为了好找，独立是为了不被误清。它已经在 `install-manifest` 的排除名单里，不会让完整性核对报 `extra`。

启动参数里 `--window-size` 不是装饰：窗口窄了，登录页的卡片会被 iframe 撑开、被横向滚动条裁掉，**二维码直接看不见**（实测 900 宽时只剩半个白框）。但**尺寸不能写死**：`1500,1100` 在 1366×768 的机器上会被系统裁到工作区，实际可视区可能只剩 1300×600，照样裁掉卡片。所以尺寸按当前屏幕算，由 `scripts/cdp/launch.ps1` 代做：

```powershell
# 实际窗口 = min(1500, 工作区宽-80) x min(1100, 工作区高-80)
pwsh ./scripts/cdp/launch.ps1 -Bootstrap
```

`launch.ps1` 输出 `work_area` / `window_size` / `shrunk` / `ready`；它把 `--user-data-dir`、`--remote-debugging-port`、`--disable-sync`、`--disable-extensions`、`--window-position` 一起定死，避免每次照抄文档漏一项。**端口已经在应答时它什么都不启动**，所以可以放在每轮开头无条件调用。

### 2.1 一次开页的标准动作（照抄，不要临场发挥）

```powershell
# 0) 启动浏览器（独立 profile + 调试端口 + 按屏幕算出来的窗口）
#    -Bootstrap 会先把 profile 标成「已见过首次运行」（浏览器须关着，它自己会挡）
#    端口已在应答时这一步什么都不做，所以每轮开头无条件跑它
pwsh ./scripts/cdp/launch.ps1 -Bootstrap

# 1) 接管首屏那个 about:blank、跳页、截两张图（页面 + 整屏），并把窗口置前
pwsh ./scripts/cdp/open-page.ps1 -ReuseBlank -OsShot -Raise -Shot '.\cache\shots\login.png'
```

`open-page.ps1` 的输出就是要看的几件事：

| 字段 | 怎么读 |
| --- | --- |
| `target` / `target_source` | `reuseblank`（接管了首屏空白页，最常见）、`newtab`（另开了新页）、`pinned`（沿用上次锁的 id）都可接受。出现 `url` = 退回了按网址猜窗口，本次运行该重开 |
| `viewport` / `dpr` / `zoom` | 只当**本次实测值**记：`innerW x innerH` 与 DPR/缩放。不要拿它跟固定数字比，换台机器就不一样 |
| `qr_in_viewport` | **真正要看的那个**：二维码图片的框是否完整落在视口内。`false` = 码被裁掉或滚出屏幕，先最大化窗口再重跑，**别发这张图** |
| `login` | `true` = 停在扫码页；脚本退 **3**，这是唯一允许请用户动手的状态 |
| `qr_rendered` / `waited_ms` | `false` = 登录卡还是**空白**（码没渲染出来，冷 profile 常见），别发这张图，等两秒重跑；`waited_ms` 是等到码出现花了多久 |
| `shot` | **页面图**：只含网页内容 |
| `os_shot` / `raised` | **窗口图**：浏览器窗口那块矩形（含浏览器 UI 与任何弹窗）。`raised` 用 `GetForegroundWindow` 校验过；`os_shot_in_front=false` 说明窗口没在前台、这张图可能拍到别的窗口；`os_shot_clipped` 表示窗口比屏幕大、只拍了可见部分 |
| `device_file` | `cache\cdp\device.json`：inner/outer/chrome/窗口位置/DPR/缩放/工作区/二维码框。换机器或坐标点歪时先比这张表 |

**聚焦是显式请求，不是默认动作。** CDP 的求值、派发点击、`DOM.setFileInputFiles` 都不需要窗口在前台（只需要窗口没被最小化、屏幕没锁），所以批量填表、抓检查点截图时**不要带 `-Raise`**——那会把浏览器从用户正在做的事前面拉过来。规矩：**给人看的图（扫码页、交付证据）带 `-Raise`；机器自用的检查点不带**，只看 `os_shot_in_front` 判断这张图能不能当证据。

**启动参数里为什么是 `about:blank`，而不是后台地址？** 把业务 URL 写进启动参数看着更省事，但会踩三个坑：① 首屏就是业务页，浏览器自己的登录/同步提示会**叠在业务页上**（现在它叠在空白页上，互不干扰）；② 启动参数里的页面没有脚本锁定的 id，要么再开一个标签变成两个后台页，要么退回 `target_source: url` 那种猜窗口的定位；③ 未登录时后台会 302 到登录页，启动那条加载链在 CDP 就绪时可能还在跳转，截图拍到中间态。

所以规矩是：**启动用空白页占位，第一件事用 `-ReuseBlank` 把它接管过去。** 一个标签、按 id 锁定、首屏还能挡提示。`-NewTab` 只用于恢复（标签被手关、浏览器重启过）——两者互斥，同时给脚本会直接报错。

### 2.2 扫码页的规矩：先看完整，再请人扫

落到登录页时，**把截图作为图片发给用户**，并说三件事：这是扫码页、请用网易云 App 扫那个窗口里的码、扫完回一句。不许只写「请扫码」四个字让他自己找窗口，也不许把一张被裁掉半边的图直接甩过去。

**发之前必须看整屏图（`os_shot`），不能只看页面图。** 这是硬规矩，原因是实测踩到的：

> `Page.captureScreenshot` **只拍网页内容，拍不到浏览器自己的 UI**。Edge 的「正在所有设备上同步你的浏览数据」「登录以同步」这类提示是浏览器 UI，页面图里干干净净、二维码整整齐齐，用户屏幕上却被那张提示盖住了。而且它占着窗口时，渲染进程可能不应答——紧接着的 `Runtime.evaluate` 会超时。

所以判据是：**整屏图里二维码整块可见、没有弹窗压在上面**，才发出去请人扫；有东西盖着，先按 §2.4 处理。

判据里"整块可见"这一条有机器可读版本：`qr_in_viewport` 为 `false` 就是二维码框超出视口（被裁或被滚走），此时先最大化窗口再重跑，**不要发图**。这一条比"`viewport` 是否 >= 1100"可靠，因为它比的是元素和视口的关系，换台机器依然成立。

扫完重跑一次 `open-page.ps1 -Shot <另一路径>`：`login: false` 且落点是音乐人后台，才算登录成功。**不要自己扫码、不要试密码、不要翻 Cookies 文件。**

### 2.3 不许按 URL 挑窗口（首次运行的微软登录窗会骗你）

新版 Edge 用全新 profile 启动时，会先弹一个「登录以同步 / 微软账户」的流程窗。那个窗口在 CDP 里**也是 `type: page`**，而且可以被别的东西导航到同一个网址。只靠 `UrlFilter='music.163.com'` 取「第一个匹配」，就会连到这个窗口上——之后每一次 `Runtime.evaluate` 都在跟一个弹窗说话，表现为「命令没反应 / 超时 / 截图是半截」。

规则：

1. 一次运行的**第一次**调用带 `-NewTab`（或 `open-page.ps1 -NewTab`），标签是自己建的，id 记在 `<技能目录>\cache\cdp\target.json`；
2. 之后所有 `cdp.ps1` / `click.ps1` / `setfile.ps1` / `dump-form.ps1` 自动复用那个 id，输出里 `target_source` 应为 `pinned`；
3. 只有标签被关掉或浏览器重启才会掉回 `url`，此时输出带 `warning`，**按提示重开而不是继续填**；
4. 输出里出现 `warning` 一律当断线处理：重新 `-NewTab`，再只读确认页面，然后才继续。

首次运行的流程窗不必去关它，也不要拿它当工作窗——`-NewTab` 之后它和你的标签互不相干。

### 2.3.5 先把窗口放到前台，再点控件

实测（2026-12-29）：窗口在后台时 `document.visibilityState` 是 `hidden`，点语种、曲风这类下拉，
`ant-select-open` 不出现、页面上连 dropdown 节点都不生成，看起来像"点不中"，其实是没渲染。
把 Edge 还原（`ShowWindow(hwnd, 9)`）再 `SetForegroundWindow` 后，同一次点击立刻生效。
所以凡是"要点开下拉/浮层"的步骤，先确认 `visibilityState === "visible"` 再动手。
**但这条不是铁律，2026-12-29 第二次实测就翻了一半**：语种下拉（`ant-select-selection--multiple`）在 `visibilityState === "hidden"` 时，用 `cdp.ps1` 派发坐标点击照样展开，用 JS 直接对 `.ant-select-selection` 派发 `mousedown` 也照样展开——两条路都拿到了完整的 11 项。所以准确的说法是：**后台点击有概率落空，先「点完立刻回读 `.ant-select-open`」再决定要不要置前**，而不是默认必须在最前面。曲风那种自绘面板仍按上面的老规矩办（它确实依赖渲染）。

## 2.4 浏览器自己的提示：只治 profile，不动机器

全新 profile 会依次冒出「登录以同步微软账户」「正在所有设备上同步你的浏览数据」「试试推荐的设置」这类提示。它们是**浏览器级 UI**，DOM 点不到、页面图拍不到，只能提前关掉或事后用鼠标点掉。两类信息来源决定了治法：

| 治法 | 落在哪 | 影响面 | 采用 |
| --- | --- | --- | --- |
| **预置 profile 标记**：`scripts/cdp/profile-bootstrap.ps1 -Apply` | 只写 `<profile>\Preferences` 与 `<profile>\Local State` | **只有这个 profile**。日常用的 Edge 是另一个 `user-data-dir`，读不到这些键，行为不变 | ✅ 默认 |
| 机器策略 `HKCU\Software\Policies\Microsoft\Edge` | 注册表 | 整机 Edge：会出「由你的组织管理」横幅，且本机不能再登录/同步微软账号 | ❌ 默认不做；只有"这台机器就是发歌机"且用户明确点头才用 |

`profile-bootstrap` 有两条护栏，写进脚本不是写进文档：**拒绝指向浏览器默认 profile**（`%LOCALAPPDATA%\Microsoft\Edge\User Data` 直接报 `REFUSED` 并退 2），**浏览器还开着就拒绝写**（文件被占用，写了也会被退出时覆盖）。默认是干跑，只打印要改的键，`-Apply` 才落盘。

预置之后启动参数里只留 `--no-first-run --no-default-browser-check --disable-sync`。**不要**一锅端 `--disable-features=...`：这套名字逐版本变，实测一组下去会让登录卡片渲染成空白，比弹窗更难查。

万一提示还是出来了（比如换了新版本、新增了某类推荐），处置顺序固定：

1. `open-page.ps1 -OsShot -Raise` 抓一张窗口图，确认到底是谁盖在上面；
2. 用真实鼠标点掉（脚本点不到浏览器 UI），或关窗重启——提示通常是**每个 profile 一次性**，点掉后不再出现；
3. 重新 `-ReuseBlank` 并再抓窗口图确认干净；
4. 命令超时不要盲重试：`cdp.ps1` 的报错会直说"疑似浏览器级弹窗占着窗口"。

### 2.5 机器上别的程序塞进来的扩展（"「Kimi」已添加到 Microsoft Edge"）

症状：每次启动都弹一张"某某已添加到 Microsoft Edge / 打开扩展 / 删除扩展"，权限里写着**访问页面调试程序后端、读取并更改所有网站的数据**。看起来像账户同步带下来的，**其实和微软账户无关**。实测来源：

```
HKCU\SOFTWARE\Microsoft\Edge\Extensions\fldmhceldgbpfpkbgopacenieobmligc
  -> %APPDATA%\kimi-desktop\webbridge-extension\edge\...crx
```

Kimi 桌面客户端在自己安装/启动时写了这条**用户级**注册表指针，Edge 于是每次启动都把那个 crx 当"外部扩展"装进任何 profile（装出来的条目是 `location=3`、`disable_reasons=8192`，即非商店来源、被禁用、等你点"打开扩展"）。所以：删 profile 里的扩展目录没用——下次启动它照样被装回来（实测确认）。

在"不动设备"的前提下，治法只有一个，并且已经写进 §2.1 的启动参数里：**`--disable-extensions`**。带它启动时 Edge 根本不走外部扩展安装流程（实测：等 15 秒后 profile 里没有 `Default\Extensions\fldmhc…` 目录，也没有那张提示），而且我们这套流程本来就不需要任何扩展。对这个 profile 来说这是双赢：少一张弹窗，也少一个能读全站数据、能接管调试通道的第三方扩展。

想从根上清掉，得动设备（删那条 HKCU 指针或卸载 Kimi 桌面端），不在本技能的动作范围内——只在用户明确要求时口头建议，不要代做。

**关于"能不能不登录微软账户"**：Edge 在 Windows 上会拿系统账户做静默登录（SSO），这是浏览器级、由机器策略或账户状态决定的；profile 里能做的只是把 `signin.allowed` 写成 `false`（`profile-bootstrap` 已写）并配合 `--disable-sync` 关掉同步，但 `Default\Preferences` 里仍可能出现 `account_info`。真正"完全不登录"只有两条路：机器级策略（会挂"由你的组织管理"横幅，用户已否决）或换不用微软账户的内核载体（Chrome for Testing）。

### 2.6 已经议定的三条边界（别再重开）

这三条都是踩过、评过、被用户否掉或判定不划算的，写在这里是为了不再重复讨论：

1. **不换内核。** Chrome for Testing 的 win64 包约 180 MB，Chromium 内核解压后最低也在 100 MB 量级——"精简版"省不掉这个体积。现有 Edge 加四层治理（`profile-bootstrap` / `--disable-sync --disable-extensions` / `-ReuseBlank` / 窗口图 + 前台校验）已经够用，不引入第二个浏览器。
2. **不处理账户头像。** 删 `Default\Preferences` 的 `account_info`、清 `Local State` 的 `signin.active_accounts`，下次启动多半被 Windows SSO 写回；能真正压住的只有机器级策略或换内核，两条都已排除。判断标准是**同步关没关**（`--disable-sync` 在，`sync.requested=false`），不是头像挂没挂。
3. **不动设备。** 不写注册表/策略/服务，不改系统浏览器目录；唯一允许写的是 `<技能目录>\cdp-profile` 里的文件。想从根上清掉 Kimi 那条扩展指针只能用户自己动手（关它的浏览器助手 / 卸载），我们只提示、不代做。

遇到"浏览器又冒提示了"这类问题，按 2.4 的四步处置；处置完还不行，再看这里是不是已经有结论——不要靠换浏览器来解。

### 登录态带不过来，必须让用户扫码一次

复制常用 profile 的关键文件（Local State / Preferences / Login Data / Web Data / Network\Cookies / Local Storage / Session Storage / IndexedDB）到新目录**没用**：凭证被 App-Bound 加密绑在原来的 profile 上，页面照样停在扫码登录页（`document.cookie` 里没有 `MUSIC_U`）。

正确做法：把这个独立 profile 的窗口留在前台，**请用户本人扫一次码**，扫完重新读 `location.href` 确认落到工作台。这一次扫码换来后续全程免登录；目录留在 `<技能目录>\cdp-profile` 可复用，收尾时问用户删不删——**别自己顺手清**，那是凭据不是缓存。

## 3. 会反复踩的六个页面事实

1. **合成点击不生效**：「发布作品」popover、卡片式单选、antd 下拉项都不吃 `el.click()`，必须 `Input.dispatchMouseEvent`。坐标点击对它们有效，这正是 `click.ps1` 的默认路径。
2. **浮层会盖住下方控件**：一个下拉展开后，点下一个下拉之前**先点空白处**收起，否则会把已选项点掉。实测语种被清空过一次。这是少数几个"只能给视口坐标"的场景，写 `click.ps1 -AtX 1250 -AtY 200 -AllowViewport`（视口右上角那一片空白，不锚定任何元素更安全）。
3. **长列表要先滚再点**：antd 的 AI 工具列表 10 项超出视口，直接点 y=959 会点空；先 `ul.scrollTop = li.offsetTop - 40` 再点。
4. **歌词是 Quill contenteditable**：合成 `paste` 事件无效。可靠写法是
   `document.querySelector('.ql-container').__quill.clipboard.dangerouslyPasteHTML('<p>line1</p>…','user')`，写完用 `q.getText()` 回读行数。
5. **文件输入两件事必须同一条 CDP 会话**：`DOM.querySelector` 拿到的 `nodeId` 只在当前 WebSocket 内有效，分两次调用必然 `Could not find node with given id`。`setfile.ps1` 就是为这件事单独存在的。
6. **打字有五个坑，全部收在 `type.ps1` 里**（2026-12-30 实测：ASCII 18 字、中文「末班车之后」5 字、追加 8 字、contenteditable 6 字、10 行歌词 139 字全对）：
   - **焦点**：不先 `focus()`，文字落到 `<body>` 上，页面毫无变化，"工具没反应"其实是没焦点；
   - **React**：这些表单是受控组件，直接给 `el.value` 赋值不会动 React 状态；所以主路径是 `Input.insertText`（真实编辑管线，会触发真 `input`），JS 原生 setter + `input`/`change` 只作兜底；
   - **清空**：`insertText` 是在光标处插入，不清就变「末班车之后末班车之后」。默认先全选（`select()` / contenteditable 拉 range）再插，用**选区**实现替换，不碰 value，所以对 React 安全；
   - **中文**：逐字敲键盘会被输入法吃掉，整段一次性插入；
   - **校验**：写完必须回读长度 + 首尾，不对就报错——"字段其实是空的"是这里最贵的失败。**报错后不要盲目再打一次**，先回读，否则会把同一段文字追加两遍。
   - 覆盖范围：`input` / `textarea` / contenteditable 均已实测；**歌词那个 Quill 编辑器尚未在真页面上验过**（当时没有音频、进不到曲目区）。按原理 `insertText` 走真实编辑管线，Quill 应当接得住，但没验就不算数——进到曲目区先用它试一次，不行再退回第 4 条的 `dangerouslyPasteHTML`。

补充：封面选完文件会弹「编辑封面」裁剪层，**不点保存不算落库**（2026-12-30 实测细节）：

- 裁剪层是 `.ant-modal`（class 带 `modalStyle--*`），实测盒子 660×631、位于 (413,183)；按钮是里面带空格的「保 存」，文字节点实测 32×21 在 (953,719)，换算到模态框内是 `fx 0.842 / fy 0.867`。`-Text '保 存'`（包含匹配吃下空格）与 `-Anchor '.ant-modal' -Fx 0.842 -Fy 0.867` 实测都能命中，后者不依赖任何绝对像素，**优先用后者**。
- **判「关没关」不能用 `getBoundingClientRect().height > 50`**：antd 关掉之后节点还留在 DOM 里，height 仍是 631、只是 `visibility:hidden`，于是判据报「还开着」，而那个点上 `elementFromPoint` 已经返回下面的页面元素（实测是「专辑版本」那个 select）。正确判据三选一：`getComputedStyle(m).display !== 'none' && visibility !== 'hidden'`；`document.elementFromPoint(x,y)` 是否落在模态内；或看遮罩 `.ant-modal-mask` 的 display。
- 这个错判据曾经骗过自己：第一次点「保 存」其实已经成功，是按 height 读成"没关"，于是又补了一刀点到遮罩上。**「补一刀」比错判据本身更危险**——遮罩点击有可能触发关闭，也可能什么都不会发生，等于把一次成功变成一次不确定。

## 4. 选择器速查（实测可用）

| 目标 | 选择器 |
| --- | --- |
| 表单行 | `[class*=formItemWrapper]`，行内标签 `[class*=labelSection]` |
| 系统下拉 | `.ant-select`，当前值 `.ant-select-selection__rendered` |
| 多选标签 | `.ant-select-selection__choice` |
| 单选已选 | `.ant-radio-wrapper-checked` |
| 专辑容器输入 | `.albuminfobar-input`（点它展开列表） |
| 「创建新专辑」项 | `.albumselector-option-item`（**点容器，不要点里面的 `<p>`**） |
| 专辑表单 | `.albumform`（关闭时 `display:none`） |
| 曲风/情绪/场景网格 | `.panel-item`（按文本前缀点，如 `民谣Folk`） |
| 协议滚动区 | `.mc-protocol-container`（`overflow:scroll`） |
| 协议勾选框 | `.ant-checkbox-input`，判据 `disabled` |
| 歌词编辑器 | `.ql-editor` / `.ql-container.__quill` |

## 5. 坐标纪律：不存像素，只存"怎么找到它"

一句话原理：`Input.dispatchMouseEvent` 收的是**视口 CSS 像素**，原点在网页可见区左上角。所以

- **窗口位置无关**：窗口挪到屏幕哪儿都不影响，视口坐标不变；
- **窗口大小有关**：宽度一变就重排、换行、下拉张开的位置全变；
- **滚动有关**：`getBoundingClientRect` 随 scrollY 变；
- **页面缩放有关**：`Ctrl +/-` 改的是 CSS 像素的尺寸。

一台 DPR 150% 的机器实测：`screenX=47, screenY=78`、`outer 1501x1084`、`inner 1486x996`、chrome 厚 `15x88`。换算关系是
`屏幕物理像素 = (47,78) + (15,88) + 视口坐标 × 1.5`。**拿屏幕截图（`os_shot`）上的像素当 `-AtX/-AtY` 用，会差 88px 再乘 1.5**，必点歪——这就是"坐标必须回读"真正在防的错。

### 5.1 三条路，按顺序选（A / B / C）

**A. 语义定位（首选，能覆盖绝大多数控件）**
`-Selector` / `-Text .. -Scope ..`。脚本在**派发点击的同一条 CDP 会话里**读 `getBoundingClientRect` 再点，中间没有 PowerShell 的 sleep 横插，所以"算"和"点"之间不会重排。窗口怎么变都无所谓。
护栏已写进脚本：同时给 `-Selector` 和 `-AtX/-AtY` 直接报错；只给 `-AtX/-AtY` 不给 `-AllowViewport` 也报错，并在错误信息里指回 `-Selector` / `-Anchor` 两条正路。

**B. 锚点比例（没有语义身份的控件：裁剪层、画布、图标）**
`-Anchor '.ant-modal' -Fx 0.62 -Fy 0.84` = 在锚点元素盒子内按比例取点。窗口宽度、屏幕 DPI 变了，比例不变。
锚点选择优先级：**元素自身 > 元素所在容器 > 窗口**。最后一档基本等于没有，别用。
反面例子：封面裁剪的「保 存」按钮跟着图片区域走，图片尺寸由图片本身决定，所以锚点要取裁剪层/图片元素；取"窗口宽度的 62%"会在 1366 和 2560 上点到两个完全不同的地方。

**C. 设备无关，而不是"锁定一个视口"**
`Emulation.setDeviceMetricsOverride(1486,996,1)` 只在**单机单次会话**里有用（连续几十次坐标操作、要消除重排变量时）。它不是默认手段：把 A 机器的视口硬套到 B 机器上，页面按错误尺寸排版，比不锁更糟。默认做法是让一切**不依赖具体尺寸**：

1. **坐标系不跨域**：`getBoundingClientRect`、`Input` 全在 CSS 域内，DPR 1.0/1.5/2.0 都不影响。只有跟屏幕截图、UIA、Windows 窗口 API 打交道时才需要乘 DPR——而那几种本来就不该和 DOM 坐标混用。
2. **视口尺寸只做健康检查，不做假设**：看 `qr_in_viewport`（元素框是否落在视口内，跨设备成立的"关系判据"），不看 `viewport` 等于多少。
3. **启动尺寸按屏幕算**：`launch.ps1` 取工作区 `min(1500,W-80) × min(1100,H-80)`，不写死。
4. **必须用坐标时，锚点选与视口无关的容器**（见 B 的优先级）。
5. **留设备画像**：每轮 `cache\cdp\device.json` 记 inner/outer/chrome/窗口位置/DPR/缩放/工作区/二维码框。换机器出问题先比这张表，比翻截图快。

### 5.2 回读

1. 点完**立刻回读状态**（`.ant-select-open`、`input.checked`、`location.href`、字段值），别靠上一张截图推断。
2. 一次没生效先截图看是不是滚动了/被浮层挡住/被浏览器提示压着，**不要原坐标连点**。
3. 输出里的 `mode` / `point` / `rect` / `viewport` 要留着，事后能按日志复现，而不是回忆。

## 6. 提交链路上的分工

- Agent 可以做：切授权卡、滚协议、勾选、点「获取验证码」（会真的发短信，按钮变成 `xxS` 倒计时）。
- 用户必须做：**读短信并给验证码**。填码后「签约授权」才从 `disabled` 变可点。
- 默认由用户点「签约授权」；用户当次明确授权 Agent 提交时才代点。提交后立刻读 `location.href` 与「审核中」计数留证。

## 7. 收尾

```powershell
# 端口还在就说明浏览器还开着；关掉那个独立 profile 的窗口即可
Invoke-WebRequest http://127.0.0.1:9222/json/version -UseBasicParsing
```

- `<技能目录>\cdp-profile` 含登录态，**不要提交、不要外传、不要复制到别的机器**；用完问用户删不删。
- `cache\cdp\target.json` 只是「本轮连的是哪张标签」的一行记录，跟着 `cache\` 一起可删；删了下次带 `-NewTab` 即可。
- 过程文件（`_shots\`、`cache\*.json`）与归档包分开放，归档只收 `releases\`。

## 6. 前台纪律与收尾：流程跑完，用户得知道

CDP 全程不需要 OS 焦点，但**人需要知道机器在干什么、干完了没有**。跑在后台的自动化最怕两件事：用户以为还在跑（其实卡住了），或者已经跑完了（他还在等）。两条都要堵住。

### 6.1 每过一个节点回一句话

登录成功、批次入队完成、表单填完 QC 通过、提交成功——每到一个节点就在对话里发一句进度。理由不是礼貌：**沉默三分钟和卡死三分钟，用户分辨不出来**。

### 6.2 收尾三件套（缺一不可）

1. **还原并最小化窗口**：把浏览器收回后台，前台还给对话。窗口留在最大化状态会让人以为还在干活。
2. **发带结论的消息**：成没成、卡在哪一步、下一步要他做什么（等审核 / 给验证码 / 授权）。
3. **响一声提示音**：默认 `C:\Windows\Media\notify.wav`，用 `System.Media.SoundPlayer` 播；播不出来退回 `[console]::beep(660,140)` + `beep(990,140)`。**声音是唯一能穿透「用户在看别的东西」的信号**，成本一行；没有它，前两条都要靠他主动切窗口才看得到。随包自带一份在 `assets/sounds/notify.wav`：`automation.notify.sound` **写相对技能目录的 `assets/sounds/notify.wav`**，运行时用技能根拼绝对路径——不要写死 `C:\Windows\Media\...`，那台机器没这个音就没声了。`automation.notify.on` 记触发点（`done` 收尾 / `need_user` 要你动手）。用户要试听就把候选 wav 复制到一个他自己指定的目录。

### 6.3 任务栏闪烁

窗口还开着、但用户注意力在别处时，`FlashWindowEx` 闪任务栏按钮比抢焦点礼貌：不打断他正在做的事，又能被余光捕捉到。它只是补充——**闪烁不能替代提示音**，因为用户可能已经切到全屏应用。

### 6.4 未采纳：全程不置前

有过一个方案是「只在你需要动手时置前，其余时间浏览器留在后台」。它更安静，但代价是用户看不到过程，出问题时也无从判断卡在哪。当前取舍是：**跑的时候让窗口在前台、他看得见；跑完了用声音 + 最小化把它收走**。
