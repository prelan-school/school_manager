/**
 * Automated version of the "Dirty Dozen" in security_spec.md plus regression
 * tests for rules fixed during the upgrade pass.
 * Run with: npm run test:rules   (needs Java + the Firestore emulator)
 */
import { after, before, beforeEach, describe, it } from 'node:test';
import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
  type RulesTestEnvironment,
} from '@firebase/rules-unit-testing';
import { doc, getDoc, setDoc, updateDoc, deleteDoc, writeBatch } from 'firebase/firestore';
import fs from 'node:fs';

const ADMIN_EMAIL = 'prelanadm@gmail.com';
let env: RulesTestEnvironment;

const verified = (uid: string, email: string) => ({ email, email_verified: true, uid });

const adminDb = () => env.authenticatedContext('admin1', verified('admin1', 'admin@school.test')).firestore();
const teacherDb = () => env.authenticatedContext('teach1', verified('teach1', 'teach@school.test')).firestore();
const parentDb = () => env.authenticatedContext('par1', verified('par1', 'par@school.test')).firestore();
const unverifiedParentDb = () =>
  env.authenticatedContext('par1', { email: 'par@school.test', email_verified: false }).firestore();

const userDoc = (role: string, extra: Record<string, unknown> = {}) => ({
  email: `${role}@school.test`,
  displayName: role,
  role,
  linkedLearnerIds: [] as string[],
  ...extra,
});

const auditEntry = (actorId: string, actorRole = 'teacher') => ({
  id: 'log1',
  timestamp: new Date().toISOString(),
  actorId,
  actorName: 'Someone',
  actorRole,
  action: 'update',
  entityType: 'learner',
  entityId: 'lrn_1',
  targetLabel: 'Learner',
  detail: 'changed',
});

before(async () => {
  env = await initializeTestEnvironment({
    projectId: 'demo-schola',
    firestore: { rules: fs.readFileSync('firestore.rules', 'utf8') },
  });
});
after(async () => env.cleanup());

beforeEach(async () => {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db, 'users/admin1'), userDoc('admin'));
    await setDoc(doc(db, 'users/teach1'), userDoc('teacher', { teacherId: 'tch_1' }));
    await setDoc(doc(db, 'users/par1'), userDoc('parent', { linkedLearnerIds: ['lrn_1'] }));
    await setDoc(doc(db, 'learners/lrn_1'), { name: 'Linked Child' });
    await setDoc(doc(db, 'learners/lrn_other'), { name: 'Someone Else' });
    await setDoc(doc(db, 'diary_entries/d1'), {
      learnerId: 'lrn_1', homeworkSummary: 'Read ch.1', parentAcknowledged: false, updatedAt: 'x',
    });
    await setDoc(doc(db, 'school_events/evt_school'), {
      date: '2026-12-10', title: 'Sports day', kind: 'sports',
    });
  });
});

describe('Dirty Dozen (security_spec.md)', () => {
  it('1. unauthenticated write to /learners is denied', async () => {
    const db = env.unauthenticatedContext().firestore();
    await assertFails(setDoc(doc(db, 'learners/lrn_1'), { name: 'x' }));
  });

  it('2. UNVERIFIED bootstrap-admin email cannot self-create an admin user', async () => {
    const db = env
      .authenticatedContext('evil', { email: ADMIN_EMAIL, email_verified: false })
      .firestore();
    await assertFails(setDoc(doc(db, 'users/evil'), userDoc('admin', { email: ADMIN_EMAIL })));
  });

  it('2b. VERIFIED bootstrap-admin email can claim the admin account', async () => {
    const db = env
      .authenticatedContext('boot', { email: ADMIN_EMAIL, email_verified: true })
      .firestore();
    await assertSucceeds(setDoc(doc(db, 'users/boot'), userDoc('admin', { email: ADMIN_EMAIL })));
  });

  it('3. parent cannot escalate their own role to admin', async () => {
    await assertFails(
      updateDoc(doc(parentDb(), 'users/par1'), { role: 'admin', updatedAt: 'now' })
    );
  });

  it('4. ghost field injection into /users is denied', async () => {
    await assertFails(
      updateDoc(doc(parentDb(), 'users/par1'), { isSuperAdmin: true, updatedAt: 'now' })
    );
  });

  it('5. oversized document ID is denied', async () => {
    await assertFails(setDoc(doc(adminDb(), `learners/${'a'.repeat(200)}`), { name: 'x' }));
  });

  it('6. parent cannot read an unlinked learner; can read a linked one', async () => {
    await assertFails(getDoc(doc(parentDb(), 'learners/lrn_other')));
    await assertSucceeds(getDoc(doc(parentDb(), 'learners/lrn_1')));
  });

  it('6b. parent with UNVERIFIED email cannot read even a linked learner', async () => {
    await assertFails(getDoc(doc(unverifiedParentDb(), 'learners/lrn_1')));
  });

  it('7. parent cannot edit homeworkSummary but can acknowledge', async () => {
    await assertFails(
      updateDoc(doc(parentDb(), 'diary_entries/d1'), { homeworkSummary: 'hacked', updatedAt: 'now' })
    );
    await assertSucceeds(
      updateDoc(doc(parentDb(), 'diary_entries/d1'), {
        parentAcknowledged: true, parentComment: 'Seen', acknowledgedAt: 'now', updatedAt: 'now',
      })
    );
  });

  it('8. deleting a learner without an atomic archive record is denied', async () => {
    await assertFails(deleteDoc(doc(adminDb(), 'learners/lrn_1')));
  });

  it('8b. deleting WITH an atomic archive record succeeds', async () => {
    const db = adminDb();
    const batch = writeBatch(db);
    batch.set(doc(db, 'archived_learners/lrn_1'), {
      name: 'Linked Child', archivedAt: new Date().toISOString(), archiveReason: 'Transferred',
    });
    batch.delete(doc(db, 'learners/lrn_1'));
    await assertSucceeds(batch.commit());
  });

  it('9. archive record without a valid reason is denied', async () => {
    await assertFails(
      setDoc(doc(adminDb(), 'archived_teachers/tch_amara'), {
        archivedAt: new Date().toISOString(), archiveReason: 'x',
      })
    );
  });

  it('10. teacher cannot modify a school-wide event', async () => {
    await assertFails(
      updateDoc(doc(teacherDb(), 'school_events/evt_school'), { title: 'Changed' })
    );
  });

  it('11. audit logs are immutable', async () => {
    const adb = adminDb();
    await assertSucceeds(setDoc(doc(adb, 'audit_logs/log1'), auditEntry('admin1', 'admin')));
    await assertFails(updateDoc(doc(adb, 'audit_logs/log1'), { detail: 'edited' }));
    await assertFails(deleteDoc(doc(adb, 'audit_logs/log1')));
  });

  it('12. unlisted/shadow collections are denied', async () => {
    await assertFails(setDoc(doc(adminDb(), 'secret_notes/doc1'), { a: 1 }));
    await assertFails(getDoc(doc(adminDb(), 'secret_notes/doc1')));
  });
});

describe('audit log forgery protection', () => {
  it('a teacher can write an entry as themselves', async () => {
    await assertSucceeds(setDoc(doc(teacherDb(), 'audit_logs/log1'), auditEntry('teach1')));
  });

  it('a teacher cannot write an entry attributed to someone else', async () => {
    await assertFails(setDoc(doc(teacherDb(), 'audit_logs/log2'), auditEntry('admin1', 'admin')));
  });

  it('a teacher cannot claim the admin role in an entry', async () => {
    await assertFails(setDoc(doc(teacherDb(), 'audit_logs/log3'), auditEntry('teach1', 'admin')));
  });

  it('entries with unexpected fields are rejected', async () => {
    await assertFails(
      setDoc(doc(teacherDb(), 'audit_logs/log4'), { ...auditEntry('teach1'), extra: true })
    );
  });
});
