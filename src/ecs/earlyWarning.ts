import type { AssessmentEntryEntity, SchoolECSState } from './types';

export interface EarlyWarningFlag {
  learnerId: string;
  learnerName: string;
  reasons: string[];
}

const LOW = new Set(['Approaching', 'Developing']);

function daysBetween(a: string, b: string): number {
  return Math.abs(Date.parse(a) - Date.parse(b)) / 86_400_000;
}

/**
 * Deterministic early-warning rules (no AI involved), so results are explainable
 * and testable. A learner is flagged when any rule fires:
 *  - 2+ of their last 3 assessments are Approaching/Developing
 *  - score trend fell by 15+ points across their last 4 assessments
 *  - 3+ absent/late marks in the 14 days before `asOf`
 */
export function detectEarlyWarnings(
  state: Pick<SchoolECSState, 'learners' | 'assessments' | 'attendanceRecords'>,
  asOf: string = new Date().toISOString().slice(0, 10)
): EarlyWarningFlag[] {
  const flags: EarlyWarningFlag[] = [];

  for (const learner of state.learners) {
    if (learner.enrollmentStatus === 'Alumni') continue;
    const reasons: string[] = [];

    const mine: AssessmentEntryEntity[] = state.assessments
      .filter((a) => a.learnerId === learner.id)
      .sort((a, b) => a.date.localeCompare(b.date));

    const last3 = mine.slice(-3);
    if (last3.filter((a) => LOW.has(a.mastery)).length >= 2) {
      reasons.push('2+ of last 3 assessments Approaching/Developing');
    }

    const last4 = mine.slice(-4);
    if (last4.length === 4) {
      const drop = last4[0].scorePercent - last4[3].scorePercent;
      if (drop >= 15) reasons.push(`Scores fell ${Math.round(drop)} points over last 4 assessments`);
    }

    const missed = state.attendanceRecords.filter(
      (r) =>
        r.learnerId === learner.id &&
        (r.status === 'absent' || r.status === 'late') &&
        r.date <= asOf &&
        daysBetween(r.date, asOf) <= 14
    ).length;
    if (missed >= 3) reasons.push(`${missed} absent/late marks in the last 14 days`);

    if (reasons.length > 0) {
      flags.push({ learnerId: learner.id, learnerName: learner.name, reasons });
    }
  }
  return flags;
}
