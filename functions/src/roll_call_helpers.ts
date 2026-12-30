const ALLOWED_STATUSES = new Set(["present", "late", "absent", "excused"]);
const ISO_DATE_RE = /^\d{4}-\d{2}-\d{2}$/;

export interface RollCallDocInput {
  id: string;
  year?: unknown;
  classroomId?: unknown;
  date?: unknown;
  loggedById?: unknown;
  gradeLevel?: unknown;
  statuses?: unknown;
  remarks?: unknown;
  customFieldsByLearner?: unknown;
}

export interface ParentAttendanceEntry {
  id: string;
  learnerId: string;
  classroomId: string;
  teacherId: string;
  date: string;
  academicYear: string;
  gradeLevel: string | null;
  status: string;
  remark: string;
  customFields: Record<string, unknown>;
}

export function isValidIsoDate(raw: unknown): raw is string {
  return typeof raw === "string" && ISO_DATE_RE.test(raw.trim());
}

/**
 * Extracts ONLY attendance records belonging to `allowedLearnerIds` from
 * compact class-level `roll_calls` documents so classmate data is never exposed
 * to parents.
 */
export function extractParentRollCallEntries(params: {
  rollCalls: RollCallDocInput[];
  allowedLearnerIds: ReadonlySet<string>;
  sinceDate?: string | null;
}): ParentAttendanceEntry[] {
  const { rollCalls, allowedLearnerIds, sinceDate } = params;
  if (allowedLearnerIds.size === 0) return [];

  const results: ParentAttendanceEntry[] = [];
  for (const rc of rollCalls) {
    const date = typeof rc.date === "string" ? rc.date.trim() : "";
    if (!date) continue;
    if (sinceDate && date < sinceDate) continue;

    const classroomId = typeof rc.classroomId === "string" ? rc.classroomId.trim() : "";
    const loggedById = typeof rc.loggedById === "string" ? rc.loggedById.trim() : "";
    const year =
      typeof rc.year === "string" && /^\d{4}$/.test(rc.year.trim())
        ? rc.year.trim()
        : date.slice(0, 4);
    const gradeLevel =
      typeof rc.gradeLevel === "string" && rc.gradeLevel.trim()
        ? rc.gradeLevel.trim()
        : null;

    const statuses =
      rc.statuses && typeof rc.statuses === "object"
        ? (rc.statuses as Record<string, unknown>)
        : {};
    const remarks =
      rc.remarks && typeof rc.remarks === "object"
        ? (rc.remarks as Record<string, unknown>)
        : {};
    const customByLearner =
      rc.customFieldsByLearner && typeof rc.customFieldsByLearner === "object"
        ? (rc.customFieldsByLearner as Record<string, unknown>)
        : {};

    for (const learnerId of allowedLearnerIds) {
      if (!(learnerId in statuses)) continue;
      const rawStatus = String(statuses[learnerId] ?? "present").trim().toLowerCase();
      const status = ALLOWED_STATUSES.has(rawStatus) ? rawStatus : "present";
      const remark =
        typeof remarks[learnerId] === "string"
          ? (remarks[learnerId] as string).trim()
          : "";
      const rawCustom = customByLearner[learnerId];
      const customFields =
        rawCustom && typeof rawCustom === "object" && !Array.isArray(rawCustom)
          ? (rawCustom as Record<string, unknown>)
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
