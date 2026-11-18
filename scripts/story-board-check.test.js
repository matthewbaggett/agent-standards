// Test for skills/issue-triage/story-board-check.js. Run: node scripts/story-board-check.test.js
// It runs the script in Node with a fake browser: a fake fetch serves JSON, and a fake
// DOMParser turns that JSON into the few selectors the script reads. No network.
const fs = require('fs');
const path = require('path');
const vm = require('vm');

const SRC = fs.readFileSync(path.join(__dirname, '..', 'skills/issue-triage/story-board-check.js'), 'utf8');
const BASE = '/o/r';

async function run(world, options) {
  const moves = [];
  const fake = (data) => ({
    querySelectorAll(sel) {
      if (sel.includes('/milestone/')) {
        return data.milestones.map((t) => ({ textContent: t }));
      }
      if (sel.includes('/projects/')) {
        return data.boards.map((b) => ({ textContent: b.title, getAttribute: () => `${BASE}/projects/${b.id}` }));
      }
      if (sel === '.project-column') {
        return data.columns.map((c) => ({
          dataset: { id: String(c.id) },
          querySelector: () => ({ textContent: c.name }),
          querySelectorAll: () => c.cards.map((n) => ({ dataset: { issue: String(n) } })),
        }));
      }
      return [];
    },
  });
  const json = (body) => Promise.resolve({ ok: true, json: async () => body, text: async () => JSON.stringify(body) });
  const window = { STORY_BOARD_OPTIONS: options };
  const ctx = {
    window,
    location: { pathname: `${BASE}/projects` },
    document: { querySelector: () => null },
    DOMParser: class { parseFromString(t) { return fake(JSON.parse(t)); } },
    Map, Set, Array, Object, Number, Date, Error, String, Boolean, JSON, Promise,
    fetch: (url, init) => {
      if (init && init.method === 'POST') {
        moves.push(url);
        return json({ ok: true });
      }
      if (url.includes('/raw/branch/')) return Promise.resolve({ ok: false });
      if (url.includes('/milestones')) return json({ milestones: world.milestones, boards: [], columns: [] });
      if (url.includes('/issues/search')) {
        if (url.includes('type=pulls')) return json([]);
        if (url.includes('project=')) return json(world.issues);
        return json(world.issues.filter((i) => i.state === 'open'));
      }
      if (/\/projects\?state=open&page=1/.test(url)) return json({ milestones: [], boards: [{ id: 7, title: 'Story' }], columns: [] });
      if (url.includes('/projects?')) return json({ milestones: [], boards: [], columns: [] });
      if (url.includes('/projects/7')) return json({ milestones: [], boards: [], columns: world.columns });
      throw new Error(`unexpected ${url}`);
    },
  };
  vm.runInNewContext(SRC, ctx);
  for (let i = 0; i < 200 && !window.__sb.done; i += 1) await new Promise((r) => setTimeout(r, 5));
  if (window.__sb.error) throw new Error(window.__sb.error);
  return { result: window.__sb.result, moves };
}

const issue = (id, extra = {}) => ({ id, number: id, title: `t${id}`, state: 'open', labels: [], milestone: null, html_url: '', ...extra });
const cols = (o) => ['Backlog', 'To Do', 'In Progress', 'Done'].map((name, i) => ({ id: i + 1, name, cards: o[name] || [] }));

let fail = 0;
const check = (name, ok) => { if (!ok) { fail += 1; console.log(`FAIL ${name}`); } };

(async () => {
  // Waveless: milestones are story names. Nothing moves, except by the two signal rules.
  const waveless = {
    milestones: ['Story alpha', 'Story beta'],
    issues: [
      issue(1, { milestone: { title: 'Story alpha' } }), // To Do, no signal
      issue(2), // In Progress, no signal
      issue(3, { state: 'closed' }), // Closed, not in Done
      issue(4, { labels: [{ name: '⏳in-progress' }] }), // claim label, in Backlog
      issue(5), // Backlog
    ],
    columns: cols({ 'To Do': [1], 'In Progress': [2], Backlog: [4, 5], Done: [] }),
  };
  waveless.columns[3].cards = [];
  waveless.columns[0].cards.push(3);
  let r = await run(waveless, { apply: true });
  check('waveless: currentWave null', r.result.currentWave === null);
  check('waveless: closed goes to Done', r.result.moved.some((m) => m.number === 3 && m.to === 'Done'));
  check('waveless: claim label goes to In Progress', r.result.moved.some((m) => m.number === 4 && m.to === 'In Progress'));
  check('waveless: no card moves to To Do or Backlog', !r.result.moved.some((m) => m.to === 'To Do' || m.to === 'Backlog'));
  check('waveless: unclaimed In Progress card stays', !r.result.misplaced.some((m) => m.number === 2));
  check('waveless: unclaimed In Progress card is unproved', r.result.inProgressUnproved.some((m) => m.number === 2));
  check('waveless: To Do card is listed', r.result.waveless.some((m) => m.number === 1));
  check('waveless: Backlog card is not listed', !r.result.waveless.some((m) => m.number === 5));

  // Waveless with a working list: the In Progress card shows under waveless and doesn't move.
  r = await run(waveless, { apply: false, working: [] });
  check('waveless+working: In Progress card stays', !r.result.misplaced.some((m) => m.number === 2));
  check('waveless+working: In Progress card in waveless', r.result.waveless.some((m) => m.number === 2));

  // With a wave: the old rules hold.
  const waved = {
    ...waveless,
    milestones: ['Wave 1: first'],
    issues: [issue(1, { milestone: { title: 'Wave 1: first' } }), issue(2), issue(3, { state: 'closed' }), issue(4, { labels: [{ name: '⏳in-progress' }] }), issue(5)],
  };
  r = await run(waved, { apply: false, working: [] });
  check('wave: current wave found', r.result.currentWave === 'Wave 1: first');
  check('wave: unclaimed In Progress card goes to Backlog', r.result.misplaced.some((m) => m.number === 2 && m.to === 'Backlog'));
  check('wave: waveless stays empty', r.result.waveless.length === 0);

  console.log(fail ? `${fail} failed` : 'all passed');
  process.exit(fail ? 1 : 0);
})().catch((e) => { console.log(`ERROR ${e.message}`); process.exit(1); });
