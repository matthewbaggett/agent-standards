// Test of the round filter in decide.js. Run: node tools/swatch/decide.test.js
'use strict';
const assert = require('node:assert');
const round = require('./decide.js');

const spec = {id: 'page', designs: [{id: 'd'}], questions: [{id: 'q', options: ['a', 'b']}]};
const past = (design, answer) => ({designs: design ? {d: design} : {}, answers: answer ? {q: answer} : {}});
const open = (s, p) => [...round(s, p).designs, ...round(s, p).questions].map(i => i.id).join();

const cases = [
  ['nothing saved: all open', spec, past(), 'd,q'],
  ['plain Accept and a picked option: settled', spec, past({decision: 'accept'}, {value: 'a'}), ''],
  ['Reject stays open', spec, past({decision: 'reject'}, {value: 'a'}), 'd'],
  ['no decision stays open', spec, past({decision: null}, {value: null}), 'd,q'],
  ['Accept with a ticked change stays open', spec, past({decision: 'accept', changes: ['x']}), 'd,q'],
  ['Accept with feedback stays open', spec, past({decision: 'accept', feedback: 'x'}, {value: 'a'}), 'd'],
  ['a note keeps a question open', spec, past({decision: 'accept'}, {value: 'a', note: 'why'}), 'q'],
  ['"Something else" stays open', spec, past({decision: 'accept'}, {value: 'other'}), 'q'],
  ['a higher rev reopens an item', {id: 'page', designs: [{id: 'd', rev: 2}], questions: []},
    past({decision: 'accept', rev: 1}), 'd'],
  ['settled and chosen are hidden', {id: 'page', designs: [{id: 'd', settled: true}], questions: [{id: 'q', chosen: 'a'}]},
    past(), ''],
];
let failed = 0;
for (const [name, s, p, want] of cases) {
  try {
    assert.strictEqual(open(s, p), want);
    console.log('ok   ' + name);
  } catch (e) {
    failed = 1;
    console.log('FAIL ' + name + ': ' + e.message);
  }
}
assert.strictEqual(round({id: 'page'}, past()).designs[0].id, 'page');
assert.strictEqual(round(spec, past()).unanswered, 2);
assert.strictEqual(round(spec, past({decision: 'reject'}, {value: 'other'})).unanswered, 0);
assert.strictEqual(round(spec, past({decision: null}, {value: null, note: ''})).unanswered, 2);
process.exit(failed);
