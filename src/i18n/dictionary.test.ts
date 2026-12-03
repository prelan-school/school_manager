import test from 'node:test';
import assert from 'node:assert/strict';
import { SW, formatChildCount, normalizeLang, translate } from './dictionary';

test('English is returned unchanged', () => {
  assert.equal(translate('en', 'Sign Out'), 'Sign Out');
});

test('Swahili translation is used when present, English fallback otherwise', () => {
  assert.equal(translate('sw', 'Sign Out'), 'Toka');
  assert.equal(translate('sw', 'Some untranslated string'), 'Some untranslated string');
});

test('no Swahili entry is empty or identical to its key', () => {
  for (const [en, sw] of Object.entries(SW)) {
    assert.ok(sw.trim().length > 0, `empty translation for "${en}"`);
    assert.notEqual(sw, en, `untranslated entry "${en}"`);
  }
});

test('child count formatting handles singular and plural in both languages', () => {
  assert.equal(formatChildCount('en', 1), '1 child');
  assert.equal(formatChildCount('en', 2), '2 children');
  assert.equal(formatChildCount('sw', 1), 'mtoto 1');
  assert.equal(formatChildCount('sw', 3), 'watoto 3');
});

test('normalizeLang rejects unknown values', () => {
  assert.equal(normalizeLang('fr'), 'en');
  assert.equal(normalizeLang('sw'), 'sw');
  assert.equal(normalizeLang(null), 'en');
});
