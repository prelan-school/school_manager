import test from 'node:test';
import assert from 'node:assert/strict';
import { pseudonymizeSnapshot } from './aiSummaryPayload';

const state = {
  learners: [
    { id: 'l1', name: 'Amani Otieno' },
    { id: 'l2', name: 'Amani' },
  ],
} as never;

test('pseudonymizeSnapshot hides names, including inside free text', () => {
  const snap = {
    a: [{ learner: 'Amani Otieno', note: 'Amani Otieno was late; Amani helped.' }],
  };
  const { snapshot } = pseudonymizeSnapshot(snap, state);
  const json = JSON.stringify(snapshot);
  assert.ok(!json.includes('Amani'));
  assert.match(json, /Learner-00\d/);
});

test('restore maps aliases in an AI response back to real names', () => {
  const { snapshot, restore } = pseudonymizeSnapshot({ x: 'Amani Otieno' }, state);
  const alias = (snapshot as { x: string }).x;
  const restored = restore({ overview: `${alias} needs support` });
  assert.equal(restored.overview, 'Amani Otieno needs support');
});

test('longer names are replaced before their prefixes', () => {
  const { snapshot } = pseudonymizeSnapshot({ x: 'Amani Otieno' }, state);
  assert.equal(/Learner-\d{3} Otieno/.test((snapshot as { x: string }).x), false);
});

test('empty learner list leaves the snapshot untouched', () => {
  const { snapshot } = pseudonymizeSnapshot({ x: 'hello' }, { learners: [] } as never);
  assert.deepEqual(snapshot, { x: 'hello' });
});
