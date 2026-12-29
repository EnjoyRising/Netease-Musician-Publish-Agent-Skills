# 网易云音乐人 · 作品发布 Agent Skill

> 给 Agent 用的作业手册：把音轨发到网易云音乐人后台——按用户口径填表、分批上传、QC、签约、打包归档。单曲 / EP / 专辑 / 系列都能跑，成品 / 草稿 / 从零创作都能接。

**A skill for publishing music to NetEase Cloud Musician: profile-driven form filling, batched upload, QC, contract sign-off, and packaging.**

在真实音乐人账号上跑过：单曲、EP、批量专辑、分期系列、驳回补发、审核中追加、AI 作品签约。

## 是什么

一套「文档 + PowerShell 脚本」的技能包，没有服务端、不联网、不需要账号密码入库：

- **口径是数据**：曲风、语种、授权、AI 工具这些因人而异的值只存在 `release.config.json` 里，仓库里全是占位符。
- **标不标 AI 由用户定**：`examples/release.config.sample.json`（AI 作品）与 `examples/release.config.non-ai.sample.json`（非 AI 作品）各一份，两条路都能走完整流程。
- **门禁是脚本**：`check-config` 拦配置，`build-manifest` 拦素材，`diff-form` 对账，`package-release` 三步校验后才许删源。
- **平台事实写在文档里**：哪些字段会条件渲染、协议怎么才算解锁、词表里到底有哪些词，都来自实测并标了日期。

## 怎么装

把仓库放进 Agent 的技能目录即可（Claude Code：`.claude/skills/netease-musician-publish/`），或直接把根目录交给能读文件的 Agent。没有安装步骤、没有构建。

**装完先验一次完整性**：`pwsh ./scripts/install-manifest.ps1` 会拿 `assets/install-manifest.json` 对数（expected / present / missing / extra）。解压被打断时目录会「看起来装好了」——顶层在、几个 references 在、缺的那几个要到很久以后才表现为「脚本找不到」。它的输出读到 `missing: 0` 才算装完；**更新版本前先删掉旧目录再解压**，不要覆盖合并——覆盖合并后旧版本残留的文件会被报成 `unexpected file(s)`，和处理半解压一样：删目录、重解压。`scripts/doctor.ps1` 里 `layout:install` 那一行就是同一项检查。

**依赖**：PowerShell 7+（必需）。`ffmpeg`/`ffprobe`（转码与规格校验）**只在拿到 mp3/m4a 时才需要**：源能原生导出 44.1 kHz / 16 bit / 立体声 WAV 的，走 `to-wav -PassThrough` 逐字节拷贝，不用 ffmpeg、也不用 ffprobe（规格与时长由脚本读 RIFF 头自己核）。**归档只用 zip**：不需要任何压缩工具，`package-release` 的暂存与校验解压都落在技能目录的 `cache\`，删掉不影响任何作品。**git 不是运行时依赖**，只有维护或推送仓库的人才需要。

## 一条快速开始

```powershell
./scripts/doctor.ps1                                                        # 缺什么、缺了会怎样、cache 能不能写
./scripts/install-manifest.ps1                                              # 这份副本是否完整（missing: 0）
./scripts/check-config.ps1 -Config '<LIB_ROOT>\.ncm\release.config.json'    # 退 2 就别填表
./scripts/build-manifest.ps1 -Root '<RELEASE>\tracks'
./tests/run-smoke.ps1                                                       # 逻辑层：打桩 ffmpeg，不碰真音频
./tests/run-real-ffmpeg.ps1                                                 # 真机层：装了 ffmpeg 才有意义
./scripts/prune-workdir.ps1 -Release '<RELEASE>'                            # 用户同意清缓存后：默认干跑，-Apply -Yes 才删
```

只发一首歌，直接看 `QUICKSTART-single.md`。每个脚本的参数与退出码以它自己的 help 为准（`Get-Help ./scripts/check-config.ps1 -Full`），README 不抄第二份。

## 实测状态（如实标注）

| 项目 | 状态 | 说明 |
| --- | --- | --- |
| `check-config` | ✅ | 占位符 / 别名（华语→国语）/ 闭集外词（怀旧）/ 歌词行数不符，全部实测拦下 |
| `build-manifest` | ✅ | 子目录与平铺两种布局、缺 wav、`-Config` 交叉核对 |
| `to-wav` | ⚠️ 逻辑已测，真 ffmpeg 未测（`-PassThrough` 免转码路径已用真 wav 验过） | 用假 ffmpeg 验了参数拼装、响度解析与四种判定；真机跑 `tests/run-real-ffmpeg.ps1`（本机无 ffmpeg，故本仓库未标真机通过） |
| `verify-audio` | ✅ | 由另一位使用者在装了 ffprobe 的机器上双向验证 |
| `diff-form` | ✅ | 一致 / 字段不符 / 缺曲目 / 多曲目 / 行数不符 |
| `package-release` | ✅ | 单一 zip 格式，三步校验（完整解压 / 条目数 / 抽样哈希），删源门禁正反两面；暂存与校验解压走 `cache\`，跑完不留残渣 |
| `prune-workdir` | ✅ | 默认干跑；`-Apply` 缺 `-Yes` 退 2；`tracks\` 无 wav 退 2；`-IncludeCache` 连技能 `cache\` 一起报；实测只删过程目录，wav 与封面保留 |
| `install-manifest` | ✅ | 完整副本 0 缺；半解压副本退 2；旧版本残留会报 `unexpected file(s)` |
| `run-smoke` | ✅ 217/217 | **打桩 ffmpeg**，验的是逻辑不是真机；只写 `%TEMP%` 与技能目录 `cache\` |
| `run-real-ffmpeg` | ⏭️ 本机未跑 | 真生成正弦 → aac → 真转码 → ffprobe 验 `pcm_s16le/44100/2ch`；无 ffmpeg 时退 2 并明说未验证 |
| GUI 上传段 | 手册，非代码 | 依赖宿主的桌面自动化能力（窗口枚举 / 截屏 / 输入）；**能力判定与桌面、浏览器选择见 `references/host-control.md`**，缺能力就转交接模式 |
| 专辑曲目排序 | ⚠️ 未取证 | 后台能否拖拽排序没验证过，文档不写操作步骤 |
| 人工听校 | 默认不做 | 歌词与演唱逐行对齐无法机械核验，也不许用 ASR 自证；默认不安排，用户要才交回给他。交付里不写「已核验」，`verify-audio` 只验采样率 / 声道 / 时长 |

## 推到 GitHub（只给维护者）

```powershell
git init; git add .; git commit -m "feat: netease musician publish skill v1.15.0"
git branch -M main
git remote add origin https://github.com/<YOUR_NAME>/netease-musician-publish.git
git push -u origin main
```

推之前确认：`.gitignore` 生效（音频、压缩包、`release.config.json` 都不入库），没有真实艺人名 / albumId / 手机号。

## 变更记录

| 版本 | 改了什么 |
| --- | --- |
| **1.15.0** | **版本编号改到这里**：自此本技能用 `1.15.0` 这套编号（此前是 `2.x`），下面 2.x 各行是旧编号下的历史记录，保留备查。同时做了一次完整性体检：修掉 `profile.md` §1 标题写「四项必问」而表里有五条、`host-control.md` §4.5 标题写「四通道」而实际是三种碰法 + 交给人这两处标题与内容不一致；新增 smoke 第 34 组 7 条文档自洽断言（标题与条数对得上、`SKILL.md` 版本号与 README 最新一行一致、references 无空文件、`platform-enums` 选填表还在），共 217 项 |
| 2.18.0 | **桌面和操作方式都改成用户选，Agent 不许替他定**：`automation.desktop` 新键（`current` / `other`，缺 WARN「去问用户」、`other` 另给一条"选别处必须能截图/读窗口/他看得见，绝不自建桌面"的 WARN、非法值 ERROR 退 2）；`automation.input` 的缺省语从"默认按 controls"改成"去问用户"，文档里所有「默认第 1 条」清掉；`host-control.md` §2 / §4.5、`profile.md` §2.6、`SKILL.md` §2、QC A0、QUICKSTART 第 0 步、两份示例配置全部同步成"两个选项都摆出来、没答不开工"；smoke 新增第 33 组 15 条（桌面四态 + 三通道改名 + 五处文档断言），并把第 26 组那条过时的 `defaults to controls` 断言改成 `ask the user`，共 217 项；顺带修掉 `install-manifest` 用 8.3 短名切相对路径会切错、把整棵树报成 `EXTRA lish/...` 的真 bug（先展开长名再切，切不上直接报错） |
| 2.17.0 | **归档只留 zip，缓存收进技能目录**：删掉 `-Format 7z` / `-SevenZip` / `-ZipFallback` 与 `scripts/find-7z.ps1`（连同 doctor 的 7z 行、smoke 里 12 条跳过项、文档里所有 7z 段落），打包只剩 zip 一条路，校验仍是完整解压 + 条目数 + 抽样哈希；新增技能目录 `cache\` 作为唯一暂存区（`package-release` 的 `pack-*` / `verify-*` 不再落 `%TEMP%`，`-CacheDir` 可改），`doctor` 报它能不能写、`prune-workdir -IncludeCache` 能连它一起报；`paths.cache` 新键（缺 WARN、相对路径 ERROR）、`.gitignore` 与 `install-manifest` 跳过 `cache/`；smoke 重排 4–8 组并新增第 31 组 10 条（7z 清零 + 缓存校验），共 195 项 |
| 2.16.0 | **作品目录由用户选**：新增 `paths` 块——`mode: custom`（用户自给绝对路径）或 `mode: skill`（放进技能目录的 `releases\`，配置在 `releases\.ncm\`）。`check-config` 校验：缺块 WARN（问一句）、mode 非法 ERROR、custom 缺 root / 占位符 / 相对路径 ERROR、skill 又填 root WARN。配套：`install-manifest` 跳过 `releases`（否则作品会被算成 extra），`.gitignore` 加 `releases/`，重打包记得 `/XD releases`；profile 新增 §2.7、字段表与片段，SKILL §1 第 5 问、QUICKSTART 第 6 问、workflow、qa、QC A0、两份样例同步；smoke 加第 30 组 10 条，共 194 项 |
| 2.15.1 | **doctor 的 ffmpeg 行改成条件式**：原来一口咬定「to-wav.ps1 and verify-audio.ps1 unusable」，在有了 `-PassThrough` 之后是错的。现在缺 ffmpeg 时写「transcode path off … Not needed when every source is a native wav」，缺 ffprobe 时写「原生 wav 的 rate / channels / bits / duration 已由 `-PassThrough` 报出，其他格式仍算未验证」；README 依赖行同步为「只在拿到 mp3/m4a 时才需要」；smoke 加 2 条（缺 ffmpeg 时必须指向 pass-through 替代），共 184 项。 |
| 2.15.0 | **浏览器也由用户选**：原来写的是「已安装且已登录优先」——口吻像 Agent 替用户定。改为 `references/host-control.md` §4 重写：先枚举这台机器上装了哪些、哪个已登录，把「已安装且已登录」那个放**推荐位**，但选哪个由用户定，选完落 `automation.browser`（自由文本）；要装新的才给 Edge / Chrome / Firefox 候选表并说明代价，装完他自己登录。新增三条禁令（不许以「更标准」为由换掉他选的、不许未经同意装、不许换了不说）。`check-config` 新增 `automation.browser` 校验：缺 WARN（问一句）、占位符 ERROR、有值 OK；profile 新增 §2.7、字段表与配置片段，SKILL §2、QC A0、两份样例同步；smoke 加第 29 组 8 条，共 182 项 |
| 2.14.0 | **原生 WAV 免转码**：新增 `to-wav.ps1 -PassThrough`——源已是 `pcm 16-bit / 44100 / 2ch` 时只拷字节进 `tracks\<TITLE>\`，不重采样、不滤波、完全不需要 ffmpeg（脚本用纯 PowerShell 读 RIFF 头核规格与时长）；混入 mp3/m4a 时退 2 并在 HINT 里说明，绝不悄悄当作无损；该路径不测响度，SUMMARY 明写 `loudness NOT measured`。文档同步 generation-capability（「能导出 WAV 更好」进硬指标表、样片第 4 步）、workflow（转码前先看源格式）、SKILL 脚本地图与依赖行、qa、QC A1、pitfalls（mp3→wav 不是无损）；smoke 加第 28 组 10 条，共 174 项 |
| 2.13.0 | **AI 标注与 AI 工具拆成两问、选项固定三段**：旧问法「这首歌不标 AI 作品，用哪个工具？」本身是拧的——标注与否是作品属性（`ai_work`），工具是标「是」之后才有的下一问。改为先问「在网易云音乐人里标不标 AI 作品」，标「否」即止（工具栏留空、不写「非 AI」）；标「是」再问工具，选项顺序固定为 **① 当前用的工具 → ② 平台下拉里展示的 AI 工具（逐项） → ③ 其他（自定义自由文本）**。`platform-enums.json` 的 `ai_tool` 新增 `choice_order` 并用 `note` 写明顺义，profile 拆成第 4/5 条（含三段顺序表）、field-spec AI 工具行、upload-playbook、SKILL §1-3、QUICKSTART 第 1 问、QC A2、pitfalls 各同步；smoke 加第 27 组 9 条，共 164 项 |
| 2.12.1 | **7z 彻底降为可选项**：`doctor` 的 7z 行从 `WARN not found -> packaging falls back to zip` 改为 `INFO not needed`（zip 是默认，只有 `-Format 7z` 才要它），借用别家副本的提示也改成「只影响这条可选路径」；README 依赖行同步为「7z 不必装」 |
| 2.12.0 | **操作通道由用户选**：新增 `automation.input`（`controls` 控件动作+键盘 / `pointer` 允许坐标兜底 / `cdp` 页面脚本直连），`check-config` 校验（缺块 WARN、非法值 ERROR、`pointer` 提示「每次点击后回读」、`cdp` 提示「先确认调试端口」）；`host-control.md` 新增 §4.5 四通道对照表 + 固定问法 + 「不许自己悄悄升级」规则；profile §2.6 与配置片段、SKILL §2、upload-playbook、QC、pitfalls 同步；smoke 加第 26 组 11 条，共 155 项 || 2.11.0 | **入口 URL 实测修正**：音乐人后台正确入口是 `https://music.163.com/musician/artist/home`；`/st/musician/artist/home`（多一层 `/st/`）实测 404，曾被误判成「账号未入驻」。新增 upload-playbook §1.0「入口 URL（实测，别自己猜）」、preflight 表加「404 / 空白页 = URL 猜错」一行，pitfalls 与 SKILL §7 各加一条；入驻判据改为看页面元素（左侧「发布作品」+ 作品管理有列表，实测账号 346 首），不再由 URL 推断 || 2.10.0 | **听校默认不做、署名二选一、归档默认 zip**：`workflow.md §5.1` 从"硬闸门"改为"默认不做、用户要才交回"，交付不再写「已核验 / 已听校」；profile 第 5 问改为「歌手署名：1 不修改 / 2 自定义」，配 `defaults.artist_mode`（`keep`/`custom`）+ `artist_custom`，`check-config` 校验（缺 WARN、非法 ERROR、custom 无名字 ERROR、keep 带名字 WARN）；`package-release` 新增 `-Format`（默认 `zip`），显式 7z 却找不到 binary 时退 2 而不是偷偷降级；qa/packaging、release-planning、workflow、field-spec、upload-playbook、QC、SKILL 同步；smoke 加第 23 组（默认 zip + 7z 不降级）与第 24 组（署名三态 + 文档事实），共 155 项 || 2.9.0 | **选填项逐项三选一（AI 填充 / 自定义 / 不填）**：`assets/platform-enums.json` 新增 `optional_fields`（7 条，带 `type` 与允许的 `modes`），`check-config.ps1` 新增 `optional` 块校验——缺整个块只 WARN（一次提醒「全留空，请与用户确认」）、mode 缺失/非法 ERROR、`custom` 无值或占位 ERROR、`blank` 带值 WARN、`ai` 带值 WARN、文件类与平台选择类用 `ai` 直接 ERROR、未取证字段名 WARN。规则：文本类（主创说/别名）可 `ai`，Agent 只起草、用户点头后才填；文件（伴奏/原创证明/素材）与平台选择（活动/关联 Beat）只许 `custom`/`blank`——造不出真实素材，也不该替用户投活动。profile 新增 §2.5 采集小节与"一张表逐项打勾"问法，field-spec §8 加「可用的处理」列，upload-playbook / QC A4.6 / pitfalls / SKILL §1 / 两份样例配置同步；smoke 155 项 |
| 2.8.0 | **收尾先问再动手 + 上一轮真机取证回写**：提交后主动问「要不要归档」「要不要清缓存」，清理只走新增的 `scripts/prune-workdir.ps1`（默认干跑、`-Apply -Yes` 才删、`tracks\` 无 wav 直接拒绝）。`to-wav` 输出改为 `tracks\<TITLE>\<TITLE>.wav`（新增 `-Flat` 给试听副本），修掉贴错一层路径的「找不到文件」。`platform-enums.json` 增 `max_select`（曲风 2 / 情绪 3 / 场景 3）并由 `check-config` 强制；AI 工具备注写明「共 10 项、无豆包」；field-spec 选填组扩成 7 项带取值/上限/后果并注明「实测至少 13 项」；ui-notes 补 secondary action、误点串行、标签搜索、长表单虚拟化、30% 是文案、协议容器滚动、错误框置灰；smoke 109 项 |
| 2.7.0 | **AI 工具也必须用户确认，不沿用页面预选**：下拉首项是「上次用过的工具」的默认值，不是这次的口径；固定问「默认是 X，还用它吗」，要换就展开 AI 类型列表按名点。`check-config` 新增 `defaults.ai_tool.list` 提示（工具名不在已收集选项 `Suno` / `其他` 里 → WARN，表单路径是「其他」+自由文本，不阻断）；field-spec 坑表由三条改四条，profile 规矩加第 4 条，QC A2 加一条勾选，smoke 87 项 |
| 2.6.0 | **封面来源由用户选**：`release.cover_source`（`ai` / `user`）+ `cover_tool`，`check-config` 校验取值（`ai` 缺工具名 WARN、`user` 带工具名 WARN、非法值退 2）；文档明确「不默认替你生成」、AI 封面必须人眼过错字与畸形、封面来源不等于作品 AI 标注；补 2 条坑与 A4 两条勾选项，样例配置与 smoke 同步 |
| 2.5.0 | 新增 `references/host-control.md`：**动手前先确认宿主能力**（窗口枚举 / 截屏 / 原生文件对话框三项自检），桌面由用户选（默认当前桌面、允许另指、绝不自建后台桌面），无能力时四步转交接；浏览器优先用已安装且已登录的那个，才谈候选与安装。QC 增 A0 前置组，坑表加三条，SKILL 新增 §2 并把后续章节顺延 |
| 2.4.0 | 按真机反馈修 7 条：`to-wav` 自动创建 `-OutDir` 并在报告里注明；`check-config` 占位符识别从 `<THIS>` 扩到 `TODO/TBD/XXX/??/占位/待登录确认` 一类并给出提示（顺带清掉语种/曲风/授权的重复行）；`find-7z` 报来源、`doctor` 与 `package-release` 把「借用别家的 7z」标成 WARN 而不是 OK；新增 `scripts/install-manifest.ps1` + `assets/install-manifest.json` 做安装完整性（解压中断会退 2）；新增 `tests/run-real-ffmpeg.ps1`，把「冒烟全绿 ≠ 真机可用」变成一条可跑的证据；文档明确人工听校不可代理、必须写进交付 |
| 2.3.0 | **标注 AI 与否由用户决定，两条路都能走完**：`ai_work=false` 时 `ai_tool` 留空即通过、账号未接受 AI 协议不再阻断（`check-config` 退 0 并写明「AI 协议不涉及」）；`ai_work=true` 但未接受协议仍退 2 并给出两条出路。文档同步去掉「不接受就没有下游」，新增 `examples/release.config.non-ai.sample.json`；smoke 66 项（+6 条标注断言） |
| 2.2.0 | 平台词表落成 `assets/platform-enums.json` 并被 `check-config` 强制校验（含歌词行数交叉核对）；补平台实测事实（AI=是 收起创作者区块、生成工具 10 行词长上限、粘贴保留换行、下拉网格按文本点、中文路径对话框）；QC 清单收成 `references/qc-checklist.md` 一份；CLI 契约交给脚本 help；UIA 考古层拆到 `references/legacy-uia-fallback.md`；新增 `QUICKSTART-single.md`、`references/post-release.md` |
| 2.1.0 | 新增 `check-config` / `to-wav` / `diff-form`；`find-7z` 五级探测；补专辑子流程、签约页四陷阱、登录 preflight、听校闸门、检查点 |
| 2.0.1 | 缺 7z 真降级、`-OutDir` 默认 `-Root`、`-SevenZip` 贯通 |
| 2.0.0 | 重构为「容器 × 音轨数 × 来源 × 日程」四维模型 |

## 合规与边界

- 只处理本人创作或已授权作品。**是否标注 AI 由用户决定**：标「否」的发布同样走完整流程（`ai_work: false`、AI 工具留空、不碰 AI 协议）；Agent 只提示一次平台标注要求，不替用户做决定。
- **桌面与浏览器由用户选**：桌面默认当前桌面、用户可另指一个（须能截图、能读窗口、他在旁边）；浏览器优先用已安装且已登录的那个，一台都没有才给候选清单。**宿主没有窗口枚举/截图/输入能力时转交接模式**，不许硬填，也不许在后台新建桌面。
- **封面来源也由用户选**：自己画/拍/授权图（`cover_source: user`）或用生成工具做（`ai`，记工具名）。两条都合法，Agent 不默认「我帮你生成」；AI 生成的封面必须人眼过一遍错字与畸形，拿不准就改纯图形版。
- 验证码、签约授权属账号本人环节，流程要求交接给人，Agent 不得代做，也不得声称已做。听校默认不做，用户主动要求时才交回给他，且交付不写「已核验」。
- 平台页面会改版：文档里的坐标、索引、滚动次数只是当时的取证，复用判据，不要硬抄数值。

## License

**GPL-3.0**，全文见 `LICENSE`（gnu.org 官方文本，逐字未改）。Copyright (C) 2026 野比大熊。

可以商用、修改、再分发；但分发时须附 License 与源码、标注改动，**衍生版本同样要以 GPL-3.0 开源**，不得加额外限制。不提供担保。
