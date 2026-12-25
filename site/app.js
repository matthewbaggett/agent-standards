(() => {
  const $ = (s, r = document) => r.querySelector(s);
  const $$ = (s, r = document) => [...r.querySelectorAll(s)];
  const reduce = matchMedia('(prefers-reduced-motion: reduce)').matches;

  /* ---------- background: drifting constellation ---------- */
  const cv = $('#bg'), cx = cv.getContext('2d');
  let W, H, pts = [], mouse = { x: -999, y: -999 };
  function size() {
    W = cv.width = innerWidth; H = cv.height = innerHeight;
    const n = Math.min(110, Math.floor(W * H / 14000));
    pts = Array.from({ length: n }, () => ({ x: Math.random() * W, y: Math.random() * H, vx: (Math.random() - .5) * .4, vy: (Math.random() - .5) * .4 }));
  }
  addEventListener('resize', size); size();
  addEventListener('pointermove', e => { mouse.x = e.clientX; mouse.y = e.clientY; });
  function frame() {
    cx.clearRect(0, 0, W, H);
    for (const p of pts) {
      p.x += p.vx; p.y += p.vy;
      if (p.x < 0 || p.x > W) p.vx *= -1;
      if (p.y < 0 || p.y > H) p.vy *= -1;
      cx.fillStyle = 'rgba(57,245,192,.7)';
      cx.fillRect(p.x, p.y, 2, 2);
    }
    for (let i = 0; i < pts.length; i++) {
      for (let j = i + 1; j < pts.length; j++) {
        const d = Math.hypot(pts[i].x - pts[j].x, pts[i].y - pts[j].y);
        if (d < 130) { cx.strokeStyle = `rgba(139,92,246,${.28 * (1 - d / 130)})`; cx.beginPath(); cx.moveTo(pts[i].x, pts[i].y); cx.lineTo(pts[j].x, pts[j].y); cx.stroke(); }
      }
      const m = Math.hypot(pts[i].x - mouse.x, pts[i].y - mouse.y);
      if (m < 170) { cx.strokeStyle = `rgba(255,79,163,${.5 * (1 - m / 170)})`; cx.beginPath(); cx.moveTo(pts[i].x, pts[i].y); cx.lineTo(mouse.x, mouse.y); cx.stroke(); }
    }
    if (!reduce) requestAnimationFrame(frame);
  }
  frame();

  /* ---------- scroll: progress bar, nav, reveal, counters ---------- */
  const bar = $('#scrollBar'), nav = $('#nav');
  addEventListener('scroll', () => {
    const h = document.documentElement;
    bar.style.width = (h.scrollTop / (h.scrollHeight - h.clientHeight) * 100) + '%';
    nav.classList.toggle('solid', h.scrollTop > 40);
  }, { passive: true });

  function count(el) {
    const to = +el.dataset.count, t0 = performance.now();
    const step = t => { const k = Math.min(1, (t - t0) / 1400); el.textContent = Math.round(to * (1 - Math.pow(1 - k, 3))); if (k < 1) requestAnimationFrame(step); };
    requestAnimationFrame(step);
  }
  // Rect check on scroll, not IntersectionObserver: it also works in a hidden or embedded pane.
  let pending = $$('.reveal');
  pending.forEach((el, i) => { el.style.transitionDelay = (i % 6) * 70 + 'ms'; });
  function reveal() {
    pending = pending.filter(el => {
      if (el.getBoundingClientRect().top > innerHeight * .92) return true;
      el.classList.add('in');
      $$('[data-count]', el).forEach(count);
      return false;
    });
  }
  addEventListener('scroll', reveal, { passive: true });
  addEventListener('resize', reveal);
  reveal(); setTimeout(reveal, 300);

  /* ---------- card spotlight ---------- */
  document.addEventListener('pointermove', e => {
    const c = e.target.closest && e.target.closest('.card');
    if (!c) return;
    const r = c.getBoundingClientRect();
    c.style.setProperty('--mx', (e.clientX - r.left) + 'px');
    c.style.setProperty('--my', (e.clientY - r.top) + 'px');
  });

  /* ---------- hero terminal ---------- */
  const script = [
    ['p', '> ', 'push this and open the PR'],
    ['d', '', '\nvcs-guard: refusing `git push --force`. Use `vcs git push`.'],
    ['ok', '', '\n✓ vcs git push  → feature/promo-site'],
    ['ok', '', '\n✓ vcs pr create  → PR opened, draft'],
    ['u', '', '\n⏳ vcs pr watch 641 …  CI 7/9'],
    ['bad', '', '\n✗ markdownlint red. Reading log, fixing, pushing.'],
    ['ok', '', '\n✓ CI green · mergeable · vcs pr ready 641'],
    ['d', '', '\n\nNext: merge PR 641?']
  ];
  const tb = $('#termBody');
  async function play() {
    tb.innerHTML = '';
    for (const [cls, pre, txt] of script) {
      const s = document.createElement('span'); s.className = cls; tb.appendChild(s);
      s.textContent = pre;
      for (const ch of txt) { s.textContent += ch; await sleep(reduce ? 0 : cls === 'p' ? 55 : 14); }
      await sleep(reduce ? 0 : 420);
    }
    await sleep(4500); play();
  }
  const sleep = ms => new Promise(r => setTimeout(r, ms));
  play();

  /* ---------- guard demo ---------- */
  const guards = [
    ['gh pr list', 'REFUSED by vcs-guard\n`gh` talks to the GitHub mirror. It can show stale data.\nUse: vcs pr list'],
    ['git push --force origin main', 'REFUSED by vcs-guard\nForce-push is never allowed.\nUse: vcs git push'],
    ['git commit --no-verify -m "wip"', 'REFUSED by vcs-guard\n--no-verify skips the quality gate.\nFix the failing check instead.'],
    ['git commit -m "fix" (on main)', 'REFUSED by vcs-guard\nNever commit on main.\nUse a branch named type/short-description.'],
    ['git commit -m "Co-Authored-By: Claude"', 'REFUSED by vcs-guard\nNo AI attribution in commit messages.'],
    ['"All green, done!" (CI still running)', 'BLOCKED by check-green-claims (Stop hook)\nA run is pending. Watch it to exit 0 first.']
  ];
  const gb = $('#guardBtns');
  guards.forEach(([c, r], i) => {
    const b = document.createElement('button'); b.textContent = '$ ' + c;
    b.onclick = () => {
      $$('button', gb).forEach(x => x.classList.remove('on')); b.classList.add('on');
      $('#guardCmd').textContent = '$ ' + c;
      const out = $('#guardRes'); out.className = 'guard-res'; void out.offsetWidth;
      out.className = 'guard-res refuse'; out.textContent = r;
    };
    gb.appendChild(b); if (i === 0) b.click();
  });

  /* ---------- skills ---------- */
  const skills = [
    ['triage-loop', 'Run the backlog as a ward: beds, patients, one worker each.', 'Loops'],
    ['pr-patrol', 'Endless patrol. Red main first, then every red or conflicted PR.', 'Loops'],
    ['babysit-ci', 'Watch one PR to green and mergeable. Fix what blocks it.', 'PRs'],
    ['resolve-pr-conflicts', 'Merge main into conflicted PRs in scratch worktrees.', 'PRs'],
    ['feedback-fetcher', 'Find review feedback, route it, prep fixes. Posts nothing unasked.', 'PRs'],
    ['issue-triage', 'Order the backlog into waves, group, label, milestone.', 'Tracker'],
    ['file-an-issue', 'Refine a freetext report, lint it, file it, wake a worker.', 'Tracker'],
    ['ask-me-questions', 'Turn open decisions into multiple-choice questions.', 'Tracker'],
    ['whats-next', 'Comb TODOs, memory, tracker, transcripts. Offer parallel tasks.', 'Tracker'],
    ['need-your-input', 'List what waits on you: decisions as popups, remote-hands steps as a checklist.', 'Tracker'],
    ['pr-backlog', 'Review open PRs with you. Owner-labelled tables, stale and redundant checks.', 'PRs'],
    ['tell-me-about-it', 'One status table per topic: PR, CI, environment, sessions, tracker.', 'Room'],
    ['dev-session', 'Clearinghouse that starts and steers subsessions.', 'Room'],
    ['dev-session-stop', 'Wind a room down in order. Merge, file, archive.', 'Room'],
    ['dev-task', 'Route one freetext task to the right session or worker.', 'Room'],
    ['dev-merger', 'Land the ready PRs of a room, one at a time.', 'Room'],
    ['dev-sweeper', 'Unblock, save and archive the stopped sessions of a room.', 'Room'],
    ['dev-land-it', 'Draw the roadmap between this thread and landed.', 'Room'],
    ['status-of-the-room', 'Uptime, main CI, every open PR, a features table.', 'Room'],
    ['dev-with-me', 'Coworking: bring up the app, open it, change it in small steps.', 'Room'],
    ['workteam', 'Mass development across many repos from one meta session.', 'Room'],
    ['hourly-qc', 'Main green? No red PR? Runner up? Reads state only.', 'QC'],
    ['daily-qc', 'Hourly plus stalled PRs and state drift.', 'QC'],
    ['weekly-qc', 'Full suite, docs audit, dependency scan, flaky-test scan.', 'QC'],
    ['monthly-qc', 'Deep audit: drift, pinned versions, labels, README tables.', 'QC'],
    ['dead-code', 'Find dead PHP or Go code, even what a baseline hides.', 'QC'],
    ['ci-pipeline-docs', 'Write the doc and Mermaid diagrams for each workflow.', 'QC'],
    ['self-check', 'Verify a consumer has the submodule, symlinks, and imports right.', 'Setup'],
    ['latest-latest', 'Bring a project to newest main and newest standards.', 'Setup'],
    ['port-to-sw-agents', 'Diff against the sibling repo, port the gaps, open a PR.', 'Setup'],
    ['all-good', 'Sweep a checkout for anything uncommitted before it vanishes.', 'Hygiene'],
    ['ward-cleanup', 'Reap merged or drift-only worktrees. Free the rest.', 'Hygiene'],
    ['ward-status', 'Print beds, patients, and progress of a ward.', 'Hygiene']
  ];
  const cats = ['All', ...new Set(skills.map(s => s[2]))];
  const grid = $('#skillGrid'), fl = $('#filters');
  grid.innerHTML = skills.map(([n, d, c]) => `<article class="card skill" data-c="${c}"><span class="tag">${c}</span><div class="cmd">/${n}</div><p>${d}</p></article>`).join('');
  cats.forEach((c, i) => {
    const b = document.createElement('button'); b.textContent = c; if (!i) b.className = 'on';
    b.onclick = () => { $$('button', fl).forEach(x => x.classList.remove('on')); b.classList.add('on'); $$('.skill').forEach(s => s.classList.toggle('hide', c !== 'All' && s.dataset.c !== c)); };
    fl.appendChild(b);
  });

  /* ---------- ward simulation ---------- */
  const issues = ['fix flaky test', 'lint code comments', 'pin vale', 'draft-PR guard', 'tracker prose', 'hk prose step', 'worktree repair', 'cloud bootstrap', 'swatch docs', 'consumer canary'];
  const nBeds = 4, beds = [], done = [], waiting = [...issues], prog = [];
  const bedsEl = $('#beds'), qEl = $('#queue');
  for (let i = 0; i < nBeds; i++) { const d = document.createElement('div'); d.className = 'bed'; d.innerHTML = `<small>bed ${i + 1}</small><div class="t">empty</div><div class="bar"><i></i></div>`; bedsEl.appendChild(d); beds.push({ el: d, job: null, p: 0 }); }
  let paused = false;
  function draw() {
    qEl.innerHTML = waiting.map(w => `<span>${w}</span>`).join('');
    $('#wDone').textContent = done.length;
    $('#wRun').textContent = beds.filter(b => b.job).length;
    $('#wWait').textContent = waiting.length;
  }
  function tick() {
    if (paused) return;
    for (const b of beds) {
      if (!b.job && waiting.length) { b.job = waiting.shift(); b.p = 0; b.el.className = 'bed busy'; b.el.querySelector('.t').textContent = b.job; draw(); }
      else if (b.job) {
        b.p += 2 + Math.random() * 5;
        const stage = b.p < 30 ? 'draft PR' : b.p < 70 ? 'CI running' : 'merge check';
        b.el.querySelector('small').textContent = `bed ${beds.indexOf(b) + 1} · ${stage}`;
        b.el.querySelector('i').style.width = Math.min(100, b.p) + '%';
        if (b.p >= 100) {
          done.push(b.job); b.el.className = 'bed done'; b.el.querySelector('.t').textContent = '✓ ' + b.job; b.job = null;
          const el = b.el; setTimeout(() => { if (!b.job) { el.className = 'bed'; el.querySelector('.t').textContent = 'empty'; el.querySelector('i').style.width = 0; } }, 900);
          if (!waiting.length && !beds.some(x => x.job)) setTimeout(() => { waiting.push(...issues); done.length = 0; draw(); }, 2500);
          draw();
        }
      }
    }
  }
  draw(); setInterval(tick, 350);
  $('#wToggle').onclick = e => { paused = !paused; e.target.textContent = paused ? 'Resume' : 'Pause'; };

  /* ---------- install tabs ---------- */
  const code = [
    '# in your project\ngit submodule add https://git.grey.ooo/Grey.ooo/agent-standards .claude/agent-standards\n.claude/agent-standards/bin/install.sh',
    '# CLAUDE.md\n@.claude/agent-standards/CLAUDE.md\n@.claude/agent-standards/languages/php/CLAUDE.md   # optional layer\n\n# declare your working agreement mode\nMode: ask-permission   # or: pull-request',
    '# then ask the agent\n/self-check\n\n# keep current\n/latest-latest'
  ];
  const cb = $('#code'); const setTab = i => { $$('#tabs button').forEach((b, k) => b.classList.toggle('on', k === i)); cb.textContent = code[i]; };
  $$('#tabs button').forEach((b, i) => b.onclick = () => setTab(i)); setTab(0);
  $('#copyBtn').onclick = e => { navigator.clipboard && navigator.clipboard.writeText(cb.textContent); e.target.textContent = 'Copied ✓'; setTimeout(() => e.target.textContent = 'Copy', 1400); };
})();
