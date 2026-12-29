# 旧版回退：用 Windows PowerShell 5.1 + 系统 UIAutomation 补刀

**只在宿主 Agent 没有稳定的 UIA 桥、AX 点击反复失效时才看这一篇。** 它是考古层，不是主路径；能走 `references/ui-automation-notes.md` §3 的常规流程，就不要下来。

## §1 两套运行时并存，分工不同

| 运行时 | 用来干什么 | 不要用来干什么 |
| --- | --- | --- |
| **PowerShell 7（pwsh）** | 跑本仓库所有 `scripts/*.ps1`、`tests/*` | 加载 `UIAutomationClient`（它不支持该托管程序集） |
| **Windows PowerShell 5.1** | 加载 `UIAutomationClient` 做 UIA 补刀 | 跑本仓库脚本（读 GBK 会毁中文字面量，`.ps1` 也因此强制纯 ASCII） |

`doctor.ps1` 只检查 pwsh 7，因为它只管脚本；5.1 只是**可选的补刀工具**，缺了不影响发歌，只是 AX 失效时少一条退路。

## §2 加载与坐标

1. **必须用 Windows PowerShell 5.1** 加载 `UIAutomationClient`；PowerShell 7 不支持该托管程序集。
2. **脚本必须无中文字面量**。PS 5.1 按 GBK 读取无 BOM 的 `.ps1`，中文会乱码并破坏正则：
   - **首选把中文放外部 UTF-8 文件**：本仓库的 `assets/tokens.json` 就是为此存在，用 `[System.IO.File]::ReadAllText($p, [Text.Encoding]::UTF8)` 读；
   - 备选才是 Unicode 码点（`[char]0xXXXX`），只当文件读不到时的兜底，且必须写注释说明这个码点是什么字；
   - 命令行传参也走外部文件或码点、以分隔符分词。
3. **DPI**：高 DPI 缩放下（如 150%，物理 2560×1600 / 逻辑 1707×1067），先 `SetProcessDpiAwarenessContext(-4)`。此后 UIA 的 `BoundingRectangle` 与 `SetCursorPos`/`mouse_event` 都是物理坐标，可以直接对齐。
4. **离屏元素的矩形是失效布局坐标**（`IsOffscreen=True`，Y 可能和地址栏重叠），绝不能直接点。流程：对元素及祖先逐层 `ScrollItemPattern.ScrollIntoView()` → 再用真实滚轮闭环 → 直到 `IsOffscreen=False` 且 Y 落在内容区（当时约 330–1100）才点击。
5. **关闭下拉浮层用真实 `keybd_event` 发 Esc**，不要用高层 `pressKey('Escape')`，后者容易触发控制暂停。
6. **下拉浮层可能向上展开**：候选过滤不能只接受输入框下方的选项，要同时接受上下方（排除与输入框同行、`Abs(candY - inputY) < 26` 的 chip/输入文本）。

## §3 点击兜底

某些主按钮（红色「下一步」）用 AX 索引点击无响应。此时用**截图归一化坐标**点击（如 `[x,y]` 相对 0–1000 的坐标），比继续找索引稳。点击后页面跳转有 2–3 秒延迟，旧索引失效属正常：先 `getState` 确认是否已到下一页，不要连点。

## §4 这批数值的保质期

330–1100、26px、16–28 次滚动，都是**某一次页面渲染下的取证结果**。平台一改版就作废。复用的是判据（`IsOffscreen`、`disabled`、文本节点数量），不是这些数字。
