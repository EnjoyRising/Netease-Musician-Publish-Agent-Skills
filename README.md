<p align="center">
  <img src="https://img.shields.io/badge/Agent%20Skill-netease--musician--publish-1f6feb?style=for-the-badge" alt="Agent Skill">
  <img src="https://img.shields.io/badge/version-1.19.6-2ea043?style=for-the-badge" alt="version 1.19.6">
  <img src="https://img.shields.io/badge/smoke-343%20passed-2ea043?style=for-the-badge" alt="343 checks">
  <img src="https://img.shields.io/badge/PowerShell-7%2B-5391FE?style=for-the-badge" alt="PowerShell 7+">
  <img src="https://img.shields.io/badge/license-GPL--3.0-blue?style=for-the-badge" alt="GPL-3.0">
</p>

<h1 align="center">网易云音乐人 · 作品发布 Agent Skill</h1>

<p align="center">
  一句话交给 AI，它自己在你的账号里把歌发上线。<br>
  <sub>不再复述「封面上传在左边、曲风最多选两个、验证码我自己填」——这些它已经知道了。</sub>
</p>

---

<p align="center">
  <img src="assets/logo.png" width="100%" alt="Netease Musician Publish">
</p>

## 为什么需要它

AI 会填表，也会**自作聪明**：把「华语」填进只认「国语」的下拉框、把「怀旧」写进根本不存在的曲风、顺手替你把作品标成 AI、把没提交的表单当已发布汇报。

这个技能包干的事只有一件：**把「发歌」从口头传授，变成一套可校验、可交接、可复用的作业系统。** 你的口径写进配置，平台的规矩写进脚本，模型的发挥空间压到只剩「按单执行」。

| 它挡住的事 | 靠什么挡 |
| --- | --- |
| 记错你的口径（语种、曲风、授权、AI 标注） | 口径落进 `release.config.json`，仓库里全是 `<占位符>` |
| 用「差不多」的词去撞平台闭集 | 实测词表 + 填表前硬校验，撞不上就停机退 2 |
| 带病往下走（素材不对、表填漏了、归档没验） | 四道门禁脚本，任一不过不许继续 |
| 把没发生的事写成发生 | 回执只认页面胶囊与截图，自动化返回值不算证据 |
| 替你签授权、替你输验证码 | 人机边界写死，默认交接给人 |

真实的账号上跑过：单曲、EP、批量专辑、分期系列、驳回补发、审核中追加、AI 作品签约。

## 八个能力

| | 能力 | 具体是什么 |
| :-: | --- | --- |
| 🎵 | **发一整张，不是发一首** | 单曲 / EP / 专辑 / 系列任意组合。容器、数量、日程、批次、命名先定一页计划，再按批入队——四维怎么组合，流程都恒定五步 |
| 🎼 | **空手也能开工** | 手上没有词、没有音频、没有封面：调用 Agent 自己的技能生成音乐与专辑封面，再把成品接进同一条发布流水线（详见下一节） |
| 🤖 | **批量 · 自动化 · 无人值守** | 一次十首多选入队、整批填完再统一 QC；填表、回读、对账、截图、打包全自动。你走开也行——撞上验证码或签约才停下并响一声叫你（详见「批量化 · 自动化 · 无人值守」） |
| 🎛 | **口径是你的，不是模型的** | 九问在上传前问完：六个选择框（歌曲类型 / 版本 / 是否 AI / 专辑类型 / 专辑版本 / 发行日期）各给三档，语种与曲风两档，会员包单独一问。缺一项挡住不开工 |
| 🛡 | **四道门禁，不许带病往下走** | 配置 → 素材 → 表单 → 归档。每道闸都有脚本、有退出码，「我觉得应该没问题」在这里不管用 |
| 📚 | **平台真实词表，带抓取日** | 曲风 28 项闭集、情绪 / 场景 / 授权枚举全部实测落盘。写「怀旧」会被拦，写「非独家永久授权」才过 |
| 🖐 | **该你动手的地方它绝不代劳** | 验证码、签约授权、听校默认归人。宿主没有截图或输入能力就转交接，不硬填、也不声称做过 |
| 🔔 | **跑完了会叫你** | 收尾三件套：窗口置顶 + 任务栏闪烁 + 提示音（随包 `assets/sounds/notify.wav`，换机也有声）。你去看别的窗口也不会漏掉结果 |

外加两件「没人注意但会救命」的能力：**断线可恢复**（`form-dump` 读回真实表单，`diff-form` 逐字段对账，恢复靠对账不靠记忆）、**升级不降级**（一条命令比对仓库与发布页，本地比线上新就原地不动）。

## 自己做歌，也自己做封面

不是每个人都先有成品。手上只有一句「想做一张深夜听的 EP」，也能从这一句走到 `publishsuccess`——**词、曲、封面这三样，Agent 可以自己产**，产完接进同一条流水线，不是另开一条野路。

```mermaid
flowchart LR
    A["立项<br/>五问定形"] --> B{"有没有<br/>生成能力"}
    B -->|"有"| D["样片验证<br/>真词探顶"]
    B -->|"没有"| C["按能力检索<br/>技能 / 插件市场"]
    C --> D
    D -->|"五步全过"| E["批量产出<br/>_raw 落盘"]
    D -->|"不过"| F["交接：如实说明<br/>不硬凑"]
    E --> G["to-wav 体检<br/>原生 WAV 免转码"]
    G --> H["封面：先问来源<br/>自己给 / 我生成"]
    H --> I["进入发布五步"]
```

| 环节 | 它做什么 | 判据 |
| --- | --- | --- |
| **立项** | 五个问题必须你答：发哪个账号、标不标 AI、什么形态、曲风与情绪、歌词谁写；答不上就给三个候选让你挑 | 不替你拍板。产出立项卡，一行一值，每批前复述 |
| **探测能力** | 先看会话里已装的工具；没有就按**能力**检索技能 / 插件市场（搜「音乐生成」「文生音乐」，不搜品牌），命中后读参数不看名字 | 六条硬指标：能指定歌词原文 / 行数上限 ≥ 目标行数 / 能控时长 / 能控曲风 BPM 配器 / 能导出可下载文件 / 有商用说明。**朗读配音、音效库、母带降噪、伴奏分离一律不算生成** |
| **样片验证** | 用**真实的定稿歌词**先做一首，顺手探词长上限 | 实测某工具约 10 行：21 行被拒两次、16 行被拒、10 行成功。别把 21 行定稿直接丢进去再猜为什么失败。五步全过才允许谈批量 |
| **音频体检** | 能原生导出 WAV 就 `-PassThrough` 直接拷字节；只有 mp3/m4a 才转码到 `pcm_s16le / 44100 / 2ch` | 转码后 `verify-audio` 核规格、`to-wav` 看响度与削波，再让你听 |
| **封面** | 先问一句「你自己有，还是要我生成」——两条路都合法，不替你做主；走生成就记 `cover_tool` | 1:1 正方形，**平台硬门槛 >640×640**，1500px 以上才谈清晰度。生成完人眼过一遍：错字、畸形手脸、没授权的 logo 与名人肖像 |

两句实话，都写进文档了：

- **mp3→wav 不是无损提升**。能拿 WAV 就拿 WAV，拿不到就老实转码，别当卖点写进交付。
- **生成模型写中文标题必错**，不是偶发。封面上的歌名宁可做纯图形版、让你自己加字，也别把错字封面传上去——那是审核一眼就能看出的破绽。

批量选题也不靠拍脑袋：时间轴 × 场景轴 × 情绪轴各取一个交叉点，整批要有弧线（治愈 → 松弛 → 小坚持 → 一点惆怅），不能七首都一个情绪。

## 一次发布长什么样

```mermaid
flowchart LR
    A["① 口径<br/>profile"] --> B["② 计划<br/>容器·数量·日程"]
    B --> C["③ 生产<br/>生成 / 转码 / 体检"]
    C --> D["④ 填表<br/>分批入队"]
    D --> E["⑤ 提交<br/>笔记 · 授权 · 验证码"]
    E --> F["⑥ 验收归档<br/>对账 · QC · zip"]
    A -.->|"check-config 退 2 就停"| B
    C -.->|"build-manifest<br/>verify-audio"| D
    D -.->|"diff-form 对账"| E
    F -.->|"三步校验通过才删源"| A
```

| 步 | 它做什么 | 交给你什么 | 手册 |
| --- | --- | --- | --- |
| 0 口径 | 九问 + 选填三态，落盘并校验 | 通过校验的 `release.config.json` | `profile.md` |
| 1 计划 | 定容器、数量、日程、批次、命名 | 一页计划卡 | `release-planning.md` |
| 2 生产 | 取素材 → 生成（先探能力）→ `to-wav` 体检 | 合格 WAV + 歌词 txt | `workflow.md` |
| 3 填表 | 分批入队，逐字段按 profile 填 | 填完的上传单 | `upload-playbook.md` |
| 4 提交 | 站内笔记 → 授权 → 协议 → 验证码 | `publishsuccess` | 同上 §6 |
| 5 验收 | 对账 → QC → 打包 → 三步校验 → 按需清理 | `<RELEASE>.zip` + 报告 | `qa-and-packaging.md` |

一句「发午夜频率」之后的真实时序：

```text
你  → 发一首「午夜频率」，封面和封面来源我自己给
AI  → 九问三档选择框（缺一项不开工）→ 计划卡 → 素材体检 → 分批入队
AI  → 填表 1478px 视口逐字段写入 → dump-form 回读 → diff-form 对账
AI  → 到签约授权页停下：验证码发到 150****0214，请你填
你  → 482913
AI  → publishsuccess 截图 → 归档 zip → 三步校验 → 提示音 + 一句话交代
```

## 批量化 · 自动化 · 无人值守

三层，从「一次发一张」到「你去忙别的，它自己跑」。

| 层 | 它替你做的 | 写死的天花板 |
| --- | --- | --- |
| **批量化** | 按 `batch_size` 一次多选入队，**整批填完再统一 QC 一次**（不逐首回头查，重渲染会把填过的字段冲掉）；被驳回的曲目、审核中想加的歌，都往**同一容器**追加，不新建容器、不删旧记录 | 默认 **10 首/批**，单曲与 EP 1–6 首，单文件 >30 MB 降 **5 首/批**；草稿箱上限实测 **10**，不能当暂存区 |
| **自动化** | 填表、`dump-form` 回读、`diff-form` 对账、检查点截图、打包、三步校验，全程不需要你按确认。**机器自用的截图不带 `-Raise`**——批量填表不抢你的焦点 | 单次调用 ≤300s、每首按 20–25s 估，所以一轮不超过 6 首；窗口不能最小化、屏幕不能锁 |
| **无人值守** | 你去开会、做饭、看别的窗口都行：它自己往下跑，**只在需要你动手时停**（`need_user`），用提示音 + 任务栏闪烁 + 窗口置顶叫你；跑完把浏览器收回最小化，前台还给对话 | 三道闸永远归人：**短信验证码、签约授权、听校确认**。撞上就停，不代做、不猜、也不谎报「已发布」 |

一个 10 首 EP 的真实节奏：

```text
20:10  你  这十首发上去，我做饭去了
20:11  它  九问 → 计划卡 → 素材体检（哪首不对直接点名，不带着病往下走）
20:20  它  批 1 六首多选入队 → 并行填表 → 回读 → 逐字段对账
20:26  它  批 2 四首 → 同上 → 全批统一 QC 一次
20:33  它  走到签约授权页，短信验证码发到 150****0214 —— 停在这里，响一声
20:41  你  回来点一次重发验证码（过期就得重发）→ 填 6 位
20:42  它  publishsuccess 截图 → zip 三步校验 → 窗口最小化 + 一句话交代
```

三条不得不说的前提：

- **验证码有时效**，你回来晚了那条就废了，点一次「获取验证码」重发即可——所以它不会替你死等。
- **无人值守 ≠ 关机干活**：机器不能休眠、不能锁屏、浏览器窗口不能被最小化，否则点击直接落空（这不是脚本能绕过的，是操作系统层面的）。
- **`schedule` 是平台上的发行节奏**（`once` / `daily` / `weekly`，用于分期系列），**不是本机定时器**，到点开跑仍然要你说一声。

## 60 秒上手

```powershell
pwsh ./scripts/doctor.ps1             # 能力账：有什么、缺什么、缺了会怎样
pwsh ./scripts/install-manifest.ps1   # 文件账：副本完整吗（解压中断会留下"看起来装好了"的空壳）
pwsh ./tests/run-smoke.ps1            # 逻辑自测，343 项
```

**装完必须跑 `doctor`**：文件齐 ≠ 装好了。`doctor` 退非 0 就先修，别往下发歌。

装法没有构建步骤：把仓库放进 Agent 的技能目录（如 `.claude/skills/netease-musician-publish/`），或者把根目录直接交给能读文件的 Agent。

没装 git 也能装——Windows 上 `git --version` 报 not recognized 是常态：页面 `Code → Download ZIP`，解压后把**里层**目录拖进技能目录并改名 `netease-musician-publish`。

只发一首歌？走 [`QUICKSTART-single.md`](QUICKSTART-single.md)，最短路径不读长文。

## 升级

```powershell
pwsh ./scripts/update.ps1 -Check                   # 只读比对：仓库 + 发布页，取较高版本
pwsh ./scripts/update.ps1 -Check -MaxAgeHours 24   # 24h 内查过就用缓存结论，不发请求
pwsh ./scripts/update.ps1 -Apply                   # 逐文件下载 → 备份 → 落位，失败整批回滚
```

三条规矩，都是踩过坑换来的：

- **永不降级**——本地比线上新就输出 `local ahead` 然后一个字节都不写（维护者本地改完还没 push 是常态，盲目同步会把机器回滚）。
- **只碰 `.skills\<名字>` 形状的副本**——含 `.git` 的目录直接 REFUSED 退 2；`cdp-profile\`（登录凭据）与 `cache\` 不在同步范围。
- **发布页和仓库都看**——zip 是整包快照，能反映删除与改名；只看仓库会漏掉。

读发布页失败时，三种情况分开说，别混成一句「没有」：

```text
RELEASE  v1.18.1 Netease-Musician-Publish.v1.18.1.zip (280 KB)   # 读到了
RELEASE  [no release page: this repo has published none]          # 真没发过，不用管
RELEASE  [unreadable: HTTP 504 Gateway Timeout]                   # 没读到，过会儿再查
```

每次检查的结论记在 `cache\update\state.json`，配合 `-MarkPrompted` / `-MarkSkipped` 让「同一个版本只提一次」成立：AI 每次开跑前用 `-MaxAgeHours 24` 静默查一次，真有新版才在动手之前顺口问一句，你不答就照旧。断网不记账，所以一次掉线不会把当天的检查静音。

## 你的口径：`release.config.json`

**放在仓库之外**（含账号信息，别提交），默认 `<LIB_ROOT>\.ncm\release.config.json`。

| 键 | 说明 |
| --- | --- |
| `artist` / `artist_id` | 署名与歌手 id。**不是账号昵称、也不是用户 ID**——后台会把三个串摆在同一页，取错了署名就错 |
| `account.verified` / `ai_agreement_accepted` | 是否已认证（唯一决定能不能发）；是否已签 AI 协议 |
| `defaults.language` / `defaults.genre` | 平台词：写「华语」会被拦，要写「国语」；曲风 ≤2 |
| `defaults.ai_work` / `ai_tool` | 标不标 AI 由你定；标了才填工具 |
| `defaults.license` / `expected_lyric_lines` | 授权类型；实际演唱行数，与 txt 交叉核对 |
| `release.unit` / `name` / `cover` / `schedule` | 容器（单曲 / EP / 专辑 / 系列）、名称、封面、日程 |
| `tracks[].title` / `wav` / `lyrics` | 每首的曲名、音频、歌词；`mood` / `scene` 可选（各 ≤3） |
| `paths.mode` / `root` | 作品放你的目录（`custom` 必须给绝对路径）还是技能目录 `releases\` |
| `automation.desktop` / `input` / `browser` | 桌面、操作方式、浏览器——**由你选，无默认值**，推荐 `cdp` |

`optional.*` 有 13+ 个选填项，每项三态：`ai`（Agent 起草、你点头）/ `custom`（你给值）/ `blank`（不填）。文件类与平台选择类禁止 `ai`。两份可直接改的样例：[标 AI](examples/release.config.sample.json)、[不标 AI](examples/release.config.non-ai.sample.json)。

### 平台闭集（实测，抓取日 2026-12-29）

存在 [`assets/platform-enums.json`](assets/platform-enums.json)，改版后按判据重取，别硬抄。

| 字段 | 取值 | 上限 |
| --- | --- | :-: |
| 语种 | 国语 | 1 |
| 曲风 | 流行 Pop / 民谣 / 电子 Electronic …（28 项闭集） | **2** |
| 情绪 | 狂欢 / 热血励志 / 活力 / 欢快 / 甜蜜 / 自信 / 浪漫 / 放松 / 治愈 / 思念 / 平静 / 孤独 / 悲伤 / 苦情 / 抑郁 | **3** |
| 场景 | 学习 / 约会 / 夜晚 / 工作 / KTV / 助眠 / 小酒馆 / 运动 / 驾车 / 游戏直播 / 清晨 | **3** |
| 授权 | 独家授权（3 年）/ 非独家永久授权 | 1 |

**平台的词不是你的词**：「非独家」要写「非独家永久授权」，「怀旧 / 通勤 / 深夜」在闭集里不存在。`check-config` 会在填表前拦下，别绕过它。

## 八条不变量

1. **未提交的上传页只活在页面会话里**：不刷新、不关标签、不切别的上传单；草稿箱容量有限（实测 10），不能当暂存区。
2. **批内一次填完，提交前统一 QC 一次**：不要「填一首回头查一首」，重渲染会重置字段。
3. **自动化回执不算证据**：以页面胶囊、控件值、截图为唯一依据。
4. **动作结果不确定时绝不重放**：先重绑窗口、只读确认，再决定。
5. **删源是最后一步**：三步校验通过且你同意，才允许删。
6. **每一步留检查点**：容器 id、`form-dump.json`、成功页截图落盘，恢复靠对账不靠记忆。
7. **选择框类字段先问再做**：平台有预填值也要给选择框，九个问题都在上传前问完，静默沿用也算错。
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

- **缓存不在作品目录里**：打包暂存与校验解压落在 `<技能目录>\cache\`，跑完清空，删掉不影响作品。
- **登录态更不在作品目录里**：CDP 通道的浏览器 profile 在 `<技能目录>\cdp-profile`，与 `cache\` 同级但**不属于** `cache\`——`cache\` 可整片清，它不能（删一次就得重新扫码）。
- **归档只用 zip**：不需要任何压缩工具，校验方式是完整解压 + 条目数 + 抽样哈希。

## 命令速查

参数与退出码以每个脚本的 `Get-Help -Full` 为准，这里只回答「什么时候跑哪个」。

| 脚本 | 什么时候跑 | 关键能力 |
| --- | --- | --- |
| `doctor.ps1` | 开工第一步、装完之后 | 逐项 `OK/WARN/FAIL` + 一句「缺了会怎样」；`-Json` |
| `install-manifest.ps1` | 拿到副本、打包前 | 对数 `expected/present/missing/extra`；`-Write` 重生成（含 `sha256`） |
| `update.ps1` | 问「有没有新版」；每次开跑前静默查一次 | 仓库 + 发布页双向比对；`-Apply` 逐文件写入失败回滚；永不降级 |
| `check-config.ps1` | 口径落盘后、填表前 | 必填键、占位符、枚举与平台词、歌词行数、容器一致性、AI 与工具互斥 |
| `build-manifest.ps1` | 素材收齐后 | 两种目录布局；中英双语歌词头；输出 `manifest.csv` + `.json` |
| `to-wav.ps1` | 收到音频后 | 转码 + 响度 / 真峰 / 削波；`-Apply` 归一；原生 WAV 走 `-PassThrough` |
| `verify-audio.ps1` | 转码之后 | 批量验 `pcm_s16le / 44100 / 2ch / 时长` |
| `dump-form.ps1` / `diff-form.ps1` | 填完一批、断线恢复 | 读回真实表单 → `form-dump.json`；再与配置逐字段对账 |
| `package-release.ps1` | 验收通过后 | 合并 → 打 zip → 三步校验（完整解压 / 条目数 / 抽样哈希） |
| `prune-workdir.ps1` | 你同意清缓存后 | 默认干跑；`-Apply -Yes` 才删；永不碰 `tracks\` 与封面 |
| `cdp\*.ps1` | 走 CDP 通道时 | `profile-bootstrap` 关提示、`open-page` 开页 + 截图 + 报落点、`cdp`/`click`/`setfile` 求值与真点击 |

**退出码**：`0` 可用（允许 WARN）｜`1` 发现问题或被阻断｜`2` 输入不可用（先补齐，别绕过）｜`3` 只有 `check-config -FailOnWarn` 会返回（能用但带警告）。

## 环境依赖

| 依赖 | 用在哪 | 缺了会怎样 |
| --- | --- | --- |
| **PowerShell 7+** | 全部脚本 | 5.1 读 GBK 会毁中文字面量，**唯一硬阻断** |
| ffmpeg / ffprobe | **仅当源是 mp3/m4a**：转码体检与规格校验 | 只能手动转码，两个脚本不可用；原生合规 WAV 走 `-PassThrough`，两者都不需要 |
| 压缩工具 | 不需要 | 归档内建 zip 打包 |
| git | 只在维护或推仓库时需要 | 使用本技能不需要 |

`doctor.ps1` 逐条打成 `OK/WARN/INFO`，**装任何东西前都会先问你**（用途、体积、装法），不静默安装、不假装跑过。

## 边界与合规

- 只处理**本人创作或已授权**作品。**AI 标注由你决定**：标「否」同样走完整流程，Agent 不替你决定、不代填、不代拒。
- **桌面、操作方式、浏览器、封面来源、选填项、作品目录、缓存位置全部由你选**，配置里不写默认值；你没答就不开工。
- 验证码、签约授权属账号本人环节，默认交接给人，不代做也不声称已做。
- 平台会改版：文档里的坐标与索引只是当时的取证，**复用判据，不要硬抄数值**。
- 不用于下载歌曲、播放控制、歌单与评论运营。

## 常见问题

**会不会自动把作品标成 AI？** 不会。标注是作品属性，由你定，两条路的样例都给了。
**后台显示的歌手名是用户 ID？** 那是平台缺陷。艺人名从 `window.G_ARTIST_INFO` 取，一条命令 [`extract-artist.js`](scripts/cdp/extract-artist.js) 给你 `artistId` + `artistName`；同名歌手靠 id 分辨。
**没装 ffmpeg 能发歌吗？** 能。原生导出 44.1 kHz / 16 bit / 立体声 WAV 走 `-PassThrough` 逐字节拷贝。
**能一个月的歌一次发完吗？** 可以，但建议按 `release.batch_size` 分批（常用 10）：会话脆弱、验证码有限，批次太大失败成本高。
**账号信息会上传吗？** 不会。配置在仓库之外，脚本只读本地文件。
**页面改版了怎么办？** 按「判据」而不是「坐标」执行；结构真变了，`dump-form` + `diff-form` 会第一时间暴露差异。
**支持别的平台吗？** 不支持。这是网易云音乐人的实测手册，字段与流程不能套用。

## 实测状态

| 项目 | 状态 | 说明 |
| --- | :-: | --- |
| `check-config` | ✅ | 占位符、别名（华语→国语）、闭集外词、歌词行数不符、歌手名写成了 ID，全部实测拦下 |
| `build-manifest` / `verify-audio` / `diff-form` | ✅ | 两种布局、缺 WAV、规格与时长、字段级对账（一致 / 不符 / 缺曲目 / 标签差异） |
| `to-wav` | ⚠️ | 逻辑已测（打桩 ffmpeg）；真机跑 `tests/run-real-ffmpeg.ps1` |
| `dump-form` + `cdp\*` | ✅ | 对真实上传页跑通；换机需自备调试端口与登录态 |
| `package-release` / `prune-workdir` | ✅ | 三步校验与删源门禁正反两面；清理默认干跑 |
| `update` | ✅ | 冷启动重试、4xx 不重试、发布页三态、缓存复用，均有真机取证 |
| `run-smoke` | ✅ 343/343 | **打桩 ffmpeg**：验的是逻辑，不是真机 |
| 专辑曲目排序 / 人工听校 | ⚠️ / 默认不做 | 后台拖拽排序未取证；听校无法机械核验，交付不写「已核验」 |

## 这套东西不止能发歌

脚本的四个角落，其实在用同一个母题：**不信任任何单侧，只信对比**。

| 差分 | 比的是谁 | 谁在做 | 挡住的错 |
| --- | --- | --- | --- |
| 字段差分 | 期望值 vs 页面真实值 | `dump-form` → `diff-form` | 填了没生效、下拉被重置、串到了别的曲目 |
| 版本差分 | 本地副本 vs 远端仓库 / 发布页 | `update.ps1 -Check` | 以为升了其实没升、拿旧包覆盖新包 |
| 文件差分 | 清单 vs 磁盘 | `install-manifest.ps1` | 解压中断留下"看起来装好了"的空壳 |
| 规格差分 | 音频 vs 目标规格 | `verify-audio` / `to-wav` | 采样率不对、声道不对、时长差一截 |

四张表、四种形态，一个判断方式。**平台会改版，脚本会重写，这个判断方式不会变**——所以它天生能搬。

任何「有审核门禁的网页后台发布」都能套：短视频上传、图文投稿、播客上架、应用商店提审。搬的时候分两堆：

| 必须换掉 | 可以照抄 |
| --- | --- |
| `assets/platform-enums.json`（平台闭集） | `doctor` / `install-manifest` / `update`（环境与副本管理） |
| `field-spec.md`（字段清单与三档） | 四种差分的写法 |
| `upload-playbook.md`、`cdp-channel.md`（页面判据与通道） | 口径三态（`ai` / `custom` / `blank`） |
| `cdp/` 里的页面选择器 | 八条不变量、四道门禁、人机边界、收尾三件套 |

**不绑模型，也不绑宿主。** 这套东西的依赖只有两样：一个能干活的文件系统，和 PowerShell 7。不依赖某个模型、某个 Agent 平台、某个云端会话——

- 口径在仓库外面的 `release.config.json` 里，换模型、换 Agent、换电脑，读同一份配置；
- 进度落在磁盘上（检查点、`form-dump.json`、`state.json`），不落在对话里，所以**断了能续、换人接手能接**；
- 升级靠逐文件哈希比对，不靠 git、不靠重新下载整包。

一句话：**它把"怎么做"写进了文件，而"谁来做"是可以换的。**

## 根目录里都是什么

```mermaid
mindmap
  root((netease-musician-publish))
    SKILL.md
      技能入口
      四维模型与八条不变量
      Agent 先读这一份
    AGENTS.md
      执行顺序
      开工到收尾的时序
    QUICKSTART-single.md
      单曲最短路径
      不想读长文就走它
    README.md
      给人看的说明书
    references
      16 篇手册
      profile 口径九问
      artist-identity 歌手名怎么取
      upload-playbook 填表与提交
      field-spec 字段三档
      cdp-channel 浏览器通道
      qa-and-packaging 归档
    scripts
      11 个 PowerShell 门禁
      cdp 子目录 8 个浏览器动作
    assets
      platform-enums 平台闭集
      install-manifest 文件账
      tokens 中文词表
      sounds 完成提示音
      logo.png
    tests
      run-smoke 343 项
      make-fixture 造样例
      fake-ffmpeg 打桩
      run-real-ffmpeg 真机
    examples
      两份可改配置
      表单快照与歌词模板
    .gitignore
      账号配置与音频不进库
    .gitattributes
      全库统一 LF 换行
    LICENSE
      GPL-3.0
```

| 名字 | 是什么 | 谁读它 |
| --- | --- | --- |
| `SKILL.md` | 技能入口：四维模型、八条不变量、必问清单 | **Agent 第一份**，人也可以只读它 |
| `AGENTS.md` | 开工到收尾的执行顺序，防止 Agent 跳步 | Agent |
| `QUICKSTART-single.md` | 只发一首歌的最短路径 | 人 |
| `README.md` | 这份说明书 | 人 |
| `references/` | 16 篇手册：口径、计划、生产、填表、提交、验收、复盘 | Agent 按需读，人查细节 |
| `scripts/` | 11 个 PowerShell 门禁 + `cdp/` 里 8 个浏览器动作 | 人和 Agent 都跑 |
| `assets/` | 平台闭集、文件清单、中文词表、提示音、LOGO——脚本的常量都在这儿 | 脚本读，不手改 |
| `tests/` | 冒烟 343 项、样例生成器、打桩与真机 ffmpeg | 改完代码就跑 |
| `examples/` | 两份可直接改的配置、表单快照、清单样例、歌词模板 | 新手照抄 |
| `.gitignore` | 挡住账号配置、音频、`cache/`、`cdp-profile/`、`releases/` | git |
| `.gitattributes` | 全库统一 LF，二进制不打 diff | git |
| `LICENSE` | GPL-3.0 全文 | 分发时附上 |

两个目录只在你机器上生成、**永远不进仓库**：`cache/`（打包暂存、校验解压、下载中转，随时可删）与 `cdp-profile/`（浏览器登录态，删了要重新扫码）。

## 文档地图

- **入口**：[`SKILL.md`](SKILL.md)（模型与不变量）、[`QUICKSTART-single.md`](QUICKSTART-single.md)（最短路径）、[`AGENTS.md`](AGENTS.md)（Agent 顺序）
- **口径与身份**：`profile.md`、`artist-identity.md`、`release-planning.md`
- **生产**：`workflow.md`、`create-from-scratch.md`、`generation-capability.md`
- **填表与提交**：`upload-playbook.md`、`field-spec.md`、`cdp-channel.md`、`host-control.md`、`ui-automation-notes.md`、`legacy-uia-fallback.md`
- **验收与复盘**：`qc-checklist.md`、`qa-and-packaging.md`、`post-release.md`、`pitfalls.md`
- **样例**（`examples/`）：两份配置、表单快照、清单、歌词模板、生成简报

以上手册共 16 篇，都在 `references/`。

**版本变化**见 [Releases](https://github.com/EnjoyRising/Netease-Musician-Publish-Agent-Skills/releases)。

## 许可

**GPL-3.0**，全文见 [`LICENSE`](LICENSE)。Copyright (C) 2026 野比大熊。

可商用、可修改、可再分发；分发时须附许可证与源码、标注改动，**衍生版本同样以 GPL-3.0 开源**。不提供担保。

---

<p align="center">
  <sub>如果你也在用 AI 做音乐、又不想每次发歌都从零解释一遍——这份手册就是为此写的。</sub>
</p>
