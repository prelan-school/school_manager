import '../../../core/ecs/ecs_seed_data.dart';
import '../../../core/ecs/school_entity.dart';
import '../../assessment_books/domain/assessment_entry.dart';
import '../../class_register/domain/attendance_record.dart';
import '../../school_diary/domain/diary_entry.dart';
import 'learner.dart';

class LearnerLongitudinalReport {
  const LearnerLongitudinalReport({
    required this.learner,
    required this.fromDate,
    required this.toDate,
    required this.diary,
    required this.assessments,
    required this.attendance,
    required this.averageScore,
    required this.attendanceRate,
    required this.awardsCount,
    required this.timeline,
  });

  final LearnerEntity learner;
  final String fromDate;
  final String toDate;
  final List<DiaryEntryEntity> diary;
  final List<AssessmentEntryEntity> assessments;
  final List<AttendanceRecordEntity> attendance;
  final int? averageScore;
  final int? attendanceRate;
  final int awardsCount;
  final List<LearnerTimelineEvent> timeline;
}

class LearnerLongitudinalSystem {
  const LearnerLongitudinalSystem._();

  static String _fmtDate(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  static String dynamicToday([DateTime? now]) => _fmtDate(now ?? DateTime.now());

  static String dynamicTermStart({
    DateTime? now,
    String? activeAcademicYear,
  }) {
    final ref = now ?? DateTime.now();
    final activeYr = int.tryParse((activeAcademicYear ?? '').trim());
    if (activeYr != null && activeYr != ref.year) {
      return '${activeYr.toString().padLeft(4, '0')}-01-01';
    }
    final termMonth = ref.month >= 9 ? 9 : (ref.month >= 5 ? 5 : 1);
    return _fmtDate(DateTime(ref.year, termMonth, 1));
  }

  static List<PageWidgetDefinition> getWidgetsForRole(
    SchoolEcsState state,
    PortalRole role,
  ) {
    final filtered = state.pageWidgets
        .where((w) => w.pageId == 'learner_profile' && w.enabled && w.allowedRoles.contains(role))
        .toList();
    filtered.sort((a, b) => a.order.compareTo(b.order));
    return filtered;
  }

  static ({String from, String to}) resolveTimeframeBounds(
    LearnerEntity learner,
    LearnerTimeframe timeframe, {
    String? activeAcademicYear,
    String? latestRecordDate,
    DateTime? now,
  }) {
    final today = dynamicToday(now);
    final refNow = now ?? DateTime.now();
    final parsedYear = int.tryParse((activeAcademicYear ?? '').trim());
    final activeYearEnd =
        parsedYear != null ? '${parsedYear.toString().padLeft(4, '0')}-12-31' : today;

    var openUpper = today;
    if (activeYearEnd.compareTo(openUpper) > 0) {
      openUpper = activeYearEnd;
    }
    if (latestRecordDate != null &&
        latestRecordDate.isNotEmpty &&
        latestRecordDate.compareTo(openUpper) > 0) {
      openUpper = latestRecordDate;
    }
    if (learner.registeredAt.compareTo(openUpper) > 0) {
      openUpper = learner.registeredAt;
    }

    switch (timeframe.preset) {
      case TimeframePreset.sinceRegistration:
        return (from: learner.registeredAt, to: openUpper);
      case TimeframePreset.thisTerm:
        final termStart = dynamicTermStart(
          now: refNow,
          activeAcademicYear: activeAcademicYear,
        );
        final termUpper = (parsedYear != null && parsedYear != refNow.year)
            ? activeYearEnd
            : openUpper;
        final from = learner.registeredAt.compareTo(termStart) > 0 &&
                learner.registeredAt.compareTo(termUpper) <= 0
            ? learner.registeredAt
            : termStart;
        return (
          from: from.compareTo(termUpper) > 0 ? termUpper : from,
          to: termUpper,
        );
      case TimeframePreset.last30Days:
        final start30 = _fmtDate(refNow.subtract(const Duration(days: 30)));
        return (from: start30, to: today);
      case TimeframePreset.custom:
        return (
          from: timeframe.fromDate ?? learner.registeredAt,
          to: timeframe.toDate ?? openUpper,
        );
    }
  }

  static LearnerLongitudinalReport? buildReport(
    SchoolEcsState state,
    String learnerId,
    PortalRole role,
    LearnerTimeframe timeframe, {
    Set<String>? allowedSubjectIds,
  }) {
    final learner = state.findAnyLearnerById(learnerId);
    if (learner == null) {
      return null;
    }

    String? latestRecordDate;
    void trackDate(String date) {
      if (date.trim().isEmpty) return;
      if (latestRecordDate == null || date.compareTo(latestRecordDate!) > 0) {
        latestRecordDate = date;
      }
    }

    for (final d in state.diaryEntries) {
      if (d.learnerId == learnerId) trackDate(d.date);
    }
    for (final a in state.assessments) {
      if (a.learnerId == learnerId &&
          (allowedSubjectIds == null ||
              allowedSubjectIds.contains(a.subjectId))) {
        trackDate(a.date);
      }
    }
    for (final r in state.attendanceRecords) {
      if (r.learnerId == learnerId) trackDate(r.date);
    }

    final bounds = resolveTimeframeBounds(
      learner,
      timeframe,
      activeAcademicYear: state.activeAcademicYear,
      latestRecordDate: latestRecordDate,
    );

    bool inWindow(String date) =>
        date.compareTo(bounds.from) >= 0 && date.compareTo(bounds.to) <= 0;

    final diary = state.diaryEntries
        .where((d) => d.learnerId == learnerId && inWindow(d.date))
        .toList()
      ..sort((a, b) => b.date.compareTo(a.date));

    final assessments = state.assessments
        .where(
          (a) =>
              a.learnerId == learnerId &&
              inWindow(a.date) &&
              (allowedSubjectIds == null ||
                  allowedSubjectIds.contains(a.subjectId)),
        )
        .toList()
      ..sort((a, b) => b.date.compareTo(a.date));

    final registerFields = state.dynamicFields
        .where((f) => f.targetEntityType == EntityType.attendanceRecord && f.isVisibleTo(role))
        .toList();
    final allowedRegisterKeys = registerFields.map((f) => f.key).toSet();

    final attendance = state.attendanceRecords
        .where((r) => r.learnerId == learnerId && inWindow(r.date))
        .map((r) {
          final projected = Map<String, dynamic>.fromEntries(
            r.customFields.entries.where((e) => allowedRegisterKeys.contains(e.key)),
          );
          return AttendanceRecordEntity(
            id: r.id,
            learnerId: r.learnerId,
            classroomId: r.classroomId,
            teacherId: r.teacherId,
            date: r.date,
            status: r.status,
            remark: r.remark,
            customFields: projected,
          );
        })
        .toList()
      ..sort((a, b) => b.date.compareTo(a.date));

    final int? averageScore = assessments.isEmpty
        ? null
        : (assessments.fold<int>(0, (sum, a) => sum + a.scorePercent) / assessments.length).round();

    final int? attendanceRate = attendance.isEmpty
        ? null
        : ((attendance.where((r) => r.status == AttendanceStatus.present || r.status == AttendanceStatus.late).length /
                    attendance.length) *
                100)
            .round();

    final awardsCount = diary.where((d) {
      final award = d.customFields['awards'];
      return award != null && award.toString().trim().isNotEmpty;
    }).length;

    final timeline = <LearnerTimelineEvent>[];
    for (final d in diary) {
      final award = d.customFields['awards'];
      final subj = d.subjectId == null
          ? null
          : state.subjects.where((s) => s.id == d.subjectId).firstOrNull;
      final cbeTags = [
        if (d.coreCompetency != null)
          formatCurriculumTagName(
            d.coreCompetency,
            state.curriculumTags,
            CurriculumTagKind.competency,
          ),
        if (d.coreValue != null)
          'Value: ${formatCurriculumTagName(d.coreValue, state.curriculumTags, CurriculumTagKind.coreValue)}',
        if (award != null && award.toString().trim().isNotEmpty) 'Award: $award',
      ].join(' · ');
      timeline.add(
        LearnerTimelineEvent(
          id: 'tl_${d.id}',
          date: d.date,
          category: 'diary',
          title: 'CBE Diary${subj != null ? ' (${subj.name})' : ''}: ${d.homeworkSummary}',
          detail: cbeTags.isNotEmpty
              ? '${d.teacherNote}${d.teacherNote.isNotEmpty ? ' · ' : ''}$cbeTags'
              : d.teacherNote,
          meta: d.parentAcknowledged ? 'Parent signed' : 'Awaiting sign-off',
        ),
      );
    }

    for (final a in assessments) {
      final subj = state.subjects.where((s) => s.id == a.subjectId).firstOrNull;
      final sub = state.substrands.where((s) => s.id == a.substrandId).firstOrNull;
      timeline.add(
        LearnerTimelineEvent(
          id: 'tl_${a.id}',
          date: a.date,
          category: 'assessment',
          title: 'Assessment: ${subj?.name ?? ''} — ${sub?.title ?? ''}',
          detail: a.performanceComment,
          meta: '${a.mastery.label} (${a.scorePercent}%)',
        ),
      );
    }

    for (final r in attendance) {
      final uniformVal = r.customFields['uniform_compliant'];
      final uniformLabel = uniformVal is bool
          ? ' · Uniform: ${uniformVal ? 'Compliant' : 'Needs Follow-up'}'
          : '';
      timeline.add(
        LearnerTimelineEvent(
          id: 'tl_${r.id}',
          date: r.date,
          category: 'attendance',
          title: 'Register: ${r.status.label.toUpperCase()}',
          detail: '${r.remark.isEmpty ? 'Daily morning roll call' : r.remark}$uniformLabel',
          meta: r.status.label,
        ),
      );
    }

    timeline.sort((a, b) => b.date.compareTo(a.date));

    return LearnerLongitudinalReport(
      learner: learner,
      fromDate: bounds.from,
      toDate: bounds.to,
      diary: diary,
      assessments: assessments,
      attendance: attendance,
      averageScore: averageScore,
      attendanceRate: attendanceRate,
      awardsCount: awardsCount,
      timeline: timeline,
    );
  }

  static List<SubjectMasterySeries> computeSubjectProgression(
    SchoolEcsState state,
    String learnerId,
    String fromDate,
    String toDate, {
    Set<String>? allowedSubjectIds,
  }) {
    final assessments = state.assessments
        .where((a) =>
            a.learnerId == learnerId &&
            a.date.compareTo(fromDate) >= 0 &&
            a.date.compareTo(toDate) <= 0 &&
            (allowedSubjectIds == null ||
                allowedSubjectIds.contains(a.subjectId)))
        .toList()
      ..sort((a, b) => a.date.compareTo(b.date));

    final bySubject = <String, List<AssessmentEntryEntity>>{};
    for (final item in assessments) {
      bySubject.putIfAbsent(item.subjectId, () => []).add(item);
    }

    final series = <SubjectMasterySeries>[];
    for (final entry in bySubject.entries) {
      final subj = state.subjects.where((s) => s.id == entry.key).firstOrNull;
      final points = entry.value.map((a) {
        final sub = state.substrands.where((s) => s.id == a.substrandId).firstOrNull;
        return SubjectMasteryPoint(
          date: a.date,
          scorePercent: a.scorePercent,
          mastery: a.mastery,
          substrandLabel: sub != null ? '${sub.code} ${sub.title}' : a.substrandId,
        );
      }).toList();

      final latestScore = points.last.scorePercent;
      final delta = points.length >= 2 ? latestScore - points.first.scorePercent : 0;

      series.add(
        SubjectMasterySeries(
          subjectId: entry.key,
          subjectName: subj?.name ?? entry.key,
          latestScore: latestScore,
          delta: delta,
          points: points,
        ),
      );
    }
    series.sort((a, b) => a.subjectName.compareTo(b.subjectName));
    return series;
  }
}

class SubjectMasteryPoint {
  const SubjectMasteryPoint({
    required this.date,
    required this.scorePercent,
    required this.mastery,
    required this.substrandLabel,
  });

  final String date;
  final int scorePercent;
  final MasteryLevel mastery;
  final String substrandLabel;
}

class SubjectMasterySeries {
  const SubjectMasterySeries({
    required this.subjectId,
    required this.subjectName,
    required this.latestScore,
    required this.delta,
    required this.points,
  });

  final String subjectId;
  final String subjectName;
  final int latestScore;
  final int delta;
  final List<SubjectMasteryPoint> points;
}

class LearnerReportFormatter {
  const LearnerReportFormatter._();

  static String toMarkdown(
    SchoolEcsState state,
    LearnerLongitudinalReport report, {
    Set<String>? allowedSubjectIds,
  }) {
    final classroom = state.classrooms
        .where((c) => c.id == report.learner.classroomId)
        .firstOrNull;
    final progression = LearnerLongitudinalSystem.computeSubjectProgression(
      state,
      report.learner.id,
      report.fromDate,
      report.toDate,
      allowedSubjectIds: allowedSubjectIds,
    );

    final buf = StringBuffer()
      ..writeln('# ${state.displaySchoolName} Longitudinal Progress Report')
      ..writeln()
      ..writeln('**Learner:** ${report.learner.name} (${report.learner.admissionNo})')
      ..writeln('**Classroom:** ${classroom?.name ?? report.learner.classroomId}')
      ..writeln('**Guardian:** ${report.learner.parentName} (${[
        if (report.learner.parentEmail.trim().isNotEmpty)
          report.learner.parentEmail.trim(),
        if (report.learner.guardianPhone.trim().isNotEmpty)
          report.learner.guardianPhone.trim(),
      ].join(' · ')})')
      ..writeln('**Period:** ${report.fromDate} to ${report.toDate}')
      ..writeln()
      ..writeln('## Summary Metrics')
      ..writeln(
        '- Average Assessment Score: ${report.averageScore != null ? '${report.averageScore}%' : 'N/A'}',
      )
      ..writeln(
        '- Attendance Rate: ${report.attendanceRate != null ? '${report.attendanceRate}%' : 'N/A'}',
      )
      ..writeln('- Diary Entries: ${report.diary.length} (${report.awardsCount} awards)')
      ..writeln();

    if (progression.isNotEmpty) {
      buf.writeln('## Subject Mastery Progression');
      for (final s in progression) {
        final deltaStr = s.delta == 0
            ? '0%'
            : (s.delta > 0 ? '+${s.delta}%' : '${s.delta}%');
        final pts = s.points
            .map((p) => '${p.date}: ${p.scorePercent}% (${p.mastery.label})')
            .join(' -> ');
        buf.writeln('- **${s.subjectName}** (Latest ${s.latestScore}%, Trend $deltaStr): $pts');
      }
      buf.writeln();
    }

    if (report.assessments.isNotEmpty) {
      buf.writeln('## Assessments (${report.assessments.length})');
      for (final a in report.assessments) {
        final subj = state.subjects.where((s) => s.id == a.subjectId).firstOrNull;
        final sub = state.substrands.where((s) => s.id == a.substrandId).firstOrNull;
        buf.writeln(
          '- ${a.date} | ${subj?.name ?? a.subjectId} (${sub?.code ?? ''}) | ${a.mastery.label} (${a.scorePercent}%) — ${a.performanceComment}',
        );
      }
      buf.writeln();
    }

    if (report.diary.isNotEmpty) {
      buf.writeln('## KICD CBE School Diary (${report.diary.length})');
      for (final d in report.diary) {
        final subj = d.subjectId == null
            ? null
            : state.subjects.where((s) => s.id == d.subjectId).firstOrNull;
        final cbeMeta = [
          if (subj != null) subj.name,
          if (d.coreCompetency != null)
            formatCurriculumTagName(
              d.coreCompetency,
              state.curriculumTags,
              CurriculumTagKind.competency,
            ),
          if (d.coreValue != null)
            'Value: ${formatCurriculumTagName(d.coreValue, state.curriculumTags, CurriculumTagKind.coreValue)}',
          if (d.pciFocus != null)
            'PCI: ${formatCurriculumTagName(d.pciFocus, state.curriculumTags, CurriculumTagKind.pci)}',
        ].join(' · ');
        buf.writeln(
          '- ${d.date}${cbeMeta.isNotEmpty ? ' [$cbeMeta]' : ''} | Homework: ${d.homeworkSummary}${d.cslActivity != null && d.cslActivity!.isNotEmpty ? ' | CSL/Home: ${d.cslActivity}' : ''}${d.teacherNote.isNotEmpty ? ' | Note: ${d.teacherNote}' : ''}',
        );
      }
      buf.writeln();
    }

    if (report.attendance.isNotEmpty) {
      buf.writeln('## Attendance (${report.attendance.length} logs)');
      for (final r in report.attendance) {
        buf.writeln(
          '- ${r.date} | ${r.status.label}${r.remark.isNotEmpty ? ' — ${r.remark}' : ''}',
        );
      }
    }

    return buf.toString().trimRight();
  }
}
