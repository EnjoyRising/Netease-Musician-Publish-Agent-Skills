# AGENTS.md

本仓库是一个 **Agent Skill**：网易云音乐人作品发布的通用作业手册（单曲 / EP / 专辑 / 系列，成品 / 草稿 / 零素材）。

这一页只写**入口与顺序**，不重复规则。规则各有归属，改了这里不改那里：

| 你要的东西 | 去哪 |
| --- | --- |
| 发布模型、分流表、不变量、流程骨架 | `SKILL.md` |
| 只发一首歌的最短路径 | `QUICKSTART-single.md` |
| 口径怎么问、配哪些键（含作品放哪儿） | `references/profile.md` |
| 平台字段有哪些取值 | `assets/platform-enums.json` + `references/field-spec.md` |
| 提交前 / 交付前逐项打勾 | `references/qc-checklist.md`（唯一一份） |
| 宿主能不能动手、用哪个桌面、用哪个浏览器 | `references/host-control.md` |
| 点哪儿、怎么点、卡住了怎么办 | `references/upload-playbook.md`、`references/pitfalls.md` |
| 脚本怎么调 | 每个 `.ps1` 的 `Get-Help -Full`（唯一真相） |

## 顺序

1. 读 `SKILL.md`，按分流表确定这次是哪种形状。
2. **先确认这份副本是完整的**：`pwsh ./scripts/install-manifest.ps1`，`missing: 0` 才往下（半解压的目录看着像装好了）。
3. 采集口径 → `release.config.json` → **跑 `scripts/check-config.ps1`，退 2 不许往下**。
4. 填表前过 `references/host-control.md` 三项自检并让用户选桌面；缺能力就转交接，不要硬填。
5. 缺依赖先问再装（`SKILL.md` §10），不许静默安装、不许把语法检查说成功能验证。
6. 生产 / 转码或原生 wav 拷贝（听校默认跳过，用户要才做）→ 填表 → QC 清单 A 段 → 提交 → QC 清单 B 段 → 打包归档（默认 zip）。
7. 交付按 `references/qc-checklist.md` B 段逐项交代，少一项都不算交付完整。

## 五条底线

- **占位符**：`<LIB_ROOT>` `<RELEASE>` `<TITLE>` `<ARTIST>` `<ALBUM_ID>` 开工前换成真值；「待登录确认」「待定」「TODO」这类备忘同样过不了 `check-config`。
- **不硬编码口径**：曲风 / 语种 / 授权 / AI 工具来自用户，不来自仓库；**封面来源（AI 生成 / 用户自有）同样由用户选**，落 `release.cover_source`。**页面预选值不算用户口径**（AI 工具首项是「上次用过的」，要回头确认一句）。
- **不代做人工环节**：验证码、签约授权、听校（听校默认不做，用户要才交回给他）。
- **不自建桌面、不硬填**：桌面由用户选（默认当前桌面），不后台新建；宿主缺窗口/截图/输入能力就转交接，结果里如实写没做哪几步。
- **不重放不确定的动作**：先只读确认，再决定。
- **删除前先校验**：源素材、已归档包、已提交作品，未经确认不动；清过程文件也要先问用户，只走 `scripts/prune-workdir.ps1`（默认干跑）。

## 维护

- 脚本纯 ASCII；中文进 `assets/tokens.json`，平台取值进 `assets/platform-enums.json`。
- 改过脚本或文档后跑 `tests/run-smoke.ps1`（217 项，全绿才算没改坏）；有 ffmpeg 的机器再跑 `tests/run-real-ffmpeg.ps1`——冒烟用打桩，真机另算。
- **增删任何文件后**跑 `scripts/install-manifest.ps1 -Write` 重生成清单，否则 `doctor` 的 `layout:install` 会报 missing/extra。
- 仓库是 GPL-3.0：别删 `LICENSE`，别给下游加限制。
