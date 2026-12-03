/**
 * @license
 * SPDX-License-Identifier: Apache-2.0
 */

import {
  onAuthStateChanged,
  sendEmailVerification,
  signOut,
  type User,
} from 'firebase/auth';
import { lazy, Suspense, useEffect, useRef, useState } from 'react';
import { ActionFeedbackProvider } from './components/ActionFeedback';
import { AuthGate } from './components/AuthGate';
import { AssessmentEntryDialog } from './components/dialogs/AssessmentEntryDialog';
import { DiaryEntryDialog } from './components/dialogs/DiaryEntryDialog';
import { OfflineIndicator } from './components/PWAInstallButton';
import type {
  DiaryPrefillInput,
  LessonPrefillDraft,
  SandboxModule,
} from './components/SandboxWorkspace';
import { TopBar, type MainSection } from './components/TopBar';
import { INITIAL_ECS_STATE, INITIAL_PORTAL_ACCOUNTS } from './ecs/initialData';
import { buildFullPlanMarkdown } from './ecs/planData';
import type {
  AuditActor,
  PortalAccount,
  Role,
  SchoolECSState,
} from './ecs/types';
import {
  auth,
  DEFAULT_FIRESTORE_DATABASE_ID,
  FIREBASE_PROJECT_ID,
  getActiveDatabaseId,
  getActiveFirestore,
  resetToDefaultDatabaseId,
  sendAccountSetupLinkEmail,
  setActiveDatabaseId,
  testFirestoreConnection,
  updateCurrentUserPassword,
} from './firebase';
import {
  EMPTY_LIVE_ECS_STATE,
  markUserInviteActive,
  resolveFirebasePortalAccount,
  seedStarterDataToFirestore,
  subscribeToLiveFirestore,
  syncStateDiffToFirestore,
} from './services/firestoreSync';

import { useI18n } from './i18n/I18nProvider';

const SandboxWorkspace = lazy(() =>
  import('./components/SandboxWorkspace').then((m) => ({ default: m.SandboxWorkspace }))
);
const ArchitecturePlanView = lazy(() =>
  import('./components/ArchitecturePlanView').then((m) => ({ default: m.ArchitecturePlanView }))
);
const SpecsAndInspectorView = lazy(() =>
  import('./components/SpecsAndInspectorView').then((m) => ({ default: m.SpecsAndInspectorView }))
);
const DocumentationPdfModal = lazy(() =>
  import('./components/DocumentationPdfModal').then((m) => ({ default: m.DocumentationPdfModal }))
);

function ModuleFallback() {
  const { t } = useI18n();
  return (
    <div role="status" aria-live="polite" className="p-8 text-sm text-slate-500">
      {t('Loading…')}
    </div>
  );
}

const STORAGE_KEY = 'schola_ecs_state_v2';
const ACCOUNTS_STORAGE_KEY = 'schola_ecs_accounts_v1';
const SESSION_STORAGE_KEY = 'schola_ecs_session_uid_v1';
const DEV_MODE_STORAGE_KEY = 'schola_ecs_dev_mode_v1';

function loadSavedState(): SchoolECSState {
  if (typeof window === 'undefined') {
    return INITIAL_ECS_STATE;
  }
  try {
    const raw = window.localStorage.getItem(STORAGE_KEY);
    if (!raw) {
      return INITIAL_ECS_STATE;
    }
    const parsed = JSON.parse(raw) as Partial<SchoolECSState>;
    if (
      parsed &&
      Array.isArray(parsed.learners) &&
      Array.isArray(parsed.pageWidgets) &&
      Array.isArray(parsed.dynamicFields) &&
      Array.isArray(parsed.diaryEntries)
    ) {
      const defaultClassTeacherById = new Map(
        INITIAL_ECS_STATE.classrooms.map((c) => [c.id, c.classTeacherId])
      );
      const classrooms = Array.isArray(parsed.classrooms)
        ? parsed.classrooms.map((cls) => ({
            ...cls,
            classTeacherId:
              cls.classTeacherId !== undefined
                ? cls.classTeacherId
                : defaultClassTeacherById.get(cls.id),
          }))
        : INITIAL_ECS_STATE.classrooms;

      const strands = Array.isArray(parsed.strands)
        ? parsed.strands.map((st) => ({
            ...st,
            classroomId: st.classroomId || 'cls_5a',
          }))
        : INITIAL_ECS_STATE.strands;

      const locations =
        Array.isArray(parsed.locations) && parsed.locations.length > 0
          ? parsed.locations
          : INITIAL_ECS_STATE.locations;

      const defaultLocationById = new Map(
        INITIAL_ECS_STATE.learners.map((l) => [l.id, l.locationId])
      );
      const learners = parsed.learners.map((l) => ({
        ...l,
        locationId:
          l.locationId !== undefined
            ? l.locationId
            : defaultLocationById.get(l.id),
      }));

      const academicTerms =
        Array.isArray(parsed.academicTerms) && parsed.academicTerms.length > 0
          ? parsed.academicTerms
          : INITIAL_ECS_STATE.academicTerms;

      const activeTermId =
        typeof parsed.activeTermId === 'string' && parsed.activeTermId.length > 0
          ? parsed.activeTermId
          : INITIAL_ECS_STATE.activeTermId;

      return {
        ...INITIAL_ECS_STATE,
        ...parsed,
        classrooms,
        locations,
        learners,
        strands,
        academicTerms,
        activeTermId,
        auditLogs: Array.isArray(parsed.auditLogs)
          ? parsed.auditLogs
          : INITIAL_ECS_STATE.auditLogs,
        users:
          Array.isArray(parsed.users) && parsed.users.length > 0
            ? parsed.users
            : INITIAL_ECS_STATE.users,
        scheduleDays:
          Array.isArray(parsed.scheduleDays) && parsed.scheduleDays.length > 0
            ? parsed.scheduleDays
            : INITIAL_ECS_STATE.scheduleDays,
        schoolEvents: Array.isArray(parsed.schoolEvents)
          ? parsed.schoolEvents
          : INITIAL_ECS_STATE.schoolEvents,
        archivedLearners: Array.isArray(parsed.archivedLearners)
          ? parsed.archivedLearners
          : [],
        archivedTeachers: Array.isArray(parsed.archivedTeachers)
          ? parsed.archivedTeachers
          : [],
        archivedClassrooms: Array.isArray(parsed.archivedClassrooms)
          ? parsed.archivedClassrooms
          : [],
        archivedSubjects: Array.isArray(parsed.archivedSubjects)
          ? parsed.archivedSubjects
          : [],
        archivedLocations: Array.isArray(parsed.archivedLocations)
          ? parsed.archivedLocations
          : [],
      } as SchoolECSState;
    }
  } catch {
    // Ignore corrupted cache and fall back to deterministic initial data
  }
  return INITIAL_ECS_STATE;
}

function loadSavedAccounts(): PortalAccount[] {
  if (typeof window === 'undefined') {
    return INITIAL_PORTAL_ACCOUNTS;
  }
  try {
    const raw = window.localStorage.getItem(ACCOUNTS_STORAGE_KEY);
    if (!raw) return INITIAL_PORTAL_ACCOUNTS;
    const parsed = JSON.parse(raw);
    if (Array.isArray(parsed) && parsed.length > 0) {
      return parsed as PortalAccount[];
    }
  } catch {
    // Fallback to deterministic seed accounts
  }
  return INITIAL_PORTAL_ACCOUNTS;
}

function loadSavedSessionUid(): string | null {
  if (typeof window === 'undefined') {
    return null;
  }
  try {
    const val = window.localStorage.getItem(SESSION_STORAGE_KEY);
    return val && val.trim().length > 0 ? val : null;
  } catch {
    return null;
  }
}

function resolveInitialPreviewRole(): Role | null {
  return null;
}

function resolveInitialDevMode(): boolean {
  return false;
}

export default function App() {
  const [isDevMode, setIsDevMode] = useState<boolean>(resolveInitialDevMode);
  const [activeSection, setActiveSection] = useState<MainSection>(() => {
    if (typeof window !== 'undefined') {
      const params = new URLSearchParams(window.location.search);
      if (params.get('section') === 'plan') {
        return 'plan';
      }
      if (params.get('section') === 'specs') {
        return 'specs';
      }
    }
    return 'sandbox';
  });

  const [localEcsState, setLocalEcsState] = useState<SchoolECSState>(loadSavedState);
  const [liveEcsState, setLiveEcsState] = useState<SchoolECSState>(EMPTY_LIVE_ECS_STATE);
  const [accounts, setAccounts] = useState<PortalAccount[]>(loadSavedAccounts);
  const [sessionUid, setSessionUid] = useState<string | null>(loadSavedSessionUid);
  const [previewRole, setPreviewRole] = useState<Role | null>(
    resolveInitialPreviewRole
  );
  const [activeDatabaseId, setActiveDatabaseIdState] = useState<string>(
    getActiveDatabaseId
  );
  const [firebaseUser, setFirebaseUser] = useState<User | null>(null);
  const [firebaseAccount, setFirebaseAccount] = useState<PortalAccount | null>(null);
  const [liveSyncing, setLiveSyncing] = useState(false);
  const [liveSyncError, setLiveSyncError] = useState<string | null>(null);
  const suppressSignOutErrorClearRef = useRef(false);
  const [syncNonce, setSyncNonce] = useState(0);
  const [isDocModalOpen, setIsDocModalOpen] = useState(false);
  const [isDarkMode, setIsDarkMode] = useState<boolean>(() => {
    if (typeof window === 'undefined') return false;
    return localStorage.getItem('schola_ecs_dark_v1') === '1';
  });

  useEffect(() => {
    if (isDarkMode) {
      document.documentElement.classList.add('dark');
      localStorage.setItem('schola_ecs_dark_v1', '1');
    } else {
      document.documentElement.classList.remove('dark');
      localStorage.setItem('schola_ecs_dark_v1', '0');
    }
  }, [isDarkMode]);

  const [isFullscreen, setIsFullscreen] = useState(false);

  useEffect(() => {
    const handleFullscreenChange = () => {
      setIsFullscreen(Boolean(document.fullscreenElement));
    };
    document.addEventListener('fullscreenchange', handleFullscreenChange);
    return () => {
      document.removeEventListener('fullscreenchange', handleFullscreenChange);
    };
  }, []);

  const toggleFullscreen = () => {
    if (!document.fullscreenElement) {
      document.documentElement.requestFullscreen().catch(() => {});
    } else {
      if (document.exitFullscreen) {
        document.exitFullscreen().catch(() => {});
      }
    }
  };

  const [role, setRole] = useState<Role>(() => resolveInitialPreviewRole() ?? 'admin');
  const [activeModule, setActiveModule] = useState<SandboxModule>('home');
  const [activeTeacherId, setActiveTeacherId] = useState<string>(
    INITIAL_ECS_STATE.teachers[0].id
  );
  const [activeParentUserId, setActiveParentUserId] = useState<string>(
    INITIAL_ECS_STATE.users.find((u) => u.role === 'parent')?.id ?? 'usr_grace'
  );
  const [activeLearnerId, setActiveLearnerId] = useState<string>(
    INITIAL_ECS_STATE.learners[0].id
  );
  const [selectedLearnerId, setSelectedLearnerId] = useState<string | null>(null);
  const [quickJumpOpen, setQuickJumpOpen] = useState(false);
  const [lessonPrefill, setLessonPrefill] = useState<LessonPrefillDraft | null>(
    null
  );
  const [diaryDialog, setDiaryDialog] = useState<
    { open: boolean } & DiaryPrefillInput
  >({ open: false });
  const [assessmentDialog, setAssessmentDialog] = useState<{
    open: boolean;
    learnerId?: string;
  }>({ open: false });
  const [exportConfirmed, setExportConfirmed] = useState(false);

  const authMode: 'firebase' | 'local_demo' | null = firebaseAccount
    ? 'firebase'
    : sessionUid || previewRole
      ? 'local_demo'
      : null;

  const ecsState = authMode === 'firebase' ? liveEcsState : localEcsState;
  const liveStateRef = useRef<SchoolECSState>(liveEcsState);
  liveStateRef.current = liveEcsState;

  const localAccount =
    accounts.find((a) => a.uid === sessionUid) ?? null;
  const currentAccount =
    authMode === 'firebase' ? firebaseAccount : localAccount;
  const isAuthenticated = Boolean(currentAccount || previewRole);

  const activeTeacherRecord = ecsState.teachers.find(
    (t) => t.id === activeTeacherId
  );
  const activeGuardianRecord = ecsState.users.find(
    (u) => u.id === activeParentUserId
  );
  const currentActor: AuditActor = currentAccount
    ? {
        actorId: currentAccount.uid,
        actorName: currentAccount.displayName,
        actorRole: currentAccount.role,
      }
    : role === 'teacher'
      ? {
          actorId: activeTeacherRecord?.id ?? activeTeacherId,
          actorName: activeTeacherRecord?.name ?? 'Teacher',
          actorRole: 'teacher',
        }
      : role === 'parent'
        ? {
            actorId: activeGuardianRecord?.id ?? activeParentUserId,
            actorName: activeGuardianRecord?.displayName ?? 'Parent',
            actorRole: 'parent',
          }
        : {
            actorId: 'usr_admin',
            actorName: 'Portal Admin',
            actorRole: 'admin',
          };

  useEffect(() => {
    try {
      window.localStorage.setItem(STORAGE_KEY, JSON.stringify(localEcsState));
    } catch {
      // Ignore storage quota errors
    }
  }, [localEcsState]);

  useEffect(() => {
    try {
      window.localStorage.setItem(ACCOUNTS_STORAGE_KEY, JSON.stringify(accounts));
    } catch {
      // Ignore storage quota errors
    }
  }, [accounts]);

  useEffect(() => {
    try {
      if (sessionUid) {
        window.localStorage.setItem(SESSION_STORAGE_KEY, sessionUid);
      } else {
        window.localStorage.removeItem(SESSION_STORAGE_KEY);
      }
    } catch {
      // Ignore storage quota errors
    }
  }, [sessionUid]);

  useEffect(() => {
    try {
      window.localStorage.setItem(DEV_MODE_STORAGE_KEY, isDevMode ? '1' : '0');
    } catch {
      // Ignore storage quota errors
    }
  }, [isDevMode]);

  // Listen to Firebase Auth state changes
  useEffect(() => {
    const unsub = onAuthStateChanged(auth, (fbUser) => {
      setFirebaseUser(fbUser);
      if (!fbUser) {
        setFirebaseAccount(null);
        setLiveEcsState(EMPTY_LIVE_ECS_STATE);
        if (suppressSignOutErrorClearRef.current) {
          suppressSignOutErrorClearRef.current = false;
        } else {
          setLiveSyncError(null);
        }
      }
    });
    return () => unsub();
  }, []);

  // Resolve Firebase user role + subscribe to active named Firestore database
  useEffect(() => {
    if (!firebaseUser) return;
    let active = true;
    let unsubscribeFirestore: (() => void) | null = null;
    const db = getActiveFirestore(activeDatabaseId);

    setLiveSyncing(true);
    setLiveSyncError(null);
    setFirebaseAccount(null);
    setLiveEcsState(EMPTY_LIVE_ECS_STATE);

    void (async () => {
      try {
        const health = await testFirestoreConnection(db, activeDatabaseId);
        if (!active) return;
        if (!health.ok) {
          const msg =
            health.error ??
            `Unable to reach Firestore database "${activeDatabaseId}".`;
          setLiveSyncError(msg);
          if (health.reason === 'not-found') {
            return;
          }
        }

        const resolved = await resolveFirebasePortalAccount(db, firebaseUser);
        if (!active) return;

        setFirebaseAccount(resolved);
        setRole(resolved.role);
        if (resolved.teacherId) {
          setActiveTeacherId(resolved.teacherId);
        }
        if (resolved.role === 'parent') {
          setActiveParentUserId(resolved.uid);
          if (resolved.linkedLearnerIds[0]) {
            setActiveLearnerId(resolved.linkedLearnerIds[0]);
          }
        }
        setPreviewRole(null);
        setSessionUid(null);
        setSelectedLearnerId(null);

        unsubscribeFirestore = subscribeToLiveFirestore(db, resolved, {
          onStatePatch: (updater) => {
            if (!active) return;
            setLiveEcsState((prev) => updater(prev));
          },
          onSyncError: (msg) => {
            if (!active) return;
            if (msg) setLiveSyncError(msg);
            else setLiveSyncError(null);
          },
        });
      } catch (err) {
        if (!active) return;
        const rawMsg =
          err instanceof Error
            ? err.message
            : 'Unable to load your school portal account.';
        if (rawMsg.startsWith('NOT_REGISTERED:')) {
          const cleanMsg = rawMsg.replace(/^NOT_REGISTERED:/, '').trim();
          suppressSignOutErrorClearRef.current = true;
          await signOut(auth).catch(() => {});
          if (active) {
            setLiveSyncError(cleanMsg);
          }
        } else {
          setLiveSyncError(rawMsg);
        }
      } finally {
        if (active) setLiveSyncing(false);
      }
    })();

    return () => {
      active = false;
      unsubscribeFirestore?.();
    };
  }, [firebaseUser, activeDatabaseId, syncNonce]);

  // Keep active teacher/learner selectors pointing to live items as Firestore updates arrive
  useEffect(() => {
    if (authMode !== 'firebase') return;
    if (
      ecsState.teachers.length > 0 &&
      !ecsState.teachers.some((t) => t.id === activeTeacherId)
    ) {
      setActiveTeacherId(
        firebaseAccount?.teacherId || ecsState.teachers[0].id
      );
    }
    if (
      ecsState.learners.length > 0 &&
      !ecsState.learners.some((l) => l.id === activeLearnerId)
    ) {
      setActiveLearnerId(
        firebaseAccount?.linkedLearnerIds[0] || ecsState.learners[0].id
      );
    }
  }, [
    authMode,
    ecsState.teachers,
    ecsState.learners,
    activeTeacherId,
    activeLearnerId,
    firebaseAccount,
  ]);

  useEffect(() => {
    if (!isAuthenticated || activeSection !== 'sandbox') return;
    const onKeyDown = (e: KeyboardEvent) => {
      if ((e.metaKey || e.ctrlKey) && e.key.toLowerCase() === 'k') {
        e.preventDefault();
        setQuickJumpOpen((prev) => !prev);
      }
    };
    window.addEventListener('keydown', onKeyDown);
    return () => window.removeEventListener('keydown', onKeyDown);
  }, [isAuthenticated, activeSection]);

  const handleStateChange = (nextState: SchoolECSState) => {
    if (authMode === 'firebase') {
      const prevState = liveStateRef.current;
      setLiveEcsState(nextState);
      const db = getActiveFirestore(activeDatabaseId);
      setLiveSyncing(true);
      void syncStateDiffToFirestore(db, prevState, nextState, currentActor)
        .then(() => {
          setLiveSyncError(null);
        })
        .catch((err) => {
          setLiveSyncError(
            err instanceof Error
              ? err.message
              : 'Failed to save changes to Firestore.'
          );
        })
        .finally(() => {
          setLiveSyncing(false);
        });
      return;
    }

    setLocalEcsState(nextState);
  };

  const handleSeedDatabase = async () => {
    const db = getActiveFirestore(activeDatabaseId);
    setLiveSyncing(true);
    try {
      await seedStarterDataToFirestore(db, currentActor);
      setLiveSyncError(null);
    } catch (err) {
      setLiveSyncError(
        err instanceof Error
          ? err.message
          : 'Failed to seed starter CBE curriculum into Firestore.'
      );
      throw err;
    } finally {
      setLiveSyncing(false);
    }
  };

  const handleDatabaseIdChange = (nextDbId: string) => {
    const normalized = setActiveDatabaseId(nextDbId);
    setActiveDatabaseIdState(normalized);
  };

  const handleResetDefaultDb = () => {
    const fallback = resetToDefaultDatabaseId();
    setActiveDatabaseIdState(fallback || DEFAULT_FIRESTORE_DATABASE_ID);
    setLiveSyncError(null);
    setSyncNonce((n) => n + 1);
  };

  const handleRetryFirebaseSync = () => {
    setLiveSyncError(null);
    setSyncNonce((n) => n + 1);
  };

  const handleResendVerificationEmail = async () => {
    if (!auth.currentUser) return;
    await sendEmailVerification(auth.currentUser);
  };

  const handleReloadVerification = async () => {
    if (!auth.currentUser) return;
    await auth.currentUser.reload();
    setFirebaseUser(auth.currentUser);
    setSyncNonce((n) => n + 1);
  };

  const handleChangePassword = async (newPassword: string) => {
    const user = auth.currentUser;
    if (!user) {
      throw new Error('Sign in first before updating your password.');
    }
    await updateCurrentUserPassword(newPassword);
    const db = getActiveFirestore(activeDatabaseId);
    await markUserInviteActive(db, user.uid).catch(() => {});
    setFirebaseAccount((prev) =>
      prev ? { ...prev, inviteStatus: 'active' } : prev
    );
    setLiveEcsState((prev) => ({
      ...prev,
      users: prev.users.map((u) =>
        u.id === user.uid ? { ...u, inviteStatus: 'active' } : u
      ),
    }));
  };

  const handleSendPasswordResetLink = async (email: string) => {
    await sendAccountSetupLinkEmail(email);
  };

  const applyPersonaForAccount = (account: PortalAccount, nextState: SchoolECSState) => {
    setRole(account.role);
    if (account.teacherId) {
      setActiveTeacherId(account.teacherId);
    }
    if (account.role === 'parent') {
      const matchedUser = nextState.users.find(
        (u) => u.id === account.uid || u.email.toLowerCase() === account.email.toLowerCase()
      );
      if (matchedUser) {
        setActiveParentUserId(matchedUser.id);
      }
      const firstChild =
        account.linkedLearnerIds[0] ?? matchedUser?.linkedLearnerIds[0];
      if (firstChild) {
        setActiveLearnerId(firstChild);
      }
    }
  };

  const handleAuthenticated = (
    account: PortalAccount,
    nextAccounts: PortalAccount[],
    nextState: SchoolECSState
  ) => {
    setAccounts(nextAccounts);
    setLocalEcsState(nextState);
    setSessionUid(account.uid);
    setPreviewRole(null);
    setSelectedLearnerId(null);
    setActiveModule('home');
    applyPersonaForAccount(account, nextState);
  };

  const handleQuickPreviewRole = (nextRole: Role) => {
    setSessionUid(null);
    setPreviewRole(nextRole);
    setSelectedLearnerId(null);
    setActiveModule('home');
    handleRoleChange(nextRole);
  };

  const handleSignOut = () => {
    if (authMode === 'firebase' || firebaseUser) {
      void signOut(auth);
    }
    setFirebaseAccount(null);
    setLiveEcsState(EMPTY_LIVE_ECS_STATE);
    setLiveSyncError(null);
    setSessionUid(null);
    setPreviewRole(null);
    setSelectedLearnerId(null);
    setQuickJumpOpen(false);
    setActiveModule('home');
    setActiveSection('sandbox');
  };

  const handleRoleChange = (nextRole: Role) => {
    setRole(nextRole);
    if (nextRole === 'parent') {
      const guardian = ecsState.users.find((u) => u.id === activeParentUserId);
      const allowedChildIds = guardian?.linkedLearnerIds ?? [];
      const resolvedChildId = allowedChildIds.includes(activeLearnerId)
        ? activeLearnerId
        : (allowedChildIds[0] ?? activeLearnerId);
      setActiveLearnerId(resolvedChildId);
      if (selectedLearnerId) {
        setSelectedLearnerId(resolvedChildId);
      }
    }
  };

  const handleParentUserChange = (nextParentUserId: string) => {
    setActiveParentUserId(nextParentUserId);
    const guardian = ecsState.users.find((u) => u.id === nextParentUserId);
    const firstChild = guardian?.linkedLearnerIds[0];
    if (firstChild) {
      setActiveLearnerId(firstChild);
      if (role === 'parent' && selectedLearnerId) {
        setSelectedLearnerId(firstChild);
      }
    }
  };

  const handleLearnerScopeChange = (nextLearnerId: string) => {
    setActiveLearnerId(nextLearnerId);
    if (role === 'parent' && selectedLearnerId) {
      setSelectedLearnerId(nextLearnerId);
    }
  };

  const handleLaunchSandbox = (module: SandboxModule = 'learners') => {
    setSelectedLearnerId(null);
    setActiveModule(module);
    setActiveSection('sandbox');
  };

  const handleExportPlan = () => {
    const markdown = buildFullPlanMarkdown();
    const blob = new Blob([markdown], { type: 'text/markdown;charset=utf-8' });
    const url = URL.createObjectURL(blob);
    const link = document.createElement('a');
    link.href = url;
    link.download = 'schola-ecs-firebase-architecture-plan.md';
    document.body.appendChild(link);
    link.click();
    document.body.removeChild(link);
    URL.revokeObjectURL(url);
    setExportConfirmed(true);
    setTimeout(() => setExportConfirmed(false), 2500);
  };

  const openDiaryWithPrefill = (input?: string | DiaryPrefillInput) => {
    if (!input) {
      setDiaryDialog({ open: true });
      return;
    }
    if (typeof input === 'string') {
      setDiaryDialog({ open: true, learnerId: input });
      return;
    }
    setDiaryDialog({ open: true, ...input });
  };

  return (
    <ActionFeedbackProvider>
      <div className="min-h-screen bg-slate-50 text-slate-900 dark:bg-slate-950 dark:text-slate-100 transition-colors">
        <TopBar
          activeSection={activeSection}
          onNavigate={setActiveSection}
          onExportPlan={handleExportPlan}
          exportConfirmed={exportConfirmed}
          isDevMode={isDevMode}
          showQuickJump={isAuthenticated}
          onOpenQuickJump={() => setQuickJumpOpen(true)}
          showSignOut={isAuthenticated}
          onSignOut={handleSignOut}
          onOpenDocumentation={() => setIsDocModalOpen(true)}
          isDarkMode={isDarkMode}
          onToggleDarkMode={() => setIsDarkMode(!isDarkMode)}
          isFullscreen={isFullscreen}
          onToggleFullscreen={toggleFullscreen}
        />

        {isDocModalOpen && (
          <Suspense fallback={null}>
            <DocumentationPdfModal
              isOpen={isDocModalOpen}
              onClose={() => setIsDocModalOpen(false)}
            />
          </Suspense>
        )}

        {isDevMode && activeSection === 'plan' && (
          <Suspense fallback={<ModuleFallback />}>
            <ArchitecturePlanView
              onLaunchSandbox={handleLaunchSandbox}
              onViewSpecs={() => setActiveSection('specs')}
            />
          </Suspense>
        )}

        {activeSection === 'sandbox' &&
          (isAuthenticated ? (
            <Suspense fallback={<ModuleFallback />}>
            <SandboxWorkspace
              state={ecsState}
              role={role}
              activeModule={activeModule}
              activeTeacherId={activeTeacherId}
              activeParentUserId={activeParentUserId}
              activeLearnerId={activeLearnerId}
              selectedLearnerId={selectedLearnerId}
              currentAccount={currentAccount}
              actor={currentActor}
              isDevMode={isDevMode}
              quickJumpOpen={quickJumpOpen}
              lessonPrefill={lessonPrefill}
                firebaseSyncInfo={{
                  isLive: authMode === 'firebase',
                  projectId: FIREBASE_PROJECT_ID,
                  databaseId: activeDatabaseId,
                  syncing: liveSyncing,
                  syncError: liveSyncError,
                  onSeedDatabase:
                    authMode === 'firebase' && role === 'admin'
                      ? handleSeedDatabase
                      : undefined,
                  onChangeDatabaseId: handleDatabaseIdChange,
                  onResetDefaultDb: handleResetDefaultDb,
                  onRetrySync: handleRetryFirebaseSync,
                  onResendVerificationEmail: handleResendVerificationEmail,
                  onReloadVerification: handleReloadVerification,
                  onChangePassword: handleChangePassword,
                  onSendPasswordResetLink: handleSendPasswordResetLink,
                }}
              onToggleDevMode={() => setIsDevMode((prev) => !prev)}
              onSetQuickJumpOpen={setQuickJumpOpen}
              onClearLessonPrefill={() => setLessonPrefill(null)}
              onCreateLessonFromSlot={(draft) => {
                setLessonPrefill(draft);
                setSelectedLearnerId(null);
                setActiveModule('lessons');
              }}
              onRoleChange={handleRoleChange}
              onModuleChange={setActiveModule}
              onTeacherChange={setActiveTeacherId}
              onParentUserChange={handleParentUserChange}
              onLearnerChange={handleLearnerScopeChange}
              onOpenLearnerPage={(lid) => setSelectedLearnerId(lid)}
              onCloseLearnerPage={() => setSelectedLearnerId(null)}
              onOpenDiaryDialog={openDiaryWithPrefill}
              onOpenAssessmentDialog={(lid) =>
                setAssessmentDialog({ open: true, learnerId: lid })
              }
              onStateChange={handleStateChange}
            />
            </Suspense>
          ) : (
            <AuthGate
              accounts={accounts}
              state={localEcsState}
              activeDatabaseId={activeDatabaseId}
              firebaseUser={firebaseUser}
              liveSyncing={liveSyncing}
              liveSyncError={liveSyncError}
              onDatabaseIdChange={handleDatabaseIdChange}
              onResetDefaultDb={handleResetDefaultDb}
              onRetryFirebaseSync={handleRetryFirebaseSync}
              onSignOutFirebase={handleSignOut}
              onAuthenticated={handleAuthenticated}
              onAccountsChange={setAccounts}
              onQuickPreviewRole={handleQuickPreviewRole}
            />
          ))}

        {isDevMode && activeSection === 'specs' && (
          <Suspense fallback={<ModuleFallback />}>
            <SpecsAndInspectorView state={ecsState} />
          </Suspense>
        )}

        <DiaryEntryDialog
          open={diaryDialog.open}
          state={ecsState}
          role={role}
          activeTeacherId={activeTeacherId}
          actor={currentActor}
          initialLearnerId={diaryDialog.learnerId}
          initialClassroomId={diaryDialog.classroomId}
          initialDate={diaryDialog.date}
          initialHomeworkSummary={diaryDialog.homeworkSummary}
          initialTeacherNote={diaryDialog.teacherNote}
          initialSubjectId={diaryDialog.subjectId}
          initialCoreCompetency={diaryDialog.coreCompetency}
          initialCoreValue={diaryDialog.coreValue}
          initialPciFocus={diaryDialog.pciFocus}
          initialCslActivity={diaryDialog.cslActivity}
          onClose={() => setDiaryDialog({ open: false })}
          onStateChange={handleStateChange}
        />

        <AssessmentEntryDialog
          open={assessmentDialog.open}
          state={ecsState}
          role={role}
          activeTeacherId={activeTeacherId}
          actor={currentActor}
          initialLearnerId={assessmentDialog.learnerId}
          onClose={() => setAssessmentDialog({ open: false })}
          onStateChange={handleStateChange}
        />

        <OfflineIndicator />
      </div>
    </ActionFeedbackProvider>
  );
}
