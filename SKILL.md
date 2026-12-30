---
name: netease-musician-publish
description: 把音轨发布到网易云音乐人后台的通用作业手册。按用户口径配置文件（profile）填表、分批上传、QC 复核、签约提交、打包归档；支持单曲 / EP / 专辑 / 连续系列四种容器，支持已有成品、已有歌词草稿、从零创作三种素材来源，支持补发驳回曲目与审核中追加。当用户说要「发一首歌 / 发一张专辑 / 发一批歌到网易云音乐人」，或要补发、追加、整理归档已发布作品时使用。不用于下载歌曲、播放控制、歌单与评论运营。
version: 1.20.0
---

# 网易云音乐人 · 作品发布

把音轨变成平台上线的完整流程。**不要照抄任何一个人的口径**——口径来自配置文件，流程骨架才是通用的。

> 只发一首歌、想尽快跑通？直接看 `QUICKSTART-single.md`（一屏：六问 → 三条命令 → 9 个字段 → 提交），其余文档按需展开。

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
2. 曲风与语种：决定平台标签，发布后不好改。**曲风不要硬抛平台词表**：有歌词就先读歌词、按歌词给 2–3 个候选，且**永远把「自定义」放进同一组选项**，选了自定义再问一句要写什么——有歌词也可能不想用他的词。
3. AI 标注与工具：**这是两问，别拧成一问**。先问「在网易云音乐人里标不标 AI 作品」，标「否」就到此为止（工具栏留空，不写「非 AI」凑数）；标「是」再问工具，**选项固定三段：① 当前用的工具 → ② 平台下拉里展示的 AI 工具（逐项） → ③ 其他（自定义自由文本）**。页面会把上次用过的工具预选在第一项，那是默认值不是答案，落值前仍要一句确认。用户改主意改配置即可，不重来整个流程。
4. 授权类型：独家 / 非独家，各有什么代价。
5. **作品放哪儿**：桌面（`<用户桌面>\<RELEASE>`）、用户指定的绝对路径（`paths.mode: custom`），还是工作目录 `releases\`（`paths.mode: skill`）——三项都合法，由他选，别替他挑。**他已经有音频或歌词文件时跳过这一问**：文件就在那儿，直接用它现有的位置，这一问只服务于"要生成 / 从零建"的情形。**选自定义就必须由他给出地址**：不给地址就先停在这一问，不许自己编一个"看起来合适"的目录（`D:\Music`、桌面、当前工作目录都不算答案），也不许拿相对路径或占位符凑数；`check-config` 对 `mode: custom` 但 `root` 空/相对/占位符一律判 ERROR。见 `references/profile.md` §2.7。

**九个问项必须在上传前问完**（不是表单上现补）：歌曲类型、歌曲版本、是否 AI 作品、专辑类型、专辑版本、发行日期（三档：1 AI 帮忙填 / 2 用户自己填 / 3 不动默认），语种与曲风标签（两档：1 AI 帮忙填 / 2 用户自己填），收益页的会员包（三档：1 AI 选 / 2 勾选 / 3 不勾选；**仅原创非AI歌曲问**，AI 作品的收益页没有这个区块，不问）。平台会预填前六项，但预填不等于用户同意，**不许默认**；全部落配置 `fill` 块与 `defaults`（`references/profile.md` §2.5），选 1 的提交前要复述。**缺任何一项 `check-config` 判 ERROR，不许先开工后补问。** 选择框超时关闭**不等于**用户选了 1（AI 帮忙填）或 3（不动默认）：权益类（是否 AI 作品、发布时间、授权卡、会员包）缺答直接 **ERROR** 停住，非权益类（歌曲类型/版本、专辑类型/版本）可由 Agent 代填但要记进 `defaults.assumed_by_agent` 并在提交前逐项复述。**题干按三档写**：硬权益（是否 AI 作品、AI 协议、会员包）一直等、不写时限；发布时间写 120 秒 + 超时按「立即发布」；其余四个选择框写 120 秒 + 超时由 **AI 代填**并复述。选项标签用第二人称。**授权卡不属于"每次必问"**：配置里有值就沿用，只在缺值或用户要改时确认（§2.5.0）。**协议签署按「标不标 AI」分流**：标 AI 作品的《AI歌曲签约协议》在用户明示授权后可由 Agent 代签；不标 AI 的原创/授权声明必须用户本人签。见 `references/profile.md` §2.5.1。其余字段（署名、笔记文案）可按平台默认处理，但**提交前要复述一遍**给用户确认。**选填项同样必须逐项问用户三选一**——`ai`（Agent 起草、他点头）/ `custom`（他给值）/ `blank`（不填）**，写进配置的 `optional` 块；文件类与平台选择类不允许 `ai`。见 `references/profile.md` §2.5。采集方法与字段说明见 `references/profile.md`，配置样例两份：`examples/release.config.sample.json`（标 AI）与 `examples/release.config.non-ai.sample.json`（不标 AI）。

## 2. 动手之前：先确认"能不能动手"

填表是 GUI 活，**能不能点不取决于这套文档，取决于宿主**。开填之前过三项自检——**能枚举窗口、能截屏、能输入（含原生文件对话框）**：三项齐才走驱动模式；缺一项就转交接模式（产出可照做的清单 + 如实说明没做哪几步），**不许先填两首试试**。

**桌面也是用户选**（`automation.desktop`）：必须把两个选项一起摆出来——「1 = 你现在看的这个桌面（推荐，你能随时接管）；2 = 你另开一个桌面/虚拟机，我在那边操作」，**没有默认值，他没答就不开工**。选别处，先确认那个桌面能截图、能读窗口、他在旁边看得见，缺一条就回去问他。**绝不在后台新建桌面或隐藏会话**——后台跑不是能力，是风险。

**操作方式同样是用户选**（`automation.input`）：把几种碰法一次说清，按推荐位排序——**1 自动化**（页面里跑脚本直连，**推荐**：文件对话框都不弹，还能把表单读回 JSON 对账；代价是要调试端口、首次扫码一次）/ **2 控件**（读控件本身来点，不点坐标，很稳但拿不到结构化证据）/ **3 键鼠**（按坐标点，有些裁剪窗只能这样，可能点偏，每次点完回读）。**没有默认值，推荐只是排序**，他没答就不开工；选了 2 之后要升级到 1 也必须先问。见 `references/host-control.md` §4.5。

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

## 4. 八条不变量（任何形状、任何用户都成立）

1. **未提交的上传页只活在页面会话里**：不刷新、不关标签、不切到别的上传单。草稿箱容量有限（实测 10），不能当暂存区。
2. **批内一次填完，提交前统一 QC 一次**；不要「填一首回头查一首」——页面重渲染会重置字段。
3. **自动化回执不算证据**：以页面胶囊、控件值、截图为唯一依据。
4. **动作结果不确定时绝不重放**（`dispatch_status=uncertain` / `CONTEXT_CLOSED` / `ELEMENT_INVALID`）：先重绑窗口、只读确认页面，再决定。
5. **删源是最后一步**：压缩包完整性 + 条目数 + 抽样哈希三项通过，且用户同意，才允许删。
6. **每一步都留检查点**：容器 id、`form-dump.json`、成功页截图落到磁盘。断线恢复靠 `scripts/diff-form.ps1` 对账，不靠记忆（`references/upload-playbook.md` §8）。
7. **选择框类字段先问再做**：控件本身是 radio / select / 下拉面板 / 日期选择器、且平台已预填值的字段（歌曲类型、歌曲版本、是否 AI 作品、专辑类型、专辑版本、发行日期，以及情绪/场景/活动/关联 Beat 这些下拉），一律给三档选择框（1 AI 帮忙填 / 2 用户自己填 / 3 不动默认）再动手；语种、曲风标签是必填且无预填值，只问两档（1 AI 填 / 2 用户填）；收益页的会员包单独一问（1 AI 选 / 2 勾选 / 3 不勾选）。**「页面有默认值」不等于「用户同意」**，静默沿用算错，`references/profile.md` §2.5。
8. **听校默认不做**：歌词与演唱逐行一致无法机械核验，也不许用 ASR 自证。默认不安排人工听校（用户明确要才做，且这一步归他）；交付里不写「已核验 / 已听校」，也不拿 `verify-audio` 的数值冒充内容正确。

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
| `scripts/dump-form.ps1` | 填完一批、要留检查点时（**只对 CDP 通道有效**） | 当前页面，输出 `form-dump.json` |
| `scripts/diff-form.ps1` | 填完一批、断线恢复时（**没有 dump 就别假装跑过**） | `form-dump.json` + config + manifest |
| `scripts/cdp/*.ps1` | `automation.input=cdp` 时的底层动作：`open-page.ps1` 开标签+跳页+截图+报落点（**每次启动浏览器后的第一条**）、`cdp.ps1` 求值/跳转/截图、`click.ps1` 真鼠标点击、`setfile.ps1` 塞文件 | 调试端口 9222 |
| `scripts/package-release.ps1` | 验收通过之后 | `<RELEASE>\` |
| `scripts/prune-workdir.ps1` | **用户同意清缓存之后**，归档完成再跑 | `<RELEASE>\`（默认干跑，`-Apply -Yes` 才删） |
| `scripts/install-manifest.ps1` | 刚拿到或更新一份副本、每次打包前 | 目录树与 `assets/install-manifest.json` 对账 |
| `scripts/update.ps1` | **每次开跑前**静默查一次（`-MaxAgeHours 24`，24h 内不联网）；用户问「有没有新版」时 | 本地 `SKILL.md` ↔ GitHub 仓库 / 发布页；结论记在 `cache\update\state.json` |

CDP 那一组不是必选路径，只在用户选了「1 自动化」时才用；它换来的两件事是别的通道做不到的：**绕过原生文件对话框**（`setfile.ps1`）和**把表单读成 JSON**（`dump-form.ps1`）。用它有两个硬规矩：每次启动浏览器后的第一条命令是 `open-page.ps1 -ReuseBlank`（接管启动时那个 `about:blank` 占位页、按 id 锁定，一次运行只有一个标签），落到扫码页必须把窗口截图发到对话里请用户扫。代价与坑见 `references/cdp-channel.md`。

**参数与退出码不在这里抄**：唯一真相是每个 `.ps1` 的 comment-based help（`Get-Help ./scripts/check-config.ps1 -Full`）。本文只回答「什么时候该跑哪一个」——抄一份契约就等着它和脚本漂移。

`scripts/install-manifest.ps1` 是库+命令：默认按 `assets/install-manifest.json` 核对这份副本是否完整（解压中断会留下「看起来装好了」的空壳），`-Write` 重新生成清单，每条记 `path` + `bytes` + `sha256`（路径比对宽松、哈希比对严格：换行符不同的检出照样算完整，而 `update.ps1` 靠哈希判断哪个文件真变了）。归档只有 zip 一条路，不需要任何外部压缩工具；打包暂存与校验解压都落在技能目录的 `cache\`（`doctor` 会报这个目录能不能写）。中文词表在 `assets/tokens.json`，平台取值在 `assets/platform-enums.json`，脚本本身不许出现中文字面量。

**更新一份已有副本不需要用户重新下载**：`scripts/update.ps1 -Check` 同时读仓库（`SKILL.md` + 清单）和发布页，取两边较高的版本，打印差在哪些文件上，**只读不写**（这也是不带参数时的默认模式）。三条规矩：① **永不降级**——本地版本不低于远端时输出 `local ahead` 然后什么都不做（维护者本地改完还没 push 是常态，盲目同步会把机器回滚）；② 只动「装在 `<某目录>\.skills\<名字>` 里」的副本，路径里有 `.git`（目录或 worktree 的 `.git` 文件）直接 REFUSED 退 2；③ 仓库没变但发布页有 zip 时以 zip 的版本为准，因为 zip 是整包快照，还能反映删除与改名。发布页长期落后（例如仓库 1.18.1、最新 release 还停在 1.15.0）会被点出来：这时候「更新」其实会把用户降到旧版，先提醒作者补 release，再谈升级。读发布页失败时分三种输出，别把三种混成一句「没有」：`RELEASE v1.18.1 ...zip (280 KB)`（读到了）、`[no release page: this repo has published none]`（真的没发过，404，不用管）、`[unreadable: HTTP 504 Gateway Timeout]`（没读到，过会儿再查）。读仓库拿到 4xx（404 没这个文件、401 token 坏了）立刻停手不重试——「没有」是个答案，重复问三遍还是同一个答案；只有超时、连接被重置这类没拿到响应的情况才重试三次。这条重试不是锦上添花：冷启动的 DNS/TLS 握手曾经一次就吃满 25 秒，把一份完好的副本判成「不可达」。

`-Apply` 才写。它按清单**逐文件**从 raw 取，只下载哈希不同的那些（不展开 zip，所以不会整包覆盖）；顺序是「先把这批全下到 `cache\update\stage-<utc>\` 并逐个对清单哈希 → 再逐个备份到 `cache\update\backup-<utc>\` → 再逐个落位 → 落完再验一遍哈希」，任何一步失败就**整批回滚**到动手前的状态并退 2。所有写入都过 `Assert-Inside`（清单条目里的 `..` 不可能写到副本外面）；不碰 `cache\`、`cdp-profile\`（那是登录凭据）；上游删掉的文件只报 `ONLY-HERE`，要 `-Prune` 才删且先备份；`-Force` 只在「版本相同但文件不同」时解锁，**永远不解锁降级**。跑完必须接着 `install-manifest.ps1` + `doctor.ps1`，`-Apply` 自己不说"装好了"。

**什么时候提更新：一次运行只提一次，提在动手之前。**

`-Apply` 会替换 `scripts\` 下的脚本，但不动 `cdp-profile\`——登录态不会丢，代价是流程要重来。所以提示的位置只有一个：**还没开始干活的时候**。

1. **查**：每次开跑前跑 `update.ps1 -MaxAgeHours 24`。24 小时内查过就直接用 `state.json` 里的结论、不发请求，输出会标 `[cached]`。
2. **判**：退 4 才有得谈。先看 `skipped_versions` 里有没有这个版本——有就闭嘴，那是用户上次明确说「这次照旧」。
3. **提**：把一句话并进本来就要发的那条消息（"我要开始扫码了"），不要为更新单独发一轮再等回复。给出默认项：用户不答就按「照旧」继续。说过之后立刻 `update.ps1 -MarkPrompted <版本>`，同一版本不再提第二次；用户选跳过就再 `-MarkSkipped <版本>`。
4. **不动的场合**：扫码页已打开、等验证码、填表中、已提交等审核、`-Check` 退 0/2/3、`doctor` 报错（先修本地，更新替代不了自检）、用户说了「赶时间」。
5. **必须提的场合**：本地报错且指向脚本缺陷、major 版本跨越（1.x → 2.x，口径可能不兼容）。

`state.json` 落在 `cache\update\`，不进清单、不参与比较，删掉只是让下一次重新联网查一遍。查不到（退 3）**不记账**：留着「已查过」会让一次断网把整天的检查静音。

## 6. 字段：取值看数据，规则看一处

**字段的取值空间在 `assets/platform-enums.json`**（语种 / 曲风 / 情绪 / 场景 / 授权 / AI 工具，带抓取日期），字段说明在 `references/field-spec.md`，判断标准在 `references/qc-checklist.md`。这里只留三条最容易返工的：

- **歌手名不是昵称、也不是 ID**：后台会混着显示账号昵称、用户 ID 和艺人名，某些页面只显示用户 ID。真值取 `window.G_ARTIST_INFO`（`artistId` + `artistName`，后台每页都内联），兜底是艺人资料页的「艺人名」单元格，最后才是上传页署名胶囊。一条命令：`scripts/cdp/cdp.ps1 -EvalFile scripts/cdp/extract-artist.js`；`suspicious=true` 就先别填表。详见 `references/artist-identity.md`，别用 `/api/nuser/account/get` 的 nickname 当署名。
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
| 选了 CDP 但连不上 / 页面要求重新扫码 | `references/cdp-channel.md`：默认 profile 不开调试端口；换 profile 必掉登录态，**不是登录过期** |
| CDP 命令超时、截图只有半截窗口、点了没反应 | 多半连到了首次运行的「登录以同步」流程窗：`references/cdp-channel.md` §2.3，用 `open-page.ps1 -ReuseBlank` 重开并按 id 锁定 |
| 扫码页看不到二维码 | 窗口太窄把登录卡裁掉了：`cdp-channel.md` §2.1，用 `scripts/cdp/launch.ps1` 启动（按屏幕工作区算窗口），再看 `qr_in_viewport` 决定能不能请人扫 |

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

开工前先跑 `scripts/doctor.ps1`——一行一个依赖，标 `OK` / `WARN` / `FAIL` / `INFO`，退出码 `0` 可用（允许 WARN）、`1` 被阻断（PowerShell 低于 7）、`2` 仓库结构不对。把它输出的「有什么 / 缺什么 / 缺了会怎样」原样转述给用户，**逐项问要不要装**。四条铁律：

1. **安装 / 升级 / 重装之后，最后一步必须是 `doctor`**：先 `install-manifest.ps1` 算文件账（缺文件、旧版残留），再 `doctor.ps1` 算能力账（pwsh 版本、ffmpeg、`cache\` 可写、CDP 前提）。两个都过才算"装好了"；`doctor` 退非 0 就是没装完，不许开始发歌，也不许口头说"已安装"。**"装完了"这句话只能由 `doctor` 的输出支撑**，不能因为文件复制成功就说。用户问「有没有新版」时在同一轮里先跑 `update.ps1 -Check`：它退 4 才有得谈升级，退 0 而本地领先就直说"你的比线上新，不升"。
2. **不许静默安装**：装任何东西（包管理器、二进制、模型）都要先说用途、体积、装法，拿到同意再装。
3. **不许假装跑过**：依赖缺失时，对应脚本只能报「未实测」，不能把「语法检查通过」说成「功能验证通过」。
4. **不许绕过**：用户拒绝安装时，降级方案要明说（如手工核对时长、人工看图确认规格），不能默默跳过校验。

| 依赖 | 用来做什么 | 缺了会怎样 | 常见装法 |
| --- | --- | --- | --- |
| PowerShell 7+ | 跑 `scripts/*.ps1` | 5.1 读 GBK 会毁中文字面量，**这是唯一的硬阻断** | `winget install Microsoft.PowerShell` |
| ffmpeg（含 ffprobe） | **只在源是 mp3/m4a 时才需要**：`to-wav.ps1` 转码与响度/削波体检、`verify-audio.ps1` 规格校验。源是原生合规 wav 走 `-PassThrough`，两者都不用 | 只能手动转码并靠耳朵判断时长与音量，两个脚本都不可用 | `winget install Gyan.FFmpeg` 或手动解压后加 PATH |


**两套运行时别混**：脚本一律 pwsh 7；Windows PowerShell 5.1 只在「AX 点击失效、要加载系统 `UIAutomationClient` 补刀」时用（`references/legacy-uia-fallback.md`）。5.1 缺了不影响发歌。

**git 不在上表**：它是「维护/开源发布」工具，不是发歌运行时依赖。使用者只要拿到这些文件就能干活，**不需要装 git**——只有维护者迭代、或被要求 `git clone` 时才需要。

**CDP 通道也不需要装东西，但需要一个前提**：浏览器以 `--remote-debugging-port=9222` 启动、且用独立 `--user-data-dir`（常用 profile 上开不出这个端口）。启动统一用 `scripts/cdp/launch.ps1`——它按当前屏幕工作区算窗口尺寸、把 `--disable-sync --disable-extensions` 等参数定在一处、端口已在跑就什么都不启动，可以每轮无条件调用。这个 profile 是**登录凭据**，放 `<技能目录>\cdp-profile`——与 `cache\` 同级但**不属于** `cache\`：`cache\` 会被整片清，它不会；`install-manifest` 也已把它排除，不影响完整性核对。**首次用这个 profile 前先跑 `scripts/cdp/profile-bootstrap.ps1 -Apply`**（或直接 `launch.ps1 -Bootstrap`）：只写该 profile 的 `Default\Preferences` 与根目录 `Local State`，关掉「登录以同步 / 同步浏览数据 / 推荐设置」这类浏览器级提示，**不碰注册表、不影响用户日常的浏览器**。启动参数固定带 `--disable-sync --disable-extensions`——后者是因为机器上别的程序（如 Kimi 桌面端）会通过 `HKCU` 外部扩展指针，每次启动往 profile 里塞一个能读全站数据、能接管调试通道的扩展并弹提示；带这个参数就不装（详见 `references/cdp-channel.md` §2.5）。启动后第一条命令是 `scripts/cdp/open-page.ps1 -ReuseBlank -OsShot -Raise`（接管首屏那个 `about:blank` 占位页、按 id 锁定、页面图 + 整屏图各一张；启动参数里**不要**写业务地址，否则浏览器自己的提示会叠在业务页上，且会丢掉 id 锁定）；落到扫码页要**看整屏图 + `qr_in_viewport`** 确认二维码真的完整可见，再发到对话里请用户扫，`login: false` 才算登录成功。收尾时问用户删还是留——详见 `references/cdp-channel.md`、`references/host-control.md` §4.6。

自检结果写成一段话给用户，例如：「pwsh ✅、cache ✅、ffmpeg ❌（影响转码体检与规格校验）——要装 ffmpeg 吗？」不要逐条弹问，一次问清。

**开工前顺手验两件事，它们证明的东西不同**：

- `tests/run-smoke.ps1`（365 项断言,全在 `%TEMP%` 与技能 `cache\` 里跑）——**用打桩的假 ffmpeg** 验参数拼装、响度解析与判定，不碰真音频。所以**全绿只说明逻辑对，不等于真机可用**。
- `tests/run-real-ffmpeg.ps1`——装过 ffmpeg 才跑得动：真生成一段正弦、编码成 m4a、真转码、再用 ffprobe 验 `pcm_s16le / 44100 / 2ch`。没装 ffmpeg 时它退 2 并明说「真机链路未验证」，此时不许把转码能力说成已验证。

任何 FAIL 都先停下修，别带着坏工具发歌。
