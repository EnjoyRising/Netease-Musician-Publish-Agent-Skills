<p align="center">
  <img src="https://img.shields.io/badge/Agent%20Skill-netease--musician--publish-1f6feb?style=for-the-badge" alt="Agent Skill">
  <img src="https://img.shields.io/badge/version-1.21.0-2ea043?style=for-the-badge" alt="version 1.21.0">
  <img src="https://img.shields.io/badge/smoke-470%20passed-2ea043?style=for-the-badge" alt="470 checks">
  <img src="https://img.shields.io/badge/PowerShell-7%2B-5391FE?style=for-the-badge" alt="PowerShell 7+">
  <img src="https://img.shields.io/badge/license-GPL--3.0-blue?style=for-the-badge" alt="GPL-3.0">
</p>

<h1 align="center">网易云音乐人 · 作品发布 Agent Skill</h1>

<p align="center">
  一句话交给 AI，它自己在你的账号里把歌发上线。<br>
  <sub>不用再复述「封面上传在左边、曲风最多选两个、验证码我自己填」——这些它已经知道了。</sub>
</p>

<p align="center">
  <img src="assets/logo.png" width="100%" alt="Netease Musician Publish">
</p>

**目录**

[它是什么](#它是什么) · [核心能力](#核心能力) · [一次发布](#一次发布五步) · [批量与无人值守](#批量--自动化--无人值守) · [从零做歌](#从零做歌词曲封面) · [上手](#60-秒上手) · [升级](#升级)

[口径与闭集](#你的口径与平台闭集) · [八条不变量](#八条不变量) · [目录与产物](#目录与产物) · [命令速查](#命令速查) · [环境依赖](#环境依赖)

[边界与常见问题](#边界与常见问题) · [实测与未验证](#实测状态) · [根目录结构](#根目录里都是什么) · [文档地图](#文档地图) · [维护约定](#维护约定)

## 它是什么

AI 会填表，也会**自作聪明**：把「华语」填进只认「国语」的下拉框、把「怀旧」写进根本不存在的曲风、顺手替你把作品标成 AI、把没提交的表单当已发布汇报。

这个技能包只干一件事：**把「发歌」从口头传授，变成可校验、可交接、可复用的作业系统。** 口径写进配置，平台规矩写进脚本，模型的发挥空间压到只剩「按单执行」。

在真实账号上跑过：单曲、EP、批量专辑、分期系列、驳回补发、审核中追加、AI 作品签约。实测覆盖见 [实测状态](#实测状态)。

## 核心能力

- 🎵 **发一整张，不是发一首**：单曲 / EP / 专辑 / 系列任意组合；容器、数量、日程、批次、命名先出一页计划卡，再按批入队。
- 🎼 **空手也能开工**：没有词、曲、封面，可由 Agent 自己的技能生成，再接入同一条流水线，不是另开野路。
- 🤖 **批量 · 自动化 · 无人值守**：一次多首入队、整批填完再统一 QC；回读、对账、截图、打包全自动，只在要你动手时停下。
- 🎛 **口径是你的，不是模型的**：七问口径 + 上传前九项，全部在上传前问完；平台预填过的字段也照样问，静默沿用算错。
- 🛡 **四道门禁，不许带病往下走**：配置 → 素材 → 表单 → 归档。三道有脚本和退出码；表单那道在 CDP 通道用 `dump-form` + `diff-form` 逐字段对账，别的通道按清单人工核——**不假装它也有一道自动闸**。
- 📚 **平台真实词表，带抓取日**：曲风 28 项、情绪 15 项、场景 11 项全部实测落盘。写「怀旧」会被拦；非 AI 作品要写「非独家歌曲授权」，「非独家永久授权」是 AI 页那张卡。
- 🖐 **该你动手的地方绝不代劳**：验证码、签约授权、听校默认归人；宿主没有截图或输入能力就转交接，不硬填、不声称做过。
- 🔔 **跑完了会叫你**：带结论的消息 + 任务栏闪烁 + 提示音（随包 `assets/sounds/notify.wav`，换机也有声）；**跑的时候不抢焦点**，只有要你扫码、输码、点签约时才把窗口抬到前面。

两件「没人注意但会救命」的能力：**断线可恢复**（`form-dump` 读回真实表单、`diff-form` 逐字段对账，恢复靠对账不靠记忆）、**升级不降级**（一条命令比对仓库与发布页，本地比线上新就原地不动）。

## 一次发布：五步

```mermaid
flowchart LR
    A["① 口径<br/>七问 + 九项"] --> B["② 计划<br/>容器·数量·日程"]
    B --> C["③ 生产<br/>生成 / 转码 / 体检"]
    C --> D["④ 填表<br/>分批入队"]
    D --> E["⑤ 提交<br/>笔记 · 授权 · 验证码"]
    E --> F["⑥ 验收归档<br/>对账 · QC · zip"]
```

- **① 口径**：七问 + 上传前九项，落盘并用 `check-config` 验一遍，退 2 就停。
- **② 计划**：定容器、数量、日程、批次、命名；封面先问来源。
- **③ 生产**：取素材 → 生成（先探能力）→ `to-wav` 体检 → 合格 WAV + 歌词 txt。
- **④ 填表**：分批入队，逐字段按 profile 填；填完 `dump-form` 留检查点。
- **⑤ 提交**：站内笔记 → 收益页 → 先切授权卡 → 再滚协议 → 验证码 → `publishsuccess`。
- **⑥ 验收**：`diff-form` 对账 → QC 清单 → 打包 → 三步校验 → 按需清理。

一句「发午夜频率」之后的真实时序：

```text
你  → 发一首「午夜频率」，封面我自己给
AI  → 七问 + 九项（缺硬权益不开工）→ 计划卡 → 素材体检 → 分批入队
AI  → 逐字段填表 → dump-form 回读 → diff-form 对账
AI  → 到签约页停下：验证码发到 150****0214，请你填
你  → 482913
AI  → publishsuccess 截图 → 归档 zip → 三步校验 → 提示音 + 一句话交代
```

## 批量 · 自动化 · 无人值守

- **批量化**：按 `batch_size` 一次多选入队，**整批填完再统一 QC 一次**（不逐首回头查，重渲染会冲掉已填字段）。被驳回的曲目、审核中想加的歌，都往**同一容器**追加。天花板：默认 10 首/批，单曲与 EP 1–6 首，单文件 >30 MB 降 5 首/批；草稿箱实测上限 10，不能当暂存区。
- **自动化**：填表、回读、对账、检查点截图、打包、三步校验全程不需要你按确认。机器自用的截图**不带 `-Raise`**，不抢你的焦点。天花板：单次调用 ≤300s，每首按 20–25s 估，一轮不超过 6 首；窗口不能最小化、屏幕不能锁。
- **无人值守**：你去开会、做饭都行，它只在 `need_user` 时停——提示音 + 任务栏闪烁 + 窗口置前叫你，跑完把浏览器收回最小化。天花板：**短信验证码、签约授权、听校确认**永远归人，撞上就停，不代做、不猜、不谎报「已发布」。

三条前提：**验证码有时效**（回来晚了点一次重发，它不会替你死等）；**无人值守 ≠ 关机干活**（机器不能休眠、不能锁屏、窗口不能最小化）；**`schedule` 是平台发行节奏**（`once` / `daily` / `weekly`），不是本机定时器。

## 从零做歌：词、曲、封面

手上只有一句「想做一张深夜听的 EP」，也能从这一句走到 `publishsuccess`——词、曲、封面这三样 Agent 可以自己产。

```mermaid
flowchart LR
    A["立项<br/>创作五问"] --> B{"有没有<br/>生成能力"}
    B -->|"有"| D["样片验证<br/>真词探顶"]
    B -->|"没有"| C["按能力检索<br/>技能 / 插件市场"]
    C --> D
    D -->|"全过"| E["批量产出<br/>_raw 落盘"]
    D -->|"不过"| F["交接：如实说明<br/>不硬凑"]
    E --> G["to-wav 体检"]
    G --> H["封面：先问来源"]
    H --> I["进入发布五步"]
```

- **立项五问**（**创作专用**，和 `SKILL.md` §1 那组「口径七问」不是同一组：那组管发歌资质与落盘，这组决定写什么）：发哪个账号、标不标 AI、什么形态、曲风与情绪、歌词谁写。答不上就给三个候选让你挑，不替你拍板。
- **探测能力**：先看会话里已装的工具；没有就按**能力**检索（搜「音乐生成」「文生音乐」，不搜品牌），命中后读参数不看名字。
- **六条硬指标**：能指定歌词原文、行数上限 ≥ 目标行数、能控时长、能控曲风 BPM 配器、能导出可下载文件、有商用说明。**朗读配音、音效库、母带降噪、伴奏分离一律不算生成。**
- **样片验证**：用真实定稿歌词先做一首、顺手探词长上限。实测某工具约 10 行：21 行被拒两次、16 行被拒、10 行成功——别把 21 行定稿直接丢进去。
- **音频体检**：能原生导出 WAV 就 `-PassThrough` 拷字节；只有 mp3/m4a 才转码到 `pcm_s16le / 44100 / 2ch`，转完 `verify-audio` 核规格、`to-wav` 看响度与削波。
- **封面**：先问「你自己有，还是要我生成」——两条路都合法，不替你做主；判据 1:1、**平台硬门槛 >640×640**、1500px 以上才谈清晰度；生成完人眼过一遍错字、畸形手脸、未授权 logo 与名人肖像。

两句实话：**mp3→wav 不是无损提升**（能拿 WAV 就拿，别当卖点）；**生成模型写中文标题必错**（封面歌名宁可做纯图形版、你自己加字）。

## 60 秒上手

```powershell
pwsh ./scripts/doctor.ps1             # 能力账：有什么、缺什么、缺了会怎样
pwsh ./scripts/install-manifest.ps1   # 文件账：副本完整吗（解压中断会留下"看起来装好了"的空壳）
pwsh ./tests/run-smoke.ps1            # 逻辑自测，470 项
```

**装完必须跑 `doctor`**：文件齐 ≠ 装好了；`doctor` 退非 0 就先修，别往下发歌。

装法没有构建步骤：把仓库放进 Agent 的技能目录（如 `.skills/netease-musician-publish/`），或把根目录直接交给能读文件的 Agent。没装 git 也能装——页面 `Code → Download ZIP`，解压后把**里层**目录拖进技能目录并改名。只发一首歌看 [`QUICKSTART-single.md`](QUICKSTART-single.md)。

## 升级

```powershell
pwsh ./scripts/update.ps1 -Check                   # 只读比对：仓库 + 发布页，取较高版本
pwsh ./scripts/update.ps1 -Check -MaxAgeHours 24   # 24h 内查过就用缓存结论，不发请求
pwsh ./scripts/update.ps1 -Apply                   # 逐文件下载 → 备份 → 落位，失败整批回滚
```

三条规矩，都是踩坑换来的：**永不降级**（本地比线上新就 `local ahead`，一个字节都不写）；**只碰 `.skills\<名字>` 形状的副本**（含 `.git` 的目录直接 REFUSED，`cdp-profile\` 与 `cache\` 不在同步范围）；**仓库和发布页都看**（zip 是整包快照，能反映删除与改名）。

读发布页失败时三种情况分开说，别混成一句「没有」：

```text
RELEASE  v1.21.0 Netease-Musician-Publish.v1.21.0.zip (280 KB)   # 读到了
RELEASE  [no release page: this repo has published none]          # 真没发过，不用管
RELEASE  [unreadable: HTTP 504 Gateway Timeout]                   # 没读到，过会儿再查
```

结论记在 `cache\update\state.json`，配合 `-MarkPrompted` / `-MarkSkipped` 让「同一版本只提一次」成立：每次开跑前静默查一次，真有新版才在动手前顺口问一句，你不答就照旧。断网不记账。

## 你的口径与平台闭集

**配置放在仓库之外**（含账号信息，别提交），默认 `<LIB_ROOT>\.ncm\release.config.json`。

- **`artist` / `artist_id`**：署名与歌手 id。**不是账号昵称、也不是用户 ID**——后台会把三个串摆在同一页，取错署名就错。
- **`account.verified` / `ai_agreement_accepted`**：是否已认证（唯一决定能不能发）、是否已签 AI 协议。
- **`defaults.language` / `genre`**：平台词，写「华语」会被拦，要写「国语」；曲风 ≤2。
- **`defaults.ai_work` / `ai_tool`**：标不标 AI 由你定；标了才填工具。
- **`defaults.license` / `expected_lyric_lines`**：授权类型；实际演唱行数，与 txt 交叉核对。
- **`release.*` / `tracks[]`**：容器、名称、封面、日程；每首的曲名、音频、歌词，`mood` / `scene` 可选（各 ≤3）。
- **`paths.mode` / `root`**：放你的目录（`custom` 必须给绝对路径）还是技能目录 `releases\`。
- **`automation.desktop` / `input` / `browser`**：桌面、操作方式、浏览器——**由你选，无默认值**。
- **`optional.*`**：13+ 个选填项，每项三态 `ai` / `custom` / `blank`；文件类与平台选择类禁止 `ai`。

两份可直接改的样例：[标 AI](examples/release.config.sample.json)、[不标 AI](examples/release.config.non-ai.sample.json)。

### 平台闭集

实测抓取日 2026-12-29，2026-12-30 逐项复核 11 组；存在 [`assets/platform-enums.json`](assets/platform-enums.json)，改版后按判据重取，别硬抄。

- **语种**（多选，11 项）：纯音乐 / 国语 / 英语 / 日语 / 韩语 / 法语 / 粤语 / 闽南语 / 维吾尔语 / 藏语 / 其他。
- **曲风**（上限 2，28 项）：如 流行 Pop / 民谣 / 电子 Electronic。
- **情绪**（上限 3，15 项）：狂欢 / 热血励志 / 活力 / 欢快 / 甜蜜 / 自信 / 浪漫 / 放松 / 治愈 / 思念 / 平静 / 孤独 / 悲伤 / 苦情 / 抑郁。
- **场景**（上限 3，11 项）：学习 / 约会 / 夜晚 / 工作 / KTV / 助眠 / 小酒馆 / 运动 / 驾车 / 游戏直播 / 清晨。
- **授权（非 AI）**：独家授权3年 / 非独家歌曲授权 / 独家音乐人，默认第一张。
- **授权（AI）**：独家3年+非独家永久授权 / 非独家永久授权，默认第一张，须签《AI歌曲签约协议》。
- **歌曲类型**：原创 / 翻唱 / remix；**歌曲版本**：录音室 / 混音 / 伴奏 / 现场 / Demo。
- **专辑类型**：专辑 / EP / Single / 精选集 / 合集 / DEMO；**专辑版本**：录音室版 / 现场版 / 伴奏版 / Remix / DEMO。
- **AI 工具**（10 项）：Suno AI / Udio AI / 天音 / 海绵音乐 / 启明星AIGC平台 / 天工AI音乐 / bgm猫 / Mureka / 网易天音AI写歌 / 其他。

`check-config` 会在填表前把这些拦下，别绕过它。

## 八条不变量

1. **未提交的上传页只活在页面会话里**：不刷新、不关标签、不切别的上传单；草稿箱上限实测 10，不能当暂存区。
2. **批内一次填完，提交前统一 QC 一次**：不要「填一首回头查一首」，重渲染会重置字段。
3. **自动化回执不算证据**：以页面胶囊、控件值、截图为唯一依据。
4. **动作结果不确定时绝不重放**：先重绑窗口、只读确认，再决定。
5. **删源是最后一步**：三步校验通过且你同意，才允许删。
6. **每一步留检查点**：容器 id、`form-dump.json`、成功页截图落盘，恢复靠对账不靠记忆。
7. **选择框类字段先问再做**：平台有预填值也要给选择框，上传前九项都在开填前问完，静默沿用也算错。
8. **听校默认不做**：也不许用 ASR 自证；`verify-audio` 的数值不等于内容正确。

## 目录与产物

```text
<LIB_ROOT>\<RELEASE>\                 # 一次发布一个工作目录
├─ cover.jpg                          # 封面（来源由你选）
├─ tracks\<TITLE>\<TITLE>.wav + .txt  # 成品：每首一个子目录，脚本都以这里为根
├─ _raw\  _batch-01\                  # 原始素材、分批暂存
├─ manifest.csv / manifest.json       # 曲目清单
└─ <RELEASE>.zip                      # 归档：唯一格式，三步校验后交付
```

- **缓存不在作品目录里**：打包暂存与校验解压落在 `<技能目录>\cache\`，删掉不影响作品。
- **登录态更不在作品目录里**：CDP 的浏览器 profile 在 `<技能目录>\cdp-profile`，与 `cache\` 同级但**不属于** `cache\`（删一次就要重新扫码）。
- **归档只用 zip**：不需要外部压缩工具，校验方式是完整解压 + 条目数 + 抽样哈希。

## 命令速查

参数与退出码以每个脚本的 `Get-Help -Full` 为准，这里只回答「什么时候跑哪个」。

- **`doctor`**：开工第一步、装完之后。逐项 `OK/WARN/FAIL` + 一句「缺了会怎样」，支持 `-Json`。
- **`install-manifest`**：拿到副本、打包前。对数 `expected/present/missing/extra`；核对用默认模式，**`-Write` 只用来重建清单**（它把磁盘现状写成基准，不能当检查）。
- **`update`**：问「有没有新版」，或每次开跑前静默查一次；`-Apply` 逐文件写入、失败回滚，永不降级。
- **`check-config`**：口径落盘后、填表前。必填键、占位符、枚举、歌词行数、容器一致性、AI 与工具互斥、缺答分级。
- **`build-manifest` / `to-wav` / `verify-audio`**：素材收齐 → 转码与响度体检 → 批量核 `pcm_s16le / 44100 / 2ch`。
- **`dump-form` / `diff-form`**：填完一批、断线恢复。读回真实表单 → `form-dump.json`，再与配置逐字段对账。
- **`cdp\` 动作**：`launch` 起浏览器、`open-page` 开页（**给 `-Url` 才跳页，不给就不动页面**）、`click` 真点击、`type` 打字回读、`pick-select` 标签选值、`setfile` 塞文件、`profile-bootstrap` 关提示；**上传单上留证据用 `cdp -Shot`**，它从不导航。
- **`package-release` / `prune-workdir`**：验收通过后打包并三步校验；清理默认干跑，`-Apply -Yes` 才删，不碰 `tracks\` 与封面。
- **`tokens.json` / `platform-enums.json`**：中文词表与平台取值，脚本不许写中文字面量。

## 环境依赖

- **PowerShell 7+**：全部脚本；5.1 读 GBK 会毁中文字面量，这是**唯一硬阻断**。
- **ffmpeg / ffprobe**：仅当源是 mp3/m4a 才需要；原生合规 WAV 走 `-PassThrough`，两者都用不上。
- **压缩工具**：不需要，归档内建 zip。
- **git**：只在维护或推仓库时需要，使用本技能不需要。

`doctor` 逐条打成 `OK/WARN/INFO`；装任何东西前都会先问用途、体积、装法，不静默安装、不假装跑过。

## 边界与常见问题

- 只处理**本人创作或已授权**作品。**AI 标注由你决定**：标「否」同样走完整流程，Agent 不代填、不代拒。
- 桌面、操作方式、浏览器、封面来源、选填项、作品目录、缓存位置**全部由你选**，配置里不写默认值；你没答就不开工。
- 验证码、签约授权属账号本人环节，默认交接给人，不代做也不声称已做。
- 平台会改版：文档里的坐标与索引只是当时的取证，**复用判据，不硬抄数值**。不用于下载歌曲、播放控制、歌单与评论运营。

常见问题：

- **会不会自动把作品标成 AI？** 不会，标注由你定，两条路的样例都给了。
- **后台显示的歌手名是用户 ID？** 那是平台缺陷，艺人名从 `window.G_ARTIST_INFO` 取，[`extract-artist.js`](scripts/cdp/extract-artist.js) 一条命令给 `artistId` + `artistName`。
- **没装 ffmpeg 能发歌吗？** 能，原生 44.1 kHz / 16 bit / 立体声 WAV 走 `-PassThrough` 逐字节拷贝。
- **能一个月的歌一次发完吗？** 可以，但按 `batch_size` 分批更稳：会话脆弱、验证码有限，批次大失败成本高。
- **页面改版了怎么办？** 按判据执行；结构真变了，`dump-form` + `diff-form` 会第一时间暴露差异。

## 实测状态

- **`check-config`** ✅ 占位符、别名（华语→国语）、闭集外词、歌词行数不符、歌手名写成 ID、缺答分级，全部实测拦下。
- **`build-manifest` / `verify-audio` / `diff-form`** ✅ 两种布局、缺 WAV、规格与时长、字段级对账。
- **`to-wav`** ⚠️ 逻辑已测（打桩 ffmpeg）；真机跑 `tests/run-real-ffmpeg.ps1`。
- **`dump-form` + `cdp\*`** ✅ 对真实上传页跑通；换机需自备调试端口与登录态。
- **`package-release` / `prune-workdir`** ✅ 三步校验与删源门禁正反两面；清理默认干跑。
- **`update`** ✅ 冷启动重试、4xx 不重试、发布页三态、缓存复用，均有真机取证。
- **`run-smoke`** ✅ 470/470；**打桩 ffmpeg**，验的是逻辑，不是真机。

## 未验证清单

只记录「没验过」的事，验完就删，不留在上面充数。

- **曲目区歌词打字（Quill 编辑器）**：`type` 已在 `input` / `textarea` / contenteditable 上实测（中文、追加、10 行歌词全对），但**没在平台的 Quill 上验过**——当天没有音频，进不到曲目区。补验：下次进曲目区先用 `type` 打一段、回读行数；不行退回 `cdp-channel.md` §3 第 4 条的 `dangerouslyPasteHTML`。
- **语种多选的上限**：实测 8 个共存过，平台没给明确上限，配置里不做硬限制。
- **专辑内曲目拖拽排序**：后台拖拽未取证；需要排序时人工调整，脚本不声称能排。
- **`to-wav` 真机 ffmpeg**：逻辑有打桩测试，真机只在需要转码时验。
- **人工听校**：无法机械核验，默认不做，交付不写「已核验」。

## 根目录里都是什么

```mermaid
mindmap
  root(("netease-musician-publish"))
    入口
      SKILL.md 模型与不变量
      QUICKSTART 单曲最短路径
      AGENTS.md 执行顺序
    references 16 篇
      口径 profile 身份 artist-identity
      流程 workflow 计划 release-planning
      填表 upload-playbook 字段 field-spec
      通道 cdp-channel host-control
      验收 qc-checklist qa-and-packaging
    scripts 11 个门禁
      doctor 环境 check-config 口径
      to-wav 转码 verify-audio 规格
      dump-form 读回 diff-form 对账
      package-release 归档 prune-workdir 清理
    scripts/cdp 12 个动作
      launch 启动 open-page 开页
      click type pick-select setfile
    assets
      platform-enums 平台闭集
      install-manifest 文件账
      tokens 中文词表
      sounds 提示音 logo
    tests 470 项
      run-smoke 冒烟
      fake-ffmpeg 打桩 run-real-ffmpeg 真机
    examples
      两份可改配置
      表单快照 歌词模板
```

- **`SKILL.md`**：技能入口——四维模型、七问口径、八条不变量。**Agent 第一份**，人也可以只读它。
- **`references/`**：16 篇手册，按「口径 → 计划 → 生产 → 填表 → 提交 → 验收」排。
- **`scripts/`**：11 个 PowerShell 门禁 + `cdp/` 里的一组浏览器动作，人和 Agent 都跑。
- **`assets/`**：平台闭集、文件清单、中文词表、提示音、LOGO——脚本读，不手改。
- **`tests/`**：470 项冒烟、样例生成器、打桩与真机 ffmpeg。改完代码就跑。
- **`examples/`**：两份可改配置、表单快照、清单样例、歌词模板、生成简报。

两个目录只在你机器上生成、**永远不进仓库**：`cache/`（打包暂存、下载中转，随时可删）与 `cdp-profile/`（浏览器登录态，删了要重新扫码）。

## 文档地图

- **入口**：[`SKILL.md`](SKILL.md)（模型与不变量）、[`QUICKSTART-single.md`](QUICKSTART-single.md)（最短路径）、[`AGENTS.md`](AGENTS.md)（Agent 顺序）。
- **口径与身份**：`profile.md`、`artist-identity.md`、`release-planning.md`。
- **生产**：`workflow.md`、`create-from-scratch.md`、`generation-capability.md`。
- **填表与提交**：`upload-playbook.md`、`field-spec.md`、`cdp-channel.md`、`host-control.md`、`ui-automation-notes.md`、`legacy-uia-fallback.md`。
- **验收与复盘**：`qc-checklist.md`、`qa-and-packaging.md`、`post-release.md`、`pitfalls.md`。

版本变化见 [Releases](https://github.com/EnjoyRising/Netease-Musician-Publish-Agent-Skills/releases)。

## 维护约定

1. **一节一句导语 + 一组列表**，列表项统一写成「**名词**：说明」，不写三列表格。
2. **表只在需要对齐短数据时用**，单元格只放一行短语；长说明一律写列表（手机端宽表格会把整页撑出去）。
3. **事实带日期**：平台取证写抓取日，没验过的写进[未验证清单](#未验证清单)，不混进结论。
4. **数字跟着改**：版本号、冒烟项数、文件数、手册篇数，改一处就同步徽章与正文。

## 许可

**GPL-3.0**，全文见 [`LICENSE`](LICENSE)。Copyright (C) 2026 野比大熊。

可商用、可修改、可再分发；分发时须附许可证与源码、标注改动，**衍生版本同样以 GPL-3.0 开源**。不提供担保。

---

<p align="center">
  <sub>如果你也在用 AI 做音乐、又不想每次发歌都从零解释一遍——这份手册就是为此写的。</sub>
</p>
