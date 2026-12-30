# 只发一首歌：最短路径

只做「单曲」时不需要读全套文档。这一页把必须知道的压到一屏，其余按链接展开。
完整模型见 `SKILL.md`，字段取值见 `references/field-spec.md`，点击细节见 `references/upload-playbook.md`。

## 第 0 步：七问口径 + 上传前九项（必须问，不要替用户默认）

**先说七问**，顺序就是问的顺序，一次问完：

1. **账号**：音乐人账号是否已认证——唯一影响「能不能发」的账号状态。
2. **在网易云音乐人里标不标 AI 作品**；标「是」再问**用哪个工具**，选项三段：① 当前用的工具 ② 平台下拉里展示的 AI 工具（逐项） ③ 其他（自定义文本）。**标「否」不影响流程**：照样填表、照样发，只是不填 AI 工具、不涉及 AI 协议；`release.config.json` 写 `ai_work: false` + `ai_tool: ""`，`check-config` 会退 0。
3. **曲风**：有歌词就先读歌词、按歌词给 2–3 个候选（优先取平台词表里的词），并把「自定义」作为最后一档放进同一组选项；**选了自定义再问一句要写什么**。**语种**平台写「国语」。
4. **授权**：卡面跟着「是不是 AI 作品」换，别混。**非 AI 三张**：独家授权3年 / 非独家歌曲授权 / 独家音乐人（页首默认选第一张）；**AI 两张**：独家3年+非独家永久授权 / 非独家永久授权。「非独家永久授权」只在 AI 页存在，非 AI 页上根本没有这张卡。权利差别大，必须用户选。
5. **有没有现成音频与歌词**。没有音频先别写配置，走 `references/generation-capability.md`。
6. **歌手署名改不改**：1 = 使用平台的音乐人名称（平台已用胶囊预填，选它就不动胶囊）；2 = 自定义（给个名字）。写 `artist_mode: keep|custom`，自定义时再填 `artist_custom`。表单预填的名字是默认值，不是这次的决定。
7. **作品放哪儿**（**他已经有音频或歌词文件时跳过这一问**，直接用文件现有位置；这一问只在要生成、要从零建时问）：1 = 桌面（`<用户桌面>\<RELEASE>`）；2 = 你指定的目录（必须给绝对路径）；3 = 工作目录（`<工作目录>\releases\<RELEASE>`，`paths.mode: skill`）。三项都由他挑，别替他选；选 2 就必须他给地址，不许自己编一个。

**再问上传前九项**——就是 `check-config` 逐个卡的九个值，缺了要按下面的等级处理：

| # | 格 | 怎么问 | 落哪儿 | 缺答 |
| --- | --- | --- | --- | --- |
| 1 | 歌曲类型 | 三档：1 AI 帮忙填 / 2 用户自己填 / 3 不动默认 | `fill.song_type` | WARN，AI 代填并复述 |
| 2 | 歌曲版本 | 同上 | `fill.version` | WARN，AI 代填并复述 |
| 3 | 是否 AI 作品 | **只有「是 / 否」两档** | `fill.ai_work` | **ERROR**，停 |
| 4 | 发布时间 | 三档（选「定时」再问日期，落 `release.release_date`） | `fill.publish_timing` | WARN，按「立即发布」走 |
| 5 | 专辑类型 | 三档（单曲也要建专辑容器，照样要答） | `fill.album_type` | WARN，AI 代填并复述 |
| 6 | 专辑版本 | 同上 | `fill.album_version` | WARN，AI 代填并复述 |
| 7 | 会员包 | 单独一问：1 AI 选 / 2 勾选 / 3 不勾选 | `fill.member_package` | **ERROR**，停 |
| 8 | 语种 | 两档：1 AI 帮忙填 / 2 用户自己填 | `defaults.language` | **ERROR**，停 |
| 9 | 曲风 | 同上，必须落在 28 项闭集里 | `defaults.genre` | **ERROR**，停 |

会员包**只有原创非 AI 会问**：AI 作品的收益页没有这个区块，不问、也不用填。**是否 AI 作品没有「不填」这一档**：写 `fill.ai_work.mode: blank` 会被 `check-config` 判 ERROR——页面预选的「否」不是你的答案。别用文字表格让人打勾，给能点的选项。

把这九项写进 `release.config.json`，`release.unit` 填 `single`，`tracks` 只放 1 首。

**动手指之前还有两问**（`automation` 块）：**桌面**——1 = 你现在看的这个（推荐）/ 2 = 你另开的桌面或虚拟机；**操作方式**——1 = 自动化（**推荐**，能留结构化证据）/ 2 = 控件 / 3 = 键鼠。两项都**没有默认值**，他没答就不开工，见 `references/profile.md` §2.6。

## 第 1 步：三条命令（缺依赖先问用户要不要装）

```powershell
./scripts/doctor.ps1                                          # 有什么、缺什么、缺了会怎样
./scripts/check-config.ps1   -Config '<LIB_ROOT>\.ncm\release.config.json'   # 退 2 就别填表
./scripts/build-manifest.ps1 -Root '<RELEASE>\tracks' -Config '<LIB_ROOT>\.ncm\release.config.json'
```

音频是 m4a 就先 `./scripts/to-wav.ps1 -Root '<RELEASE>\_raw' -OutDir '<RELEASE>\tracks'`，再加 `-Apply` 归一。输出是 `tracks\<曲名>\<曲名>.wav`（每首一个子文件夹，上传时贴这个路径才找得到）；`-OutDir` 不存在会自己建（报告里打 `(created just now)`），不用手动 mkdir。只想试听的临时副本才用 `-Flat`。

**没装 git 时怎么拿到这份技能**：GitHub 页面 `Code → Download ZIP`，解压后把里层同名目录放进技能目录改名 `netease-musician-publish`，再跑 `./scripts/install-manifest.ps1` 核对完整性（详见 `README.md`「安装」段）。

**装完必须跑 `./scripts/doctor.ps1`**：`install-manifest` 只证明"文件都在"，证明不了"这台机器跑得动"（pwsh 版本、ffmpeg、cache 可写、CDP 前提）。顺序固定为 `install-manifest` → `doctor`，`doctor` 退非 0 就是没装好，不许往下发歌。

**选了「3 自动化（CDP）」的话**，第 1 步之后多两条：浏览器要以 `--remote-debugging-port=9222` + 独立 `--user-data-dir` 启动（默认 profile 开不出端口），并请用户本人扫码登录一次；填完表用 `./scripts/dump-form.ps1` 落检查点、`./scripts/diff-form.ps1` 对账。三个必踩的坑见 `references/cdp-channel.md`。

## 第 2 步：表单九格（页面要填的 9 个字段）

单曲表单真正要动手的只有这些（其余按默认或自动带入）：

| 字段 | 取值来源 |
| --- | --- |
| 标题 | 用户给的名字 |
| 语种 | 平台词「国语」等 |
| 曲风 | 平台词「流行 Pop」等 |
| 情绪 / 场景 | **也要问**，三档选择框（1 我按歌词语义给 2–3 个候选 / 2 你指定 / 3 留空）。取值必须落在 `assets/platform-enums.json` 的闭集里；AI 给的候选记进 `defaults.assumed_by_agent`，提交前复述。平台不预填，所以没有"不动默认"这一档 |
| 是否 AI 作品 | 第 0 步的答案（用户定） |
| AI 工具（仅 AI=是） | 实际工具名；选「其他」要填自由文本；标「否」则整栏留空 |
| 歌词 | 整段粘贴后复核行数；内容对不对不替用户下结论（听校默认不做）。txt 两种排版都认：纯正文，或「表头 + 空行 + 正文」——后者只数空行之后的行 |
| 歌手署名 | `artist_mode`：`keep` 不动预填胶囊，`custom` 删胶囊后填用户给的名字 |
| 封面 | 先问清来源：用户自有，还是用工具生成；上传后**必须点「保 存」**（按钮上真有空格）；门槛「大于 640×640」 |

笔记（站内笔记框）必填，私信框留空。

**专辑表单另有 6 个字段**（专辑名 / 类型 / 发行日期 / 描述 / 版本 / 封面），入口是 `.albuminfobar-input` 打开的选专辑浮层；发行日期**预填今天**，配置里用 `release.release_date`（`auto` = 就用预填值）记下来，否则等于静默定了一个日期。

## 第 3 步：提交

顺序固定：**笔记 → 下一步 →（收益页，可能存在也可能不存在）→ 先切授权卡 → 再滚协议（容器内按几何算次数、滚到 `disabled === false` 为止）→ 验证码 → 授权**。

- 收益页的判据是 URL 里出现 `authorization`；没出现就直接是下一步，不要去找不存在的页面。
- 判据不只 `disabled`：卡片要回读 `input.checked`，协议容器要 `scrollTop + clientHeight >= scrollHeight - 5` **且** `disabled === false` 双条都满足；点了没勾上就再点一次并回读，别假设生效。
- 验证码与签约授权默认交给账号本人。
- 提交成功后作品管理在 `/musician/artist/manage/album/nalbum/work/index`（`auditStatus=AUDITTING`）；`/manage/works` 会 302 回首页，那不是「作品没了」。

## 第 4 步：交代

按 `references/qc-checklist.md` B 段过一遍；听校默认不做，交付里不写「已核验」，也不替用户下这个结论。后续审核与驳回见 `references/post-release.md`。
