import test from 'node:test';
import assert from 'node:assert/strict';
import {validateCapture} from '../capture.mjs';

const sample = {schemaVersion: 1, kind: 'page', title: 'Fixture', text: 'Source text.', sourceURL: 'https://example.com/a'};
test('accepts page and selection preserving source', () => {
  assert.deepEqual(validateCapture(sample), sample);
  assert.equal(validateCapture({...sample, kind: 'selection', text: '中文。'}).text, '中文。');
});
test('rejects unsupported URLs, empty and oversized UTF8 text', () => {
  for (const change of [{sourceURL:'chrome://settings'}, {sourceURL:'https://a:b@example.com'}, {sourceURL:'https://exa mple.com'}, {text:' '}, {text:'中'.repeat(26667)}, {kind:'command'}, {schemaVersion:2}]) {
    assert.throws(() => validateCapture({...sample, ...change}));
  }
  assert.equal(validateCapture({...sample, text:'x'.repeat(80000)}).text.length, 80000);
});
