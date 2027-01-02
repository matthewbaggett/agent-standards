/* The decision panel. serve.py adds it to a page that has
   <script type="application/json" id="swatch-questions">. It lives in a shadow root, so the
   page's styles and handlers do not reach it. */

/* A round shows only open and changed items. The page can mark an item settled. A clear last
   answer at the same "rev" also settles it: a plain Accept, or a picked option with no note.
   decide.test.js tests this function. */
function swatchRound(spec, past) {
  const allDesigns = spec.designs || [{id: spec.id, title: 'This design', changes: spec.changes || []}];
  const allQuestions = spec.questions || [];
  const rev = item => item.rev || 1;
  const last = (kind, item) => { const e = past[kind][item.id]; return e && (e.rev || 1) === rev(item) ? e : null; };
  const openDesign = d => {
    const e = last('designs', d);
    return !d.settled && !(e && e.decision === 'accept' && !(e.changes || []).length && !(e.feedback || '').trim());
  };
  const openQuestion = q => {
    const e = last('answers', q), v = e ? [].concat(e.value ?? []) : [];
    return !q.settled && q.chosen === undefined && !(v.length && !v.includes('other') && !(e.note || '').trim());
  };
  const designs = allDesigns.filter(openDesign), questions = allQuestions.filter(openQuestion);
  const hidden = allDesigns.length + allQuestions.length - designs.length - questions.length;
  /* An answered item that stays open waits for the asker. Do not ask it again until it changes. */
  const said = e => !!e && !!(e.decision || [].concat(e.value ?? []).length || (e.changes || []).length ||
    (e.feedback || '').trim() || (e.note || '').trim());
  const unanswered = designs.filter(d => !said(last('designs', d))).length + questions.filter(q => !said(last('answers', q))).length;
  return {designs, questions, hidden, unanswered, rev, last};
}

if (typeof module !== 'undefined') module.exports = swatchRound;
else if (document.getElementById('swatch-questions')) (async () => {
  const spec = JSON.parse(document.getElementById('swatch-questions').textContent);
  const key = 'decide:' + spec.id;
  const kept = JSON.parse(localStorage.getItem(key) || '{}');
  const esc = s => String(s).replace(/[&<>"]/g, c => ({'&':'&amp;', '<':'&lt;', '>':'&gt;', '"':'&quot;'}[c]));
  const option = o => typeof o === 'string' ? {value: o, label: o} : o;
  const host = document.createElement('div');
  host.id = 'swatch-decide';
  document.body.append(host);
  const root = host.attachShadow({mode: 'open'});
  /* typing or clicking in the panel must not drive the demo behind it */
  ['click', 'keydown', 'keyup', 'keypress', 'pointerdown', 'contextmenu', 'input', 'change']
    .forEach(type => host.addEventListener(type, e => e.stopPropagation()));

  /* One Accept or Reject for each design on the page. "changes" lists the likely changes. */
  let past = {designs: {}, answers: {}};
  try {
    const reply = await fetch('/__state?id=' + encodeURIComponent(spec.id), {cache: 'no-store'});
    if (reply.ok) past = await reply.json();
  } catch (e) { /* an old server: show everything */ }
  const {designs, questions, hidden, rev, last} = swatchRound(spec, past);
  for (const item of [...designs, ...questions]) item.k = item.id + '@' + rev(item);
  /* why an item is here again */
  const why = (kind, item) => {
    if (item.changed) return 'Changed since last round: ' + item.changed;
    const e = last(kind, item);
    if (!e) return '';
    const said = [...(kind === 'designs' ? e.changes || [] : []), (e.feedback ?? e.note ?? '').trim()].filter(Boolean).join('; ');
    return said ? `Last round you said: ${said}. Not applied yet.` : '';
  };
  const reason = (kind, item) => why(kind, item) ? `<p class="why">${esc(why(kind, item))}</p>` : '';
  const card = d => `<fieldset class="design" data-d="${esc(d.id)}"><legend>${esc(d.title)}</legend>
    ${reason('designs', d)}<p>Accept it as it is now, or say what to change.</p>
    <div class="verdict">${['accept', 'reject'].map(v => `<button type="button" class="${v}" data-v="${v}" aria-pressed="${kept['d:' + d.k] === v}">${v === 'accept' ? 'Accept' : 'Reject'}</button>`).join('')}</div>
    ${(d.changes || []).length ? '<p>Change:</p>' + d.changes.map(c => `<label><input type="checkbox" value="${esc(c)}" ${(kept['c:' + d.k] || []).includes(c) ? 'checked' : ''}> ${esc(c)}</label>`).join('') : ''}
    <textarea rows="2" placeholder="Feedback" data-f="${esc(d.id)}">${esc(kept['f:' + d.k] ?? '')}</textarea></fieldset>`;
  const field = q => {
    const type = q.type === 'multi' ? 'checkbox' : 'radio';
    const chosen = [].concat(kept[q.k] ?? []);
    const picks = [].concat(q.pick ?? []);
    let options = q.options.map(option);
    /* with one pick, the question reads as: accept this, or say otherwise */
    const single = type === 'radio' && picks.length === 1 && options.some(o => o.value === picks[0]);
    if (single) options = [...options.filter(o => o.value === picks[0]).map(o => ({...o, show: 'Accept: ' + o.label})),
      ...options.filter(o => o.value !== picks[0]).map(o => ({...o, show: 'Instead: ' + o.label})),
      {value: 'other', label: 'Something else', show: 'Another round: something else (say below)'}];
    else options = [...options, {value: 'other', label: 'None of these', show: 'Another round: none of these (say below)'}];
    return `<fieldset data-q="${esc(q.id)}"><legend>${esc(q.text)}</legend>${reason('answers', q)}` +
      options.map(o => `<label><input type="${type}" name="${esc(q.id)}" value="${esc(o.value)}" ${chosen.includes(o.value) ? 'checked' : ''}> ${esc(o.show || o.label)}${!single && picks.includes(o.value) ? ' <i>my pick</i>' : ''}</label>`).join('') +
      `<input type="text" placeholder="Note (a note asks for another round)" data-note="${esc(q.id)}" value="${esc(kept[q.k + ':note'] ?? '')}"></fieldset>`;
  };
  root.innerHTML = `<style>
    *{box-sizing:border-box;margin:0;padding:0;font:13px Tahoma,Inter,"Noto Sans",sans-serif}
    .win{position:fixed;right:12px;bottom:12px;width:360px;max-height:calc(100vh - 24px);display:flex;flex-direction:column;background:#ece9d8;color:#000;border:3px solid #0855dd;border-top:0;border-radius:8px 8px 0 0;box-shadow:4px 4px 14px #0008;z-index:2147483647;user-select:text}
    .tb{cursor:move;touch-action:none;display:flex;align-items:center;height:28px;flex:none;margin:0 -3px;padding:0 6px 0 9px;border-radius:8px 8px 0 0;background:linear-gradient(#0997ff,#0053ee 8%,#06f 88%,#0053e1);color:#fff;font-weight:bold}
    .tb span{flex:1;font-weight:bold}
    .tb button{min-width:21px;width:21px;height:21px;padding:0}
    .body{overflow:auto;padding:8px}
    fieldset{border:1px solid #c5c2b0;border-radius:4px;padding:4px 8px 8px;margin-bottom:8px}
    legend{float:left;width:100%;color:#0046d5;padding:0 0 3px}
    legend+*{clear:left}
    label{display:flex;gap:6px;align-items:baseline;padding:2px 0}
    i{color:#2a7a2a;font-style:normal;font-size:11px;white-space:nowrap}
    input[type=text],textarea{width:100%;border:1px solid #7f9db9;padding:2px 4px;margin-top:4px}
    .foot{flex:none;display:flex;gap:8px;align-items:center;justify-content:flex-end;padding:0 8px 8px}
    .foot span{flex:1;font-weight:bold}
    button{min-width:80px;height:25px;padding:0 10px;border:1px solid #003c74;border-radius:3px;background:linear-gradient(#fff,#ecebe5 85%,#d6d0c5);cursor:pointer}
    .save{font-weight:bold}
    .design{border-color:#0855dd}.design legend{font-weight:bold}
    .verdict{display:flex;gap:8px;margin:2px 0 6px}.verdict button{flex:1;font-weight:bold}
    .accept[aria-pressed=true]{background:#2f8a2f;color:#fff}.reject[aria-pressed=true]{background:#c0392b;color:#fff}
    p{margin-top:2px;color:#555}
    .why{color:#7a4a00;background:#ffffe1;border:1px solid #c9b458;padding:2px 5px;margin-bottom:4px}
    .min .body,.min .foot{display:none}
    .min{width:230px}
  </style>
  <div class="win"><div class="tb"><span>${esc(spec.title || 'Your decisions')}</span><button title="Fold or open">_</button></div>
    <div class="body">${designs.map(card).join('')}${questions.map(field).join('')}${designs.length + questions.length ? `<textarea class="rest" rows="2" placeholder="Anything else">${esc(kept.notes ?? '')}</textarea>` : '<p>All settled. Nothing to decide on this page.</p>'}${hidden ? `<p>${hidden} settled and unchanged: not shown.</p>` : ''}</div>
    <div class="foot"><span></span><button class="save">SAVE</button></div></div>`;

  const win = root.querySelector('.win'), status = root.querySelector('.foot span');
  const value = q => {
    const on = [...root.querySelectorAll(`input[name="${q.id}"]:checked`)].map(e => e.value);
    return q.type === 'multi' ? on : on[0] ?? null;
  };
  const notes = () => root.querySelector('textarea.rest')?.value ?? '';
  if (!designs.length && !questions.length) { win.classList.add('min'); root.querySelector('.save').hidden = true; }
  const decided = d => {
    const box = root.querySelector(`[data-d="${d.id}"]`);
    return {id: d.id, rev: rev(d), title: d.title,
      decision: box.querySelector('[aria-pressed="true"]')?.dataset.v ?? null,
      changes: [...box.querySelectorAll('input:checked')].map(e => e.value),
      feedback: box.querySelector('textarea').value};
  };
  const remember = () => {
    const state = {notes: notes()};
    for (const d of designs) {
      const e = decided(d);
      state['d:' + d.k] = e.decision;
      state['c:' + d.k] = e.changes;
      state['f:' + d.k] = e.feedback;
    }
    for (const q of questions) {
      const v = value(q);
      if (v !== null) state[q.k] = v;
      state[q.k + ':note'] = root.querySelector(`[data-note="${q.id}"]`).value;
    }
    localStorage.setItem(key, JSON.stringify(state));
  };
  /* a question with "control" mirrors a <select> of the page, both ways */
  for (const q of questions) {
    const control = q.control && document.querySelector(q.control);
    if (!control) continue;
    const show = () => { const radio = root.querySelector(`input[name="${q.id}"][value="${CSS.escape(control.value)}"]`); if (radio) radio.checked = true; };
    control.addEventListener('change', show);
    root.querySelector(`[data-q="${q.id}"]`).addEventListener('change', e => {
      if (e.target.type !== 'radio') return;
      control.value = e.target.value;
      control.dispatchEvent(new Event('change', {bubbles: true}));
    });
    /* no first call of show(): the start value of the page is not an answer */
  }
  /* Accept and Reject exclude each other. A second press takes the choice back. */
  root.querySelectorAll('.verdict button').forEach(b => b.onclick = () => {
    const on = b.getAttribute('aria-pressed') !== 'true';
    b.parentElement.querySelectorAll('button').forEach(o => o.setAttribute('aria-pressed', o === b && on));
    remember();
  });
  root.addEventListener('input', remember);
  root.addEventListener('change', remember);
  /* Drag the panel by its title bar. It keeps that place, inside the window. */
  const bar = root.querySelector('.tb');
  const place = (x, y) => {
    x = Math.max(0, Math.min(x, innerWidth - win.offsetWidth));
    y = Math.max(0, Math.min(y, innerHeight - 30));
    Object.assign(win.style, {left: x + 'px', top: y + 'px', right: 'auto', bottom: 'auto', maxHeight: `calc(100vh - ${y}px)`});
    return [x, y];
  };
  const at = JSON.parse(localStorage.getItem(key + ':at') || 'null');
  if (at) place(...at);
  bar.onpointerdown = e => {
    if (e.target.closest('button')) return;
    const box = win.getBoundingClientRect(), dx = e.clientX - box.left, dy = e.clientY - box.top;
    bar.setPointerCapture(e.pointerId);
    e.preventDefault();
    bar.onpointermove = m => localStorage.setItem(key + ':at', JSON.stringify(place(m.clientX - dx, m.clientY - dy)));
    bar.onpointerup = bar.onpointercancel = () => { bar.onpointermove = null; };
  };
  root.querySelector('.tb button').onclick = () => win.classList.toggle('min');
  const post = (path, body) => fetch(path, {method: 'POST', headers: {'Content-Type': 'application/json'}, body: JSON.stringify(body)});
  root.querySelector('.save').onclick = async () => {
    remember();
    const answers = questions.map(q => {
      const v = value(q), labels = q.options.map(option).filter(o => [].concat(v).includes(o.value)).map(o => o.label);
      return {id: q.id, rev: rev(q), question: q.text, value: v, label: q.type === 'multi' ? labels : labels[0] ?? (v === 'other' ? 'Something else' : null),
        note: root.querySelector(`[data-note="${q.id}"]`).value};
    });
    try {
      const reply = await post('/__save', {id: spec.id, from: spec.from, page: location.pathname, designs: designs.map(decided), answers, notes: notes()});
      if (!reply.ok) throw new Error(reply.status);
    } catch (e) {
      status.textContent = 'NOT saved. Is the server running?';
      return;
    }
    status.textContent = 'Saved.';
    window.close();
    /* still here: the browser did not let the page close its tab */
    setTimeout(() => { status.textContent = 'Saved. You can close this tab.'; post('/__stillopen', {id: spec.id}); }, 800);
  };
})();
