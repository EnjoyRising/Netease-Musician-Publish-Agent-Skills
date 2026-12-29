<p align="center">
  <img src="https://img.shields.io/badge/Agent%20Skill-netease--musician--publish-1f6feb?style=for-the-badge" alt="Agent Skill">
  <img src="https://img.shields.io/badge/version-1.18.1-2ea043?style=for-the-badge" alt="version 1.18.1">
  <img src="https://img.shields.io/badge/tests-298%20passed-2ea043?style=for-the-badge" alt="298 tests">
  <img src="https://img.shields.io/badge/PowerShell-7%2B-5391FE?style=for-the-badge" alt="PowerShell 7+">
  <img src="https://img.shields.io/badge/license-GPL--3.0-blue?style=for-the-badge" alt="GPL-3.0">
</p>

<h1 align="center">网易云音乐人 · 作品发布 Agent Skill</h1>

<p align="center">
  把「发一首歌」从口头传授，变成一套<strong>可校验、可交接、可复用</strong>的作业系统。<br>
  <sub>Profile-driven publishing for NetEase Cloud Musician — config as data, scripts as gates, docs as the map.</sub>
</p>

---

<p align="center">
  <img src="assets/logo.png" width="100%" alt="Netease Musician Publish">
</p>

## 这是什么

一套「文档 + PowerShell 脚本」的 Agent 技能包：让 AI 在你的**真实音乐人账号**上，按**你的口径**把音轨发上线——填表、上传、QC、签约、归档。没有服务端，不联网，不需要交出账号。

| 设计 | 含义 |
| --- | --- |
| **口径是数据** | 曲风、语种、授权、AI 标注这些人人都不同的值只存在 `release.config.json`，仓库里全是 `<占位符>` |
| **门禁是脚本** | 配置、素材、表单、归档四道闸，任一不过就不许往下走 |
| **平台事实带日期** | 词表与页面判据来自实测并标注抓取日；改版按判据重取，不硬抄坐标 |
| **人机边界写死** | 验证码、签约授权、听校默认归人；宿主没截图/输入能力就转交接，绝不硬填 |

已在真实账号上跑过：单曲、EP、批量专辑、分期系列、驳回补发、审核中追加、AI 作品签约。

## 60 秒上手

```powershell
pwsh ./scripts/doctor.ps1             # 环境自检：有什么、缺什么、缺了会怎样
pwsh ./scripts/install-manifest.ps1   # 副本完整吗（解压中断会留下"看起来装好了"的空壳）
pwsh ./tests/run-smoke.ps1            # 逻辑自测，298 项
```

**装完必须跑 `doctor`**：`install-manifest` 只算文件账（缺文件、旧版残留），`doctor` 才算能力账（pwsh ≥7、ffmpeg、`cache\` 可写、CDP 前提）。两个都过才算装好；`doctor` 退非 0 就先修，别往下发歌。

只发一首歌？走 [`QUICKSTART-single.md`](QUICKSTART-single.md)：六问 → 三命令 → 九个字段 → 提交 → 交代。

## 安装与升级

**安装**：把仓库放进 Agent 的技能目录（如 `.claude/skills/netease-musician-publish/`），或把根目录直接交给能读文件的 Agent。没有构建步骤。

没装 git 也能装（Windows 上 `git --version` 报 not recognized 是常态）：页面点 `Code → Download ZIP`，解压后把**里层**目录拖进技能目录并改名 `netease-musician-publish`。

**升级**：

```powershell
pwsh ./scripts/update.ps1 -Check   # 只读：退 4 才有新版；退 0 且显示 local ahead 说明你比线上新
pwsh ./scripts/update.ps1 -Apply   # 按清单逐文件下载 → 备份 → 落位，失败整批回滚
```

`-Apply` **永不降级**，只认 `.skills\<名字>` 形状的副本（含 `.git` 的目录直接拒绝），不碰 `cdp-profile\`（登录凭据）与 `cache\`。不想用它也行，手动路线照旧：删旧目录再解压。哪条路都必须以 `install-manifest` + `doctor` 收尾。

## 流程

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
| 0 口径 | 五项必问 + 选填三态，落盘并校验 | 通过校验的 `release.config.json` | `references/profile.md` |
| 1 计划 | 定容器、数量、日程、批次、命名 | 一页计划卡 | `references/release-planning.md` |
| 2 生产 | 取素材 → 生成（先探能力）→ `to-wav` 体检 | 合格 WAV + 歌词 txt | `references/workflow.md` |
| 3 填表 | 分批入队，逐字段按 profile 填 | 填完的上传单 | `references/upload-playbook.md` |
| 4 提交 | 笔记 → 授权 → 协议 → 验证码 | `publishsuccess` | 同上 §6 |
| 5 验收 | 对账 → QC → 打包 → 三步校验 → 按需清理 | `<RELEASE>.zip` + 报告 | `references/qa-and-packaging.md` |

四维（容器 × 音轨数 × 素材来源 × 日程）任意组合都成立，**流程五步恒定**。

## 命令

参数与退出码以每个脚本的 `Get-Help -Full` 为准，这里只回答「什么时候跑哪个」。

| 脚本 | 什么时候跑 | 关键能力 |
| --- | --- | --- |
| `doctor.ps1` | 开工第一步 | 逐项 `OK/WARN/FAIL` + 一句「缺了会怎样」；`-Json` |
| `install-manifest.ps1` | 拿到副本、打包前 | 对数 `expected/present/missing/extra`；`-Write` 重生成（含 `sha256`） |
| `update.ps1` | 问「有没有新版」 | `-Check` 只读比对仓库 + 发布页；`-Apply` 逐文件写入、失败回滚；永不降级 |
| `check-config.ps1` | 口径落盘后、填表前 | 必填键、占位符、枚举与平台词、歌词行数、容器一致性、AI 与工具互斥 |
| `build-manifest.ps1` | 素材收齐后 | 两种目录布局；中英双语歌词头；输出 `manifest.csv` + `.json` |
| `to-wav.ps1` | 收到音频后 | 转码 + 响度/真峰/削波；`-Apply` 归一；`-PassThrough` 原生 WAV 免转码 |
| `verify-audio.ps1` | 转码之后 | 批量验 `pcm_s16le / 44100 / 2ch / 时长` |
| `dump-form.ps1` / `diff-form.ps1` | 填完一批、断线恢复 | 读回真实表单 → `form-dump.json`；再与配置逐字段对账 |
| `package-release.ps1` | 验收通过后 | 合并 → 打 zip → 三步校验（完整解压 / 条目数 / 抽样哈希） |
| `prune-workdir.ps1` | 你同意清缓存后 | 默认干跑；`-Apply -Yes` 才删；永不碰 `tracks\` 与封面 |
| `cdp\*.ps1` | 走 CDP 通道时 | `profile-bootstrap` 关提示、`open-page` 开页+截图+报落点、`cdp`/`click`/`setfile` 求值与真点击 |

**退出码**：`0` 可用（允许 WARN）｜`1` 发现问题或被阻断｜`2` 输入不可用（先补齐，别绕过）｜`3` 只有 `check-config -FailOnWarn` 会返回（能用但带警告）。

## 配置：`release.config.json`

**放在仓库之外**（含账号信息，别提交）。默认 `<LIB_ROOT>\.ncm\release.config.json`。

| 键 | 说明 |
| --- | --- |
| `artist` / `account.verified` / `account.ai_agreement_accepted` | 署名；是否已认证（唯一决定能不能发）；是否已签 AI 协议 |
| `defaults.language` / `defaults.genre` | 平台词：写「华语」会被拦，要写「国语」；曲风 ≤2 |
| `defaults.ai_work` / `defaults.ai_tool` | 标不标 AI 由你定；标了才填工具 |
| `defaults.license` / `expected_lyric_lines` | 授权类型；实际演唱行数，与 txt 交叉核对 |
| `release.unit` / `name` / `cover` / `schedule` | 容器（单曲/EP/专辑/系列）、名称、封面、日程 |
| `tracks[].title` / `wav` / `lyrics` | 每首的曲名、音频、歌词；`mood` / `scene` 可选（各 ≤3） |
| `paths.mode` / `root` | 作品放你的目录（`custom` 必须给绝对路径）还是技能目录 `releases\` |
| `automation.desktop` / `input` / `browser` | 桌面、操作方式、浏览器——**由你选，无默认值**，推荐 `cdp` |

`optional.*` 有 13+ 个选填项，每项三态：`ai`（Agent 起草、你点头）/ `custom`（你给值）/ `blank`（不填）。文件类与平台选择类禁止 `ai`。两份可直接改的样例：[标 AI](examples/release.config.sample.json)、[不标 AI](examples/release.config.non-ai.sample.json)。

**平台词表**（实测，抓取日 2026-12-29，存在 [`assets/platform-enums.json`](assets/platform-enums.json)）：

| 字段 | 取值 | 上限 |
| --- | --- | :-: |
| 语种 | 国语 | 1 |
| 曲风 | 流行 Pop / 民谣 / 电子 Electronic | **2** |
| 情绪 | 狂欢 / 热血励志 / 活力 / 欢快 / 甜蜜 / 自信 / 浪漫 / 放松 / 治愈 / 思念 / 平静 / 孤独 / 悲伤 / 苦情 / 抑郁 | **3** |
| 场景 | 学习 / 约会 / 夜晚 / 工作 / KTV / 助眠 / 小酒馆 / 运动 / 驾车 / 游戏直播 / 清晨 | **3** |
| 授权 | 独家授权（3 年）/ 非独家永久授权 | 1 |

**平台的词不是你的词**：「非独家」要写「非独家永久授权」，「怀旧 / 通勤 / 深夜」在闭集里根本不存在。`check-config` 会在填表前拦下，别绕过它。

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
- **登录态也不在作品目录里**：CDP 通道的浏览器 profile 在 `<技能目录>\cdp-profile`，与 `cache\` 同级但**不属于** `cache\`——`cache\` 可整片清，它不能（删一次就得重新扫码）。
- 归档**只用 zip**：不需要任何压缩工具，校验方式是完整解压 + 条目数 + 抽样哈希。

## 七条不变量

1. **未提交的上传页只活在页面会话里**：不刷新、不关标签、不切别的上传单；草稿箱容量有限（实测 10），不能当暂存区。
2. **批内一次填完，提交前统一 QC 一次**；不要「填一首回头查一首」——重渲染会重置字段。
3. **自动化回执不算证据**：以页面胶囊、控件值、截图为唯一依据。
4. **动作结果不确定时绝不重放**：先重绑窗口、只读确认，再决定。
5. **删源是最后一步**：三步校验通过且你同意，才允许删。
6. **每一步留检查点**：容器 id、`form-dump.json`、成功页截图落盘，恢复靠对账不靠记忆。
7. **听校默认不做**：也不许用 ASR 自证；`verify-audio` 的数值不等于内容正确。

## 环境依赖

| 依赖 | 用在哪 | 缺了会怎样 |
| --- | --- | --- |
| **PowerShell 7+** | 全部脚本 | 5.1 读 GBK 会毁中文字面量，**唯一硬阻断** |
| ffmpeg / ffprobe | **仅当源是 mp3/m4a**：转码体检与规格校验 | 只能手动转码；两个脚本不可用。原生合规 WAV 走 `-PassThrough`，两者都不需要 |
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
**没装 ffmpeg 能发歌吗？** 能。原生导出 44.1 kHz / 16 bit / 立体声 WAV 走 `-PassThrough` 逐字节拷贝。
**能一个月的歌一次发完吗？** 可以，但建议按 `release.batch_size` 分批（常用 10）：会话脆弱、验证码有限，批次太大失败成本高。
**账号信息会上传吗？** 不会。配置在仓库之外，脚本只读本地文件。
**页面改版了怎么办？** 按「判据」而不是「坐标」执行；结构真变了，`dump-form` + `diff-form` 会第一时间暴露差异。
**支持别的平台吗？** 不支持。这是网易云音乐人的实测手册，字段与流程不能套用。

## 实测状态

| 项目 | 状态 | 说明 |
| --- | :-: | --- |
| `check-config` | ✅ | 占位符、别名（华语→国语）、闭集外词、歌词行数不符，全部实测拦下 |
| `build-manifest` / `verify-audio` / `diff-form` | ✅ | 两种布局、缺 WAV、规格与时长、字段级对账（一致 / 不符 / 缺曲目 / 标签差异） |
| `to-wav` | ⚠️ | 逻辑已测（打桩 ffmpeg）；真机跑 `tests/run-real-ffmpeg.ps1` |
| `dump-form` + `cdp\*` | ✅ | 对真实上传页跑通；换机需自备调试端口与登录态 |
| `package-release` / `prune-workdir` | ✅ | 三步校验与删源门禁正反两面；清理默认干跑 |
| `run-smoke` | ✅ 298/298 | **打桩 ffmpeg**：验的是逻辑，不是真机 |
| 专辑曲目排序 / 人工听校 | ⚠️ / 默认不做 | 后台拖拽排序未取证；听校无法机械核验，交付不写「已核验」 |

## 文档地图

- **入口**：[`SKILL.md`](SKILL.md)（模型与不变量）、[`QUICKSTART-single.md`](QUICKSTART-single.md)（最短路径）、[`AGENTS.md`](AGENTS.md)（Agent 顺序）
- **口径与计划**：`profile.md`、`release-planning.md`
- **生产**：`workflow.md`、`create-from-scratch.md`、`generation-capability.md`
- **填表与提交**：`upload-playbook.md`、`field-spec.md`、`cdp-channel.md`、`host-control.md`、`ui-automation-notes.md`、`legacy-uia-fallback.md`
- **验收与复盘**：`qc-checklist.md`、`qa-and-packaging.md`、`post-release.md`、`pitfalls.md`
- **样例**（`examples/`）：两份配置、表单快照、清单、歌词模板、交接单

以上手册共 15 篇，都在 `references/`。

## 变更记录

每个版本只留重点；更细的过程见对应版本的 commit 与 Release 说明。

| 版本 | 重点 |
| --- | --- |
| 1.18.1 | **按实跑反馈修补更新器 + README 重写**：`-Apply` 在上游清单与文件不一致时明确报「upstream is inconsistent，未写入任何内容」，不再让人误判成本地问题；下载失败按文件报错并退避重试 3 次（此前一次网络抖动会打断整批）；「同版本不同文件」的判词改为同时给出两种成因（未升版 / 上传不全）。README 从 391 行压到 240 行并加入 LOGO 与流程图；冒烟 298 项 |
| 1.18.0 | **副本可自更新**：新增 `update.ps1`，`-Check` 只读比对仓库 + 发布页、`-Apply` 逐文件写入失败整批回滚，**永不降级**、只认 `.skills\<名字>` 形状的副本；清单每条补 `sha256`；`doctor` 纳入新脚本 |
| 1.17.6 | 截图不再抢焦点：`-OsShot` 只在显式 `-Raise` 时置前，未置前时用 `os_shot_in_front` 标注可信度 |
| 1.17.5 | 三条边界写进文档：不换内核、不处理账户头像、不动设备 |
| 1.17.4 | 三处「看着成功其实没成功」：按窗口矩形抓图、置前结果校验、二维码轮询到真渲染；修 `Preferences` 写入位置；`--disable-extensions` 挡外部扩展 |
| 1.17.3 | 一次运行只有一个标签：`open-page.ps1 -ReuseBlank` 接管 `about:blank` 并锁 target id |
| 1.17.2 | 治理浏览器自带提示（`profile-bootstrap.ps1`）；承认 `Page.captureScreenshot` 拍不到浏览器 UI，扫码前改看窗口图 |
| 1.17.1 | 「装完了」的最后一步固定是 `doctor` |
| 1.17.0 | CDP 会话按 target id 而非网址锁定；新增 `open-page.ps1`；扫码页必须发图并确认窗口够宽；`paths.mode: custom` 必须用户给路径 |
| 1.16.0 | 歌词表头计数修正；`diff-form` 扩到 v2；新增 CDP 通道与 `dump-form`；真实 UI 校正上传手册 |
| 1.15.0 | 首个开源版：四维组合的通用流程、9 个命令、14 篇手册、217 项冒烟 |

## 许可

**GPL-3.0**，全文见 [`LICENSE`](LICENSE)。Copyright (C) 2026 野比大熊。

可商用、可修改、可再分发；分发时须附许可证与源码、标注改动，**衍生版本同样以 GPL-3.0 开源**。不提供担保。

---

<p align="center">
  <sub>如果你也在用 AI 做音乐、又不想每次发歌都从零解释一遍——这份手册就是为此写的。</sub>
</p>
