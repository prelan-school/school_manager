import test from 'node:test';
import assert from 'node:assert/strict';
import { detectEarlyWarnings } from './earlyWarning';

const learner = (id: string, enrollmentStatus = 'Active') => ({ id, name: id, enrollmentStatus });
const a = (learnerId: string, date: string, mastery: string, scorePercent: number) =>
  ({ id: `${learnerId}${date}`, learnerId, date, mastery, scorePercent });
const att = (learnerId: string, date: string, status: string) =>
  ({ id: `${learnerId}${date}`, learnerId, date, status });

test('flags repeated low mastery', () => {
  const state = {
    learners: [learner('l1')],
    assessments: [a('l1', '2026-01-01', 'Meeting', 70), a('l1', '2026-02-01', 'Approaching', 45), a('l1', '2026-03-01', 'Developing', 30)],
    attendanceRecords: [],
  } as never;
  const flags = detectEarlyWarnings(state, '2026-03-02');
  assert.equal(flags.length, 1);
  assert.match(flags[0].reasons.join(), /Approaching\/Developing/);
});

test('flags a steep score decline even when mastery label holds', () => {
  const state = {
    learners: [learner('l1')],
    assessments: [a('l1', '2026-01-01', 'Exceeding', 95), a('l1', '2026-02-01', 'Meeting', 85), a('l1', '2026-03-01', 'Meeting', 80), a('l1', '2026-04-01', 'Meeting', 72)],
    attendanceRecords: [],
  } as never;
  assert.match(detectEarlyWarnings(state, '2026-04-02')[0].reasons.join(), /fell 23/);
});

test('flags attendance clusters only inside the 14-day window', () => {
  const state = {
    learners: [learner('l1'), learner('l2')],
    assessments: [],
    attendanceRecords: [
      att('l1', '2026-03-01', 'absent'), att('l1', '2026-03-03', 'late'), att('l1', '2026-03-05', 'absent'),
      att('l2', '2026-01-01', 'absent'), att('l2', '2026-01-02', 'absent'), att('l2', '2026-01-03', 'absent'),
    ],
  } as never;
  const flags = detectEarlyWarnings(state, '2026-03-06');
  assert.deepEqual(flags.map((f) => f.learnerId), ['l1']);
});

test('ignores alumni and healthy learners', () => {
  const state = {
    learners: [learner('l1', 'Alumni'), learner('l2')],
    assessments: [a('l1', '2026-01-01', 'Developing', 10), a('l1', '2026-02-01', 'Developing', 10)],
    attendanceRecords: [],
  } as never;
  assert.equal(detectEarlyWarnings(state, '2026-03-01').length, 0);
});
