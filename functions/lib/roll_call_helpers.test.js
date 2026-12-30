"use strict";
var __importDefault = (this && this.__importDefault) || function (mod) {
    return (mod && mod.__esModule) ? mod : { "default": mod };
};
Object.defineProperty(exports, "__esModule", { value: true });
const node_test_1 = __importDefault(require("node:test"));
const strict_1 = __importDefault(require("node:assert/strict"));
const roll_call_helpers_1 = require("./roll_call_helpers");
(0, node_test_1.default)("extractParentRollCallEntries returns only allowed learners and never leaks classmates", () => {
    const entries = (0, roll_call_helpers_1.extractParentRollCallEntries)({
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
    strict_1.default.equal(entries.length, 1);
    strict_1.default.equal(entries[0].learnerId, "lrn_child_a");
    strict_1.default.equal(entries[0].status, "late");
    strict_1.default.equal(entries[0].remark, "Bus delayed");
    strict_1.default.equal(entries[0].teacherId, "tch_01");
    strict_1.default.equal(entries[0].classroomId, "cls_4e");
    strict_1.default.deepEqual(entries[0].customFields, { uniform_compliant: true });
    const serialized = JSON.stringify(entries);
    strict_1.default.equal(serialized.includes("lrn_other_1"), false);
    strict_1.default.equal(serialized.includes("Private medical note"), false);
});
(0, node_test_1.default)("extractParentRollCallEntries sanitizes unknown statuses and respects empty allowed set", () => {
    const empty = (0, roll_call_helpers_1.extractParentRollCallEntries)({
        allowedLearnerIds: new Set(),
        rollCalls: [
            {
                id: "2026_cls_4e_2026-05-12",
                date: "2026-05-12",
                statuses: { lrn_child_a: "absent" },
            },
        ],
    });
    strict_1.default.equal(empty.length, 0);
    const sanitized = (0, roll_call_helpers_1.extractParentRollCallEntries)({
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
    strict_1.default.equal(sanitized.length, 1);
    strict_1.default.equal(sanitized[0].status, "present");
});
(0, node_test_1.default)("isValidIsoDate accepts YYYY-MM-DD only", () => {
    strict_1.default.equal((0, roll_call_helpers_1.isValidIsoDate)("2026-05-12"), true);
    strict_1.default.equal((0, roll_call_helpers_1.isValidIsoDate)("2026-5-1"), false);
    strict_1.default.equal((0, roll_call_helpers_1.isValidIsoDate)("not-a-date"), false);
    strict_1.default.equal((0, roll_call_helpers_1.isValidIsoDate)(null), false);
});
//# sourceMappingURL=roll_call_helpers.test.js.map