# 阶段 5：验收、打包与归档

发布流程的最后一步：确认页面事实 → 打包留档 → 校验 → 按需清理。**任何形状的发布都用同一套**，只是名字与条目数不同。

## §1 验收：先看页面事实

| 检查 | 依据 |
| --- | --- |
| 提交是否成功 | 跳转到 `publishsuccess` |
| 平台是否登记 | 作品管理显示「审核中(N)」，N = 本批首数 |
| 容器信息 | 容器名、发行日期正确 |
| 是否需要补 | 有解析失败/待重传的曲目 |

不采信自动化回执，只采信页面。

## §2 打包形态

一次发布一个包，包名用容器名。工作目录结构见 `references/workflow.md` §2，包里只保留**正式资产**：

```
<RELEASE>.zip           # 唯一的归档格式：不需要任何压缩工具
└── <RELEASE>\
    ├── cover.jpg              # 容器封面（1 张）
    └── tracks\
        ├── <TITLE-A>\
        │   ├── <TITLE-A>.wav
        │   └── <TITLE-A>.txt
        └── <TITLE-B>\ ...
```

- 每首一个子目录，wav 与歌词同放，便于日后重传或改词。
- **过程目录不入包**：`_raw\`（生成原始文件）、`_batch-XX\`（批次切片）、`manifest.csv/json` 一律排除。`scripts/package-release.ps1` 已内置排除规则；手工打包要自己加 `-xr!_raw -xr!_batch*`。
- 单曲一样是一个包，只是条目数是 1。

## §3 打包命令

> 作品放在技能目录里（`paths.mode: skill`）时，重打技能包要把它排除：`releases\` 已在 `.gitignore` 与 `install-manifest` 的跳过名单里，自己拼命令时也记得 `/XD releases`，否则几十首歌会被塞进技能包。

```powershell
# 默认就是 zip：合并 → 打包 → 三步校验（不改动源目录），产物 <RELEASE>.zip
./scripts/package-release.ps1 -SourceDir '<RELEASE 目录>'

# 校验通过后清理源目录
./scripts/package-release.ps1 -SourceDir '<RELEASE 目录>' -DeleteSource

# 暂存与校验解压落在技能目录 cache\（-CacheDir 可改），跑完自动清干净
./scripts/package-release.ps1 -SourceDir '<RELEASE 目录>' -CacheDir 'D:\scratch'
```

手工打包时（zip 是默认，够用且谁都能打开）：

```powershell
Compress-Archive -LiteralPath '<RELEASE>' -DestinationPath '<RELEASE>.zip' -Force
```

- **只有 zip**：不装任何东西，跨平台都能开，交付时直接写 `.zip`。完整性靠「全量解压 + 条目数 + 抽样哈希」，不解压就发现不了坏包，所以这一步不许省。
- 体积大时后台跑，别占满单次调用预算。

## §3.5 清过程文件：先问，再干跑，最后才删

归档完成、校验通过之后才谈清理，并且**必须先问用户**「要不要清掉 `_raw\`、批次目录这些过程文件，只留作品文件」。

```powershell
# 1) 干跑：只列将删什么、能省多少，不动手
./scripts/prune-workdir.ps1 -Release '<RELEASE 目录>'

# 2) 用户同意后再删（-Apply 必须配 -Yes）
./scripts/prune-workdir.ps1 -Release '<RELEASE 目录>' -Apply -Yes
```

保护规则写在脚本里，不靠记性：`tracks\`（wav + txt）、`cover.*`、`manifest.*`、目录内的压缩包一律不动；`tracks\` 里没有 wav 时脚本直接退 2 拒绝执行——多半是路径指错了。

## §4 三步校验（缺一不可）

| 步骤 | 通过标准 |
| --- | --- |
| 完整性 | 全量解压无异常（zip 头没坏、目录树能完整落地）
| 条目数 | 从 zip 条目表数：wav 数 == txt 数 == 曲目数；封面 ≥1 |
| 抽样哈希 | 从 zip 条目流直接算 SHA256，与源文件比对 |

单曲体量小，三项几乎没有成本，**不要省**——省一次，日后发现包坏了就只能重传。zip 的校验不能修复，只保证能完整解开、条目对、抽样一致；它比「打不开才发现」强得多，但不等于内容被你审过。

## §4.5 两层测试，别混着说

| 你跑的 | 它证明什么 | 它**不**证明什么 |
| --- | --- |
| `tests/run-smoke.ps1` | 参数拼装、退出码、解析、门禁逻辑都对；用**打桩的假 ffmpeg**，全在 `%TEMP%` | 真 ffmpeg 在本机能转码、能读出响度；也**不**证明 GUI 上传段能用 |
| `tests/run-real-ffmpeg.ps1` | 真生成正弦 → aac → 真转码 → ffprobe 验 `pcm_s16le/44100/2ch`；原生 wav 免转码路径（`-PassThrough`）另由 smoke 用纯 PowerShell 写的 wav 验证，不需要 ffmpeg | 你的特定 m4a 一定过；仍需对真素材跑一次 `to-wav` |

所以「冒烟全绿」这句话只能这么用：**脚本逻辑没问题**。要对外说「转码能力已验证」，得拿真 ffmpeg 跑过 `run-real-ffmpeg.ps1`，而且首次对真素材转码时再看一眼那行 `lufs / tp / peak`。听校同理——它根本不在任何脚本的能力范围内，而且**默认就不做**（见 `references/workflow.md` §5.1），交付里不写「已核验」。

## §5 清理


- 删源顺序：先打印各目录体积留痕 → 校验三条全过 → 用户同意 → 删除。
- 删除用 `Remove-Item -LiteralPath ... -Recurse -Force`（不走回收站）。
- 只删自己产出的中间目录（待发、批次副本），**不要删用户原始素材、已归档包、已提交作品的本地备份**。
- 用户只说「归档」时，也先做完校验再问一句要不要删源。

## §6 交付前 QC：只有一份清单

**逐项清单在 `references/qc-checklist.md`**，这里不再复述条款——两处各写一份就是两处漂移的起点。本文件只管「怎么验、怎么打、怎么交代」，清单归那边。

唯一要在这里强调的分工：`references/qc-checklist.md` 的 A 段（提交前）在点下一步之前跑，B 段（交付前）在打包与交代之前跑；A 段没过不许提交，B 段没过不许说"已归档"。

## §7 交给用户的最终交代

1. 提交了什么：容器名、首数、批次数、结果页。
2. 平台状态（审核中 N 首 / 48h 审核提醒）。
3. **不写「已核验 / 已听校」**：听校默认不做，`verify-audio` 只验采样率 / 声道 / 时长。用户自己听过并确认，才按他的说法记（谁 / 日期）。
4. 未完成项：待补曲目、驳回曲目、待申诉项。
5. 归档结论：包路径、体积、条目数、校验结论、回收空间。
6. 需要人工的环节：验证码、签约授权；听校默认不做，用户要才交回给他。
