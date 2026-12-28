import test from "node:test";
import assert from "node:assert/strict";
import {
  extractParentRollCallEntries,
  isValidIsoDate,
} from "./roll_call_helpers";

test("extractParentRollCallEntries returns only allowed learners and never leaks classmates", () => {
  const entries = extractParentRollCallEntries({
    allowedLearnerIds: new Set(["lrn_child_a"]),
    sinceDate: "2026-05-01",
    rollCalls: [
      {
        id: "2026_cls_4e_2026-05-12",
        year: "2026",
        classroomId: "cls_4e",
        date: "2026-05-12",
        loggedById: "tch_01",
        gradeLevel: "Grade 4",
        statuses: {
          lrn_child_a: "late",
          lrn_other_1: "absent",
          lrn_other_2: "present",
        },
        remarks: {
          lrn_child_a: "Bus delayed",
          lrn_other_1: "Private medical note",
        },
        customFieldsByLearner: {
          lrn_child_a: { uniform_compliant: true },
          lrn_other_1: { uniform_compliant: false },
        },
      },
      {
        id: "2026_cls_4e_2026-04-20",
        year: "2026",
        classroomId: "cls_4e",
        date: "2026-04-20",
        loggedById: "tch_01",
        statuses: {
          lrn_child_a: "present",
        },
      },
    ],
  });

  assert.equal(entries.length, 1);
  assert.equal(entries[0].learnerId, "lrn_child_a");
  assert.equal(entries[0].status, "late");
  assert.equal(entries[0].remark, "Bus delayed");
  assert.equal(entries[0].teacherId, "tch_01");
  assert.equal(entries[0].classroomId, "cls_4e");
  assert.deepEqual(entries[0].customFields, { uniform_compliant: true });

  const serialized = JSON.stringify(entries);
  assert.equal(serialized.includes("lrn_other_1"), false);
  assert.equal(serialized.includes("Private medical note"), false);
});

test("extractParentRollCallEntries sanitizes unknown statuses and respects empty allowed set", () => {
  const empty = extractParentRollCallEntries({
    allowedLearnerIds: new Set(),
    rollCalls: [
      {
        id: "2026_cls_4e_2026-05-12",
        date: "2026-05-12",
        statuses: { lrn_child_a: "absent" },
      },
    ],
  });
  assert.equal(empty.length, 0);

  const sanitized = extractParentRollCallEntries({
    allowedLearnerIds: new Set(["lrn_child_a"]),
    rollCalls: [
      {
        id: "2026_cls_4e_2026-05-12",
        date: "2026-05-12",
        classroomId: "cls_4e",
        loggedById: "tch_01",
        statuses: { lrn_child_a: "unexpected_state" },
      },
    ],
  });
  assert.equal(sanitized.length, 1);
  assert.equal(sanitized[0].status, "present");
});

test("isValidIsoDate accepts YYYY-MM-DD only", () => {
  assert.equal(isValidIsoDate("2026-05-12"), true);
  assert.equal(isValidIsoDate("2026-5-1"), false);
  assert.equal(isValidIsoDate("not-a-date"), false);
  assert.equal(isValidIsoDate(null), false);
});
