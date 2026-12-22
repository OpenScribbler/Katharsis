// The token-cut journey through the prompt hook, run by `claude plugin test .`:
// one session that starts quiet, asks a question, gets a task notification,
// and compacts. tests/test-token-journey.sh runs the script and Stop-gate half.

import { expect, test } from 'claude-code/testing';
import { DATA, lines, SID, submit, world } from './register-world.ts';

const LEDGER = `${DATA}/ledger/x-p/${SID}.jsonl`;
const QS = 'Question rules for the journey.';
const COUNTERS = 'Katharsis codes continue, never restart. Next free: AT2  Q2';
const row = (code: string, prefix: string, n: number, options: object[] = []) =>
  JSON.stringify({ ts: '2026-12-22T09:00:00Z', code, prefix, n, title: `${code} title`, summary: '', options });

test('a session pays for each line once, and again only after a compaction', async ($, on) => {
  const w = world(on, { outputStyle: 'katharsis:Katharsis' });
  w.attaches = { questions: `${QS}\n` };

  // The first typed turn of a fresh session carries nothing: no classify or verify line.
  expect(lines(await submit($, 'does kref have a json mode?'))).toEqual([]);

  // The reply defined AT1 and asked Q1; the next typed turn gets the question rules once.
  w.files.set(LEDGER, `${row('AT1', 'AT', 1)}\n${row('Q1', 'Q', 1, [{ key: 'a', text: 'a' }, { key: 'b', text: 'b' }])}\n`);
  w.files.set(`${DATA}/.exchange-last-${SID}`, 't\twork-request\t\n');
  const asked = lines(await submit($, 'go on'));
  expect(asked).toContain(QS);
  expect(asked.some((l) => l.startsWith('Open questions: Q1'))).toBe(true);
  expect(lines(await submit($, 'keep going'))).not.toContain(QS);

  // A task notification is stamped with the inherited type and adds nothing.
  expect(lines(await submit($, 'Agent finished', { kind: 'task-notification' }))).toEqual([]);
  expect(w.files.get(`${DATA}/.exchange-state-${SID}`)?.split('\t').slice(1)).toEqual(['work-request', 'inherited\n']);

  // After a compaction the counters line and the question rules come back.
  const resumed = lines(await submit($, 'This session is being continued from a previous conversation that ran out of context.'));
  expect(resumed).toContain(COUNTERS);
  expect(resumed).toContain(QS);
});
