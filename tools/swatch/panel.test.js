// Test of the answer panel in a headless browser. Run: node tools/swatch/panel.test.js
// It needs Chromium or Chrome, and Node 22 or newer. Without them it prints SKIP and passes.
'use strict';
const assert = require('node:assert');
const {spawn, spawnSync} = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');

const browser = [process.env.CHROMIUM, 'chromium', 'chromium-browser', 'google-chrome', 'google-chrome-stable']
  .find(name => name && spawnSync(name, ['--version']).status === 0);
if (!browser || typeof WebSocket === 'undefined') {
  const need = process.env.SWATCH_REQUIRE_BROWSER === '1';
  console.log((need ? 'FAIL' : 'SKIP') + ' panel test: ' + (browser ? 'this Node has no WebSocket' : 'no Chromium or Chrome'));
  process.exit(need ? 1 : 0);
}

const PAGE = `<!doctype html><meta charset="utf-8">
<select id="look"><option value="white">White</option><option value="blue">Blue</option></select>
<script type="application/json" id="swatch-questions">
{"id": "panel", "designs": [{"id": "box", "changes": ["Bigger"]}, {"id": "done", "settled": true}],
 "questions": [{"id": "look", "text": "Which look?", "control": "#look", "pick": "white",
   "options": [{"value": "white", "label": "White"}, {"value": "blue", "label": "Blue"}]}]}
</script>`;

const wait = ms => new Promise(r => setTimeout(r, ms));
const firstMatch = (stream, pattern) => new Promise((resolve, reject) => {
  let text = '';
  const timer = setTimeout(() => reject(new Error('no line: ' + pattern)), 20000);
  stream.on('data', d => { text += d; const m = text.match(pattern); if (m) { clearTimeout(timer); resolve(m); } });
});

(async () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'swatch-panel-'));
  const pages = path.join(dir, 'pages'), out = path.join(dir, 'out');
  fs.mkdirSync(pages);
  fs.writeFileSync(path.join(pages, 'page.html'), PAGE);
  const port = 20000 + Math.floor(Math.random() * 20000);
  const server = spawn('python3', ['-I', path.join(__dirname, 'serve.py'), pages, '--out', out, '--port', String(port)]);
  const chrome = spawn(browser, ['--headless=new', '--no-sandbox', '--remote-debugging-port=0',
    '--user-data-dir=' + path.join(dir, 'profile'), 'about:blank'], {env: {...process.env, DISPLAY: '', WAYLAND_DISPLAY: ''}});
  let failed = 0;
  try {
    await firstMatch(server.stderr, /serving/);
    const debug = new URL((await firstMatch(chrome.stderr, /ws:\/\/\S+/))[0]);
    const target = (await (await fetch(`http://${debug.host}/json`)).json()).find(t => t.type === 'page');
    const socket = new WebSocket(target.webSocketDebuggerUrl);
    await new Promise(r => { socket.onopen = r; });
    let id = 0;
    const replies = {};
    socket.onmessage = e => { const m = JSON.parse(e.data); if (m.id) replies[m.id](m); };
    const send = (method, params = {}) => new Promise(r => { replies[++id] = r; socket.send(JSON.stringify({id, method, params})); });
    const run = async expression => (await send('Runtime.evaluate', {expression, returnByValue: true})).result.result.value;
    const root = 'document.querySelector("#swatch-decide").shadowRoot';
    const load = async () => {
      await send('Page.navigate', {url: `http://127.0.0.1:${port}/page.html`});
      for (let i = 0; i < 100; i++) { await wait(100); if (await run('!!document.querySelector("#swatch-decide")')) return; }
      throw new Error('no panel');
    };
    const shown = () => run(`[...${root}.querySelectorAll("[data-d],[data-q]")].map(e => e.dataset.d || e.dataset.q).join()`);
    const check = async (name, got, want) => {
      try { assert.strictEqual(await got, want); console.log('ok   ' + name); }
      catch (e) { failed = 1; console.log('FAIL ' + name + ': ' + e.message); }
    };

    await send('Page.enable');
    await load();
    await check('a settled item is hidden', shown(), 'box,look');
    await check('nothing starts selected', run(`${root}.querySelectorAll("input:checked,[aria-pressed=true]").length`), 0);
    await run(`${root}.querySelector('input[value="blue"]').click()`);
    await check('a choice drives the control of the page', run('document.querySelector("#look").value'), 'blue');
    await run(`${root}.querySelector('.accept').click(); ${root}.querySelector('.save').click()`);
    const [, file] = await firstMatch(server.stdout, /SAVED (\S+)/);
    const saved = JSON.parse(fs.readFileSync(file, 'utf8'));
    await check('the save holds the decision', saved.designs[0].decision, 'accept');
    await check('the save holds the answer', saved.answers[0].value, 'blue');
    await load();
    await check('the next round hides each clear answer', shown(), '');
    await send('Page.navigate', {url: `http://127.0.0.1:${port}/`});
    await wait(1500);
    await check('the list shows the answered page', run('document.querySelector("#done").textContent.includes("page.html")'), true);
    await check('nothing waits', run('document.querySelector("#open").textContent'), 'Nothing waits for you.');
  } catch (e) {
    failed = 1;
    console.log('FAIL panel test: ' + e.message);
  } finally {
    chrome.kill();
    server.kill();
    await wait(500);
    fs.rmSync(dir, {recursive: true, force: true});
  }
  process.exit(failed);
})();
