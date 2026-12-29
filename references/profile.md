# 口径采集与发布配方（profile）

**为什么单独一篇**：这套流程最容易的失败不是技术，而是把某个人的习惯当成所有人的默认。曲风、语言、AI 工具、授权类型、笔记文案、是否填情绪——每一项都是**账号级的口径**，换个用户就变。所以口径必须落成数据文件，而不是文档里的固定值。

## §1 五项必问（不能替用户决定）

| # | 问题 | 为什么必须问 | 答错的后果 |
| --- | --- | --- | --- |
| 1 | 账号是否已认证？ | **唯一**影响「能不能发」的账号状态 | 未认证可能挡住发布 |
| 2 | 曲风与语种定什么？（有歌词就先按歌词给候选，再让他改或自定义） | 决定平台标签与流量入口，发布后不好改 | 整批重填或整批返工 |
| 3 | **这一首/这一批在网易云音乐人里标不标 AI 作品？** 标的话，用哪个工具？ | 标注是作品属性，用户说了算；标「是」才涉及 AI 签约协议 | 替用户决定 = 越权；标错 = 协议选错 |
| 4 | 授权类型选哪种？ | 独家与否影响后续分发与收益 | 签错等于让出权利，不可逆 |
| 5 | **歌手署名改不改？** 1 = 使用平台的音乐人名称（表单会预填，选它就不动）；2 = 自定义（给一个名字） | 表单会预填账号的艺人名，那是默认值，不等于这次的决定 | 名字错了整批署名都错，改起来要逐首重填 |

问法：**一次问完五条**，不要挤牙膏。每条都用选择题给默认建议，用户点头即可。

**AI 标注这条有三条规矩**（它是本轮最容易搞错的一条）：

1. **不标注是合法路线，不是失败路线**。用户选「否」，就 `ai_work: false`、`ai_tool` 留空、`account.ai_agreement_accepted` 可以是 `false`，`scripts/check-config.ps1` 会退 0 并明确写「not AI: the AI agreement is not involved, flow continues」。
2. **Agent 不替用户判断「这算不算 AI 作品」**。用户说否就按否填；他说不清就问他怎么做的，不给他扣帽子，也不替他圆。
3. **只提示一次风险，然后照用户口径执行**：平台要求如实标注，作品若确实是 AI 生成而用户选择标「否」，把这条规则说清、把决定权交回去；用户仍选「否」，就按他说的填，并在交付记录里写明「用户确认标注口径为：否」。不隐瞒、不说教、不拒绝干活。
4. **问的是「标不标 + 用哪个工具」，不是「不标 AI 用哪个工具」**。这两件事常被问拧：标注与否是作品属性（`ai_work`），工具是标注成立后才填的下一问。标「否」时**没有工具可问**，整栏留空。
5. **工具选项按固定三段给，顺序不能乱**：

   | 序 | 选项 | 说明 |
   | --- | --- | --- |
   | 1 | **当前用的工具** | 这一首实际是拿什么生成的（Agent 从上下文就知道，如 Suno / Mureka / 本地模型），作为第一项给出来 |
   | 2 | **平台下拉里展示的 AI 工具** | 按网易云音乐人下拉里实际出现的项逐个列出（实测共 10 项、默认可见 6 项、无「豆包」），要换就按**类型名**找，不按序号猜 |
   | 3 | **其他 → 自定义** | 列表里没有的，选「其他」再填自由文本工具名 |

   页面预选的第一项是「上次用过的工具」，那是默认值不是答案——照旧要回一句确认，但**别把它当成候选清单的第一项**。

## §2 可默认项（默认值要在提交前复述确认）

| 字段 | 平台/常见默认 | 何时需要用户改 |
| --- | --- | --- |
| 歌曲类型 | 原创（闭集：原创/翻唱/remix） | 但**仍要问**，见 §2.5 |
| 歌曲版本 | 录音室（闭集：录音室/混音/伴奏/现场/Demo） | 但**仍要问**，见 §2.5 |
| 发布时间 | 立即发布 | 用户要卡点、要错峰 |
| 歌手/作词/作曲/编曲 | **平台预填为胶囊**（`.u-artist-tag`，输入框是空的，值在胶囊的 title 上）；`artist_mode=keep` = 不动胶囊，`custom` = 删胶囊后填用户给的名字 | 有多位合作者时逐个填 |
| 选填组 | 见 §2.5：每项由用户选「AI 填充 / 自定义 / 不填」，不是一律留空；**下拉类逐个问**，不合并 | 用户逐项定 |
| 站内笔记 | **宣发区唯一的硬必填**，每批一次 | 私信通知粉丝可填可不填；文案由用户定调，Agent 只写草稿 |
| 收益设置 | 赞赏计划默认已加入，不勾；会员包页面默认勾选，**单独一问**（AI 选 / 勾选 / 不勾选） | 用户明确要退出提现计划 |
| 情绪/场景 | 逐个问三档（AI 起草 / 用户给值 / 不填），各 ≤3 个 | 用户有固定标签策略时按其策略 |

## §2.5 选填项：每项三选一

选填项不是"一律留空"，也不是"Agent 看着办"。每一个都让用户在三种处理里挑一种，写进配置的 `optional` 块：

| 处理 | 含义 | 谁做 | 适用 |
| --- | --- | --- | --- |
| `ai` | Agent 起草（文案类），**给用户过一眼**再填 | Agent 写、用户点头 | 主创说、别名这类纯文本 |
| `custom` | 用户自己给的值，Agent 只负责照抄 | 用户给，Agent 填 | 所有项；文件类与平台选择类**只能走这条** |
| `blank` | 不填，控件不碰 | 没人做 | 用户不想加的项 |

**不能走 `ai` 的三类**：文件（伴奏、原创证明、素材）、平台选择（活动、关联 Beat）。理由很直接——Agent 造不出一份真实的授权截图，也不该替用户决定投哪个活动。`assets/platform-enums.json` 的 `optional_fields` 里每项都写了 `type` 与允许的 `modes`，`scripts/check-config.ps1` 按它拦。

**问法**：一次问完，不要一项一条消息。给一张表让用户逐项打勾：

```
主创说   [ai]  [自定义：____]  [不填]
别名     [ai]  [自定义：____]  [不填]
伴奏     [自定义：____]  [不填]
原创证明 [自定义：____]  [不填]
素材     [自定义：____]  [不填]
活动     [自定义：____]  [不填]   ← 选了活动，活动期间作品不可编辑
关联Beat [自定义：____]  [不填]
```

这张表只是让用户看清有哪几种处理；真正问的时候要给**能点的选择框**（每项 1 / 2 / 3 三档），别让他照格式手写回复。

配置写法：

```json
"optional": {
  "producer_note":     { "mode": "ai" },
  "alias":             { "mode": "custom", "value": "<ALIAS>" },
  "campaign":          { "mode": "blank" },
  "originality_proof": { "mode": "blank" }
}
```

没写的项等于没决定：`check-config` 对缺整个 `optional` 块只 WARN（提示「所有选填项将留空，请与用户确认一次」），但交付里不能声称"用户选择了不填"——除非真的问过。

### 选择框类字段：一律先问，不得静默用页面默认值

**判据是控件本身，不是字段重不重要**：只要控件是 radio / select / 下拉面板 / 日期选择器，且平台已经预填了一个值，它就是"决策"而不是"常量"。这类字段**必须先问再做**——"页面已经有默认值"不等于"用户同意这个值"。

**问的时机是开工第一步，不是表单现场**：这六个、语种曲风那两个、收益页的会员包，九个问题要在**上传第一首歌之前**问完并落进配置。等表单已经打开才问，等于把用户拖进界面里逐项陪跑；没答完就开工也不许——`check-config` 会直接判 ERROR 挡住。

上传页实测的六个（2026-12-29，非 AI 作品）：

| 页面字段 | 配置键 | 平台预填 | 闭集 |
| --- | --- | --- | --- |
| 歌曲类型 | `song_type` | 原创 | 原创 / 翻唱 / remix |
| 歌曲版本 | `version` | 录音室 | 录音室 / 混音 / 伴奏 / 现场 / Demo |
| 是否 AI 作品 | `ai_work` | 否 | 是 / 否 |
| 专辑类型 | `album_type` | 专辑 | 专辑 / EP / 单曲（未逐个点开取证） |
| 专辑版本 | `album_version` | 录音室版 | 录音室版 / 现场版 / 精选集 / 翻唱集（未逐个点开取证） |
| 发行日期 | `publish_timing` | 当天 | 立即 / 定时（定时再给 `release.release_date`） |

每个都给**三档选择框**，同一批一次问完：

| 档 | 含义 | 落配置 |
| --- | --- | --- |
| 1 AI 帮忙填 | Agent 按作品性质判断一个值，**提交前复述一遍**；闭集字段必须落在 `assets/platform-enums.json` 的取值里 | `{ "mode": "ai" }` |
| 2 用户自己填 | 用户给值，Agent 只照抄；不在闭集里的值直接告诉用户选不了 | `{ "mode": "custom", "value": "<值>" }` |
| 3 不动默认 | 不碰控件，保留页面预填值 | `{ "mode": "blank" }` |

```json
"fill": {
  "song_type":      { "mode": "ai" },
  "version":        { "mode": "blank" },
  "ai_work":        { "mode": "blank" },
  "album_type":     { "mode": "blank" },
  "album_version":  { "mode": "blank" },
  "publish_timing": { "mode": "custom", "value": "now" }
}
```

`defaults` 里也可以直接写死一个值（`"song_type": "原创"`），两者取其一。`check-config` 的口径很硬：这六个**任何一个没表态 = ERROR**，配置直接不可用——它们属于"开工前就该问完"的那一组，不是表单上现补的。`mode: custom` 且字段有闭集时，值必须是闭集或已登记别名，否则 ERROR。

**选填项里的下拉类同样逐个问**：情绪、场景、活动、关联 Beat 各有自己的选择框，不许合并成一句"要不要加标签"。其中情绪、场景是描述性闭集，允许 `ai` 起草后让用户点头；活动、关联 Beat 有审核后果，只允许 `custom` / `blank`。

### 必填里的选择控件：语种、曲风只给两档

语种和曲风标签是**必填**，页面没有预填值，要从闭集里挑——所以没有"不动默认"这一档，只问两个：

| 档 | 含义 | 落配置 |
| --- | --- | --- |
| 1 AI 帮忙填 | 按歌名、歌词、作品气质挑一个，**提交前复述**；必须落在闭集里 | `defaults.language: "ai"` |
| 2 用户自己填 | 用户点名，Agent 照抄；不在闭集里就直接告诉他选不了（曲风 28 项里**没有「轻松」**） | `defaults.language: "国语"` |

口径进 `defaults.language` / `defaults.genre`：写 `ai` 表示交给 Agent 判断后复述，写实值表示用户自己定的。两项都不许留空——留空等于让 Agent 猜。

### 会员包：单独一问，三档

收益设置页的会员包是**页面预勾选**的，预勾选不等于用户同意。它不挤进前面那六个，单独一问：

| 档 | 含义 | 落配置 |
| --- | --- | --- |
| 1 AI 选 | Agent 按作品判断并复述（默认倾向：保持勾选，这是作品的会员传播开关） | `{ "mode": "ai" }` |
| 2 勾选 | 用户要勾上；本来就是勾着的就确认一次，别重复点 | `{ "mode": "on" }` |
| 3 不勾选 | 用户不要；Agent **必须主动取消勾选并回读**确认已取消 | `{ "mode": "off" }` |

```json
"fill": {
  "member_package": { "mode": "on" }
}
```

`check-config` 对没问过的会员包报 **ERROR**（"not answered: ask it on its own before the first upload"），预勾选不算答复。选了 `off` 是一次真实写入，交付里要写"已取消勾选"，不能写成"没动"。

## §2.6 桌面与操作方式：两个都要用户选，Agent 不许替他定

这两件事最容易"顺手替用户决定"，而它们恰恰是最该问的：桌面关系到出问题时他能不能接管，通道关系到他的手会不会被你抢走。

### 桌面（`automation.desktop`）

> 这次操作放在哪个桌面？1 = 你现在看的这个（推荐，你能随时接管）；2 = 你另开一个桌面/虚拟机，我在那边做。你说哪个我就用哪个。

| 选项 | 配置 | 说明 |
| --- | --- | --- |
| 1 当前桌面 | `automation.desktop: "current"` | 他能看着你点、随时接手；文件对话框、验证码、剪贴板都在同一个桌面 |
| 2 另一个桌面 / 虚拟机 | `automation.desktop: "other"` | 开工前必须先证三条：能截图、能列窗口、他在旁边（详见 `references/host-control.md` §2） |

**没有默认值**：他不答就不开工，也不许替他勾一个。`check-config` 缺这一项只 WARN，但提示语写的是"去问用户"，不是"按 current 跑"。

### 操作方式（`automation.input`）

> 页面我这边有几种碰法，你选一种：1 = 自动化（页面里跑脚本直连，文件对话框都不弹，还能把表单读回来对账，**推荐**；浏览器得开调试端口，第一次要你扫一次码）；2 = 控件（读控件本身来点，不点坐标，很稳但拿不到结构化证据）；3 = 键鼠（按坐标点，有些裁剪窗只能这样，但可能点偏）。

| 选项 | 配置 | 说明 |
| --- | --- | --- |
| **1 自动化 · 推荐** | `automation.input: "cdp"` | 页面脚本直连；先确认浏览器带调试端口。启动后第一条命令是 `scripts/cdp/open-page.ps1 -NewTab`（自己开标签、按 id 锁定），落到扫码页截图发人 |
| 2 控件 | `automation.input: "controls"` | 无障碍树/UI 控件动作 + 键盘；不点坐标，很稳，但没有 `form-dump` 这种可对账的证据 |
| 3 键鼠 | `automation.input: "pointer"` | 允许坐标兜底，但**每次点击后必须回读**控件值或截图 |

```json
"automation": { "desktop": "current", "input": "controls", "browser": "Edge" }
```

**同样没有默认值**。不给这个块、或块里缺 `desktop` / `input`，`check-config` 只 WARN——那声 WARN 的意思是"去问用户"，不是"可以开跑了"。没有问过，就不许在交付里写"用户选了不点坐标"或"用户同意在当前桌面跑"。


### §2.7 作品放哪儿：也让用户选

发布目录（`<LIB_ROOT>`）是用户的资产，放哪里他说了算——家里有一个固定的音乐盘，或者干脆塞进技能目录好一起备份，两种都合法。

> 这批东西你想放哪儿？1 = 你自己的目录（给我一个绝对路径），2 = 就放在技能目录里，我用 `<技能目录>\releases\<RELEASE>` 给你分好，方便一块儿管。

**选 1 就必须由他给出地址。** 他不给地址，这一问就没答完：不许自己挑一个"看起来整齐"的地方（`D:\Music`、桌面、`文档`、当前工作目录都不算），不许写相对路径，不许留着 `<LIB_ROOT>` 之类的占位符先往下走。地址要写到盘符（`D:\Music\lib`），写到文件夹为止，不要指定到某一首歌。`check-config` 对 `mode: custom` 而 `root` 空 / 相对 / 占位符一律判 **ERROR**，退 2——那时要回去问，不是改配置绕过。

| 选择 | 配置 | 实际落点 | 注意 |
| --- | --- | --- | --- |
| 1 自定义目录 | `"paths": { "mode": "custom", "root": "D:\\Music\\lib" }` | `<root>\<RELEASE>\…`，配置在 `<root>\.ncm\release.config.json` | `root` 必须是**绝对路径**；写文件名/相对名会被 `check-config` 拒 |
| 2 放技能目录里 | `"paths": { "mode": "skill" }` | `<技能目录>\releases\<RELEASE>\…`，配置在 `<技能目录>\releases\.ncm\release.config.json` | `releases/` 已进 `.gitignore`，`install-manifest` 也不计它，重打包不会把作品带进去 |

```json
"paths": { "mode": "skill", "cache": "skill" }
```

规则：

- 只问一次，之后按配置跑；**不许自己挑一个"看起来更整齐"的地方**。
- **`mode: custom` 的地址只能来自用户**：他没给就停在这一问（见上文），不许从"他上次用的目录""这台机器上常见的音乐盘"里推断。
- `mode: skill` 时不要再填 `root`（填了只会 WARN，说明你两处口径打了架）。
- 换目录要整批一起搬，不许一半在新目录、一半在旧目录——`build-manifest` 只扫一个根。
- **缓存不跟着作品走**：打包暂存、校验解压、下载中转一律落 `<技能目录>\cache\`（`paths.cache` 默认 `skill`），无论作品放哪儿都不散落在 `%TEMP%`。要换地方就写绝对路径，写相对名会被拒。
- `cache\` 属于可丢的东西：正常结束脚本自己清空；残留的 `pack-*` / `verify-*` 直接删，或 `prune-workdir -IncludeCache` 一起报。

### §2.8 浏览器：也让用户选

用哪个浏览器不由 Agent 定（细节见 `references/host-control.md` §4）。问法：

> 这台机器上装了 A（已登录网易云音乐）、B（没登录）。默认给你用 A，你也可以选 B，或者你装好 C 我再切过去。你要哪个？

落配置 `automation.browser`（自由文本，写他选的那个浏览器名）：

| 情形 | 怎么写 | `check-config` |
| --- | --- | --- |
| 用户说"用现在这个 / 就 Edge" | `"browser": "Edge"` | OK |
| 用户还没表态 | 不写 | WARN「问一句用哪个浏览器」 |
| 用户要装新的 | 先征得同意再装，装完他自己登录，再写浏览器名 | OK |

**不许**因为"更标准"换掉他选的那个；**不许**拿内置 webview / 隔离配置 / 云端浏览器顶替后声称"一样能用"。换了哪一个必须写进交付。

## §3 profile 的字段



配置文件是一份 JSON，放在仓库之外（含账号信息，不要提交到 git），建议路径 `<LIB_ROOT>\.ncm\release.config.json`。

```json
{
  "artist": "<ARTIST>",
  "account": { "verified": true, "ai_agreement_accepted": true },
  "defaults": {
    "language": "<LANGUAGE>",
    "genre": "<GENRE>",
    "ai_work": true,
    "ai_tool": "<AI_TOOL>",
    "ai_tool_mode": "enum|custom",

    "license": "<LICENSE>",
    "fill_credits": true,
    "artist_mode": "keep|custom",
    "artist_custom": "<PERFORMER_NAME>"
  },
  "optional": {
    "producer_note": { "mode": "ai" },
    "alias": { "mode": "custom", "value": "<ALIAS>" },
    "campaign": { "mode": "blank" }
  },
  "fill": {
    "song_type": { "mode": "ai" },
    "version": { "mode": "blank" },
    "publish_timing": { "mode": "blank" }
  },
  "release": {
    "unit": "single|ep|album|series",
    "name": "<RELEASE_NAME>",
    "cover": "<COVER_PATH>",
    "cover_source": "ai|user",
    "cover_tool": "<COVER_TOOL>",
    "release_date": "auto|<YYYY-MM-DD>",
    "schedule": "once|daily|weekly",
    "batch_size": 10
  },
  "tracks": [
    { "title": "<TITLE>", "wav": "<PATH>", "lyrics": "<PATH>", "mood": [], "scene": [] }
  ],
  "paths": { "mode": "custom|skill", "root": "<absolute folder, only when mode=custom>", "cache": "skill|<absolute folder>" },
  "automation": { "input": "controls|pointer|cdp", "browser": "<browser the user picked>" },
  "notes_template": "<文案模板>"
}
```

字段说明：

| 字段 | 必填 | 说明 |
| --- | --- | --- |
| `artist` | 是 | 平台上的艺人名，用来核对署名是否自动带入 |
| `account.*` | 是 | `verified` 未认证时上传可能被挡；`ai_agreement_accepted` 只约束 `ai_work=true` 的那批，`ai_work=false` 时它是 `false` 也不影响流程 |
| `defaults.genre` / `language` | 是 | 一批一值；同一容器内不混用，混用等于自毁标签 |
| `defaults.ai_tool` | 仅 AI 作品必填 | `ai_work=false` 时必须留空（填了会 WARN，因为非 AI 发布不该出现工具名）；**填的是用户确认过的工具，不是页面预选值**；平台下拉的选项见 `assets/platform-enums.json` 的 `ai_tool.values`（实测 10 项），列表里没有的工具名同样合法——表单路径是「其他」+ 自由文本 |
| `defaults.ai_tool_mode` | 建议 | `enum` = 就在下拉列表里，直接点选；`custom` = 列表里没有，故意走「其他」+ 自由文本。写清楚之后 `check-config` 才能把"故意"和"写错"分开：`enum` 但不在列表 → ERROR，`custom` 但本来就在列表 → WARN，不写 → 不在列表就 WARN |
| `defaults.license` | 是 | 一次授权决定长期分发权利 |
| `defaults.artist_mode` | 建议 | `keep` = 不动平台预填的胶囊（账号艺人名，例 `野比大熊`）；`custom` = 删掉胶囊再填用户给的名字。**这仍要问**：胶囊是账号默认，不是用户这次的决定；且胶囊名与导航里的账号昵称可能不同（实测 `野比大熊` vs `社交败类`）。**这条要问，别默认**：预填值是账号默认，不是用户这次的决定 |
| `defaults.artist_custom` | 仅 `custom` | 用户给的歌手名；`keep` 时必须留空（填了会 WARN） |
| `release.release_date` | 建议 | 专辑表单**预填今天**，不记录就等于静默定了一个日期。`auto` = 就用预填的今天；`YYYY-MM-DD` = 用户点过具体日期。`publish_timing` 是定时发布时缺这条会 ERROR |
| `release.unit` / `batch_size` | 是 | 决定入口与批次，见 `references/release-planning.md` |
| `release.cover_source` | 建议 | `ai`（生成工具做的）或 `user`（用户自有：画、拍、设计、授权图）。两边都合法，**不填只 WARN**；填了就决定下一步是「去做图」还是「去要图」 |
| `release.cover_tool` | 仅 `cover_source=ai` | 哪个工具/模型做的封面，便于下一代复现；`cover_source=user` 时留空 |
| `fill.song_type` / `fill.version` / `fill.publish_timing` | 建议 | 可填项三选一：`ai`（Agent 判断后复述）/ `custom` + `value`（用户给的）/ `blank`（用页面预填）。与 `defaults` 里写死一个值二选一；都没有 = ERROR。问法是给选择框，见 §2.5 |
| `optional` | 建议 | 每个选填项三种处理之一：`ai`（起草后用户点头）/ `custom`（用户给值）/ `blank`（不填）。文件类与平台选择类只允许 `custom` / `blank`，见 §2.5 |
| `tracks[]` | 是 | 每首的标题、wav、歌词、标签；份数以容器实际为准 |
| `automation.desktop` | 建议 | 这次在哪个桌面跑：`current`（用户当前看的）/ `other`（他自己开的）。**没有默认值**，缺了只 WARN 且提示去问，见 §2.6 |
| `automation.input` | 建议 | 填表通道，**由用户点**：`cdp`（页面脚本直连，**推荐**，能留 `form-dump` 对账）/ `controls`（控件+键盘）/ `pointer`（键鼠坐标兜底）。缺了只 WARN 且提示去问，见 §2.6 |
| `paths.mode` | 建议 | 作品放哪儿：`custom`（用户自己的绝对路径）/ `skill`（技能目录下 `releases/`）。缺了只 WARN，见 §2.7 |
| `paths.root` | 建议 | `mode: custom` 时的绝对路径；相对路径与被占位符的路径都 ERROR |
| `paths.cache` | 可选 | 缓存放哪儿：`skill`（默认，`<技能目录>\cache\`）或一个绝对路径。缺了只 WARN，见 §2.7 |
| `automation.browser` | 建议 | 用户选的浏览器名（推荐位是「已安装且已登录」那个，但决定权在他）。缺了只 WARN，见 §2.8 |
| `notes_template` | 建议 | 站内笔记必填，模板化能保证每批一致 |

## §3.5 单一事实源：让脚本吃 config，而不是只放在文字里

profile 不是"给人看的备忘录"，它是**这条流水线唯一的输入**。做法是：开工第一步就把 config 交给脚本验一遍，缺键直接不许往下走。

```powershell
./scripts/check-config.ps1 -Config '<LIB_ROOT>\.ncm\release.config.json'
```

- 退出码 `0` = 可用（允许 WARN）；`2` = 不可用，逐行告诉你是哪个键缺了、哪个还是 `<占位符>`、哪个和容器首数矛盾。
- **占位符就是错误，而且不只一种形状**：`<GENRE>` 这类尖括号模板、`TODO/TBD/FIXME`、`XXX`、`??`、「占位」、「待登录确认 / 待定 / 待补充」一律判 2。写「等登录后确认」当备忘，等于这道门禁形同虚设——**没确认的值根本不要写进 config**，去问用户。
- 校验内容：必填键、枚举值（`release.unit` / `schedule`）、`ai_work=true` 但 `ai_tool` 空、单曲塞了 2 首、同名曲目重复、`batch_size` 超范围。
- **平台用词校验**：语种 / 曲风 / 授权 / 每首的情绪与场景会对照 `assets/platform-enums.json`。写了平台不认的别名（「华语」「非独家」）或闭集外的词（「怀旧」「通勤」「深夜」）直接退 2，并告诉你该改成什么。
- **歌词行数交叉核对**：`defaults.expected_lyric_lines` 会和 `tracks[].lyrics` 的 txt 实际行数比对，不一致退 2——这一项专门防「配置写 21 行、音频只唱了 10 行」。txt 的两种合法排版（纯正文 / 表头+空行+正文）都认，报错行会写明它按哪种在数，见 `references/field-spec.md` §5.1。
- 不想用词表校验时可以 `-Enums ''` 关掉，但那就等于自愿放弃这层保护。

写完之后，各脚本的消费关系是固定的：

| 脚本 | 读 config 的哪些字段 | 用途 |
| --- | --- | --- |
| `scripts/check-config.ps1` | 全部 + `assets/platform-enums.json` | 开工门禁（含平台用词与歌词行数）；`-FailOnWarn` 时 WARN 也退 3，供 CI 用 |
| `scripts/build-manifest.ps1 -Config` | `tracks[].title`、`defaults.expected_lyric_lines` | config 承诺的曲子必须存在于磁盘，否则退 2 |
| `scripts/dump-form.ps1` | 不读 config，只读页面 | 产出 checkpoint（`form-dump.json`），字段形状即 `diff-form` 的输入 |
| `scripts/diff-form.ps1 -Config` | `release.name`/`unit`/`release_date`、`defaults.*`、`artist`、`tracks[].title`/`mood`/`scene`、`notes_template` | 与页面 dump 对账（标签集合、笔记、容器字段都在比对范围内） |
| 人工/Agent | `defaults.*`、`release.*`、`notes_template` | 填表取值，**不许自行改写** |

`defaults.expected_lyric_lines` 建议**必填**：不填只是少一道校验，会让「歌词与演唱不一致」这个最狠的驳回点完全裸奔。它的含义是「这首实际唱了多少行」，不是「模板要求几行」。

## §4 采集顺序（十分钟内能跑完）

1. 读用户已有材料（目录、歌词、封面），能推断的先推断，别问已知项。**目录里有现成 cover.jpg 就当 `cover_source=user`**，没有就问一句要生成还是他自己给。
2. 一次性抛出 §1 四问，附上你推断的默认值（"曲风我按 XX 填，不对就说"）。
3. 落成 profile，把关键五项念给用户听一遍。
4. 开工后每次新批次前**复述 profile**，防口径漂移——这是这套流程最大的隐性风险。

## §5 口径变更怎么记

- 用户当次指定的值**覆盖 profile**，但只在当次生效；除非用户说"以后都这样"。
- 说"以后都这样"就写回 profile，并在下一次开工时复述确认。
- 变更要记一行：改了哪个字段、原值、新值、生效批次。曲风这类字段变更往往意味着已提交的作品要么将错就错、要么整批重做，必须让用户明确选。

## §6 反例（真实踩过的）

- 把"申请曲风"统一成听感完全不符的标签，只因为用户当时拍板过——如果没写进 profile，换 Agent 或换批次就会自行"纠正"，导致同一容器内标签不一致。
- 把某个艺人的笔记文案写进手册当模板，换用户后文案带着别人的署名与主题上线。
- 把"非独家永久授权"当默认，用户其实要首发独家，签完才发现拿不到核心资源。

**结论**：文档只写"怎么问、怎么判、有什么风险"，具体值只存在 profile 里。

