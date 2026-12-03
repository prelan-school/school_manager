import test from 'node:test';
import assert from 'node:assert/strict';
import { toCsv } from './csv';

const cols = [
  { header: 'Name', value: (r: { n: string }) => r.n },
  { header: 'Score', value: (r: { n: string }) => r.n.length },
];

test('escapes commas, quotes and newlines', () => {
  const out = toCsv([{ n: 'Doe, "Jane"\nX' }], cols);
  assert.ok(out.includes('"Doe, ""Jane""\nX"'));
});

test('neutralises spreadsheet formula injection', () => {
  const out = toCsv([{ n: '=HYPERLINK("http://evil")' }, { n: '@SUM(A1)' }], cols);
  assert.ok(out.includes(`"'=HYPERLINK(""http://evil"")"`));
  assert.ok(out.includes("'@SUM(A1)"));
});

test('plain negative numbers are not mangled', () => {
  const out = toCsv([{ n: '-5' }], cols);
  assert.ok(out.includes('\r\n-5,2'));
});

test('starts with a BOM and uses CRLF', () => {
  const out = toCsv([{ n: 'a' }], cols);
  assert.equal(out.charCodeAt(0), 0xfeff);
  assert.ok(out.includes('\r\n'));
});
