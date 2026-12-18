import test from 'node:test';
import assert from 'node:assert/strict';
import {localParts,scoreFrom,integerOrNull} from './index.js';
test('timezone Brasilia', () => {
  assert.deepEqual(localParts(new Date('2026-12-11T07:00:00Z')),{day:'2026-12-11',hour:4,minute:0});
});
test('sleep score must match local date', () => {
  assert.equal(scoreFrom({calendarDate:'2026-12-11',sleepScores:{overall:{value:82}}},'2026-12-11'),82);
  assert.equal(scoreFrom({calendarDate:'2026-12-10',sleepScores:{overall:{value:82}}},'2026-12-11'),null);
});
test('no invalid hydration values', () => {
  assert.equal(integerOrNull(null),null);
  assert.equal(integerOrNull(-1),null);
  assert.equal(integerOrNull(2000),2000);
});
