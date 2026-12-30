"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.isValidIsoDate = isValidIsoDate;
exports.extractParentRollCallEntries = extractParentRollCallEntries;
const ALLOWED_STATUSES = new Set(["present", "late", "absent", "excused"]);
const ISO_DATE_RE = /^\d{4}-\d{2}-\d{2}$/;
function isValidIsoDate(raw) {
    return typeof raw === "string" && ISO_DATE_RE.test(raw.trim());
}
/**
 * Extracts ONLY attendance records belonging to `allowedLearnerIds` from
 * compact class-level `roll_calls` documents so classmate data is never exposed
 * to parents.
 */
function extractParentRollCallEntries(params) {
    const { rollCalls, allowedLearnerIds, sinceDate } = params;
    if (allowedLearnerIds.size === 0)
        return [];
    const results = [];
    for (const rc of rollCalls) {
        const date = typeof rc.date === "string" ? rc.date.trim() : "";
        if (!date)
            continue;
        if (sinceDate && date < sinceDate)
            continue;
        const classroomId = typeof rc.classroomId === "string" ? rc.classroomId.trim() : "";
        const loggedById = typeof rc.loggedById === "string" ? rc.loggedById.trim() : "";
        const year = typeof rc.year === "string" && /^\d{4}$/.test(rc.year.trim())
            ? rc.year.trim()
            : date.slice(0, 4);
        const gradeLevel = typeof rc.gradeLevel === "string" && rc.gradeLevel.trim()
            ? rc.gradeLevel.trim()
            : null;
        const statuses = rc.statuses && typeof rc.statuses === "object"
            ? rc.statuses
            : {};
        const remarks = rc.remarks && typeof rc.remarks === "object"
            ? rc.remarks
            : {};
        const customByLearner = rc.customFieldsByLearner && typeof rc.customFieldsByLearner === "object"
            ? rc.customFieldsByLearner
            : {};
        for (const learnerId of allowedLearnerIds) {
            if (!(learnerId in statuses))
                continue;
            const rawStatus = String(statuses[learnerId] ?? "present").trim().toLowerCase();
            const status = ALLOWED_STATUSES.has(rawStatus) ? rawStatus : "present";
            const remark = typeof remarks[learnerId] === "string"
                ? remarks[learnerId].trim()
                : "";
            const rawCustom = customByLearner[learnerId];
            const customFields = rawCustom && typeof rawCustom === "object" && !Array.isArray(rawCustom)
                ? rawCustom
                : {};
            results.push({
                id: `att_${learnerId}_${date}`,
                learnerId,
                classroomId,
                teacherId: loggedById,
                date,
                academicYear: year,
                gradeLevel,
                status,
                remark,
                customFields,
            });
        }
    }
    results.sort((a, b) => b.date.localeCompare(a.date));
    return results;
}
//# sourceMappingURL=roll_call_helpers.js.map