# 歌手名（艺人名）到底从哪儿取

实测 2026-12-29，账号 `社交败类`（userId 1306590899）。

## 结论先说

后台会把**三样东西**混着摆在你面前，它们互不相等：

| 你看到的 | 实际是什么 | 能不能当署名 |
| --- | --- | --- |
| `社交败类` | 账号昵称（`profile.nickname`、顶栏 `.username`） | 不能 |
| `1306590899` | 用户 ID（`account.id` / `profile.userId`） | 不能 |
| `野比大熊` | **艺人名**（`G_ARTIST_INFO.artistName`，artistId `52812115`） | 就是这个 |

**平台有缺陷**：有些后台页面（以及某些账号状态下的歌手位置）显示的是用户 ID 而不是艺人名。所以"我在页面上看到一串数字"不等于这个账号没有艺人名——**别急着问用户，也别拿昵称作答**，按下面的顺序自己取。

## 取值顺序（前一步拿不到再走下一步）

1. **`window.G_ARTIST_INFO`** —— 每个音乐人后台页都把这段内联在 HTML 里，最权威：

   ```json
   {"artistId":52812115,"artistName":"野比大熊","certStatus":2,"musicianType":200,...}
   ```

   实测 `/musician/artist/home`、`/musician/artist/manage/album`、`.../nalbum/songupload`、`/musician/artist/profile/edit` 四个页面**都带**，不用登录接口就能读。

2. **艺人资料页的表格** —— `https://music.163.com/musician/artist/profile/edit`，`label=艺人名` 那一行的 content 就是名字。同一页的「我的歌手页」链接 `a[href*="artist?id="]` 给出 artistId，可用来交叉验证第 1 步的 id。

3. **上传页的署名胶囊** —— `.u-artist-tag` 的 `title`。这是最终会落到作品上的署名，适合做最后一道对账（`input.value` 是空的，读它只会读成未填）。

4. 三处都读不到：**停下来问用户**，不要用账号昵称顶上，也不要去歌手库按昵称搜。

一条命令：

```powershell
pwsh ./scripts/cdp/cdp.ps1 -EvalFile ./scripts/cdp/extract-artist.js
# {"artistId":52812115,"artistName":"野比大熊","source":"global","suspicious":false,...}
```

`source` 告诉你值是从哪来的（`global` / `table` / `capsule`）；`suspicious=true` 表示这一页把 ID 当名字显示，或者 id 和歌手页链接对不上，这时先别填表。

## 别踩的坑

- **别用 `/api/nuser/account/get` 判艺人名**：它给的是 `profile.nickname`（昵称）和 `account.id`（用户 ID），两个都不是艺人名。上一轮就是拿昵称当歌手名，才多花了一轮核对。
- **别按昵称搜歌手库**：「野比大熊」在库里同名 3 个（`52812115` 17 张专辑 / `36292298` 3 张 / `51706397` 1 张），按昵称搜索连关键词都对不上（搜「社交败类」返回的是「野比大熊」）。有了 `artistId` 才能对号。
- **别把数字当名字**：`artistName` 是纯数字或等于 `artistId`，说明这一页显示的是 ID，换页面读 `G_ARTIST_INFO`。
- **两处名字不一致时不要自己选**：胶囊名 ≠ `G_ARTIST_INFO.artistName` 意味着账号下的署名和后台艺人身份不是一回事，停下来问用户（这也正是"歌手名不一致必须先问"那条的由来）。

## 落配置

```json
"artist": "野比大熊",
"artist_id": 52812115
```

`artist` 写**艺人名**，不是昵称；`artist_id` 用来在歌手库对号、在复核时验证拿到的名字没串号。
