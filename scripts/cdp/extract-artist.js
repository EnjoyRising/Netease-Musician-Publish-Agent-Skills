/*
 * 读「艺人名 / artistId」，不猜、不搜。
 *
 * 背景：音乐人后台会把三样东西混着摆在你面前 —— 账号昵称、用户ID、艺人名。
 * 有的页面只显示用户ID（平台已知缺陷），所以「页面上看到什么」不能直接当署名。
 * 取值顺序：G_ARTIST_INFO（服务端内联的权威值）→ 艺人资料页的「艺人名」单元格
 * → 上传页署名胶囊。三处都没有就返回空，让调用方停下问人。
 *
 * 用法：pwsh ./scripts/cdp/cdp.ps1 -EvalFile ./scripts/cdp/extract-artist.js
 * 输出 JSON: { artistId, artistName, source, suspicious, hint, href, candidates }
 */
(() => {
  const out = { artistId: null, artistName: '', source: '', suspicious: false, hint: '', href: location.href, candidates: [] };
  const g = window.G_ARTIST_INFO || null;

  // 1) 权威值：每个音乐人后台页都内联了这段
  if (g) {
    if (g.artistId) out.artistId = g.artistId;
    if (g.artistName && String(g.artistName).trim()) {
      out.artistName = String(g.artistName).trim();
      out.source = 'global';
    }
  }

  // 2) 艺人资料页的表格：label=艺人名 的那一行的 content
  if (!out.artistName) {
    const rows = Array.from(document.querySelectorAll('.music-one-descriptions-item'));
    for (const r of rows) {
      const l = r.querySelector('.music-one-descriptions-item-label');
      const c = r.querySelector('.music-one-descriptions-item-content');
      if (l && c && l.innerText.trim() === '艺人名' && c.innerText.trim()) {
        out.artistName = c.innerText.trim();
        out.source = 'table';
        break;
      }
    }
  }

  // 3) 歌手主页链接里的 id，用来交叉验证 artistId
  const link = document.querySelector('a[href*="artist?id="]');
  if (link) {
    const m = (link.getAttribute('href') || '').match(/artist\?id=(\d+)/);
    if (m) {
      out.linkArtistId = Number(m[1]);
      if (!out.artistId) out.artistId = out.linkArtistId;
    }
  }

  // 4) 兜底：上传页的署名胶囊（title 才是名字）
  if (!out.artistName) {
    const tags = Array.from(document.querySelectorAll('.u-artist-tag'));
    tags.forEach(t => { const v = t.getAttribute('title'); if (v) out.candidates.push(v.trim()); });
    if (out.candidates.length) {
      out.artistName = out.candidates[0];
      out.source = 'capsule';
    }
  }

  // 纯数字 / 等于 artistId，说明这一页把 ID 当名字显示了
  if (out.artistName) {
    const digits = /^\d+$/.test(out.artistName);
    const sameAsId = String(out.artistName) === String(out.artistId);
    if (digits || sameAsId) {
      out.suspicious = true;
      out.hint = '这一页显示的是 ID 不是艺人名：别拿它署名，改开 /musician/artist/profile/edit 读 G_ARTIST_INFO，两处都拿不到就问用户';
    }
  } else {
    out.hint = '三处都没读到艺人名：先打开 /musician/artist/profile/edit 再跑一次，仍然读不到就问用户，不要用账号昵称代替';
  }

  if (out.artistId && out.linkArtistId && out.artistId !== out.linkArtistId) {
    out.suspicious = true;
    out.hint = 'artistId 与「我的歌手页」链接不一致：先停下来核对，别继续填表';
  }

  return JSON.stringify(out);
})()
