// Pick one or more values in a tag select, in a single page turn.
//
// Why a page turn instead of click-then-click: the option list is a transient layer,
// and ANY click on the page closes it -- including a click from the person watching
// the browser. Two tool calls leave a window where the list is gone and the second
// call reports "option not found" on a field that was never broken.
//
// Why not a CSS-module class: the label column and the field wrapper carry build
// hashes (labelSection--DBG4G, languageStyle--uefu2). Those change when the platform
// ships, so the row is found by its LABEL TEXT and the field is taken from the same
// row -- structural, not hashed.
//
// Two option structures exist on this console and both are tried:
//   genre / mood / scene   hand-drawn panel  .panel-item.able > p.able
//   language              antd dropdown     visible .ant-select-dropdown li
//
// __CFG__ is replaced by the PowerShell wrapper with { near, selector, rowSel, want }.
(async () => {
  const CFG = __CFG__;
  const t = (s) => (s || '').replace(/\s+/g, ' ').trim();
  const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
  const chipsOf = (h) => [...h.querySelectorAll('.ant-select-selection__choice__')].map((e) => t(e.textContent));
  const hasValue = (chips, v) => chips.some((c) => c === v || c.split(' ')[0] === v);

  let host = null;
  let field = null;
  if (CFG.selector) {
    host = document.querySelector(CFG.selector);
    field = CFG.selector;
    if (!host) return { error: 'selector not found: ' + CFG.selector };
  } else {
    const cols = [...document.querySelectorAll(CFG.rowSel)];
    const near = t(CFG.near);
    // "情绪" has to match "情绪标签": compare both directions on the prefix, then
    // prefer the column that shows nothing but the label (not a whole form block).
    const cand = cols.filter((c) => {
      const s = t(c.textContent);
      return s === near || s.startsWith(near) || near.startsWith(s);
    });
    const hit = cand.find((c) => t(c.textContent).length <= near.length + 4) || cand[0];
    if (!hit) {
      return { error: 'no row labelled "' + near + '"', known: cols.map((c) => t(c.textContent)).slice(0, 40) };
    }
    field = t(hit.textContent);
    const row = hit.parentElement;
    host = [...row.children].map((c) => c.querySelector('.ant-select')).find(Boolean) || row.querySelector('.ant-select');
    if (!host) {
      const inp = row.querySelector('input, textarea');
      if (inp) return { error: '"' + field + '" is a plain field, not a tag select: type.ps1 fills it', field };
      return { error: '"' + field + '" has no select in its row', field };
    }
  }

  const before = chipsOf(host);
  const picked = [];
  const offered = [];
  for (const w of CFG.want) {
    if (hasValue(chipsOf(host), w)) { picked.push(w + ' (already)'); continue; }
    host.click();
    await sleep(500);
    let clickable = null;
    const panels = [...document.querySelectorAll('.panel-item.able')];
    if (panels.length) {
      offered.push(...panels.map((p) => t(p.textContent).split(' ')[0]));
      const it = panels.find((p) => t(p.textContent).split(' ')[0] === w) || panels.find((p) => t(p.textContent).includes(w));
      if (it) clickable = it.querySelector('p.able') || it;
    } else {
      const dds = [...document.querySelectorAll('.ant-select-dropdown')]
        .filter((e) => getComputedStyle(e).display !== 'none');
      const lis = dds.length ? [...dds[dds.length - 1].querySelectorAll('li')] : [];
      offered.push(...lis.map((l) => t(l.textContent)));
      const it = lis.find((l) => t(l.textContent) === w) || lis.find((l) => t(l.textContent).includes(w));
      if (it) clickable = it;
    }
    if (!clickable) continue;
    clickable.click();
    await sleep(350);
    picked.push(w);
  }
  await sleep(200);
  const after = chipsOf(host);
  const missing = CFG.want.filter((v) => !hasValue(after, v));
  return {
    ok: missing.length === 0,
    field,
    before,
    after,
    picked,
    missing,
    offered: [...new Set(offered)].slice(0, 40)
  };
})()
