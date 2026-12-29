# 只发一首歌：最短路径

只做「单曲」时不需要读全套文档。这一页把必须知道的压到一屏，其余按链接展开。
完整模型见 `SKILL.md`，字段取值见 `references/field-spec.md`，点击细节见 `references/upload-playbook.md`。

## 第 0 步：六问口径（必须问，不要替用户默认）

1. **在网易云音乐人里标不标 AI 作品**；标「是」再问**用哪个工具**，选项三段：① 当前用的工具 ② 平台下拉里展示的 AI 工具（逐项） ③ 其他（自定义文本）。**标「否」不影响流程**：照样填表、照样发，只是不填 AI 工具、不涉及 AI 协议；`release.config.json` 写 `ai_work: false` + `ai_tool: ""`，`check-config` 会退 0。
2. **曲风**（平台词，如「流行 Pop」「民谣」）与**语种**（平台写「国语」）。
3. **授权**：独家授权（3 年）/ 非独家永久授权——两者权利差别大，必须用户选。
4. **有没有现成音频与歌词**。没有音频先别写配置，走 `references/generation-capability.md`。
5. **歌手署名改不改**：1 = 不修改（用表单自动带入的艺人名）；2 = 自定义（给个名字）。写 `artist_mode: keep|custom`，自定义时再填 `artist_custom`。表单预填的名字是默认值，不是这次的决定。
6. **作品放哪儿**：1 = 你自己的目录（给绝对路径，`paths.mode: custom`）；2 = 放技能目录里，落 `<技能目录>\releases\<RELEASE>`（`paths.mode: skill`）。两种都行，别替他挑。

把这六项写进 `release.config.json`，`release.unit` 填 `single`，`tracks` 只放 1 首。

**动手指之前还有两问**（`automation` 块）：**桌面**——1 = 你现在看的这个（推荐）/ 2 = 你另开的桌面或虚拟机；**操作方式**——1 = 控件 / 2 = 键鼠 / 3 = 自动化。两项都**没有默认值**，他没答就不开工，见 `references/profile.md` §2.6。

## 第 1 步：三条命令（缺依赖先问用户要不要装）

```powershell
./scripts/doctor.ps1                                          # 有什么、缺什么、缺了会怎样
./scripts/check-config.ps1   -Config '<LIB_ROOT>\.ncm\release.config.json'   # 退 2 就别填表
./scripts/build-manifest.ps1 -Root '<RELEASE>\tracks' -Config '<LIB_ROOT>\.ncm\release.config.json'
```

音频是 m4a 就先 `./scripts/to-wav.ps1 -Root '<RELEASE>\_raw' -OutDir '<RELEASE>\tracks'`，再加 `-Apply` 归一。输出是 `tracks\<曲名>\<曲名>.wav`（每首一个子文件夹，上传时贴这个路径才找得到）；`-OutDir` 不存在会自己建（报告里打 `(created just now)`），不用手动 mkdir。只想试听的临时副本才用 `-Flat`。

## 第 2 步：填表 9 个字段

单曲表单真正要动手的只有这些（其余按默认或自动带入）：

| 字段 | 取值来源 |
| --- | --- |
| 标题 | 用户给的名字 |
| 语种 | 平台词「国语」等 |
| 曲风 | 平台词「流行 Pop」等 |
| 情绪 / 场景 | `assets/platform-enums.json` 的闭集 |
| 是否 AI 作品 | 第 0 步的答案（用户定） |
| AI 工具（仅 AI=是） | 实际工具名；选「其他」要填自由文本；标「否」则整栏留空 |
| 歌词 | 整段粘贴后复核行数；内容对不对不替用户下结论（听校默认不做） |
| 歌手署名 | `artist_mode`：`keep` 不动预填值，`custom` 才替换 |
| 封面 | 先问清来源：用户自有，还是用工具生成；上传后**必须保存裁剪窗**；门槛「大于 640×640」 |

笔记（站内笔记框）必填，私信框留空。

## 第 3 步：提交

顺序固定：**笔记 → 下一步 → 收益页 → 先切授权卡 → 再滚协议（容器内 16–28 次）→ 验证码 → 授权**。

判据只有 checkbox 的 `disabled`。验证码与签约授权默认交给账号本人。

## 第 4 步：交代

按 `references/qc-checklist.md` B 段过一遍；听校默认不做，交付里不写「已核验」，也不替用户下这个结论。后续审核与驳回见 `references/post-release.md`。
