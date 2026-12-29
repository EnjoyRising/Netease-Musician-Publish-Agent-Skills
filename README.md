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

<img width="1280" height="640" alt="netease-cloud-music-icon-1280x640-transparent" src="https://github.com/user-attachments/assets/3cf9963e-9417-4e22-9c03-6762faf757ae" />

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
- 作品目录二选一：你的绝对路径，或技能目录 `releases\`

**宿主与自动化**
- 开工前三项自检：能枚举窗口、能截屏、能输入（含原生文件对话框）
- **桌面由你选**（当前桌面 / 你另开的桌面），没有默认值；绝不在后台新建桌面
- **操作方式由你选**：控件 / 键鼠 / 自动化，三种代价说清，不许悄悄升级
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

**安装**：把仓库放进 Agent 的技能目录（如 Claude Code 的 `.claude/skills/netease-musician-publish/`），或直接把根目录交给能读文件的 Agent。没有构建步骤。
**升级**：先删旧目录再解压——覆盖合并会把旧版本残留报成 `unexpected file(s)`。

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

九个命令，各管一段；**参数与退出码以每个脚本的 `Get-Help -Full` 为准**，这里只回答「什么时候跑哪个」。

| 脚本 | 什么时候跑 | 关键能力 |
| --- | --- | --- |
| `doctor.ps1` | 每次开工第一步 | 逐项 `OK/WARN/FAIL/INFO` + 汇总；`-Json` 供 Agent 分支 |
| `install-manifest.ps1` | 刚拿到副本、每次打包前 | 对数 `expected/present/missing/extra`；`-Write` 重生成；`-Quiet` 只报一行 |
| `check-config.ps1` | 口径落盘后、填表前 | 必填键、占位符（含「待确认」类）、枚举、平台词与别名、歌词行数、容器与曲目数一致性、AI 与工具互斥；`-Enums ''` 可跳过词表、`-Json` 供程序读 |
| `build-manifest.ps1` | 素材收齐后 | 支持 `子目录/平铺` 两布局；解析中英双语歌词头；输出 `manifest.csv`（Excel 友好）+ `manifest.json`；`-Config` 交叉核对缺曲目 |
| `to-wav.ps1` | 生成或收到音频后 | 转码 + 响度/真峰/削波体检；`-Apply` 归一；`-DryRun` 只测；`-PassThrough` 原生 WAV 免转码；`-Flat` 试听副本 |
| `verify-audio.ps1` | 转码之后 | 批量验 `pcm_s16le / 44100 / 2ch / 时长`；`-MinSeconds`、`-SampleRate` |
| `diff-form.ps1` | 填完一批、断线恢复 | 把 `form-dump.json` 跟 config（可选 manifest）逐字段对账 |
| `package-release.ps1` | 验收通过后 | 合并 pending → 打 zip → 三步校验；`-DeleteSource` 需校验全过；`-CacheDir` 改暂存区 |
| `prune-workdir.ps1` | 你同意清缓存后 | 默认干跑列大小；`-Apply` 必须配 `-Yes`；`-IncludeCache` 连技能 `cache\` 一起报 |

### 退出码约定

| 码 | 含义 | 遇到怎么办 |
| --- | --- | --- |
| `0` | 可用（允许 WARN） | 继续 |
| `1` | 发现问题 / 被阻断（`diff-form` 有差异、`to-wav` 有超差、`doctor` 版本过低） | 先修再走，别带着坏工具发歌 |
| `2` | 输入不可用（文件缺、JSON 坏、占位符残留、参数冲突、路径不对） | 补齐输入后重跑，不要绕过 |

测试脚本：`tests/run-smoke.ps1`（逻辑层，打桩 ffmpeg，217 项断言）、`tests/run-real-ffmpeg.ps1`（真机层，装过 ffmpeg 才有意义）、`tests/make-fixture.ps1`（造样例）、`tests/fake-ffmpeg.ps1`（打桩替身）。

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
| `automation.input` | ⬜ | `controls`/`pointer`/`cdp` | 控件 / 键鼠 / 自动化，**由你选，无默认值** |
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
- 归档**只用 zip**：不需要装任何压缩工具，任何系统都能打开，校验方式为完整解压 + 条目数 + 抽样哈希

## 文档地图

**手册（`references/`，14 篇）**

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
| `host-control.md` | 宿主能力、桌面选择、操作方式、浏览器、交接四步 |
| `legacy-uia-fallback.md` | 旧版回退：用系统 UIAutomation 补刀 |
| `qc-checklist.md` | QC 清单（唯一一份：A 提交前 / B 交付前 / C 常见误判） |
| `qa-and-packaging.md` | 阶段 5：验收、打包、清理 |
| `post-release.md` | 审核、驳回、补发、申诉 |
| `pitfalls.md` | 踩坑 → 解药，按「会卡住流程」排序 |

**样例（`examples/`）**：两份配置、表单快照、清单样例、歌词模板、交接单。

**入口文档**：[`SKILL.md`](SKILL.md)（模型与不变量）、[`QUICKSTART-single.md`](QUICKSTART-single.md)（最短路径）、[`AGENTS.md`](AGENTS.md)（Agent 入口与顺序）。

## 测试与实测状态

| 项目 | 状态 | 说明 |
| --- | :-: | --- |
| `check-config` | ✅ | 占位符 / 别名（华语→国语）/ 闭集外词（怀旧）/ 歌词行数不符，全部实测拦下 |
| `build-manifest` | ✅ | 子目录与平铺两种布局、缺 WAV、`-Config` 交叉核对 |
| `to-wav` | ⚠️ 逻辑已测，真机未测 | 假 ffmpeg 验了参数拼装、响度解析与四种判定；`-PassThrough` 路径用真 WAV 验过。真机跑 `tests/run-real-ffmpeg.ps1`（本仓库未标真机通过） |
| `verify-audio` | ✅ | 由另一位使用者在装了 ffprobe 的机器上双向验证 |
| `diff-form` | ✅ | 一致 / 字段不符 / 缺曲目 / 多曲目 / 行数不符 |
| `package-release` | ✅ | 单一 zip，三步校验，删源门禁正反两面，跑完不留残渣 |
| `prune-workdir` | ✅ | 默认干跑；`-Apply` 缺 `-Yes` 退 2；`tracks\` 无 WAV 退 2；只删过程目录 |
| `install-manifest` | ✅ | 完整副本 0 缺；半解压退 2；旧版残留报 `unexpected file(s)` |
| `run-smoke` | ✅ 217/217 | **打桩 ffmpeg**：验的是逻辑不是真机，全绿只说明逻辑对 |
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
| 1.15.0 | 首个对外开源版本：四种容器 × 三种素材来源 × 两种日程的通用发布流程；9 个命令（环境自检 / 完整性核对 / 配置门禁 / 清单 / 转码体检 / 规格校验 / 表单对账 / 打包三步校验 / 安全清理）；14 篇手册 + 6 份样例；`release.config.json` 全字段校验（占位符、平台词与别名、歌词行数、容器一致性、AI 与工具互斥、标签上限、选填三态、作品目录、缓存位置）；桌面 / 操作方式 / 浏览器 / 封面来源全部改为用户选择、无默认值；归档单一 zip + 技能目录 `cache\`；217 项冒烟断言（含文档自洽断言） |

更早的实验性编号（2.x）为内部迭代记录，未随开源版发布。

## 许可

**GPL-3.0**，全文见 [`LICENSE`](LICENSE)。Copyright (C) 2026 野比大熊。

可商用、可修改、可再分发；分发时须附许可证与源码、标注改动，**衍生版本同样以 GPL-3.0 开源**，不得加额外限制。不提供担保。

---

<p align="center">
  <sub>如果你也在用 AI 做音乐、又不想每次发歌都从零解释一遍——这份手册就是为此写的。</sub>
</p>
