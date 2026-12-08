import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/app_theme.dart';
import '../../../app/router.dart';
import '../../../core/ecs/ecs_providers.dart';
import '../../../core/ecs/school_entity.dart';
import '../../../core/i18n/i18n.dart';
import '../../../core/platform/web_io.dart';
import '../../../core/utils/csv.dart';
import '../../auth/data/firebase_auth_repository.dart';
import '../domain/learner.dart';
import '../domain/learner_longitudinal_system.dart';

class LearnersDirectoryPage extends ConsumerStatefulWidget {
  const LearnersDirectoryPage({super.key});

  @override
  ConsumerState<LearnersDirectoryPage> createState() =>
      _LearnersDirectoryPageState();
}

class _LearnersDirectoryPageState extends ConsumerState<LearnersDirectoryPage> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _search = '';
  String _classroomId = 'all';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadDirectoryData();
    });
  }

  Future<void> _loadDirectoryData({bool forceRefresh = false}) async {
    final notifier = ref.read(schoolEcsProvider.notifier);
    await Future.wait([
      notifier.ensureLearnersLoaded(forceRefresh: forceRefresh),
      notifier.ensureAssessmentsLoaded(forceRefresh: forceRefresh),
      notifier.ensureDiaryLoaded(forceRefresh: forceRefresh),
      notifier.ensureAttendanceLoaded(forceRefresh: forceRefresh),
    ]);
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  String tr(String en) => translate(ref.read(langProvider), en);

  @override
  Widget build(BuildContext context) {
    ref.watch(langProvider); // rebuild when the language changes
    final p = context.schola;
    final user = ref.watch(currentUserProvider).value;
    final role = user?.role ?? PortalRole.admin;
    final ecs = ref.watch(schoolEcsProvider);
    final selectedParentLearnerId = ref.watch(selectedParentLearnerIdProvider);

    final scopedLearners = role == PortalRole.parent
        ? ecs.learners
            .where((l) => user?.linkedLearnerIds.contains(l.id) ?? false)
            .toList()
        : ecs.learners.where((l) {
            final matchClass =
                _classroomId == 'all' || l.classroomId == _classroomId;
            final q = _search.trim().toLowerCase();
            final matchSearch = q.isEmpty ||
                l.name.toLowerCase().contains(q) ||
                l.admissionNo.toLowerCase().contains(q);
            return matchClass && matchSearch;
          }).toList();

    return ScholaPageContainer(
      children: [
        if (ecs.hasAnyLoadingScope) ...[
          const LinearProgressIndicator(minHeight: 3),
          const SizedBox(height: 10),
        ],
        ScholaSectionHeader(
          title: role == PortalRole.parent ? tr('My Children') : 'Learners Directory',
          subtitle: role == PortalRole.parent
              ? 'Select a linked child to view full academic progress, attendance, and diary notes.'
              : 'Search enrolled learners, monitor attendance and mastery, and open student portfolios.',
          actions: [
            if (role == PortalRole.admin)
              OutlinedButton.icon(
                onPressed: () {
                  String className(String id) => ecs.classrooms
                      .where((c) => c.id == id)
                      .map((c) => c.name)
                      .firstOrNull ?? id;
                  final csv = toCsv<LearnerEntity>(scopedLearners, [
                    CsvColumn('Admission No', (l) => l.admissionNo),
                    CsvColumn('Name', (l) => l.name),
                    CsvColumn('Class', (l) => className(l.classroomId)),
                    CsvColumn('Status', (l) => l.enrollmentStatus),
                    CsvColumn('Registered', (l) => l.registeredAt),
                    CsvColumn('Parent/Guardian', (l) => l.parentName),
                    CsvColumn('Parent Email', (l) => l.parentEmail),
                    CsvColumn('Guardian Phone', (l) => l.guardianPhone),
                  ]);
                  downloadTextFile(
                    'learners-${DateTime.now().toIso8601String().substring(0, 10)}.csv',
                    csv,
                  );
                },
                icon: const Icon(Icons.download_outlined, size: 15),
                label: const Text('Export CSV'),
              ),
            if (role != PortalRole.parent) ...[
              SizedBox(
                width: 220,
                child: TextField(
                  controller: _searchCtrl,
                  decoration: InputDecoration(
                    hintText: 'Search name or admission...',
                    prefixIcon: const Icon(Icons.search, size: 16),
                    suffixIcon: _search.isNotEmpty
                        ? IconButton(
                            tooltip: 'Clear search',
                            icon: const Icon(Icons.close, size: 16),
                            onPressed: () {
                              _searchCtrl.clear();
                              setState(() => _search = '');
                            },
                          )
                        : null,
                  ),
                  onChanged: (v) => setState(() => _search = v),
                ),
              ),
              SizedBox(
                width: 210,
                child: DropdownButtonFormField<String>(
                  key: ValueKey(('dd_25', _classroomId)),
                  initialValue: _classroomId,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Classroom',
                  ),
                  items: [
                    const DropdownMenuItem(
                      value: 'all',
                      child: Text(
                        'All Classrooms',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    ...ecs.classrooms.map(
                      (c) => DropdownMenuItem(
                        value: c.id,
                        child: Text(c.name, overflow: TextOverflow.ellipsis),
                      ),
                    ),
                  ],
                  onChanged: (v) {
                    if (v != null) {
                      setState(() => _classroomId = v);
                    }
                  },
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 16),
        if (scopedLearners.isEmpty)
          ScholaEmptyState(
            icon: Icons.groups_outlined,
            title: role == PortalRole.parent
                ? 'No linked children yet'
                : 'No matching learners',
            message: role == PortalRole.parent
                ? 'Ask your school administrator to link your guardian account to a learner profile in Schema Studio.'
                : 'Try adjusting your classroom filter or search query.',
            action: (_classroomId != 'all' || _search.trim().isNotEmpty) &&
                    role != PortalRole.parent
                ? OutlinedButton.icon(
                    onPressed: () {
                      _searchCtrl.clear();
                      setState(() {
                        _search = '';
                        _classroomId = 'all';
                      });
                    },
                    icon: const Icon(Icons.filter_alt_off_outlined, size: 15),
                    label: const Text('Reset Search & Filters'),
                  )
                : null,
          )
        else
          LayoutBuilder(
            builder: (context, constraints) {
              final twoCols = constraints.maxWidth >= 820;
              final cardWidth = twoCols
                  ? (constraints.maxWidth - 16) / 2
                  : constraints.maxWidth;
              return Wrap(
                spacing: 16,
                runSpacing: 16,
                children: scopedLearners.map((learner) {
                  final classroom = ecs.classrooms
                      .where((c) => c.id == learner.classroomId)
                      .firstOrNull;
                  final location = learner.locationId == null
                      ? null
                      : ecs.locations
                          .where((loc) => loc.id == learner.locationId)
                          .firstOrNull;
                  final classTeacher = classroom?.classTeacherId == null
                      ? null
                      : ecs.teachers
                          .where((t) => t.id == classroom!.classTeacherId)
                          .firstOrNull;
                  final report = LearnerLongitudinalSystem.buildReport(
                    ecs,
                    learner.id,
                    role,
                    const LearnerTimeframe(
                      preset: TimeframePreset.sinceRegistration,
                    ),
                  );
                  final isSelectedChild = role == PortalRole.parent &&
                      selectedParentLearnerId == learner.id;
                  final isActive = learner.enrollmentStatus == 'Active';

                  return SizedBox(
                    width: cardWidth,
                    child: ScholaCard(
                      padding: const EdgeInsets.all(18),
                      borderColor: isSelectedChild ? p.primary : p.border,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${learner.admissionNo} · ${classroom?.name ?? ''}${location != null ? ' · ${location.name}' : ''}',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        color: p.textMuted,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      learner.name,
                                      style: TextStyle(
                                        fontSize: 16.5,
                                        fontWeight: FontWeight.w700,
                                        color: p.textPrimary,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      'Class Teacher: ${classTeacher?.name ?? 'Unassigned'} · Reg ${learner.registeredAt}',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        color: p.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              ScholaBadge(
                                label: learner.enrollmentStatus,
                                foreground: isActive ? p.success : p.warning,
                                background: isActive
                                    ? p.successSoftBg
                                    : p.warningSoftBg,
                                borderColor: isActive
                                    ? p.successBorder
                                    : p.warningBorder,
                              ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          Divider(height: 1, color: p.divider),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: _MetricTile(
                                  label: 'Avg Mastery',
                                  value: report?.averageScore != null
                                      ? '${report!.averageScore}%'
                                      : '—',
                                ),
                              ),
                              Expanded(
                                child: _MetricTile(
                                  label: 'Attendance',
                                  value: report?.attendanceRate != null
                                      ? '${report!.attendanceRate}%'
                                      : '—',
                                ),
                              ),
                              Expanded(
                                child: _MetricTile(
                                  label: 'Diary Logs',
                                  value: '${report?.diary.length ?? 0}',
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Divider(height: 1, color: p.divider),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  'Guardian: ${learner.parentName}${location != null ? ' · Zone: ${location.zone}' : ''}',
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: p.textMuted,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              FilledButton.icon(
                                onPressed: () {
                                  if (role == PortalRole.parent) {
                                    ref
                                        .read(selectedParentLearnerIdProvider
                                            .notifier)
                                        .state = learner.id;
                                  }
                                  PortalNavigator.go(
                                    context,
                                    '/learners/${learner.id}',
                                  );
                                },
                                icon: const Icon(Icons.arrow_forward, size: 15),
                                label: const Text('Open Profile'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  );
                }).toList(),
              );
            },
          ),
      ],
    );
  }
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final p = context.schola;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(fontSize: 11, color: p.textMuted)),
        const SizedBox(height: 2),
        Text(
          value,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: p.textPrimary,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}
