---
name: netease-musician-publish
description: 把音轨发布到网易云音乐人后台的通用作业手册。按用户口径配置文件（profile）填表、分批上传、QC 复核、签约提交、打包归档；支持单曲 / EP / 专辑 / 连续系列四种容器，支持已有成品、已有歌词草稿、从零创作三种素材来源，支持补发驳回曲目与审核中追加。当用户说要「发一首歌 / 发一张专辑 / 发一批歌到网易云音乐人」，或要补发、追加、整理归档已发布作品时使用。不用于下载歌曲、播放控制、歌单与评论运营。
version: 1.15.0
---

# 网易云音乐人 · 作品发布

把音轨变成平台上线的完整流程。**不要照抄任何一个人的口径**——口径来自配置文件，流程骨架才是通用的。

> 只发一首歌、想尽快跑通？直接看 `QUICKSTART-single.md`（一屏：四问 → 三命令 → 八个字段 → 提交），其余文档按需展开。

## 0. 先建立模型：一次发布 = 四维组合

| 维度 | 取值 | 它改变什么 |
| --- | --- | --- |
| 容器 | 单曲 1 首 / EP 2–6 首 / 专辑 7 首以上 / 系列（多个容器分期发） | 创建入口、封面、笔记文案、归档粒度 |
| 音轨数 N | 1 到几百 | 批次大小、失败成本、单次调用预算 |
| 素材来源 | 已有成品 wav / 只有歌词草稿 / 什么都没有 | 是否进入创作阶段 |
| 日程 | 一次性提交 / 按每天、每周分期 | 提交次数、审核窗口、验证码次数 |

这四个维度任意组合都成立，差别只在参数。**流程五步恒定**：口径 → 计划 → 生产 → 填表 → 提交与归档。

一个常见的错误是把某个人的习惯当成平台的默认：某位艺人固定用某曲风、某个 AI 工具、某一种授权，换个人就全错。这些值必须由 `references/profile.md` 采集，不能沉淀成文档默认值。

## 1. 开工第一步永远是口径（profile）

没有 profile 不要开始生成，也不要开始填表。必须先问清五项：

1. 账号：音乐人账号是否已认证（这是**唯一**会影响能否发布的状态）。**AI 标注由用户对作品本身决定，不是账号门槛**：用户选「否」，整条流程照走，不需要 AI 协议、不需要填 AI 工具；只有选「是」时才涉及 AI 签约协议。
2. 曲风与语种：决定平台标签，发布后不好改。
3. AI 标注与工具：**这是两问，别拧成一问**。先问「在网易云音乐人里标不标 AI 作品」，标「否」就到此为止（工具栏留空，不写「非 AI」凑数）；标「是」再问工具，**选项固定三段：① 当前用的工具 → ② 平台下拉里展示的 AI 工具（逐项） → ③ 其他（自定义自由文本）**。页面会把上次用过的工具预选在第一项，那是默认值不是答案，落值前仍要一句确认。用户改主意改配置即可，不重来整个流程。
4. 授权类型：独家 / 非独家，各有什么代价。
5. **作品放哪儿**：用户的绝对路径（`paths.mode: custom`），还是放进技能目录 `releases\`（`paths.mode: skill`）——都合法，由他选，别替他挑。见 `references/profile.md` §2.7。

其余字段（歌曲类型、版本、发布时间、署名、笔记文案）可按平台默认处理，但**提交前要复述一遍**给用户确认。**选填项例外：必须逐项问用户三选一——`ai`（Agent 起草、他点头）/ `custom`（他给值）/ `blank`（不填）**，写进配置的 `optional` 块；文件类与平台选择类不允许 `ai`。见 `references/profile.md` §2.5。采集方法与字段说明见 `references/profile.md`，配置样例两份：`examples/release.config.sample.json`（标 AI）与 `examples/release.config.non-ai.sample.json`（不标 AI）。

## 2. 动手之前：先确认"能不能动手"

填表是 GUI 活，**能不能点不取决于这套文档，取决于宿主**。开填之前过三项自检——**能枚举窗口、能截屏、能输入（含原生文件对话框）**：三项齐才走驱动模式；缺一项就转交接模式（产出可照做的清单 + 如实说明没做哪几步），**不许先填两首试试**。

**桌面也是用户选**（`automation.desktop`）：必须把两个选项一起摆出来——「1 = 你现在看的这个桌面（推荐，你能随时接管）；2 = 你另开一个桌面/虚拟机，我在那边操作」，**没有默认值，他没答就不开工**。选别处，先确认那个桌面能截图、能读窗口、他在旁边看得见，缺一条就回去问他。**绝不在后台新建桌面或隐藏会话**——后台跑不是能力，是风险。

**操作方式同样是用户选**（`automation.input`）：把三种碰法一次说清——**1 控件**（读控件本身来点，不点坐标，最稳）/ **2 键鼠**（按坐标点，有些裁剪窗只能这样，可能点偏，每次点完回读）/ **3 自动化**（页面里跑脚本直连，文件对话框都不弹，但要调试端口）。**没有默认值**，他没答就不开工；选了 1 之后要升级到 2/3 也必须先问。见 `references/host-control.md` §4.5。

浏览器**由用户选**：先列出这台机器上装了哪些、哪个已登录目标站点，把「已安装且已登录」那个放推荐位（登录态 > 版本新），但选哪个他说了算，落 `automation.browser`；他要装新的才给候选清单（Edge / Chrome / Firefox）说明代价，不许静默安装；内置 webview、无痕、远程浏览器不优先。硬判据只有一条：目标站点能**弹出原生文件选择对话框并选中文件**。

完整判定、交接四步、禁止清单见 `references/host-control.md`。

## 3. 分流：用户说的话决定走哪条

| 用户的话 | 计划阶段 | 加工手册 |
| --- | --- | --- |
| 「发一首歌」 | 单曲，1 首 | `references/release-planning.md` §2 |
| 「做张 EP / 四五首」 | EP | `references/release-planning.md` §2 |
| 「发一张专辑 / 一批歌」 | 专辑 | `references/release-planning.md` §3 |
| 「一天发一首」「每周发一首，连发一阵」 | 系列（分期发布） | `references/release-planning.md` §4 |
| 「随便来一段，听听效果」 | 不发布，只交付音频 | `references/workflow.md` §1 来源 C，跳过填表 |
| 「我有 wav，只差上传」 | 成品来源 | `references/workflow.md` §1 来源 A |
| 「我有歌词，没音频」 | 草稿来源 | `references/workflow.md` §1 来源 B |
| 「什么都没有」 | 零素材 | `references/create-from-scratch.md` |
| 「帮我生成一首」，但当前会话没有生成能力 | 先补齐能力（探测 → 选型 → 样片验证），补齐失败才交接 | `references/generation-capability.md`；交接单 `examples/generation-brief.md` |
| 「上次有几首被驳回」 | 补发 | `references/upload-playbook.md` §2 追加 |
| 「审核中还能加歌吗」 | 追加 | `references/upload-playbook.md` §2 |

## 4. 七条不变量（任何形状、任何用户都成立）

1. **未提交的上传页只活在页面会话里**：不刷新、不关标签、不切到别的上传单。草稿箱容量有限（实测 10），不能当暂存区。
2. **批内一次填完，提交前统一 QC 一次**；不要「填一首回头查一首」——页面重渲染会重置字段。
3. **自动化回执不算证据**：以页面胶囊、控件值、截图为唯一依据。
4. **动作结果不确定时绝不重放**（`dispatch_status=uncertain` / `CONTEXT_CLOSED` / `ELEMENT_INVALID`）：先重绑窗口、只读确认页面，再决定。
5. **删源是最后一步**：压缩包完整性 + 条目数 + 抽样哈希三项通过，且用户同意，才允许删。
6. **每一步都留检查点**：容器 id、`form-dump.json`、成功页截图落到磁盘。断线恢复靠 `scripts/diff-form.ps1` 对账，不靠记忆（`references/upload-playbook.md` §8）。
7. **听校默认不做**：歌词与演唱逐行一致无法机械核验，也不许用 ASR 自证。默认不安排人工听校（用户明确要才做，且这一步归他）；交付里不写「已核验 / 已听校」，也不拿 `verify-audio` 的数值冒充内容正确。

## 5. 流程骨架

| 步 | 做什么 | 产物 | 手册 |
| --- | --- | --- | --- |
| 0 口径 | 五项必问 + 其余确认，落成 profile，**用 `scripts/check-config.ps1` 验一遍**（含平台词表与歌词行数） | `release.config.json`（校验通过） | `references/profile.md`、`assets/platform-enums.json` |
| 1 计划 | 定容器、数量、日程、批次、命名；**封面先问来源**（用户自有图 / 用工具生成，两条都合法，别替用户选） | 一页计划卡 | `references/release-planning.md` |
| 2 生产 | 按来源三态取素材 → 生成（先探测能力，见 `references/generation-capability.md`）→ `scripts/to-wav.ps1`（源是原生 wav 就 `-PassThrough` 只拷贝，否则转码）体检 →（听校默认跳过，用户要才做） | 合格 wav + 歌词 txt | `references/workflow.md`、`references/create-from-scratch.md` |
| 3 填表 | 分批入队，逐字段按 profile 填；容器用「新建专辑」5 步链路 | 填完的上传单 | `references/upload-playbook.md` §2–§5 |
| 4 提交 | 笔记 → 下一步 → 收益页 → **先切授权卡再滚协议** → 验证码 → 授权 | `publishsuccess` | `references/upload-playbook.md` §6 |
| 5 验收 | `scripts/diff-form.ps1` 对账 → QC 清单 → 打包（默认 zip）→ 三步校验 → 按需清理 | `<RELEASE>.zip` + 报告 | `references/qa-and-packaging.md` |

### 脚本地图（谁在什么时候用）

| 脚本 | 什么时候跑 | 读什么 |
| --- | --- | --- |
| `scripts/doctor.ps1` | 每次开工第一步 | 机器环境 |
| `scripts/check-config.ps1` | 口径落盘之后，**填表之前** | `release.config.json` + `assets/platform-enums.json` |
| `scripts/build-manifest.ps1` | 素材收齐、填表之前 | `tracks\` + 可选 config |
| `scripts/to-wav.ps1` | 生成或收到音频之后（原生 wav 用 `-PassThrough` 免转码） | `_raw\` |
| `scripts/verify-audio.ps1` | 转码之后 | `tracks\` |
| `scripts/diff-form.ps1` | 填完一批、断线恢复时（**没有 dump 就别假装跑过**） | `form-dump.json` + config + manifest |
| `scripts/package-release.ps1` | 验收通过之后 | `<RELEASE>\` |
| `scripts/prune-workdir.ps1` | **用户同意清缓存之后**，归档完成再跑 | `<RELEASE>\`（默认干跑，`-Apply -Yes` 才删） |
| `scripts/install-manifest.ps1` | 刚拿到或更新一份副本、每次打包前 | 目录树与 `assets/install-manifest.json` 对账 |

**参数与退出码不在这里抄**：唯一真相是每个 `.ps1` 的 comment-based help（`Get-Help ./scripts/check-config.ps1 -Full`）。本文只回答「什么时候该跑哪一个」——抄一份契约就等着它和脚本漂移。

`scripts/install-manifest.ps1` 是库+命令：默认按 `assets/install-manifest.json` 核对这份副本是否完整（解压中断会留下「看起来装好了」的空壳），`-Write` 重新生成清单。归档只有 zip 一条路，不需要任何外部压缩工具；打包暂存与校验解压都落在技能目录的 `cache\`（`doctor` 会报这个目录能不能写）。中文词表在 `assets/tokens.json`，平台取值在 `assets/platform-enums.json`，脚本本身不许出现中文字面量。

## 6. 字段：取值看数据，规则看一处

**字段的取值空间在 `assets/platform-enums.json`**（语种 / 曲风 / 情绪 / 场景 / 授权 / AI 工具，带抓取日期），字段说明在 `references/field-spec.md`，判断标准在 `references/qc-checklist.md`。这里只留三条最容易返工的：

- **平台的词不是你的词**：写「华语」平台要「国语」，写「非独家」平台要「非独家永久授权」，「怀旧 / 通勤 / 深夜」在闭集里根本没有。`scripts/check-config.ps1` 会在填表前把这些拦下来，别绕过它。
- **歌词行数由演唱决定，不按容器裁**；但生成工具单次词长有上限（实测 10 行上下），超限要压副歌/分段/换工具，不许删词。
- **AI = 是 之后创作者区块会收起**（只剩歌手名），这是平台设计：别找、别刷新、别反复重填，QC 里记一笔即可。

## 7. 故障速查

症状 → 判断 → 解药，**统一在 `references/pitfalls.md`**，按「会卡住流程」排序。这里只报四个最常拦路的入口：

| 现象 | 去哪 |
| --- | --- |
| 情绪/场景/歌词整块「不存在」 | `references/ui-automation-notes.md` §3.1（条件渲染，要先真实点一次） |
| 协议提示一直挂着「滚动后可勾选」 | `references/pitfalls.md` 上传表（判据只有 `disabled`） |
| 驳回「歌词与演唱不一致」 | `references/post-release.md` §2（补歌词 → 同一容器追加） |
| 配置写完心里没底 | 先跑 `scripts/check-config.ps1`，它退 0 再谈填表 |
| 音乐人后台 404 / 空白 | `references/upload-playbook.md` §1.0：入口只有 `https://music.163.com/musician/artist/home`，多一层 `/st/` 就 404，**别当成未入驻** |
| 判不清账号有没有入驻 | 看页面元素：左侧「发布作品」+ 作品管理有列表就是已入驻，不看 URL、不猜 |

## 8. 收尾必须交代

1. 提交了什么（容器名 + 首数 + 批次数）、结果页。
2. 哪些环节需要人工（验证码、签约授权默认由账号本人完成）。
3. **听校默认不做**：交付里不写「已核验 / 已听校」这类话；用户自己听过并确认了，才按他的说法记（`references/qc-checklist.md` B 段）。
4. 未完成与被驳回的项、待申诉项（处理路径见 `references/post-release.md`）。
5. 归档结论（包大小、校验结果、回收空间）。
6. **提交完成后主动问用户三件事，问完再动手**：① 要不要归档（打 zip 留档）；② 要不要清掉过程文件（`_raw\`、`_batch-*\`、临时文件、空文件夹）只留作品文件；③ 要不要连技能目录的 `cache\` 一起清。用户没答就不动，也不自作主张"顺手清一下"。
7. **未经确认不要动**的目录：源素材、已完成归档、已提交作品。清理只通过 `scripts/prune-workdir.ps1`（默认干跑，`-Apply -Yes` 才删，且绝不碰 `tracks\` 与封面）。

## 9. 边界

- 验证码必须账号本人输入；「签约授权」默认本人点击，除非当次明确授权 Agent 提交。
- 平台页面会改版：手册里的坐标与索引只是当时的取证，复用判定逻辑，不硬抄数值。
- **生成能力必须先探测再承诺**：没有就转交接模式（`references/workflow.md` §4.0），不许伪造音频、不许用朗读或音效冒充、不许承诺后撤回。
- 只处理本人创作或已授权作品。**AI 标注与 AI 签约协议由用户决定**：Agent 提示一次平台要求（如实标注、未标可能被驳回），然后按用户口径执行，不代填、不代拒；用户选择不标 AI 时流程照常走完，并在交付记录里写明口径来源。

## 10. 环境自检：缺什么先问，不问不动手

开工前先跑 `scripts/doctor.ps1`——一行一个依赖，标 `OK` / `WARN` / `FAIL` / `INFO`，退出码 `0` 可用（允许 WARN）、`1` 被阻断（PowerShell 低于 7）、`2` 仓库结构不对。把它输出的「有什么 / 缺什么 / 缺了会怎样」原样转述给用户，**逐项问要不要装**。三条铁律：

1. **不许静默安装**：装任何东西（包管理器、二进制、模型）都要先说用途、体积、装法，拿到同意再装。
2. **不许假装跑过**：依赖缺失时，对应脚本只能报「未实测」，不能把「语法检查通过」说成「功能验证通过」。
3. **不许绕过**：用户拒绝安装时，降级方案要明说（如手工核对时长、人工看图确认规格），不能默默跳过校验。

| 依赖 | 用来做什么 | 缺了会怎样 | 常见装法 |
| --- | --- | --- | --- |
| PowerShell 7+ | 跑 `scripts/*.ps1` | 5.1 读 GBK 会毁中文字面量，**这是唯一的硬阻断** | `winget install Microsoft.PowerShell` |
| ffmpeg（含 ffprobe） | **只在源是 mp3/m4a 时才需要**：`to-wav.ps1` 转码与响度/削波体检、`verify-audio.ps1` 规格校验。源是原生合规 wav 走 `-PassThrough`，两者都不用 | 只能手动转码并靠耳朵判断时长与音量，两个脚本都不可用 | `winget install Gyan.FFmpeg` 或手动解压后加 PATH |


**两套运行时别混**：脚本一律 pwsh 7；Windows PowerShell 5.1 只在「AX 点击失效、要加载系统 `UIAutomationClient` 补刀」时用（`references/legacy-uia-fallback.md`）。5.1 缺了不影响发歌。

**git 不在上表**：它是「维护/开源发布」工具，不是发歌运行时依赖。使用者只要拿到这些文件就能干活，**不需要装 git**——只有维护者迭代、或被要求 `git clone` 时才需要。

自检结果写成一段话给用户，例如：「pwsh ✅、cache ✅、ffmpeg ❌（影响转码体检与规格校验）——要装 ffmpeg 吗？」不要逐条弹问，一次问清。

**开工前顺手验两件事，它们证明的东西不同**：

- `tests/run-smoke.ps1`（217 项断言,全在 `%TEMP%` 与技能 `cache\` 里跑）——**用打桩的假 ffmpeg** 验参数拼装、响度解析与判定，不碰真音频。所以**全绿只说明逻辑对，不等于真机可用**。
- `tests/run-real-ffmpeg.ps1`——装过 ffmpeg 才跑得动：真生成一段正弦、编码成 m4a、真转码、再用 ffprobe 验 `pcm_s16le / 44100 / 2ch`。没装 ffmpeg 时它退 2 并明说「真机链路未验证」，此时不许把转码能力说成已验证。

任何 FAIL 都先停下修，别带着坏工具发歌。
