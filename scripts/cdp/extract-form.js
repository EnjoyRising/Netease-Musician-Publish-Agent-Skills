/*
  extract-form.js -- read the live upload form back as a form-dump.json payload.

  Loaded by scripts/dump-form.ps1 through Runtime.evaluate (utf-8, returnByValue), so
  the Chinese labels live here and never inside a .ps1. The output shape is exactly what
  scripts/diff-form.ps1 expects; keys the current page does not have are omitted, because
  "this step has no license field" must not read as "the license is empty".

  One rule while editing: prefer class fragments and placeholder text over nth-child
  indexes. The page re-renders on almost every interaction and any positional selector
  goes stale silently.
*/
(() => {
  const T = (s) => (s || '').replace(/\s+/g, ' ').trim();
  const rows = [...document.querySelectorAll('[class*=formItemWrapper]')];

  const labelOf = (r) => {
    const l = r.querySelector('[class*=labelSection]');
    return l ? T(l.innerText) : '';
  };
  const rowOf = (needle) => rows.find((r) => labelOf(r).includes(needle)) || null;

  const selectText = (row) => {
    if (!row) return '';
    const s = row.querySelector('.ant-select-selection__rendered');
    if (!s) return '';
    return T(s.innerText).split(' ')[0] || T(s.innerText);
  };
  const choices = (row) => {
    if (!row) return [];
    return [...row.querySelectorAll('.ant-select-selection__choice')]
      .map((c) => T(c.innerText)).filter(Boolean);
  };
  const checkedRadio = (row) => {
    if (!row) return '';
    const l = row.querySelector('.ant-radio-wrapper-checked');
    return l ? T(l.innerText) : '';
  };
  const inputOf = (row, ph) => {
    if (!row) return null;
    const all = [...row.querySelectorAll('input, textarea')];
    if (!ph) return all[0] || null;
    return all.find((i) => (i.placeholder || '').includes(ph)) || null;
  };

  // ---- album container ------------------------------------------------------
  const album = document.querySelector('.albumform');
  const albumVisible = !!(album && album.offsetParent !== null &&
    getComputedStyle(album).display !== 'none');

  const albumName = albumVisible ? T((inputOf(album, '专辑名称') || {}).value) : '';
  const albumDate = albumVisible ? T((inputOf(album, '发行日期') || {}).value) : '';
  const albumDesc = albumVisible ? T((inputOf(album, '专辑描述') || {}).value) : '';
  const albumSels = albumVisible ? [...album.querySelectorAll('.ant-select')] : [];
  const albumType = albumSels[0] ? T(albumSels[0].innerText) : '';
  const albumVersion = albumSels[1] ? T(albumSels[1].innerText) : '';
  const coverShown = albumVisible && !!album.querySelector('img, canvas') ||
    albumVisible && [...album.querySelectorAll('div')].some((d) =>
      (getComputedStyle(d).backgroundImage || '').includes('url('));

  const urlAlbum = (location.search.match(/[?&]albumId=(\d+)/) || [])[1] || 'unknown-pending';

  // ---- song card ------------------------------------------------------------
  const titleRow = rowOf('歌曲名');
  const title = T((inputOf(titleRow, '') || {}).value);

  const lyricRow = rowOf('歌词');
  const ql = lyricRow ? lyricRow.querySelector('.ql-editor') : null;
  const lyricLines = ql
    ? ql.innerText.split('\n').map((x) => x.trim()).filter(Boolean).length
    : 0;

  const aiRow = rowOf('是否AI作品');
  const aiToolSel = aiRow ? T((aiRow.querySelector('.ant-select-selection__rendered') || {}).innerText) : '';
  const aiToolCustom = aiRow ? T((inputOf(aiRow, '其他AI工具') || {}).value) : '';
  const aiTool = aiToolCustom || aiToolSel;

  const singerRow = rowOf('歌手名');
  // 歌手名不是 selection choice，而是预填的胶囊标签 .u-artist-tag（title = 名字），
  // 输入框本身是空的 —— 只读 input.value / selection__choice 会把已填的署名读成空。
  const singers = [
    ...choices(singerRow),
    ...(singerRow ? [...singerRow.querySelectorAll('.u-artist-tag')] : [])
      .map((c) => T(c.getAttribute('title') || c.innerText))
      .filter(Boolean)
  ];

  const creditsRow = rowOf('作词');
  const creditsDone = creditsRow
    ? [...creditsRow.querySelectorAll('input')].some((i) => T(i.value)) ||
      creditsRow.querySelectorAll('.u-artist-tag').length > 0
    : false;

  const notesEl = [...document.querySelectorAll('textarea')]
    .find((t) => (t.placeholder || '').includes('#话题#用笔记'));

  const dump = {
    saved_at: new Date().toISOString(),
    _page: location.href,
    release: albumName || title || '',
    container: {
      album_id: urlAlbum,
      name: albumName,
      type: albumType,
      release_date: albumDate,
      description_filled: albumDesc.length > 0,
      version: albumVersion
    },
    fields: {
      language: selectText(rowOf('语种')),
      genre: (choices(rowOf('曲风'))[0] || ''),
      ai_work: (() => {
        const r = checkedRadio(aiRow);
        if (!r) return null;
        return r === '是';
      })(),
      ai_tool: aiTool,
      song_type: checkedRadio(rowOf('歌曲类型')),
      version: checkedRadio(rowOf('歌曲版本')),
      publish_timing: checkedRadio(rowOf('发布时间')),
      artist: singers[0] || ''
    },
    tracks: [{
      title: title,
      lyric_lines: lyricLines,
      filled: title.length > 0 && lyricLines > 0,
      mood: choices(rowOf('情绪')),
      scene: choices(rowOf('场景')),
      credits_done: creditsDone,
      cover_saved: coverShown
    }]
  };

  if (notesEl) dump.notes = notesEl.value || '';

  return dump;
})()
