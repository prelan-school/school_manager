import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/router.dart';
import '../../../core/ecs/archived_record.dart';
import '../../../core/ecs/ecs_providers.dart';
import '../../../core/ecs/school_entity.dart';
import '../../../core/widgets/action_feedback.dart';
import '../../../core/widgets/archive_confirm_dialog.dart';
import '../../learners/domain/learner.dart';

class SchoolSetupPage extends ConsumerStatefulWidget {
  const SchoolSetupPage({super.key});

  @override
  ConsumerState<SchoolSetupPage> createState() => _SchoolSetupPageState();
}

class _SchoolSetupPageState extends ConsumerState<SchoolSetupPage>
    with BusyActionMixin {
  int _activeTab =
      0; // 0: Checklist, 1: Subjects, 2: Classrooms, 3: Teachers, 4: Learners, 5: Archive Vault

  @override
  Widget build(BuildContext context) {
    final ecsState = ref.watch(schoolEcsProvider);
    final notifier = ref.read(schoolEcsProvider.notifier);

    if (ecsState.isLoading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    final hasSubjects = ecsState.subjects.isNotEmpty;
    final hasClassrooms = ecsState.classrooms.isNotEmpty;
    final hasTeachers = ecsState.teachers.isNotEmpty;
    final hasLearners = ecsState.learners.isNotEmpty;
    final hasLocations = ecsState.locations.isNotEmpty;

    final completedSteps = [
      hasSubjects,
      hasClassrooms,
      hasTeachers,
      hasLearners,
      hasLocations,
    ].where((c) => c).length;
    final progress = completedSteps / 5.0;

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        title: const Text('School Setup & Real Data Onboarding'),
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        actions: [
          OutlinedButton.icon(
            onPressed: isBusy
                ? null
                : () => _showClearSampleDataDialog(context, notifier),
            icon: const Icon(
              Icons.delete_sweep_outlined,
              size: 16,
              color: Color(0xFFDC2626),
            ),
            label: const Text(
              'Clear Sample Data',
              style: TextStyle(color: Color(0xFFDC2626)),
            ),
            style: OutlinedButton.styleFrom(
              side: const BorderSide(color: Color(0xFFFCA5A5)),
            ),
          ),
          const SizedBox(width: 12),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Onboarding Header Card
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'School Deployment Readiness',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        '$completedSteps of 5 Steps Complete (${(progress * 100).round()}%)',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF2563EB),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(
                      value: progress,
                      minHeight: 10,
                      backgroundColor: const Color(0xFFE2E8F0),
                      color: progress == 1.0
                          ? const Color(0xFF10B981)
                          : const Color(0xFF2563EB),
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Follow the checklist below to add your school tracks, teachers, classrooms, and learners. Once ready, you can clear the demo data to start fresh.',
                    style: TextStyle(fontSize: 13, color: Color(0xFF64748B)),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // Tab Navigation Bar
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _navChip(0, 'Setup Checklist', Icons.checklist_outlined),
                _navChip(
                  1,
                  'Subjects (${ecsState.subjects.length})',
                  Icons.menu_book_outlined,
                ),
                _navChip(
                  2,
                  'Classrooms (${ecsState.classrooms.length})',
                  Icons.class_outlined,
                ),
                _navChip(
                  3,
                  'Teachers (${ecsState.teachers.length})',
                  Icons.person_outline,
                ),
                _navChip(
                  4,
                  'Learners (${ecsState.learners.length})',
                  Icons.groups_outlined,
                ),
                _navChip(
                  5,
                  'Archive Vault (${ecsState.totalArchivedCount})',
                  Icons.inventory_2_outlined,
                ),
              ],
            ),
            const SizedBox(height: 16),

            // Tab Content
            switch (_activeTab) {
              1 => _buildSubjectsTab(context, ecsState, notifier),
              2 => _buildClassroomsTab(context, ecsState, notifier),
              3 => _buildTeachersTab(context, ecsState, notifier),
              4 => _buildLearnersTab(context, ecsState, notifier),
              5 => _buildArchiveVaultTab(context, ecsState, notifier),
              _ => _buildChecklistTab(context, ecsState, notifier),
            },
          ],
        ),
      ),
    );
  }

  Widget _navChip(int index, String label, IconData icon) {
    final isSelected = _activeTab == index;
    return ChoiceChip(
      avatar: Icon(
        icon,
        size: 16,
        color: isSelected ? Colors.white : const Color(0xFF475569),
      ),
      label: Text(label),
      selected: isSelected,
      onSelected: (_) {
        setState(() {
          _activeTab = index;
        });
      },
    );
  }

  Widget _buildChecklistTab(
    BuildContext context,
    SchoolEcsState ecs,
    SchoolEcsNotifier notifier,
  ) {
    return Column(
      children: [
        _checkStep(
          stepNumber: 1,
          title: 'Curriculum Subjects',
          subtitle:
              'Add subjects taught at the school (e.g. Mathematics, English, Kiswahili, Science).',
          isDone: ecs.subjects.isNotEmpty,
          actionLabel: 'Manage Subjects',
          onTap: () => setState(() => _activeTab = 1),
        ),
        _checkStep(
          stepNumber: 2,
          title: 'Classrooms & Grade Streams',
          subtitle:
              'Define class streams and allocate classroom codes (e.g. Grade 5A — Acacia).',
          isDone: ecs.classrooms.isNotEmpty,
          actionLabel: 'Manage Classrooms',
          onTap: () => setState(() => _activeTab = 2),
        ),
        _checkStep(
          stepNumber: 3,
          title: 'Faculty Teachers & Class Teachers',
          subtitle:
              'Register teachers with subject specialties and assign homeroom class teachers.',
          isDone: ecs.teachers.isNotEmpty,
          actionLabel: 'Manage Teachers',
          onTap: () => setState(() => _activeTab = 3),
        ),
        _checkStep(
          stepNumber: 4,
          title: 'Learner Enrollment & Parent Linking',
          subtitle: 'Add learners one by one or import in bulk via CSV format.',
          isDone: ecs.learners.isNotEmpty,
          actionLabel: 'Manage Learners',
          onTap: () => setState(() => _activeTab = 4),
        ),
        _checkStep(
          stepNumber: 5,
          title: 'Transport Catchment Zones',
          subtitle:
              'Configure school bus and pickup routes for guardian families.',
          isDone: ecs.locations.isNotEmpty,
          actionLabel: 'Manage Zones',
          onTap: () => PortalNavigator.go(context, '/parents'),
        ),
      ],
    );
  }

  Widget _checkStep({
    required int stepNumber,
    required String title,
    required String subtitle,
    required bool isDone,
    required String actionLabel,
    required VoidCallback onTap,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDone ? const Color(0xFFA7F3D0) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: isDone ? const Color(0xFF10B981) : const Color(0xFFE2E8F0),
            ),
            child: Icon(
              isDone ? Icons.check : Icons.circle_outlined,
              color: isDone ? Colors.white : const Color(0xFF64748B),
              size: 20,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Step $stepNumber: $title',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFF64748B),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          FilledButton.tonal(
            onPressed: isBusy ? null : onTap,
            child: Text(actionLabel, style: const TextStyle(fontSize: 12)),
          ),
        ],
      ),
    );
  }

  Widget _buildSubjectsTab(
    BuildContext context,
    SchoolEcsState ecs,
    SchoolEcsNotifier notifier,
  ) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Curriculum Subjects',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
              FilledButton.icon(
                onPressed: isBusy
                    ? null
                    : () => _showSubjectDialog(context, notifier, null),
                icon: const Icon(Icons.add, size: 16),
                label: const Text('Add Subject'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (ecs.subjects.isEmpty)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Center(
                child: Text(
                  'No subjects added yet. Click "Add Subject" above.',
                ),
              ),
            )
          else
            ...ecs.subjects.map(
              (subj) => Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF2563EB).withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        subj.code,
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF2563EB),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        subj.name,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      onPressed: isBusy
                          ? null
                          : () => _showSubjectDialog(context, notifier, subj),
                    ),
                    IconButton(
                      icon: const Icon(
                        Icons.archive_outlined,
                        size: 18,
                        color: Color(0xFFB45309),
                      ),
                      tooltip: 'Archive Subject',
                      onPressed: isBusy
                          ? null
                          : () => runLockedAction(() async {
                              final reason = await showProtectedArchiveDialog(
                                context: context,
                                entityLabel: 'Subject',
                                recordName: '${subj.code}: ${subj.name}',
                                confirmationToken: subj.code,
                                archiveCollection: 'archived_subjects',
                                impactSummary:
                                    'Moves this subject to archived_subjects while keeping existing assessment & strand links.',
                              );
                              if (reason == null || !context.mounted) {
                                return;
                              }
                              await notifier.archiveSubject(
                                subj.id,
                                reason: reason,
                              );
                              if (!context.mounted) {
                                return;
                              }
                              showActionSnackBar(
                                context,
                                kind: ActionFeedbackKind.info,
                                message:
                                    'Subject "${subj.name}" moved to Archive Vault.',
                              );
                            }),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildClassroomsTab(
    BuildContext context,
    SchoolEcsState ecs,
    SchoolEcsNotifier notifier,
  ) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Classrooms & Streams',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
              FilledButton.icon(
                onPressed: isBusy
                    ? null
                    : () => _showClassroomDialog(context, notifier, null),
                icon: const Icon(Icons.add, size: 16),
                label: const Text('Add Classroom'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (ecs.classrooms.isEmpty)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Center(
                child: Text(
                  'No classrooms added yet. Click "Add Classroom" above.',
                ),
              ),
            )
          else
            ...ecs.classrooms.map((cls) {
              final teacher = ecs.teachers
                  .where((t) => t.id == cls.classTeacherId)
                  .firstOrNull;
              final learnerCount = ecs.learners
                  .where((l) => l.classroomId == cls.id)
                  .length;
              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            cls.name,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            '${cls.gradeLevel} · Room ${cls.roomCode} · Class Teacher: ${teacher?.name ?? "Unassigned"} · $learnerCount learners',
                            style: const TextStyle(
                              fontSize: 11,
                              color: Color(0xFF64748B),
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      onPressed: isBusy
                          ? null
                          : () => _showClassroomDialog(context, notifier, cls),
                    ),
                    IconButton(
                      icon: const Icon(
                        Icons.archive_outlined,
                        size: 18,
                        color: Color(0xFFB45309),
                      ),
                      tooltip: 'Archive Classroom',
                      onPressed: isBusy
                          ? null
                          : () => runLockedAction(() async {
                              final reason = await showProtectedArchiveDialog(
                                context: context,
                                entityLabel: 'Classroom',
                                recordName: cls.name,
                                confirmationToken: cls.roomCode,
                                archiveCollection: 'archived_classrooms',
                                impactSummary:
                                    '$learnerCount enrolled learner${learnerCount == 1 ? '' : 's'} remain intact; classroom moves to archived_classrooms.',
                              );
                              if (reason == null || !context.mounted) {
                                return;
                              }
                              await notifier.archiveClassroom(
                                cls.id,
                                reason: reason,
                              );
                              if (!context.mounted) {
                                return;
                              }
                              showActionSnackBar(
                                context,
                                kind: ActionFeedbackKind.info,
                                message:
                                    'Classroom "${cls.name}" moved to Archive Vault.',
                              );
                            }),
                    ),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }

  Widget _buildTeachersTab(
    BuildContext context,
    SchoolEcsState ecs,
    SchoolEcsNotifier notifier,
  ) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Faculty Teachers',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
              FilledButton.icon(
                onPressed: isBusy
                    ? null
                    : () => _showTeacherDialog(context, ecs, notifier, null),
                icon: const Icon(Icons.add, size: 16),
                label: const Text('Add Teacher'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (ecs.teachers.isEmpty)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Center(
                child: Text(
                  'No teachers registered yet. Click "Add Teacher" above.',
                ),
              ),
            )
          else
            ...ecs.teachers.map((teacher) {
              final homeroom = ecs.classrooms
                  .where((c) => c.classTeacherId == teacher.id)
                  .toList();
              final subjects = ecs.subjects
                  .where((s) => teacher.subjectIds.contains(s.id))
                  .map((s) => s.name)
                  .join(', ');
              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            teacher.name,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            '${teacher.email}${subjects.isNotEmpty ? " · Subjects: $subjects" : ""}',
                            style: const TextStyle(
                              fontSize: 11,
                              color: Color(0xFF64748B),
                            ),
                          ),
                          if (homeroom.isNotEmpty)
                            Text(
                              'Class Teacher: ${homeroom.map((c) => c.name).join(", ")}',
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF2563EB),
                              ),
                            ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      onPressed: isBusy
                          ? null
                          : () => _showTeacherDialog(
                              context,
                              ecs,
                              notifier,
                              teacher,
                            ),
                    ),
                    IconButton(
                      icon: const Icon(
                        Icons.archive_outlined,
                        size: 18,
                        color: Color(0xFFB45309),
                      ),
                      tooltip: 'Archive Teacher',
                      onPressed: isBusy
                          ? null
                          : () => runLockedAction(() async {
                              final reason = await showProtectedArchiveDialog(
                                context: context,
                                entityLabel: 'Teacher',
                                recordName: teacher.name,
                                confirmationToken: teacher.name,
                                archiveCollection: 'archived_teachers',
                                impactSummary: homeroom.isEmpty
                                    ? 'Moves faculty profile to archived_teachers; lesson plans and assessments remain attributed.'
                                    : 'Clears homeroom assignment on ${homeroom.map((c) => c.name).join(', ')} and moves profile to archived_teachers.',
                              );
                              if (reason == null || !context.mounted) {
                                return;
                              }
                              await notifier.archiveTeacher(
                                teacher.id,
                                reason: reason,
                              );
                              if (!context.mounted) {
                                return;
                              }
                              showActionSnackBar(
                                context,
                                kind: ActionFeedbackKind.info,
                                message:
                                    'Teacher "${teacher.name}" moved to Archive Vault.',
                              );
                            }),
                    ),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }

  Widget _buildLearnersTab(
    BuildContext context,
    SchoolEcsState ecs,
    SchoolEcsNotifier notifier,
  ) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: [
              const Text(
                'Learners Directory',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
              Wrap(
                spacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: isBusy
                        ? null
                        : () => _showCsvImportDialog(context, ecs, notifier),
                    icon: const Icon(Icons.upload_file_outlined, size: 16),
                    label: const Text('Bulk CSV Import'),
                  ),
                  FilledButton.icon(
                    onPressed: isBusy
                        ? null
                        : () =>
                              _showLearnerDialog(context, ecs, notifier, null),
                    icon: const Icon(Icons.person_add_outlined, size: 16),
                    label: const Text('Enroll Learner'),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (ecs.learners.isEmpty)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Center(
                child: Text(
                  'No learners enrolled yet. Add one or use Bulk CSV Import above.',
                ),
              ),
            )
          else
            ...ecs.learners.map((learner) {
              final cls = ecs.classrooms
                  .where((c) => c.id == learner.classroomId)
                  .firstOrNull;
              final loc = ecs.locations
                  .where((l) => l.id == learner.locationId)
                  .firstOrNull;
              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${learner.name} (${learner.admissionNo})',
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            '${cls?.name ?? learner.classroomId}${loc != null ? " · ${loc.name}" : ""} · Guardian: ${learner.parentName} (${learner.guardianPhone})',
                            style: const TextStyle(
                              fontSize: 11,
                              color: Color(0xFF64748B),
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      onPressed: isBusy
                          ? null
                          : () => _showLearnerDialog(
                              context,
                              ecs,
                              notifier,
                              learner,
                            ),
                    ),
                    IconButton(
                      icon: const Icon(
                        Icons.archive_outlined,
                        size: 18,
                        color: Color(0xFFB45309),
                      ),
                      tooltip: 'Archive Learner',
                      onPressed: isBusy
                          ? null
                          : () => runLockedAction(() async {
                              final reason = await showProtectedArchiveDialog(
                                context: context,
                                entityLabel: 'Learner',
                                recordName:
                                    '${learner.name} (${learner.admissionNo})',
                                confirmationToken: learner.admissionNo,
                                archiveCollection: 'archived_learners',
                                impactSummary:
                                    'Moves learner to archived_learners while preserving longitudinal CBE assessments, diary entries, and attendance.',
                              );
                              if (reason == null || !context.mounted) {
                                return;
                              }
                              await notifier.archiveLearner(
                                learner.id,
                                reason: reason,
                              );
                              if (!context.mounted) {
                                return;
                              }
                              showActionSnackBar(
                                context,
                                kind: ActionFeedbackKind.info,
                                message:
                                    'Learner "${learner.name}" moved to Archive Vault.',
                              );
                            }),
                    ),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }

  Widget _buildArchiveVaultTab(
    BuildContext context,
    SchoolEcsState ecs,
    SchoolEcsNotifier notifier,
  ) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.shield_outlined, color: Color(0xFFB45309), size: 20),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Protected Archive Vault (Dedicated Firestore Archive Collections)',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          const Text(
            'Sensitive school records (Classrooms, Teachers, Learners, Subjects, and Catchment Zones) cannot be permanently deleted without moving to their dedicated archive collection first. Administrators can audit reasons and restore any record below.',
            style: TextStyle(fontSize: 12, color: Color(0xFF475569)),
          ),
          const SizedBox(height: 16),
          if (ecs.totalArchivedCount == 0)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: const Center(
                child: Text(
                  'No archived records in the vault yet.',
                  style: TextStyle(fontSize: 13, color: Color(0xFF64748B)),
                ),
              ),
            )
          else ...[
            _archiveSection<LearnerEntity>(
              context: context,
              title: 'Archived Learners (archived_learners)',
              records: ecs.archivedLearners,
              labelOf: (l) => '${l.name} (${l.admissionNo})',
              subtitleOf: (l) =>
                  'Class: ${l.classroomId} · Guardian: ${l.parentName}',
              onRestore: (r) => notifier.restoreLearner(r.id),
            ),
            _archiveSection<TeacherEntity>(
              context: context,
              title: 'Archived Teachers (archived_teachers)',
              records: ecs.archivedTeachers,
              labelOf: (t) => t.name,
              subtitleOf: (t) => t.email,
              onRestore: (r) => notifier.restoreTeacher(r.id),
            ),
            _archiveSection<ClassroomEntity>(
              context: context,
              title: 'Archived Classrooms (archived_classrooms)',
              records: ecs.archivedClassrooms,
              labelOf: (c) => c.name,
              subtitleOf: (c) => '${c.gradeLevel} · Room ${c.roomCode}',
              onRestore: (r) => notifier.restoreClassroom(r.id),
            ),
            _archiveSection<SubjectEntity>(
              context: context,
              title: 'Archived Subjects (archived_subjects)',
              records: ecs.archivedSubjects,
              labelOf: (s) => '${s.code}: ${s.name}',
              subtitleOf: (s) => 'Curriculum Track ID: ${s.id}',
              onRestore: (r) => notifier.restoreSubject(r.id),
            ),
            _archiveSection<LocationEntity>(
              context: context,
              title: 'Archived Catchment Zones (archived_locations)',
              records: ecs.archivedLocations,
              labelOf: (loc) => loc.name,
              subtitleOf: (loc) => loc.zone,
              onRestore: (r) => notifier.restoreLocation(r.id),
            ),
          ],
        ],
      ),
    );
  }

  Widget _archiveSection<T>({
    required BuildContext context,
    required String title,
    required List<ArchivedRecord<T>> records,
    required String Function(T entity) labelOf,
    required String Function(T entity) subtitleOf,
    required Future<void> Function(ArchivedRecord<T> record) onRestore,
  }) {
    if (records.isEmpty) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$title (${records.length})',
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: Color(0xFF92400E),
            ),
          ),
          const SizedBox(height: 8),
          ...records.map((rec) {
            final label = labelOf(rec.entity);
            return Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFFFFBEB),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFFDE68A)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          label,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          '${subtitleOf(rec.entity)} · Reason: ${rec.archiveReason}',
                          style: const TextStyle(
                            fontSize: 11,
                            color: Color(0xFF78350F),
                          ),
                        ),
                        Text(
                          'Archived by ${rec.archivedBy} on ${rec.archivedDatePart}',
                          style: const TextStyle(
                            fontSize: 11,
                            color: Color(0xFF92400E),
                          ),
                        ),
                      ],
                    ),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: isBusy
                        ? null
                        : () => runLockedAction(() async {
                            await onRestore(rec);
                            if (!context.mounted) {
                              return;
                            }
                            showActionSnackBar(
                              context,
                              kind: ActionFeedbackKind.success,
                              message: '"$label" restored from archive.',
                            );
                          }),
                    icon: const Icon(Icons.restore_outlined, size: 16),
                    label: const Text('Restore'),
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  void _showSubjectDialog(
    BuildContext context,
    SchoolEcsNotifier notifier,
    SubjectEntity? existing,
  ) {
    final codeCtrl = TextEditingController(text: existing?.code ?? '');
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    var isSubmitting = false;

    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (modalCtx, setModalState) => AlertDialog(
          title: Text(existing == null ? 'Add Subject' : 'Edit Subject'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: codeCtrl,
                decoration: const InputDecoration(
                  labelText: 'Subject Code (e.g. MATH, KISW)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Subject Name (e.g. Mathematics)',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: isSubmitting ? null : () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: isSubmitting
                  ? null
                  : () async {
                      if (codeCtrl.text.trim().isEmpty ||
                          nameCtrl.text.trim().isEmpty) {
                        return;
                      }
                      setModalState(() => isSubmitting = true);
                      final subj = SubjectEntity(
                        id:
                            existing?.id ??
                            'sub_${DateTime.now().millisecondsSinceEpoch}',
                        code: codeCtrl.text.trim().toUpperCase(),
                        name: nameCtrl.text.trim(),
                      );
                      await notifier.upsertSubject(subj);
                      if (ctx.mounted) {
                        Navigator.pop(ctx);
                      }
                      if (context.mounted) {
                        showActionSnackBar(
                          context,
                          kind: ActionFeedbackKind.success,
                          message: 'Subject "${subj.name}" saved.',
                        );
                      }
                    },
              child: Text(isSubmitting ? 'Saving...' : 'Save Subject'),
            ),
          ],
        ),
      ),
    );
  }

  void _showClassroomDialog(
    BuildContext context,
    SchoolEcsNotifier notifier,
    ClassroomEntity? existing,
  ) {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final gradeCtrl = TextEditingController(
      text: existing?.gradeLevel ?? 'Grade 5',
    );
    final roomCtrl = TextEditingController(text: existing?.roomCode ?? 'B2-01');
    var isSubmitting = false;

    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (modalCtx, setModalState) => AlertDialog(
          title: Text(existing == null ? 'Add Classroom' : 'Edit Classroom'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Classroom Name (e.g. Grade 5A — Acacia)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: gradeCtrl,
                decoration: const InputDecoration(
                  labelText: 'Grade Level (e.g. Grade 5)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: roomCtrl,
                decoration: const InputDecoration(
                  labelText: 'Room Code (e.g. B2-04)',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: isSubmitting ? null : () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: isSubmitting
                  ? null
                  : () async {
                      if (nameCtrl.text.trim().isEmpty) {
                        return;
                      }
                      setModalState(() => isSubmitting = true);
                      final cls = ClassroomEntity(
                        id:
                            existing?.id ??
                            'cls_${DateTime.now().millisecondsSinceEpoch}',
                        name: nameCtrl.text.trim(),
                        gradeLevel: gradeCtrl.text.trim(),
                        roomCode: roomCtrl.text.trim(),
                        classTeacherId: existing?.classTeacherId,
                      );
                      await notifier.upsertClassroom(cls);
                      if (ctx.mounted) {
                        Navigator.pop(ctx);
                      }
                      if (context.mounted) {
                        showActionSnackBar(
                          context,
                          kind: ActionFeedbackKind.success,
                          message: 'Classroom "${cls.name}" saved.',
                        );
                      }
                    },
              child: Text(isSubmitting ? 'Saving...' : 'Save Classroom'),
            ),
          ],
        ),
      ),
    );
  }

  void _showTeacherDialog(
    BuildContext context,
    SchoolEcsState ecs,
    SchoolEcsNotifier notifier,
    TeacherEntity? existing,
  ) {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final emailCtrl = TextEditingController(text: existing?.email ?? '');
    final selectedSubjects = <String>{...?existing?.subjectIds};
    String? assignedClassroomId = ecs.classrooms
        .where((c) => c.classTeacherId == existing?.id)
        .firstOrNull
        ?.id;
    var isSubmitting = false;

    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (modalCtx, setModalState) => AlertDialog(
          title: Text(existing == null ? 'Add Teacher' : 'Edit Teacher'),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Teacher Name *',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: emailCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Staff Email *',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String?>(
                    key: ValueKey(('dd_52', assignedClassroomId)),
                    initialValue: assignedClassroomId,
                    decoration: const InputDecoration(
                      labelText: 'Homeroom Class Teacher',
                      border: OutlineInputBorder(),
                    ),
                    items: [
                      const DropdownMenuItem<String?>(
                        value: null,
                        child: Text('No Class Teacher Role'),
                      ),
                      ...ecs.classrooms.map(
                        (c) => DropdownMenuItem<String?>(
                          value: c.id,
                          child: Text(c.name),
                        ),
                      ),
                    ],
                    onChanged: (v) =>
                        setModalState(() => assignedClassroomId = v),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Subject Specialties:',
                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    children: ecs.subjects.map((s) {
                      final isSelected = selectedSubjects.contains(s.id);
                      return FilterChip(
                        label: Text(
                          s.name,
                          style: const TextStyle(fontSize: 12),
                        ),
                        selected: isSelected,
                        onSelected: (val) {
                          setModalState(() {
                            if (val) {
                              selectedSubjects.add(s.id);
                            } else {
                              selectedSubjects.remove(s.id);
                            }
                          });
                        },
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: isSubmitting ? null : () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: isSubmitting
                  ? null
                  : () async {
                      if (nameCtrl.text.trim().isEmpty ||
                          emailCtrl.text.trim().isEmpty) {
                        return;
                      }
                      setModalState(() => isSubmitting = true);
                      final teacher = TeacherEntity(
                        id:
                            existing?.id ??
                            'tch_${DateTime.now().millisecondsSinceEpoch}',
                        name: nameCtrl.text.trim(),
                        email: emailCtrl.text.trim(),
                        subjectIds: selectedSubjects.toList(),
                      );
                      await notifier.upsertTeacher(teacher);
                      if (assignedClassroomId != null) {
                        await notifier.assignClassTeacher(
                          classroomId: assignedClassroomId!,
                          teacherId: teacher.id,
                        );
                      }
                      if (ctx.mounted) {
                        Navigator.pop(ctx);
                      }
                      if (context.mounted) {
                        showActionSnackBar(
                          context,
                          kind: ActionFeedbackKind.success,
                          message: 'Teacher "${teacher.name}" saved.',
                        );
                      }
                    },
              child: Text(isSubmitting ? 'Saving...' : 'Save Teacher'),
            ),
          ],
        ),
      ),
    );
  }

  void _showLearnerDialog(
    BuildContext context,
    SchoolEcsState ecs,
    SchoolEcsNotifier notifier,
    LearnerEntity? existing,
  ) {
    if (ecs.classrooms.isEmpty) {
      showActionSnackBar(
        context,
        kind: ActionFeedbackKind.warning,
        message:
            'Please create at least one classroom before enrolling learners.',
      );
      return;
    }
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final admCtrl = TextEditingController(
      text:
          existing?.admissionNo ??
          'ADM-2026-${(ecs.learners.length + 1).toString().padLeft(3, "0")}',
    );
    var selectedClassId = existing?.classroomId ?? ecs.classrooms.first.id;
    String? selectedLocationId = existing?.locationId;
    final parentCtrl = TextEditingController(text: existing?.parentName ?? '');
    final emailCtrl = TextEditingController(text: existing?.parentEmail ?? '');
    final phoneCtrl = TextEditingController(
      text: existing?.guardianPhone ?? '+254 7',
    );
    var isSubmitting = false;

    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (modalCtx, setModalState) => AlertDialog(
          title: Text(existing == null ? 'Enroll New Learner' : 'Edit Learner'),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Learner Full Name *',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: admCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Admission Number *',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    key: ValueKey(('dd_53', selectedClassId)),
                    initialValue: selectedClassId,
                    decoration: const InputDecoration(
                      labelText: 'Assigned Classroom',
                      border: OutlineInputBorder(),
                    ),
                    items: ecs.classrooms
                        .map(
                          (c) => DropdownMenuItem(
                            value: c.id,
                            child: Text(c.name),
                          ),
                        )
                        .toList(),
                    onChanged: (v) {
                      if (v != null) {
                        setModalState(() => selectedClassId = v);
                      }
                    },
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String?>(
                    key: ValueKey(('dd_54', selectedLocationId)),
                    initialValue: selectedLocationId,
                    decoration: const InputDecoration(
                      labelText: 'Catchment / Bus Zone',
                      border: OutlineInputBorder(),
                    ),
                    items: [
                      const DropdownMenuItem<String?>(
                        value: null,
                        child: Text('Unassigned Route'),
                      ),
                      ...ecs.locations.map(
                        (loc) => DropdownMenuItem<String?>(
                          value: loc.id,
                          child: Text(loc.name),
                        ),
                      ),
                    ],
                    onChanged: (v) =>
                        setModalState(() => selectedLocationId = v),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: parentCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Primary Guardian Name *',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: emailCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Guardian Email',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: phoneCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Guardian Phone',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: isSubmitting ? null : () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: isSubmitting
                  ? null
                  : () async {
                      if (nameCtrl.text.trim().isEmpty ||
                          parentCtrl.text.trim().isEmpty) {
                        return;
                      }
                      setModalState(() => isSubmitting = true);
                      final learner = LearnerEntity(
                        id:
                            existing?.id ??
                            'lrn_${DateTime.now().millisecondsSinceEpoch}',
                        name: nameCtrl.text.trim(),
                        admissionNo: admCtrl.text.trim(),
                        classroomId: selectedClassId,
                        locationId: selectedLocationId,
                        parentName: parentCtrl.text.trim(),
                        parentEmail: emailCtrl.text.trim().isEmpty
                            ? 'parent@school.org'
                            : emailCtrl.text.trim(),
                        guardianPhone: phoneCtrl.text.trim(),
                        registeredAt: existing?.registeredAt ?? '2026-09-01',
                        enrollmentStatus:
                            existing?.enrollmentStatus ?? 'Active',
                        internalHealthNote: existing?.internalHealthNote ?? '',
                        customFields: existing?.customFields ?? const {},
                      );
                      await notifier.upsertLearner(learner);
                      if (ctx.mounted) {
                        Navigator.pop(ctx);
                      }
                      if (context.mounted) {
                        showActionSnackBar(
                          context,
                          kind: ActionFeedbackKind.success,
                          message: 'Learner "${learner.name}" enrolled.',
                        );
                      }
                    },
              child: Text(isSubmitting ? 'Saving...' : 'Save Learner'),
            ),
          ],
        ),
      ),
    );
  }

  void _showCsvImportDialog(
    BuildContext context,
    SchoolEcsState ecs,
    SchoolEcsNotifier notifier,
  ) {
    if (ecs.classrooms.isEmpty) {
      showActionSnackBar(
        context,
        kind: ActionFeedbackKind.warning,
        message: 'Create classrooms first before importing learners.',
      );
      return;
    }
    final csvCtrl = TextEditingController(
      text:
          'AdmissionNo,FullName,ParentName,ParentEmail,Phone\n'
          'ADM-2026-050,Faith Wanjiku,Mary Wanjiku,mary@example.com,+254 711 123456\n'
          'ADM-2026-051,Brian Otieno,Peter Otieno,peter@example.com,+254 722 654321',
    );
    var targetClassId = ecs.classrooms.first.id;
    var isSubmitting = false;

    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (modalCtx, setModalState) => AlertDialog(
          title: const Text('Bulk CSV Learner Import'),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  DropdownButtonFormField<String>(
                    key: ValueKey(('dd_55', targetClassId)),
                    initialValue: targetClassId,
                    decoration: const InputDecoration(
                      labelText: 'Import into Classroom',
                      border: OutlineInputBorder(),
                    ),
                    items: ecs.classrooms
                        .map(
                          (c) => DropdownMenuItem(
                            value: c.id,
                            child: Text(c.name),
                          ),
                        )
                        .toList(),
                    onChanged: (v) {
                      if (v != null) {
                        setModalState(() => targetClassId = v);
                      }
                    },
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'CSV Content (Header: AdmissionNo,FullName,ParentName,ParentEmail,Phone):',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: csvCtrl,
                    maxLines: 8,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 12,
                    ),
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: isSubmitting ? null : () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: isSubmitting
                  ? null
                  : () async {
                      setModalState(() => isSubmitting = true);
                      final lines = csvCtrl.text.split('\n');
                      final stamp = DateTime.now().millisecondsSinceEpoch;
                      final parsedLearners = <LearnerEntity>[];
                      for (var i = 1; i < lines.length; i++) {
                        final line = lines[i].trim();
                        if (line.isEmpty) {
                          continue;
                        }
                        final parts = line.split(',');
                        if (parts.length >= 2) {
                          final adm = parts[0].trim();
                          final name = parts[1].trim();
                          final parent = parts.length > 2
                              ? parts[2].trim()
                              : 'Guardian';
                          final email = parts.length > 3
                              ? parts[3].trim()
                              : 'parent@school.org';
                          final phone = parts.length > 4
                              ? parts[4].trim()
                              : '+254 700 000000';
                          parsedLearners.add(
                            LearnerEntity(
                              id: 'lrn_${stamp}_$i',
                              name: name,
                              admissionNo: adm,
                              classroomId: targetClassId,
                              parentName: parent,
                              parentEmail: email,
                              guardianPhone: phone,
                              registeredAt: '2026-09-01',
                              enrollmentStatus: 'Active',
                              internalHealthNote: '',
                            ),
                          );
                        }
                      }
                      final imported = await notifier.upsertLearners(
                        parsedLearners,
                      );
                      if (ctx.mounted) {
                        Navigator.pop(ctx);
                      }
                      if (context.mounted) {
                        showActionSnackBar(
                          context,
                          kind: ActionFeedbackKind.success,
                          message:
                              'Successfully imported $imported learners via CSV.',
                        );
                      }
                    },
              child: Text(isSubmitting ? 'Importing...' : 'Import CSV'),
            ),
          ],
        ),
      ),
    );
  }

  void _showClearSampleDataDialog(
    BuildContext context,
    SchoolEcsNotifier notifier,
  ) {
    final confirmCtrl = TextEditingController();
    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (modalCtx, setModalState) {
          final canClear =
              confirmCtrl.text.trim().toUpperCase() == 'CLEAR DEMO';
          return AlertDialog(
            title: const Text('Clear Sample / Demo Data?'),
            content: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Sample learners will be archived to "archived_learners" (not destroyed), while sample attendance, timetable slots, and dummy diary logs will be cleared for clean real deployment.\n\nYour classrooms, subjects, teachers, and custom fields are preserved.',
                    style: TextStyle(fontSize: 13),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: confirmCtrl,
                    onChanged: (_) => setModalState(() {}),
                    decoration: const InputDecoration(
                      labelText: 'Type CLEAR DEMO to confirm',
                      hintText: 'CLEAR DEMO',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFDC2626),
                ),
                onPressed: canClear
                    ? () async {
                        Navigator.pop(ctx);
                        await notifier.removeSampleData();
                        if (context.mounted) {
                          showActionSnackBar(
                            context,
                            kind: ActionFeedbackKind.info,
                            message:
                                'Sample learners archived and demo activity cleared.',
                          );
                        }
                      }
                    : null,
                child: const Text('Confirm Clear'),
              ),
            ],
          );
        },
      ),
    );
  }
}
