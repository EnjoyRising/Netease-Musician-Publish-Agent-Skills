<p align="center">
  <img src="https://img.shields.io/badge/Agent%20Skill-netease--musician--publish-1f6feb?style=for-the-badge" alt="Agent Skill">
  <img src="https://img.shields.io/badge/version-1.15.0-2ea043?style=for-the-badge" alt="version 1.15.0">
  <img src="https://img.shields.io/badge/tests-217%20passed-2ea043?style=for-the-badge" alt="217 tests">
  <img src="https://img.shields.io/badge/PowerShell-7%2B-5391FE?style=for-the-badge" alt="PowerShell 7+">
  <img src="https://img.shields.io/badge/license-GPL--3.0-blue?style=for-the-badge" alt="GPL-3.0">
</p>

<h1 align="center">网易云音乐人 · 作品发布 Agent Skill</h1>

<p align="center">
  把「发一首歌」从口头传授，变成一套<strong>可校验、可交接、可复用</strong>的作业系统。<br>
  <sub>Profile-driven publishing for NetEase Cloud Musician — config as data, scripts as gates, docs as the map.</sub>
</p>

---

<img width="1920" height="720" alt="Netease-Musician-Publish_LOGO_1920x720_透明底" src="https://github.com/user-attachments/assets/368b585a-2573-4c69-a0a3-23f61e54ce8c" />

## 这是什么

一套「文档 + PowerShell 脚本」的 Agent 技能包：让 AI 助手在你的**真实音乐人账号**上，按**你的口径**把音轨发上线——填表、分批上传、QC 复核、签约提交、打包归档。

没有服务端、不联网、不需要把账号密码交给任何服务：

| 设计 | 含义 |
| --- | --- |
| **口径是数据** | 曲风、语种、授权、AI 工具这些因人而异的值只存在 `release.config.json`，仓库里全是 `<占位符>`。换个人用，改配置即可 |
| **门禁是脚本** | `check-config` 拦配置、`build-manifest` 拦素材、`diff-form` 对账、`package-release` 三步校验后才许删源 |
| **平台事实带日期** | 词表、条件渲染、协议解锁判据全部来自实测并标注抓取日期；页面改版时按判据重取，不硬抄坐标 |
| **人机边界写死** | 验证码、签约授权、听校默认归人；宿主没有截图/输入能力就转交接，绝不硬填 |

已在真实音乐人账号上跑过：单曲、EP、批量专辑、分期系列、驳回补发、审核中追加、AI 作品签约。

## 功能总览

### 1. 四种容器 × 三种素材来源 × 两种日程

| 维度 | 取值 | 影响什么 |
| --- | --- | --- |
| 容器 | 单曲 1 首 / EP 2–6 首 / 专辑 7 首以上 / 系列（多容器分期发） | 创建入口、封面、笔记文案、归档粒度 |
| 音轨数 | 1 → 数百 | 批次大小、失败成本、验证码次数 |
| 素材来源 | 已有成品 WAV / 只有歌词草稿 / 什么都没有（从零创作） | 是否进入生成阶段 |
| 日程 | 一次性提交 / 按天、按周分期 | 提交次数、审核窗口 |

四维任意组合都成立，**流程五步恒定**：口径 → 计划 → 生产 → 填表 → 提交与归档。

### 2. 完整能力清单

**口径采集**
- 五项必问（账号认证、曲风语种、AI 标注与工具、授权类型、作品放哪儿），一次问完，不挤牙膏
- 选填项**逐项三选一**：`ai`（Agent 起草、你点头）/ `custom`（你给值）/ `blank`（不填）；文件类与平台选择类禁止 `ai`
- 页面上「上次用过的」预选值不算答案，落值前再确认一句
- 作品目录二选一：你的绝对路径，或技能目录 `releases\`；**选你的目录就必须你给地址**，不让 Agent 替你猜

**宿主与自动化**
- 开工前三项自检：能枚举窗口、能截屏、能输入（含原生文件对话框）
- **桌面由你选**（当前桌面 / 你另开的桌面），没有默认值；绝不在后台新建桌面
- **操作方式由你选**：自动化 / 控件 / 键鼠（推荐自动化：能留 `form-dump` 结构化证据），几种代价说清，不许悄悄升级
- **浏览器由你选**：优先已安装且已登录的那个，缺了才给候选清单，不静默安装
- 能力缺失自动转**交接模式**：产出可照做的清单 + 如实说明没做哪几步

**生产**
- `to-wav`：转码到 `pcm_s16le / 44.1 kHz / 立体声`，同时测综合响度、真峰、削波；支持 `-Apply` 一次归一
- `-PassThrough`：源本来就是合规 WAV 时**逐字节拷贝**，不转码、不碰 ffmpeg、不损音质
- `verify-audio`：批量核对规格与时长（`-MinSeconds`）
- 听校默认不做，也不许拿 ASR 自证；交付里不写「已核验」

**填表**
- 字段字典覆盖基础信息、AI 区块、创作者、标签、歌词、宣传区、收益授权、封面；选填项已取证 7 个名字（真实表单项更多，未取证的只登记不硬写）
- 标签硬上限：曲风 ≤ 2、情绪 ≤ 3、场景 ≤ 3，词表闭集校验
- 条件渲染与联动写进手册：AI 选「是」会收起创作者区块；协议必须滚到底才解锁勾选；标签搜索必须等候选渲染
- 长表单虚拟化后要回滚核验，`form-dump.json` 留检查点

**提交**
- 笔记 → 下一步 → 收益页 → 先切授权卡再滚协议 → 验证码 → 授权
- 签约页四个陷阱逐条对应；入口 URL 实测唯一（多一层 `/st/` 就 404，**不要误判成未入驻**）

**验收与归档**
- `diff-form`：把页面实际值 dump 出来跟配置对账，断线恢复靠对账不靠记忆
- 唯一一份 QC 清单：A 段提交前、B 段交付前、C 段常见误判
- `package-release`：合并成品 → 打 zip → 三步校验（完整解压 / 条目数 / 抽样哈希），通过且你同意才删源
- `prune-workdir`：清过程文件默认**干跑**，`-Apply -Yes` 才删；永不碰 `tracks\` 与封面
- 收尾三问：要不要归档、要不要清过程文件、要不要连 `cache\` 一起清——你没答就不动

**复盘**
- `post-release`：审核中、驳回（含「歌词与演唱不一致」）、补发、申诉的处理路径

## 快速开始

```powershell
# 0. 环境自检：有什么、缺什么、缺了会怎样
pwsh ./scripts/doctor.ps1

# 1. 确认这份副本是完整的（解压中断会留下"看起来装好了"的空壳）
pwsh ./scripts/install-manifest.ps1          # 读到 missing: 0 才算装完

# 2. 口径落盘后立刻验：退 2 就不许填表
pwsh ./scripts/check-config.ps1 -Config '<LIB_ROOT>\.ncm\release.config.json'

# 3. 素材收齐后出清单
pwsh ./scripts/build-manifest.ps1 -Root '<RELEASE>\tracks'

# 4. 逻辑层自测（打桩 ffmpeg，不碰真音频）
pwsh ./tests/run-smoke.ps1
```

只发**一首歌**？直接看 [`QUICKSTART-single.md`](QUICKSTART-single.md)：六问 → 三命令 → 九个字段 → 提交 → 交代。

**安装**：把仓库放进 Agent 的技能目录（如 Claude Code 的 `.claude/skills/netease-musician-publish/`），或直接把根目录交给能读文件的 Agent。没有构建步骤。**装完（含每次升级、每次重新安装）最后一步固定是 `pwsh ./scripts/doctor.ps1`**。
**升级**：先跑 `pwsh ./scripts/update.ps1 -Check` 看线上到底有没有比你新的版本（只读，退 4 才有得升，退 0 而显示 `local ahead` 说明你的比线上新）。确认要升就跑 `-Apply`：按清单逐文件下载、逐文件备份、逐文件落位，失败整批回滚；上游删掉的文件只列出来，要 `-Prune` 才删。不想用它也行，手动升级的路子仍然是**先删旧目录再解压**——覆盖合并会把旧版本残留报成 `unexpected file(s)`。无论哪条路，升级后都要跑 `install-manifest` + `doctor`。

**没装 git 也能装**（实测：Windows 机器上 `git --version` 报 not recognized 是常态）：从 `https://github.com/EnjoyRising/Netease-Musician-Publish-Agent-Skills` 页面点 `Code → Download ZIP`，或直接抓 `https://codeload.github.com/EnjoyRising/Netease-Musician-Publish-Agent-Skills/zip/refs/heads/main`，解压后把**里层**同名目录整个拖进技能目录，改名为 `netease-musician-publish`。装完对一遍完整性：

```powershell
pwsh ./scripts/install-manifest.ps1            # 报 "verified" 且 0 unexpected 才算装好
pwsh ./scripts/doctor.ps1                      # 装完必须跑：退非 0 就是没装好，别往下发歌
```

**装完必须跑 `doctor`**，不是"建议顺手跑一下"：`install-manifest` 只算文件账（有没有缺、有没有旧版残留），`doctor` 才算能力账（pwsh 是否 ≥7、ffmpeg / ffprobe 在不在、`cache\` 能不能写、CDP 前提齐不齐）。两个都过才算安装完成；`doctor` 出 `FAIL` 先修再谈发歌，出 `WARN` 要把"缺了会怎样"如实转述。

两句提醒：① zip 里多一层 `Netease-Musician-Publish-Agent-Skills-main\`，路径别指错到外壳目录；② 解压中断会留下「看起来装好了」的空壳，`install-manifest.ps1` 就是为这个场景写的——它报缺文件就重新解压，不要手补。

## 工作流

```mermaid
flowchart LR
    A[口径<br/>profile] --> B[计划<br/>容器/数量/日程]
    B --> C[生产<br/>生成/转码/校验]
    C --> D[填表<br/>分批入队]
    D --> E[提交<br/>笔记/授权/验证码]
    E --> F[验收归档<br/>对账/QC/zip]
    A -.->|check-config 退 2 不许走| B
    C -.->|build-manifest<br/>verify-audio| D
    D -.->|diff-form 对账| E
    F -.->|三步校验通过才删源| A
```

| 步 | 做什么 | 产物 | 手册 |
| --- | --- | --- | --- |
| 0 口径 | 五项必问 + 选填三态，落成 profile 并跑校验 | `release.config.json`（校验通过） | `references/profile.md` |
| 1 计划 | 定容器、数量、日程、批次、命名；封面先问来源 | 一页计划卡 | `references/release-planning.md` |
| 2 生产 | 取素材 → 生成（先探测能力）→ `to-wav` 体检 | 合格 WAV + 歌词 txt | `references/workflow.md`、`references/create-from-scratch.md` |
| 3 填表 | 分批入队，逐字段按 profile 填 | 填完的上传单 | `references/upload-playbook.md` §2–§5 |
| 4 提交 | 笔记 → 授权 → 协议 → 验证码 | `publishsuccess` | `references/upload-playbook.md` §6 |
| 5 验收 | `diff-form` 对账 → QC → 打包 → 三步校验 → 按需清理 | `<RELEASE>.zip` + 报告 | `references/qa-and-packaging.md` |

## 脚本

十个命令，各管一段；**参数与退出码以每个脚本的 `Get-Help -Full` 为准**，这里只回答「什么时候跑哪个」。

| 脚本 | 什么时候跑 | 关键能力 |
| --- | --- | --- |
| `doctor.ps1` | 每次开工第一步 | 逐项 `OK/WARN/FAIL/INFO` + 汇总；`-Json` 供 Agent 分支 |
| `install-manifest.ps1` | 刚拿到副本、每次打包前 | 对数 `expected/present/missing/extra`；`-Write` 重生成（每条含 `sha256`）；`-Quiet` 只报一行 |
| `update.ps1` | 用户问「有没有新版」、副本久未更新 | `-Check` 只读比对仓库 + 发布页（默认模式）；`-Apply` 逐文件下载/备份/落位、失败整批回滚；**永不降级**，只认 `.skills\<名字>` 形状的副本；退 4 = 有新版 |
| `check-config.ps1` | 口径落盘后、填表前 | 必填键、占位符（含「待确认」类）、枚举、平台词与别名、歌词行数、容器与曲目数一致性、AI 与工具互斥；`-Enums ''` 可跳过词表、`-Json` 供程序读 |
| `build-manifest.ps1` | 素材收齐后 | 支持 `子目录/平铺` 两布局；解析中英双语歌词头；输出 `manifest.csv`（Excel 友好）+ `manifest.json`；`-Config` 交叉核对缺曲目 |
| `to-wav.ps1` | 生成或收到音频后 | 转码 + 响度/真峰/削波体检；`-Apply` 归一；`-DryRun` 只测；`-PassThrough` 原生 WAV 免转码；`-Flat` 试听副本 |
| `verify-audio.ps1` | 转码之后 | 批量验 `pcm_s16le / 44100 / 2ch / 时长`；`-MinSeconds`、`-SampleRate` |
| `diff-form.ps1` | 填完一批、断线恢复 | 把 `form-dump.json` 跟 config（可选 manifest）逐字段对账：容器名/类型/发行日期/描述、8 个标量、署名、每首情绪与场景标签集合、站内笔记；dump 里没有的键直接跳过（= 这一步没这个字段） |
| `dump-form.ps1` | 填完一批、要留检查点（**CDP 通道**） | 页面侧提取器读回真实表单 → `form-dump.json`，附「容器未展开 / 描述为空 / 笔记为空」等 NOTE；不编值 |
| `cdp\profile-bootstrap.ps1` | 首次用某个专用 profile 之前（浏览器关着） | 只写该 profile 的 `Preferences` / `Local State`，关掉「登录以同步 / 同步数据 / 推荐设置」提示；默认干跑，`-Apply` 才写；拒绝指向浏览器默认 profile、拒绝在浏览器运行时写 |
| `cdp\open-page.ps1` | 每次启动浏览器后的**第一条**；也用于复查登录态 | 接管首屏空白页（`-ReuseBlank`）或新开标签（`-NewTab`）并按 target id 锁定 → 跳页 → 截图 → 输出 `login` / `viewport`；`-OsShot` 另抓整屏图、`-Raise` 置前；登录页退 3 |
| `cdp\cdp.ps1` `cdp\click.ps1` `cdp\setfile.ps1` | 走 CDP 通道时的底层动作 | 求值 / 跳转 / 截图；真鼠标事件点击（选择器、文本、坐标三选一）；同一 WebSocket 内 query + `DOM.setFileInputFiles` 塞文件；三者都自动复用被锁定的标签 |
| `package-release.ps1` | 验收通过后 | 合并 pending → 打 zip → 三步校验；`-DeleteSource` 需校验全过；`-CacheDir` 改暂存区 |
| `prune-workdir.ps1` | 你同意清缓存后 | 默认干跑列大小；`-Apply` 必须配 `-Yes`；`-IncludeCache` 连技能 `cache\` 一起报 |

### 退出码约定

| 码 | 含义 | 遇到怎么办 |
| --- | --- | --- |
| `0` | 可用（允许 WARN） | 继续 |
| `1` | 发现问题 / 被阻断（`diff-form` 有差异、`to-wav` 有超差、`doctor` 版本过低） | 先修再走，别带着坏工具发歌 |
| `2` | 输入不可用（文件缺、JSON 坏、占位符残留、参数冲突、路径不对） | 补齐输入后重跑，不要绕过 |
| `3` | 只有 `check-config -FailOnWarn` 会返回：能用但带了警告 | CI / 流水线用这套开关；交互式跑默认仍退 0，不要让已决定的警告挡住发歌 |

测试脚本：`tests/run-smoke.ps1`（逻辑层，打桩 ffmpeg，219 项断言）、`tests/run-real-ffmpeg.ps1`（真机层，装过 ffmpeg 才有意义）、`tests/make-fixture.ps1`（造样例）、`tests/fake-ffmpeg.ps1`（打桩替身）。

## 配置：`release.config.json`

**放在仓库之外**（含账号信息，别提交到 git）。默认位置 `<LIB_ROOT>\.ncm\release.config.json`；`paths.mode: skill` 时为 `<技能目录>\releases\.ncm\release.config.json`。

| 键 | 必填 | 取值 | 说明 |
| --- | :-: | --- | --- |
| `artist` | ✅ | 文本 | 账号署名（与表单预填值可不同，走 `artist_mode` 决定） |
| `account.verified` | ✅ | `true`/`false` | 账号是否已认证——唯一影响「能不能发」的状态 |
| `account.ai_agreement_accepted` | ✅ | `true`/`false` | 仅在标 AI 作品时需要；没签会在签约页被挡 |
| `defaults.language` | ✅ | 平台词 | 实测为「国语」，写「华语」会被拦 |
| `defaults.genre` | ✅ | 平台词 ×≤2 | 「流行 Pop / 民谣 / 电子 Electronic」 |
| `defaults.ai_work` | ✅ | `true`/`false` | 标不标 AI 由你定；`false` 时工具必须留空 |
| `defaults.ai_tool` | 条件 | 文本 | 标 AI 时必填；选项三段：当前工具 → 平台下拉逐项 → 其他 |
| `defaults.song_type` | ✅ | 文本 | 歌曲类型 |
| `defaults.version` | ✅ | 文本 | 版本（如 Original / Remix） |
| `defaults.publish_timing` | ✅ | 文本 | 发布时间口径 |
| `defaults.license` | ✅ | 平台词 | 「独家授权 / 非独家永久授权」 |
| `defaults.expected_lyric_lines` | ✅ | 整数 | 实际演唱行数，跟 txt 行数交叉核对 |
| `defaults.fill_credits` | ⬜ | `true`/`false` | 是否填创作者区块（AI=是 时平台会收起） |
| `defaults.artist_mode` / `artist_custom` | ⬜ | `keep`/`custom` | 署名：不修改 / 自定义（`custom` 必须给名字） |
| `optional.*` | ⬜ | 见下 | 13+ 选填项，每项三选一 |
| `release.unit` | ✅ | `single`/`ep`/`album`/`series` | 容器，与曲目数强一致 |
| `release.name` | ✅ | 文本 | 容器名 |
| `release.cover` | ✅ | 路径 | 封面文件 |
| `release.cover_source` / `cover_tool` | ⬜ | `ai`/`user` | 封面来源由你选；`ai` 记工具名 |
| `release.schedule` | ✅ | `once`/`daily`/`weekly` | 一次性 / 分期 |
| `release.batch_size` | ⬜ | 整数 | 单批条数（低频验证码友好，常用 10） |
| `tracks[].title` | ✅ | 文本 | 曲名，不许重复 |
| `tracks[].wav` / `lyrics` | ✅ | 路径 | 音频与歌词 |
| `tracks[].mood` / `scene` | ⬜ | 平台词 ×≤3 | 每首独立 |
| `paths.mode` | ⬜ | `custom`/`skill` | 作品放你的目录，还是技能目录 `releases\` |
| `paths.root` | 条件 | 绝对路径 | `custom` 时必填 |
| `paths.cache` | ⬜ | `skill`/绝对路径 | 暂存与校验解压放哪；跑完自动清空 |
| `automation.desktop` | ⬜ | `current`/`other` | **由你选，无默认值**；选 `other` 要能截图、能读窗口、你在场 |
| `automation.input` | ⬜ | `cdp`/`controls`/`pointer` | 自动化 / 控件 / 键鼠，**由你选，无默认值**（推荐 `cdp`） |
| `automation.browser` | ⬜ | 文本 | 你选的浏览器 |
| `notes_template` | ⬜ | 文本 | 整批统一的站内笔记文案 |

### 选填项：每项三态

| 字段 | 类型 | 允许 | 说明 |
| --- | --- | --- | --- |
| 主创说 `producer_note` | 文本 | `ai`/`custom`/`blank` | 推荐填，Agent 只起草、你过一眼再填 |
| 别名 `alias` | 文本 | `ai`/`custom`/`blank` | 只影响检索展示 |
| 伴奏上传 `instrumental_upload` | 文件 | `custom`/`blank` | 必须是真实音频，Agent 不代填 |
| 原创证明 `originality_proof` | 文件 | `custom`/`blank` | 被以版权理由拒审后才补 |
| 素材 `material` | 文件 | `custom`/`blank` | 图片或文本，需你提供 |
| 活动 `campaign` | 平台选择 | `custom`/`blank` | 投稿期间作品不可编辑，属于你的决策 |
| 关联 Beat `related_beat` | 平台选择 | `custom`/`blank` | 会引入授权审核，属于你的决策 |

两份可直接改的样例：[`examples/release.config.sample.json`](examples/release.config.sample.json)（标 AI）、[`examples/release.config.non-ai.sample.json`](examples/release.config.non-ai.sample.json)（不标 AI）。表单快照样例见 [`examples/form-dump.sample.json`](examples/form-dump.sample.json)。

## 平台词表（实测，抓取日 2026-12-29）

| 字段 | 项数 | 取值 | 上限 |
| --- | :-: | --- | :-: |
| 语种 | 1 | 国语 | 1 |
| 曲风 | 3 | 流行 Pop / 民谣 / 电子 Electronic | **2** |
| 情绪 | 15 | 狂欢 / 热血励志 / 活力 / 欢快 / 甜蜜 / 自信 / 浪漫 / 放松 / 治愈 / 思念 / 平静 / 孤独 / 悲伤 / 苦情 / 抑郁 | **3** |
| 场景 | 11 | 学习 / 约会 / 夜晚 / 工作 / KTV / 助眠 / 小酒馆 / 运动 / 驾车 / 游戏直播 / 清晨 | **3** |
| 授权 | 2 | 独家授权（3 年）/ 非独家永久授权 | 1 |
| AI 工具 | 下拉可见 6 / 共 10 | 已取证：Suno、其他（选「其他」必填自由文本；首项是「上次用过的」） | 1 |

词表存在 [`assets/platform-enums.json`](assets/platform-enums.json)，含 `max_select`、`optional_fields`、别名表。**平台的词不是你的词**：写「华语」平台要「国语」，写「非独家」平台要「非独家永久授权」，「怀旧 / 通勤 / 深夜」在闭集里根本不存在——`check-config` 会在填表前拦下，别绕过它。

## 目录与产物约定

```text
<LIB_ROOT>\<RELEASE>\                 # 一次发布一个工作目录
├─ cover.jpg                          # 封面（来源由你选）
├─ tracks\<TITLE>\<TITLE>.wav + .txt  # 成品：每首一个子目录（脚本与文档都以这里为列表根）
├─ _raw\                              # 原始素材（生成/收到的 m4a、mp3…）
├─ _batch-01\                         # 分批暂存
├─ manifest.csv / manifest.json       # 曲目清单（build-manifest 产出）
└─ <RELEASE>.zip                      # 归档：唯一 zip，三步校验后交付
```

- `<LIB_ROOT>`：`paths.mode: custom` 时是你的绝对路径；`skill` 时是技能目录下 `releases\`
- **缓存不在作品目录里**：打包暂存与校验解压落在 `<技能目录>\cache\`，跑完自动清空，删掉不影响任何作品
- **登录态也不在作品目录里**：走 CDP 通道时浏览器 profile 落在 `<技能目录>\cdp-profile`，与 `cache\` 同级但**不属于** `cache\`——`cache\` 可以整片清，它不能（删一次就得重新扫码）。`install-manifest` 已排除它，`releases\` 与归档也不收它
- 归档**只用 zip**：不需要装任何压缩工具，任何系统都能打开，校验方式为完整解压 + 条目数 + 抽样哈希

## 文档地图

**手册（`references/`，15 篇）**

| 文档 | 管什么 |
| --- | --- |
| `profile.md` | 口径采集与发布配方（含桌面 / 操作方式 / 浏览器 / 作品目录怎么问） |
| `release-planning.md` | 阶段 1：容器、数量、日程、批次 |
| `workflow.md` | 阶段 2：素材、生成、转码、校验，目录约定 |
| `create-from-scratch.md` | 零素材从零创作 |
| `generation-capability.md` | 生成能力探测、补齐、选型、交接单 |
| `upload-playbook.md` | 阶段 3–4：入口、选文件、填表、提交、检查点 |
| `field-spec.md` | 字段字典：取值空间、怎么问、常见坑 |
| `ui-automation-notes.md` | 桌面自动化工程细节（条件渲染、虚拟化、假选中） |
| `cdp-channel.md` | 第一条推荐通道：启动姿势（独立 profile + 够大的窗口）、`-NewTab` 锁定标签、扫码页截图规矩、profile 与登录态、选择器速查、Agent/用户分工 |
| `host-control.md` | 宿主能力、桌面选择、操作方式、浏览器、交接四步 |
| `legacy-uia-fallback.md` | 旧版回退：用系统 UIAutomation 补刀 |
| `qc-checklist.md` | QC 清单（唯一一份：A 提交前 / B 交付前 / C 常见误判） |
| `qa-and-packaging.md` | 阶段 5：验收、打包、清理 |
| `post-release.md` | 审核、驳回、补发、申诉 |
| `pitfalls.md` | 踩坑 → 解药，按「会卡住流程」排序 |

**样例（`examples/`）**：两份配置、表单快照（`form-dump` 的真实形状）、清单样例、歌词模板（表头排版）、交接单。

**入口文档**：[`SKILL.md`](SKILL.md)（模型与不变量）、[`QUICKSTART-single.md`](QUICKSTART-single.md)（最短路径）、[`AGENTS.md`](AGENTS.md)（Agent 入口与顺序）。

## 测试与实测状态

| 项目 | 状态 | 说明 |
| --- | :-: | --- |
| `check-config` | ✅ | 占位符 / 别名（华语→国语）/ 闭集外词（怀旧）/ 歌词行数不符，全部实测拦下 |
| `build-manifest` | ✅ | 子目录与平铺两种布局、缺 WAV、`-Config` 交叉核对 |
| `to-wav` | ⚠️ 逻辑已测，真机未测 | 假 ffmpeg 验了参数拼装、响度解析与四种判定；`-PassThrough` 路径用真 WAV 验过。真机跑 `tests/run-real-ffmpeg.ps1`（本仓库未标真机通过） |
| `verify-audio` | ✅ | 由另一位使用者在装了 ffprobe 的机器上双向验证 |
| `diff-form` | ✅ | 一致 / 字段不符 / 缺曲目 / 多曲目 / 行数不符 / 标签集合差异 / 容器字段差异 |
| `dump-form` + `cdp\*` | ✅ 单机实测 | 对真实上传页跑通（字段空 + NOTE 降级、不编值）；`click.ps1` 负例抛可读错误；换机后需自备调试端口与登录态 |
| `package-release` | ✅ | 单一 zip，三步校验，删源门禁正反两面，跑完不留残渣 |
| `prune-workdir` | ✅ | 默认干跑；`-Apply` 缺 `-Yes` 退 2；`tracks\` 无 WAV 退 2；只删过程目录 |
| `install-manifest` | ✅ | 完整副本 0 缺；半解压退 2；旧版残留报 `unexpected file(s)` |
| `run-smoke` | ✅ 219/219 | **打桩 ffmpeg**：验的是逻辑不是真机，全绿只说明逻辑对 |
| `run-real-ffmpeg` | ⏭️ 本机未跑 | 真生成正弦 → 编码 → 转码 → ffprobe 验 `pcm_s16le / 44100 / 2ch` |
| GUI 上传段 | 手册，非代码 | 依赖宿主桌面能力；判定与交接见 `references/host-control.md` |
| 专辑曲目排序 | ⚠️ 未取证 | 后台能否拖拽排序未验证，文档不写操作步骤 |
| 人工听校 | 默认不做 | 歌词与演唱逐行一致无法机械核验，交付不写「已核验」 |

## 七条不变量

1. **未提交的上传页只活在页面会话里**：不刷新、不关标签、不切别的上传单；草稿箱容量有限（实测 10），不能当暂存区。
2. **批内一次填完，提交前统一 QC 一次**；不要「填一首回头查一首」——重渲染会重置字段。
3. **自动化回执不算证据**：以页面胶囊、控件值、截图为唯一依据。
4. **动作结果不确定时绝不重放**：先重绑窗口、只读确认页面，再决定。
5. **删源是最后一步**：完整解压 + 条目数 + 抽样哈希三项通过，且你同意，才允许删。
6. **每一步留检查点**：容器 id、`form-dump.json`、成功页截图落盘，恢复靠对账不靠记忆。
7. **听校默认不做**：也不许用 ASR 自证；`verify-audio` 的数值不等于内容正确。

## 环境依赖

| 依赖 | 用在哪 | 缺了会怎样 | 装法 |
| --- | --- | --- | --- |
| **PowerShell 7+** | 跑全部脚本 | 5.1 读 GBK 会毁中文字面量，**唯一硬阻断** | `winget install Microsoft.PowerShell` |
| ffmpeg / ffprobe | **只在源是 mp3/m4a 时才要**：转码体检与规格校验 | 只能手动转码、靠耳朵判断；两个脚本不可用 | `winget install Gyan.FFmpeg` |
| — 压缩工具 | 不需要 | 归档只走 zip，`scripts` 内建打包 | — |
| — git | 只在维护或推仓库时需要 | 使用本技能不需要 | — |

`doctor.ps1` 会把这些逐条打成 `OK/WARN/INFO` 并给出一句「缺了会怎样」，**装任何东西前都会先问你**（用途、体积、装法），不静默安装、不假装跑过。

两套运行时别混：脚本一律 pwsh 7；Windows PowerShell 5.1 只在「控件点击失效、需加载系统 UIAutomation 补刀」时用。

## 边界与合规

- 只处理**本人创作或已授权**作品。**AI 标注由你决定**：标「否」同样走完整流程（工具留空、不碰 AI 协议）；Agent 只提示一次平台要求，不替你决定，也不代填、不代拒。
- **桌面、操作方式、浏览器、封面来源、选填项、作品目录、缓存位置——全部由你选**，配置里不写默认值；你没答，Agent 不开工。
- 验证码、签约授权属账号本人环节，默认交接给人，不代做也不声称已做。
- 听校默认不做，你主动要求才交回给你，且交付不写「已核验」。
- 平台页面会改版：文档里的坐标、索引、滚动次数只是当时的取证，**复用判据，不要硬抄数值**。
- 不用于下载歌曲、播放控制、歌单与评论运营。

## 常见问题

**会不会自动帮我把作品标成 AI？**
不会。标注是作品属性，由你定；两条路的配置样例都给了，校验脚本都放行。

**没装 ffmpeg 能发歌吗？**
能。源能原生导出 44.1 kHz / 16 bit / 立体声 WAV 的，走 `-PassThrough` 逐字节拷贝，不用 ffmpeg；只有拿到 mp3/m4a 才需要它。

**能把一整月的歌一次发完吗？**
可以，但建议按 `release.batch_size` 分批（常用 10）：页面会话脆弱、验证码频率有限，批次过大失败成本高。

**我的账号信息会上传吗？**
不会。配置放在仓库之外，脚本只读本地文件，不发任何网络请求。

**页面改版了怎么办？**
按「判据」而不是「坐标」执行：字段是否存在看控件名、协议是否解锁看 `disabled`、上传是否完成看「替换/删除 + 时长」。彻底换了结构时，`form-dump` + `diff-form` 会第一时间暴露差异。

**支持别的平台吗？**
不支持。这是一份网易云音乐人的实测手册，其他平台的字段与流程不同，不能套用。

## 变更记录

| 版本 | 内容 |
| --- | --- |
| 1.18.0 | **更新不再靠手动重下**：新增 `scripts/update.ps1`。`-Check`（默认，只读）同时读仓库（`SKILL.md` + 清单）与发布页，取两边较高版本，打印差在哪些文件；`-Apply` 按清单**逐文件**从 raw 取，只下载哈希不同的那些（不展开 zip，因此不会整包覆盖），顺序是「全量下到 `cache\update\stage-<utc>\` 并逐个对清单哈希 → 逐个备份到 `backup-<utc>\` → 逐个落位 → 落完再验一遍」，任何一步失败**整批回滚**退 2；所有写入过 `Assert-Inside`（清单里的 `..` 写不出副本）；上游删掉的文件只报 `ONLY-HERE`，`-Prune` 才删且先备份。三条规矩：**永不降级**（本地不低于远端就 `local ahead` 退出，`-Force` 只在「版本相同文件不同」时解锁）；**只认 `.skills\<名字>` 形状的副本**，含 `.git` 直接 REFUSED 退 2；发布页与仓库不一致时取高并点名（实测现在仓库 1.18.0、release 还停在 1.15.0，只认发布页反而会降级）。配套：`install-manifest.json` 每条新增 `sha256`（以前只有 `bytes`，同字节数的改动看不见），`install-manifest.ps1` 校验仍只比路径，所以换行符不同的检出照样算完整；`doctor` 的脚本清单纳入 `update.ps1` |
| 1.17.6 | **聚焦改成显式请求**：`-OsShot` 不再自动抢前台（以前一次检查点截图就会把浏览器从用户正在做的事前面拉过来）。CDP 的求值、派发点击、`DOM.setFileInputFiles` 本来就不需要 OS 焦点，只需要窗口没最小化、屏幕没锁。现在不带 `-Raise` 时只**只读检查**窗口在不在前台，并用 `os_shot_in_front` 如实标注这张窗口图能不能当证据；`-Raise` 仍会抢前台并校验结果（扫码页、交付证据必须带）。冒烟新增 3 项 |
| 1.17.5 | **把三条已议定的边界写进文档**（`cdp-channel.md` §2.6）：不换内核（Chrome for Testing 约 180 MB、Chromium 最低也在 100 MB 量级，"精简版"省不掉这个体积）、不处理账户头像（删了会被 Windows SSO 写回，判据是同步关没关而不是头像挂没挂）、不动设备（只准写 `<技能目录>\cdp-profile`）。目的是遇到"浏览器又冒提示"时不再重开换浏览器的讨论；冒烟新增 3 项盯这三条 |
| 1.17.4 | **三处"看着成功其实没成功"的修补**：① `-OsShot` 从"整屏抓图"改为**抓浏览器窗口矩形**——整屏抓图在其他窗口压在前面时只是把那个窗口拍下来，等于没证据；`-Raise` 改用 `AttachThreadInput` 并把结果用 `GetForegroundWindow` 校验，`raised` 不再谎报 `true`。② `open-page.ps1` 不再固定睡 6 秒：改为**轮询到二维码真的渲染出来**（`qr_rendered` / `waited_ms`），冷 profile 上"登录卡是空的"再也不会被当成扫码页发出去。③ `profile-bootstrap.ps1` 写错了文件——`Preferences` 落在 user-data-dir 根上（Chromium 不读），现在写进 `Default\Preferences`；同时删掉无效的 `distribution.*` 键。另新增 `cdp-channel.md` §2.5：机器上别的程序（Kimi 桌面端）经 `HKCU` 外部扩展指针每次启动塞一个带调试权限的扩展，启动参数加 `--disable-extensions` 即可（实测：等 15 秒也不装）；冒烟新增 6 项 |
| 1.17.3 | **一个运行只有一个标签**：`open-page.ps1` 新增 `-ReuseBlank`，接管浏览器启动时那个 `about:blank` 占位页、导航到目标并锁 id——启动参数继续留空白页（业务地址写进启动参数会让浏览器自己的提示叠在业务页上、丢掉 id 锁定、还可能与 302 竞争），但不再留下"空白页 + 工作页"两个标签；没有空白页可接管时自动退回 `-NewTab` 并给出提示。`-ReuseBlank` 与 `-NewTab` 互斥，同时给直接报错；冒烟新增 4 项 |
| 1.17.2 | **浏览器自带提示的治理**：新增 `scripts/cdp/profile-bootstrap.ps1`（默认干跑，`-Apply` 才写），首次启动前把专用 profile 标成「已见过首次运行」——只改该 profile 的 `Preferences` / `Local State`，**不写注册表、不动机器、不影响用户日常浏览器**；护栏两条：拒绝指向默认 profile、浏览器运行时拒绝写。同时承认一个实测事实：`Page.captureScreenshot` **拍不到浏览器 UI**，「同步浏览数据」这类弹窗会把二维码盖住而页面图依然干净——`open-page.ps1` 因此新增 `-OsShot`（整屏图）与 `-Raise`（置前），扫码前的判据改为**看整屏图**；`cdp.ps1` 超时不再泄漏 WebSocket 取消异常，改为直说「疑似浏览器级弹窗占着窗口，别盲重试」；冒烟新增 6 项 |
| 1.17.1 | **安装完成的判据收紧**：`install-manifest` 只算文件账，`doctor` 才算能力账，所以「装完了」的最后一步固定是 `doctor`（退非 0 = 没装好，不许往下发歌）。SKILL §10 把它写成第一条铁律，README「安装/升级」段与 `QUICKSTART-single.md` 同步改口，冒烟新增 4 项盯这条规则 |
| 1.17.0 | 第二次实发后按踩坑改版：**CDP 会话不再按网址猜窗口**——`Open-CdpSession` 改为「自己开标签（`/json/new`）→ 记下 target id → 之后全部按 id 复用」，id 记在 `cache\cdp\target.json`，网址匹配降级为兜底并输出 `target_source`/`warning`（全新 profile 首次启动的「登录以同步」流程窗在 CDP 里也是 `page`，旧逻辑会连到它，表现为命令超时与半截截图）；**新增 `scripts/cdp/open-page.ps1`**——一条命令开标签+跳页+截图+报落点，输出 `login` / `viewport`，登录页退 3；**扫码页规矩写死**——落到 `/login` 必须把截图发到对话里、并先确认 `viewport` 够宽再请人扫（窗口窄时登录卡被裁，二维码直接看不见，启动参数补 `--window-size=1500,1100`）；**口径收紧**——`paths.mode: custom` 必须由用户给出绝对路径，不给就停在那一问，禁猜禁占位；**操作方式顺序调整**——自动化（CDP）改为第 1 项并标推荐（理由是文件对话框为零 + 可 `form-dump` 对账），控件、键鼠顺延，仍然无默认值 |
| 1.16.0 | 实发一首《晚风啊》后按踩坑改版：**修错**——歌词 txt 的「表头+空行+正文」排版不再被算成 0 行（`check-config` 会写明它按哪种排版在数）；`check-config` 增 `-FailOnWarn`（退 3）与 `WARN-ITEM` 回显；`diff-form` 扩到 v2（容器名/类型/发行日期/描述、署名、情绪与场景标签集合、站内笔记，dump 无键即跳过）；**补能力**——新增 CDP 通道（`cdp\cdp.ps1` / `click.ps1` / `setfile.ps1` / `extract-form.js`）与 `dump-form.ps1`，让检查点由脚本产出而不是手抄，`references/cdp-channel.md` 记下五个反复踩的页面事实；**补口径**——`defaults.ai_tool_mode`（enum/custom 三态）取代「工具名不在列表只 WARN」的糊判、`release.release_date` 记下被静默预填的发行日期；AI 工具词表补到实测 10 项、专辑类型补 DEMO；上传手册改回真实 UI（专辑表单 6 字段、两个 textarea 的 placeholder、「保 存」按钮、收益页可能不存在、作品管理真实路径）；冒烟 219 项 |
| 1.15.0 | 首个对外开源版本：四种容器 × 三种素材来源 × 两种日程的通用发布流程；9 个命令（环境自检 / 完整性核对 / 配置门禁 / 清单 / 转码体检 / 规格校验 / 表单对账 / 打包三步校验 / 安全清理）；14 篇手册 + 6 份样例；`release.config.json` 全字段校验（占位符、平台词与别名、歌词行数、容器一致性、AI 与工具互斥、标签上限、选填三态、作品目录、缓存位置）；桌面 / 操作方式 / 浏览器 / 封面来源全部改为用户选择、无默认值；归档单一 zip + 技能目录 `cache\`；217 项冒烟断言（含文档自洽断言） |

更早的实验性编号（2.x）为内部迭代记录，未随开源版发布。

## 许可

**GPL-3.0**，全文见 [`LICENSE`](LICENSE)。Copyright (C) 2026 野比大熊。

可商用、可修改、可再分发；分发时须附许可证与源码、标注改动，**衍生版本同样以 GPL-3.0 开源**，不得加额外限制。不提供担保。

---

<p align="center">
  <sub>如果你也在用 AI 做音乐、又不想每次发歌都从零解释一遍——这份手册就是为此写的。</sub>
</p>
