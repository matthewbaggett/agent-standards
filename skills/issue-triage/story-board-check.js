// Story-board check: every open issue on a board, and every card in the right column.
//
// Run it in a logged-in Forgejo tab on any page of the repo you check, for example
// https://git.grey.ooo/<owner>/<repo>/projects. Paste the whole file into the browser tool's
// JavaScript runner (Claude-in-Chrome `javascript_tool`) or the devtools console.
//
// The full check can take more than 45 seconds. That's longer than `javascript_tool` waits
// for one call. So the file doesn't wait for the check. It starts the check, returns at once,
// and puts the state in the global `window.__sb`. Poll it with more `javascript_tool` calls:
//
//   window.__sb.done     false while the check runs. true when it stops.
//   window.__sb.result   the result, when the check finishes.
//   window.__sb.error    the error message, when the check fails.
//
// It only reads, unless you set `apply: true`. Then it moves each card in the wrong column.
// It never puts an issue on a board, never takes one off, and never starts a board.
// It never closes a board either. Boards stay open, and a finished story keeps its board
// with every card in Done. That board passes. The check reads closed boards too, so an issue
// on a closed board still counts as on a board. It lists each closed board in closedBoards.
// Only the triage session runs it with `apply: true`. A background worker never does: every
// session shares one browser login. See docs/Topics/Story-Boards.md.
//
// Options. Set them in an earlier call, then paste this file unchanged. For example, set
// the global `STORY_BOARD_OPTIONS` to `{ apply: true, working: [1863] }` first.
//
//   apply        false (default) reports. true also moves each misplaced card.
//   working      issue numbers a worker has now (the ward's beds). null (default) means
//                "unknown": an open card in In Progress with no other signal stays there,
//                and shows in inProgressUnproved. An array makes that list a move instead.
//   currentWave  the milestone title of the wave now running. null (default) takes the open
//                milestone "Wave <n>..." with the lowest <n>. A repo with no such milestone
//                (its milestones are story names, say) has no wave. The check then skips the
//                wave rule and the Backlog fallback, and leaves each card where it is.
//   exempt       issue numbers exempt from boards. null (default) reads the consuming repo's
//                docs/story-boards.md: every #N in its "## Exempt" section.
//   chunked      board ids worked one chunk at a time. null (default) reads the Mode
//                column of the "## Stories" table in the same file.
//
// The column rules. The first rule that holds wins:
//
//   Done         the issue has the state `closed`.
//   In Progress  it carries the in-progress label, or it's in `working`, or an open PR
//                closes it (a closing keyword before #N in the PR title or body).
//   To Do        its milestone is the current wave, and it isn't blocked or needs-scoping.
//                On a board whose Mode is "chunked" in the story table, the triage session
//                picks the one chunk that goes next. So the check leaves a To Do-ready card
//                in Backlog or To Do where it sits, and reports noNextChunk when none is in To Do.
//   Backlog      anything else.
//
// With no current wave, the last two rules don't apply. A card that no signal puts in Done or
// In Progress stays in its column. The check never moves it, and lists it in `waveless`.
//
// The result:
//   unboarded            open issues on no board, minus the exempt list. Place each one.
//   misplaced            cards in the wrong column: { board, number, from, to, why }.
//   moved                the moves this run made (apply only).
//   inProgressUnproved   open cards in In Progress with no signal. Confirm a worker has them.
//   waveless             with no current wave: open cards in To Do or In Progress that no
//                        signal explains. The check left each one where it is.
//   noNextChunk          chunked boards with To Do-ready cards but none in To Do.
//   exemptButBoarded     exempt issues a board holds anyway. Fix the list or the board.
//   exemptClosed         exempt issues with the state `closed`. Drop them from the list.
//   boardsNotInTable     boards the story table doesn't name. Add a row.
//   tableRowsNoBoard     story-table rows that name no board. Fix the row.
//   closedBoards         boards someone closed. Reopen each one in the web UI.
//   boardErrors          boards that lack one of the four columns.

window.__sb = { done: false, started: new Date().toISOString() };

(async () => {
  const OPTIONS = {
    apply: false,
    working: null,
    currentWave: null,
    exempt: null,
    chunked: null,
    ...(window.STORY_BOARD_OPTIONS || {}),
  };
  const STORY_DOC = 'docs/story-boards.md';
  const LABEL_IN_PROGRESS = '⏳in-progress';
  const LABELS_NOT_READY = ['blocked', 'needs-scoping'];
  const COLUMNS = ['Backlog', 'To Do', 'In Progress', 'Done'];
  const CLOSES = /\b(?:close[sd]?|fix(?:e[sd])?|resolve[sd]?)\b[\s:]+(?:[\w.-]+\/[\w.-]+)?#(\d+)\b/gi;

  const [owner, repo] = location.pathname.split('/').filter(Boolean);
  if (!owner || !repo) {
    throw new Error('Open a page inside the repo first, for example /<owner>/<repo>/projects');
  }
  const base = `/${owner}/${repo}`;
  // git.grey.ooo pages carry no CSRF token, and the move route works without one (2026-09-28).
  // Send the header only when the page has a token.
  const csrf = document.querySelector('meta[name=_csrf]')?.content || window.config?.csrfToken;
  const moveHeaders = { 'Content-Type': 'application/json', ...(csrf ? { 'X-Csrf-Token': csrf } : {}) };
  const parse = (html) => new DOMParser().parseFromString(html, 'text/html');
  const get = async (path) => {
    const res = await fetch(path, { credentials: 'same-origin' });
    if (!res.ok) {
      throw new Error(`${res.status} on ${path}`);
    }
    return res;
  };
  // The issue pickers' web route. /api/v1 wants a token and ignores the session cookie.
  const search = async (query) => {
    const out = [];
    for (let page = 1; page < 200; page += 1) {
      const batch = await (await get(`${base}/issues/search?${query}&limit=50&page=${page}`)).json();
      out.push(...batch);
      if (batch.length < 50) {
        break;
      }
    }
    return out;
  };

  // 1. The story doc: the story table and the exempt list.
  const doc = { stories: new Map(), exempt: [], found: false };
  const docRes = await fetch(`${base}/raw/branch/HEAD/${STORY_DOC}`, { credentials: 'same-origin' });
  if (docRes.ok) {
    doc.found = true;
    let section = '';
    let header = null;
    for (const line of (await docRes.text()).split('\n')) {
      if (/^##\s/.test(line)) {
        section = line.replace(/^##\s+/, '').trim().toLowerCase();
        header = null;
        continue;
      }
      if (section.startsWith('exempt')) {
        for (const m of line.matchAll(/#(\d+)\b/g)) {
          doc.exempt.push(Number(m[1]));
        }
      }
      if (section.startsWith('stories') && line.startsWith('|')) {
        const cells = line.split('|').slice(1, -1).map((c) => c.trim());
        if (!header) {
          header = cells.map((c) => c.toLowerCase());
        } else if (!/^-+$/.test(cells[0])) {
          const id = Number((cells[0].match(/\d+/) || [])[0]);
          const mode = (cells[header.indexOf('mode')] || '').toLowerCase();
          if (id) {
            doc.stories.set(id, { id, chunked: mode.includes('chunk') });
          }
        }
      }
    }
  }
  const exempt = new Set(Array.isArray(OPTIONS.exempt) ? OPTIONS.exempt : doc.exempt);
  const working = Array.isArray(OPTIONS.working) ? new Set(OPTIONS.working) : null;

  // 2. The current wave.
  let currentWave = OPTIONS.currentWave;
  if (!currentWave) {
    const mdoc = parse(await (await get(`${base}/milestones?state=open`)).text());
    const waves = [...mdoc.querySelectorAll('a[href*="/milestone/"]')]
      .map((a) => a.textContent.trim())
      .map((t) => ({ t, n: Number((t.match(/^Wave (\d+)\b/) || [])[1]) }))
      .filter((w) => w.n)
      .sort((a, b) => a.n - b.n);
    currentWave = waves.length ? waves[0].t : null;
  }

  // 3. Open PRs, and the issues each one closes.
  const closedByPr = new Map();
  for (const pr of await search('state=open&type=pulls')) {
    for (const m of `${pr.title}\n${pr.body || ''}`.matchAll(CLOSES)) {
      closedByPr.set(Number(m[1]), pr.number);
    }
  }

  // 4. Every board, open and closed, across every page of the project list. Boards stay
  // open, so a closed one is a mistake to report. Its cards still count as on a board.
  const boards = new Map();
  for (const state of ['open', 'closed']) {
    for (let page = 1; page < 50; page += 1) {
      const list = parse(await (await get(`${base}/projects?state=${state}&page=${page}`)).text());
      let found = 0;
      for (const a of list.querySelectorAll(`a[href^="${base}/projects/"]`)) {
        const m = a.getAttribute('href').match(/\/projects\/(\d+)$/);
        if (m && !boards.has(Number(m[1]))) {
          boards.set(Number(m[1]), { id: Number(m[1]), title: a.textContent.trim(), state });
          found += 1;
        }
      }
      if (found === 0) {
        break;
      }
    }
  }
  if (boards.size === 0) {
    throw new Error('No board found. Check the login, or start the first story board.');
  }

  // Returns [column, why], or null when no rule applies. Only the missing wave gives null.
  const want = (issue) => {
    const labels = (issue.labels || []).map((l) => l.name);
    if (issue.state === 'closed') {
      return ['Done', 'closed'];
    }
    if (labels.includes(LABEL_IN_PROGRESS)) {
      return ['In Progress', LABEL_IN_PROGRESS];
    }
    if (working && working.has(issue.number)) {
      return ['In Progress', 'a worker has it'];
    }
    if (closedByPr.has(issue.number)) {
      return ['In Progress', `PR #${closedByPr.get(issue.number)} closes it`];
    }
    if (!currentWave) {
      return null;
    }
    const ready = issue.milestone && issue.milestone.title === currentWave
      && !labels.some((l) => LABELS_NOT_READY.includes(l));
    return ready ? ['To Do', `in ${currentWave}`] : ['Backlog', 'not in the current wave, or not ready'];
  };

  // 5. Each board: its columns, its cards, and where each card belongs.
  const boarded = new Set();
  const result = {
    repo: `${owner}/${repo}`,
    checkedAt: new Date().toISOString(),
    currentWave,
    storyDoc: doc.found ? STORY_DOC : `${STORY_DOC} (missing)`,
    apply: Boolean(OPTIONS.apply),
    unboarded: [],
    misplaced: [],
    moved: [],
    inProgressUnproved: [],
    waveless: [],
    noNextChunk: [],
    exemptButBoarded: [],
    exemptClosed: [],
    boardsNotInTable: [],
    tableRowsNoBoard: [...doc.stories.keys()].filter((id) => !boards.has(id)),
    closedBoards: [...boards.values()].filter((b) => b.state === 'closed')
      .map((b) => ({ board: b.id, title: b.title })),
    boardErrors: [],
    boards: [],
  };

  for (const board of boards.values()) {
    const page = parse(await (await get(`${base}/projects/${board.id}`)).text());
    const issues = new Map((await search(`state=all&type=issues&project=${board.id}`)).map((i) => [i.id, i]));
    const columns = new Map();
    for (const col of page.querySelectorAll('.project-column')) {
      const title = col.querySelector('.project-column-title-label')?.textContent.trim() || '';
      const name = COLUMNS.find((c) => c.toLowerCase() === title.toLowerCase());
      if (name) {
        columns.set(name, {
          id: col.dataset.id,
          cards: [...col.querySelectorAll('.issue-card[data-issue]')].map((c) => Number(c.dataset.issue)),
        });
      }
    }
    const missing = COLUMNS.filter((c) => !columns.has(c));
    if (missing.length) {
      result.boardErrors.push({ board: board.id, title: board.title, missing });
      continue;
    }
    if (doc.found && !doc.stories.has(board.id)) {
      result.boardsNotInTable.push({ board: board.id, title: board.title });
    }
    const chunked = Array.isArray(OPTIONS.chunked)
      ? OPTIONS.chunked.includes(board.id)
      : doc.stories.get(board.id)?.chunked || false;
    const moves = [];
    let readyInBacklog = 0;
    let readyInToDo = 0;
    for (const [from, col] of columns) {
      for (const id of col.cards) {
        boarded.add(id);
        const issue = issues.get(id);
        if (!issue) {
          continue;
        }
        const rule = want(issue);
        if (!rule) {
          if (from === 'In Progress' && !working) {
            result.inProgressUnproved.push({ board: board.id, number: issue.number, title: issue.title });
          } else if (from !== 'Backlog') {
            result.waveless.push({ board: board.id, number: issue.number, title: issue.title, column: from });
          }
          continue;
        }
        let [to, why] = rule;
        if (from === 'In Progress' && to !== 'In Progress' && to !== 'Done' && !working) {
          result.inProgressUnproved.push({ board: board.id, number: issue.number, title: issue.title });
          to = 'In Progress';
        }
        if (chunked && to === 'To Do') {
          readyInToDo += from === 'To Do' ? 1 : 0;
          readyInBacklog += from === 'Backlog' ? 1 : 0;
          if (from === 'Backlog') {
            to = 'Backlog';
          }
        }
        if (to !== from) {
          moves.push({ board: board.id, number: issue.number, id, from, to, why });
        }
      }
    }
    if (chunked && readyInToDo === 0 && readyInBacklog > 0) {
      result.noNextChunk.push({ board: board.id, title: board.title, readyInBacklog });
    }
    result.misplaced.push(...moves.map(({ id, ...m }) => m));

    if (OPTIONS.apply && moves.length) {
      for (const target of COLUMNS) {
        const incoming = moves.filter((m) => m.to === target).map((m) => m.id);
        if (!incoming.length) {
          continue;
        }
        const order = columns.get(target).cards.concat(incoming);
        const res = await fetch(`${base}/projects/${board.id}/${columns.get(target).id}/move`, {
          method: 'POST',
          credentials: 'same-origin',
          headers: moveHeaders,
          body: JSON.stringify({ issues: order.map((issueID, sorting) => ({ issueID, sorting })) }),
        });
        if (!res.ok) {
          throw new Error(`${res.status} moving cards to ${target} on board ${board.id}`);
        }
        result.moved.push(...moves.filter((m) => m.to === target).map(({ id, ...m }) => m));
      }
    }
    result.boards.push({
      id: board.id,
      title: board.title,
      chunked,
      counts: Object.fromEntries(COLUMNS.map((c) => [c, columns.get(c).cards.length])),
    });
  }

  // 6. Open issues on no board, and a check of the exempt list.
  const open = (await search('state=open&type=issues')).filter((i) => !i.pull_request);
  const openNumbers = new Set(open.map((i) => i.number));
  const row = (i) => ({ number: i.number, id: i.id, title: i.title, url: i.html_url });
  result.unboarded = open.filter((i) => !boarded.has(i.id) && !exempt.has(i.number)).map(row);
  result.exemptButBoarded = open.filter((i) => boarded.has(i.id) && exempt.has(i.number)).map(row);
  result.exemptClosed = [...exempt].filter((n) => !openNumbers.has(n));
  result.openIssues = open.length;
  return result;
})().then(
  (result) => {
    window.__sb = { ...window.__sb, done: true, result };
  },
  (error) => {
    window.__sb = { ...window.__sb, done: true, error: String(error?.message || error) };
  },
);

'Started. Poll window.__sb until done is true.';
