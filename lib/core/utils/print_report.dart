import '../../features/assessment_books/domain/assessment_entry.dart';
import '../../features/assessment_books/domain/cbe_assessment_book_system.dart';
import '../../features/class_register/domain/attendance_record.dart';
import '../../features/learners/domain/learner.dart';
import '../../features/learners/domain/learner_longitudinal_system.dart';
import '../ecs/ecs_seed_data.dart';
import '../ecs/school_entity.dart';

String _escHtml(String s) => s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&#39;');

/// Converts the app's simple report Markdown (#/##/### headings, "- " bullets,
/// **bold**, plain paragraphs) into a print-ready HTML document. The browser's
/// "Save as PDF" in the print dialog then yields a vector PDF.
String markdownToPrintableHtml(String markdown, {String title = 'Report'}) {
  String inline(String s) => _escHtml(s).replaceAllMapped(
        RegExp(r'\*\*(.+?)\*\*'),
        (m) => '<strong>${m[1]}</strong>',
      );

  final out = StringBuffer();
  var inList = false;
  void closeList() {
    if (inList) {
      out.writeln('</ul>');
      inList = false;
    }
  }

  for (final raw in markdown.split(RegExp(r'\r?\n'))) {
    final line = raw.trimRight();
    if (line.trim().isEmpty) {
      closeList();
      continue;
    }
    final heading = RegExp(r'^(#{1,3})\s+(.*)$').firstMatch(line);
    if (heading != null) {
      closeList();
      final level = heading[1]!.length;
      out.writeln('<h$level>${inline(heading[2]!)}</h$level>');
    } else if (line.startsWith('- ')) {
      if (!inList) {
        out.writeln('<ul>');
        inList = true;
      }
      out.writeln('<li>${inline(line.substring(2))}</li>');
    } else {
      closeList();
      out.writeln('<p>${inline(line)}</p>');
    }
  }
  closeList();

  return '''<!doctype html>
<html lang="en"><head><meta charset="utf-8"><title>${_escHtml(title)}</title>
<style>
  body{font-family:Arial,Helvetica,sans-serif;color:#0f172a;margin:32px;line-height:1.45}
  h1{font-size:22px;border-bottom:2px solid #1d4ed8;padding-bottom:6px}
  h2{font-size:16px;margin-top:22px;color:#1d4ed8}
  h3{font-size:13px;margin-top:14px}
  p,li{font-size:12px} ul{padding-left:18px}
  @media print{body{margin:12mm}}
</style></head><body>
$out
</body></html>''';
}

/// Builds a formal, branded institutional CBE Term Progress Report Card HTML
/// document ready for browser print / Save-as-PDF export.
String buildCbeTermReportHtml(
  SchoolEcsState ecs,
  LearnerCbeReport cbeReport, {
  LearnerLongitudinalReport? longitudinalReport,
  String? schoolName,
  Set<String>? allowedSubjectIds,
}) {
  final resolvedSchoolName =
      (schoolName != null && schoolName.trim().isNotEmpty)
          ? schoolName.trim()
          : ecs.displaySchoolName;
  final learner = ecs.findAnyLearnerById(cbeReport.learnerId);
  final classroom = learner == null
      ? null
      : ecs.classrooms.where((c) => c.id == learner.classroomId).firstOrNull;
  final classTeacher = classroom?.classTeacherId == null
      ? null
      : ecs.teachers.where((t) => t.id == classroom!.classTeacherId).firstOrNull;

  final activeAttendance = longitudinalReport?.attendance ??
      ecs.activeYearAttendanceRecords
          .where((r) => r.learnerId == cbeReport.learnerId)
          .toList();
  final presentDays = activeAttendance
      .where(
        (r) =>
            r.status == AttendanceStatus.present ||
            r.status == AttendanceStatus.late,
      )
      .length;
  final attendanceRate = longitudinalReport?.attendanceRate ??
      (activeAttendance.isEmpty
          ? null
          : ((presentDays / activeAttendance.length) * 100).round());

  final diaryNotes = (longitudinalReport?.diary ??
          ecs.activeYearDiaryEntries
              .where((d) => d.learnerId == cbeReport.learnerId)
              .toList())
      .take(5)
      .toList();

  final activeYearMeta = ecs.academicYears
      .where((y) => y.year == ecs.activeAcademicYear)
      .firstOrNull;
  final yearLabel = activeYearMeta?.label ?? 'Academic Year ${ecs.activeAcademicYear}';
  final printedDate = DateTime.now().toIso8601String().substring(0, 10);

  final competencySet = <String>{};
  final valueSet = <String>{};
  for (final subj in cbeReport.subjects) {
    for (final strand in subj.strands) {
      for (final sub in strand.substrands) {
        if (sub.assessment != null) {
          for (final c in sub.coreCompetencies) {
            competencySet.add(
              formatCurriculumTagLabel(
                c,
                ecs.curriculumTags,
                CurriculumTagKind.competency,
              ),
            );
          }
          for (final v in sub.coreValues) {
            valueSet.add(
              formatCurriculumTagLabel(
                v,
                ecs.curriculumTags,
                CurriculumTagKind.coreValue,
              ),
            );
          }
        }
      }
    }
  }

  String badgeForMastery(MasteryLevel? m, int? score) {
    if (m == null) {
      return '<span class="badge pending">Pending</span>';
    }
    final cls = switch (m) {
      MasteryLevel.exceeding => 'ee',
      MasteryLevel.meeting => 'me',
      MasteryLevel.approaching => 'ae',
      MasteryLevel.developing => 'be',
    };
    return '<span class="badge $cls">${_escHtml(m.shortCode)} (${score ?? 0}%)</span>';
  }

  final subjectSections = StringBuffer();
  final visibleSubjects = allowedSubjectIds == null
      ? cbeReport.subjects
      : cbeReport.subjects
          .where((s) => allowedSubjectIds.contains(s.subjectId))
          .toList();

  for (final subj in visibleSubjects) {
    final rows = StringBuffer();
    for (final strand in subj.strands) {
      for (final sub in strand.substrands) {
        final asm = sub.assessment;
        final rubricText = asm != null
            ? (sub.resolvedRubricFor(
                  asm.mastery.shortCode,
                  ecs.rubricDescriptors,
                ) ??
                '')
            : '';
        final methodLabels = sub.assessmentMethods
            .map((m) => formatAssessmentMethodName(m, ecs.assessmentMethods))
            .where((s) => s.trim().isNotEmpty)
            .join(', ');
        final detailParts = <String>[
          if (rubricText.isNotEmpty) 'Rubric: $rubricText',
          if (methodLabels.isNotEmpty) 'Tools: $methodLabels',
        ];
        rows.writeln('''
          <tr>
            <td><strong>${_escHtml(strand.strandCode)}</strong> ${_escHtml(strand.strandTitle)}<div class="muted">${_escHtml(strand.term)}</div></td>
            <td><strong>${_escHtml(sub.substrandCode)}</strong> ${_escHtml(sub.substrandTitle)}<div class="muted">${_escHtml(sub.learningOutcome)}</div></td>
            <td>${detailParts.isEmpty ? '<span class="muted">-</span>' : _escHtml(detailParts.join(' | '))}</td>
            <td class="num">${badgeForMastery(asm?.mastery, asm?.scorePercent)}</td>
            <td>${asm == null ? '<span class="muted">Not evaluated</span>' : _escHtml(asm.performanceComment.isEmpty ? asm.assessmentType.label : asm.performanceComment)}</td>
          </tr>''');
      }
    }

    subjectSections.writeln('''
      <section class="subject-block">
        <div class="subject-header">
          <div>
            <span class="subj-code">${_escHtml(subj.subjectCode)}</span>
            <span class="subj-name">${_escHtml(subj.subjectName)}</span>
          </div>
          <div class="subj-stats">
            Assessed: <strong>${subj.assessedCount}/${subj.totalSubstrands}</strong>
            &nbsp;&middot;&nbsp;
            Average: <strong>${subj.assessedCount > 0 ? '${subj.averageScore}%' : '-'}</strong>
            &nbsp;&middot;&nbsp;
            EE ${subj.exceedingCount} / ME ${subj.meetingCount} / AE ${subj.approachingCount} / BE ${subj.developingCount}
          </div>
        </div>
        ${rows.isEmpty ? '<p class="muted empty-note">No scheme strands or substrands configured for this learning area yet.</p>' : '''
        <table>
          <thead>
            <tr>
              <th style="width:18%">Strand / Term</th>
              <th style="width:26%">Substrand &amp; Outcome</th>
              <th style="width:22%">CBE Rubric / Methods</th>
              <th style="width:12%">Mastery</th>
              <th style="width:22%">Teacher Observation</th>
            </tr>
          </thead>
          <tbody>
            $rows
          </tbody>
        </table>'''}
      </section>''');
  }

  final subjNameById = {for (final s in ecs.subjects) s.id: s.name};
  final diaryRows = diaryNotes.isEmpty
      ? '<p class="muted empty-note">No active-year school diary remarks recorded for this learner.</p>'
      : '''<table>
          <thead>
            <tr>
              <th style="width:14%">Date</th>
              <th style="width:18%">Learning Area</th>
              <th style="width:50%">Homework &amp; Teacher Remark</th>
              <th style="width:18%">Parent Sign-off</th>
            </tr>
          </thead>
          <tbody>
            ${diaryNotes.map((d) {
            final area = (d.subjectId != null && subjNameById.containsKey(d.subjectId))
                ? subjNameById[d.subjectId]!
                : 'General Diary';
            final parts = <String>[
              if (d.homeworkSummary.trim().isNotEmpty) d.homeworkSummary.trim(),
              if (d.teacherNote.trim().isNotEmpty) d.teacherNote.trim(),
            ];
            final remarkBody = parts.isEmpty ? '-' : parts.join(' — ');
            final signStatus = d.parentAcknowledged
                ? ((d.parentComment != null && d.parentComment!.trim().isNotEmpty)
                    ? 'Signed (${_escHtml(d.parentComment!.trim())})'
                    : 'Signed by Parent')
                : 'Pending';
            return '''
            <tr>
              <td class="num">${_escHtml(d.date)}</td>
              <td>${_escHtml(area)}</td>
              <td>${_escHtml(remarkBody)}</td>
              <td>$signStatus</td>
            </tr>''';
          }).join('\n')}
          </tbody>
        </table>''';

  final timeframeLine = longitudinalReport == null
      ? 'Academic Year ${ecs.activeAcademicYear}'
      : '${longitudinalReport.fromDate} to ${longitudinalReport.toDate}';

  return '''<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<title>CBE Progress Report Card - ${_escHtml(cbeReport.learnerName)}</title>
<style>
  * { box-sizing: border-box; }
  body {
    font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, Helvetica, Arial, sans-serif;
    color: #0f172a;
    margin: 24px;
    background: #ffffff;
    font-size: 11.5px;
    line-height: 1.45;
  }
  .report-header {
    display: flex;
    justify-content: space-between;
    align-items: flex-start;
    border-bottom: 2px solid #0f172a;
    padding-bottom: 12px;
    margin-bottom: 14px;
  }
  .school-title {
    font-size: 20px;
    font-weight: 800;
    letter-spacing: -0.02em;
    color: #0f172a;
  }
  .doc-subtitle {
    font-size: 12.5px;
    font-weight: 700;
    color: #1d4ed8;
    text-transform: uppercase;
    letter-spacing: 0.06em;
    margin-top: 2px;
  }
  .meta-right {
    text-align: right;
    font-size: 11px;
    color: #475569;
    font-variant-numeric: tabular-nums;
  }
  .info-grid {
    display: grid;
    grid-template-columns: repeat(3, minmax(0, 1fr));
    gap: 8px 14px;
    padding: 10px 12px;
    background: #f8fafc;
    border: 1px solid #cbd5e1;
    border-radius: 6px;
    margin-bottom: 14px;
  }
  .info-label {
    font-size: 10px;
    text-transform: uppercase;
    letter-spacing: 0.05em;
    color: #64748b;
    font-weight: 700;
  }
  .info-value {
    font-size: 12px;
    font-weight: 700;
    color: #0f172a;
  }
  .kpi-row {
    display: grid;
    grid-template-columns: repeat(4, minmax(0, 1fr));
    gap: 10px;
    margin-bottom: 16px;
  }
  .kpi-card {
    border: 1px solid #cbd5e1;
    border-radius: 6px;
    padding: 10px 12px;
  }
  .kpi-val {
    font-size: 17px;
    font-weight: 800;
    color: #0f172a;
    font-variant-numeric: tabular-nums;
    margin-top: 2px;
  }
  .kpi-sub {
    font-size: 10.5px;
    color: #475569;
    margin-top: 2px;
  }
  .rubric-legend {
    display: flex;
    flex-wrap: wrap;
    gap: 12px;
    font-size: 10.5px;
    color: #334155;
    padding: 7px 10px;
    background: #f1f5f9;
    border-radius: 5px;
    margin-bottom: 16px;
  }
  .subject-block {
    margin-bottom: 16px;
    page-break-inside: avoid;
  }
  .subject-header {
    display: flex;
    justify-content: space-between;
    align-items: baseline;
    flex-wrap: wrap;
    gap: 8px;
    background: #0f172a;
    color: #ffffff;
    padding: 7px 11px;
    border-radius: 5px 5px 0 0;
  }
  .subj-code {
    font-size: 10px;
    font-weight: 800;
    background: #1d4ed8;
    padding: 2px 6px;
    border-radius: 3px;
    margin-right: 6px;
    letter-spacing: 0.04em;
  }
  .subj-name { font-size: 13px; font-weight: 700; }
  .subj-stats { font-size: 11px; color: #e2e8f0; font-variant-numeric: tabular-nums; }
  table {
    width: 100%;
    border-collapse: collapse;
    border: 1px solid #cbd5e1;
  }
  th {
    background: #f8fafc;
    color: #334155;
    font-size: 10.5px;
    font-weight: 700;
    text-align: left;
    padding: 6px 8px;
    border-bottom: 1px solid #cbd5e1;
    border-right: 1px solid #e2e8f0;
  }
  td {
    padding: 6px 8px;
    border-bottom: 1px solid #e2e8f0;
    border-right: 1px solid #e2e8f0;
    vertical-align: top;
  }
  td:last-child, th:last-child { border-right: none; }
  .num { font-variant-numeric: tabular-nums; white-space: nowrap; }
  .muted { color: #64748b; font-size: 10.5px; margin-top: 2px; }
  .empty-note { border: 1px solid #cbd5e1; padding: 10px; margin: 0; border-top: none; }
  .badge {
    display: inline-block;
    padding: 2px 6px;
    border-radius: 4px;
    font-size: 10.5px;
    font-weight: 700;
    border: 1px solid transparent;
  }
  .badge.ee { background: #ecfdf5; color: #047857; border-color: #a7f3d0; }
  .badge.me { background: #eff6ff; color: #1d4ed8; border-color: #bfdbfe; }
  .badge.ae { background: #fffbeb; color: #b45309; border-color: #fde68a; }
  .badge.be { background: #fef2f2; color: #b91c1c; border-color: #fecaca; }
  .badge.pending { background: #f1f5f9; color: #475569; border-color: #cbd5e1; }
  .section-title {
    font-size: 13px;
    font-weight: 800;
    color: #0f172a;
    border-bottom: 1px solid #cbd5e1;
    padding-bottom: 4px;
    margin: 16px 0 8px 0;
  }
  .tags-box {
    display: grid;
    grid-template-columns: 1fr 1fr;
    gap: 10px;
    margin-bottom: 14px;
  }
  .tag-panel {
    border: 1px solid #cbd5e1;
    border-radius: 6px;
    padding: 8px 10px;
  }
  .signatures {
    display: grid;
    grid-template-columns: repeat(3, minmax(0, 1fr));
    gap: 18px;
    margin-top: 24px;
    page-break-inside: avoid;
  }
  .sig-box {
    border-top: 1px solid #475569;
    padding-top: 6px;
    font-size: 11px;
    color: #334155;
  }
  @media print {
    body { margin: 10mm; }
    .subject-header { -webkit-print-color-adjust: exact; print-color-adjust: exact; }
    .badge, .info-grid, .rubric-legend { -webkit-print-color-adjust: exact; print-color-adjust: exact; }
  }
</style>
</head>
<body>
  <header class="report-header">
    <div>
      <div class="school-title">${_escHtml(resolvedSchoolName)}</div>
      <div class="doc-subtitle">Competency-Based Education (CBE) Term Progress Report Card</div>
    </div>
    <div class="meta-right">
      <div><strong>${_escHtml(yearLabel)}</strong></div>
      <div>Reporting Window: ${_escHtml(timeframeLine)}</div>
      <div>Issued: ${_escHtml(printedDate)}</div>
    </div>
  </header>

  <section class="info-grid">
    <div>
      <div class="info-label">Learner Full Name</div>
      <div class="info-value">${_escHtml(cbeReport.learnerName)}</div>
    </div>
    <div>
      <div class="info-label">Admission No.</div>
      <div class="info-value num">${_escHtml(cbeReport.admissionNo)}</div>
    </div>
    <div>
      <div class="info-label">Grade &amp; Stream</div>
      <div class="info-value">${_escHtml(cbeReport.classroomName)}</div>
    </div>
    <div>
      <div class="info-label">Class Teacher</div>
      <div class="info-value">${_escHtml(classTeacher?.name ?? 'Assigned Staff')}</div>
    </div>
    <div>
      <div class="info-label">Parent / Guardian</div>
      <div class="info-value">${_escHtml(learner?.parentName ?? '-')}</div>
    </div>
    <div>
      <div class="info-label">Enrollment Status</div>
      <div class="info-value">${_escHtml(learner?.enrollmentStatus ?? 'Active')}</div>
    </div>
  </section>

  <section class="kpi-row">
    <div class="kpi-card">
      <div class="info-label">Substrands Assessed</div>
      <div class="kpi-val">${cbeReport.assessedCount} / ${cbeReport.totalSubstrands}</div>
      <div class="kpi-sub">Linked to active Schemes</div>
    </div>
    <div class="kpi-card">
      <div class="info-label">Overall Average</div>
      <div class="kpi-val">${cbeReport.assessedCount > 0 ? '${cbeReport.overallAverageScore}%' : '-'}</div>
      <div class="kpi-sub">${cbeReport.proficientRate}% Proficient (EE + ME)</div>
    </div>
    <div class="kpi-card">
      <div class="info-label">Mastery Distribution</div>
      <div class="kpi-val">EE ${cbeReport.exceedingCount} &middot; ME ${cbeReport.meetingCount}</div>
      <div class="kpi-sub">AE ${cbeReport.approachingCount} &middot; BE ${cbeReport.developingCount}</div>
    </div>
    <div class="kpi-card">
      <div class="info-label">Attendance Rate</div>
      <div class="kpi-val">${attendanceRate != null ? '$attendanceRate%' : '-'}</div>
      <div class="kpi-sub">$presentDays of ${activeAttendance.length} roll calls</div>
    </div>
  </section>

  <div class="rubric-legend">
    <strong>CBE Mastery Key:</strong>
    <span><strong>EE</strong> = Exceeding Expectation (85-100%)</span>
    <span><strong>ME</strong> = Meeting Expectation (65-84%)</span>
    <span><strong>AE</strong> = Approaching Expectation (45-64%)</span>
    <span><strong>BE</strong> = Below Expectation (0-44%)</span>
  </div>

  $subjectSections

  ${(competencySet.isNotEmpty || valueSet.isNotEmpty) ? '''
  <div class="section-title">KICD Core Competencies &amp; Values Observed</div>
  <div class="tags-box">
    <div class="tag-panel">
      <div class="info-label">Core Competencies</div>
      <div>${competencySet.isEmpty ? '<span class="muted">Pending evaluation evidence</span>' : _escHtml(competencySet.join(' · '))}</div>
    </div>
    <div class="tag-panel">
      <div class="info-label">Core Values</div>
      <div>${valueSet.isEmpty ? '<span class="muted">Pending evaluation evidence</span>' : _escHtml(valueSet.join(' · '))}</div>
    </div>
  </div>''' : ''}

  <div class="section-title">School Diary &amp; Pastoral Remarks</div>
  $diaryRows

  <section class="signatures">
    <div class="sig-box">
      <strong>Class Teacher Signature</strong><br>
      <span class="muted">${_escHtml(classTeacher?.name ?? '')} &nbsp;&middot;&nbsp; Date: _____________</span>
    </div>
    <div class="sig-box">
      <strong>Head Teacher / Principal</strong><br>
      <span class="muted">Official School Stamp &nbsp;&middot;&nbsp; Date: _____________</span>
    </div>
    <div class="sig-box">
      <strong>Parent / Guardian Signature</strong><br>
      <span class="muted">${_escHtml(learner?.parentName ?? '')} &nbsp;&middot;&nbsp; Date: _____________</span>
    </div>
  </section>
</body>
</html>''';
}

/// Builds a print-ready HTML roster for active, graduated, or transferred
/// learners suitable for browser print / Save-as-PDF export.
String buildLearnersRosterHtml(
  SchoolEcsState ecs,
  List<LearnerEntity> learners, {
  String? classroomLabel,
  String cohort = 'enrolled',
  List<ExitedLearnerRecord> exitedRecords = const [],
  String? schoolName,
}) {
  final resolvedSchoolName =
      (schoolName != null && schoolName.trim().isNotEmpty)
          ? schoolName.trim()
          : ecs.displaySchoolName;
  final printedDate = DateTime.now().toIso8601String().substring(0, 10);
  final classNameById = {for (final c in ecs.classrooms) c.id: c.name};
  final exitedById = {for (final r in exitedRecords) r.id: r};

  final cohortTitle = switch (cohort) {
    'graduated' => 'Graduated Learners Roster',
    'transferred' => 'Transferred Learners Roster',
    _ => 'Enrolled Learners Roster',
  };
  final scopeLine = (classroomLabel != null && classroomLabel.trim().isNotEmpty)
      ? classroomLabel.trim()
      : 'All Visible Streams';

  final rows = StringBuffer();
  for (var i = 0; i < learners.length; i++) {
    final l = learners[i];
    final ex = exitedById[l.id] ?? ecs.findExitedLearnerById(l.id);
    final streamName =
        ex?.previousClassroomName ?? classNameById[l.classroomId] ?? l.classroomId;
    final statusText = ex != null
        ? '${ex.exitType} (${ex.exitYear})'
        : l.enrollmentStatus;
    final contactParts = <String>[
      if (l.parentName.trim().isNotEmpty) l.parentName.trim(),
      if (l.guardianPhone.trim().isNotEmpty) l.guardianPhone.trim(),
    ];
    rows.writeln('''
      <tr>
        <td class="num">${i + 1}</td>
        <td class="num"><strong>${_escHtml(l.admissionNo)}</strong></td>
        <td>${_escHtml(l.name)}</td>
        <td>${_escHtml(streamName)}</td>
        <td>${_escHtml(statusText)}</td>
        <td>${_escHtml(contactParts.isEmpty ? '-' : contactParts.join(' / '))}</td>
        <td class="num">${_escHtml(ex != null ? ex.exitedDatePart : l.registeredAt)}</td>
      </tr>''');
  }

  return '''<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<title>${_escHtml(cohortTitle)} - ${_escHtml(resolvedSchoolName)}</title>
<style>
  * { box-sizing: border-box; }
  body {
    font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, Helvetica, Arial, sans-serif;
    color: #0f172a;
    margin: 22px;
    font-size: 11px;
    line-height: 1.4;
  }
  .header {
    display: flex;
    justify-content: space-between;
    align-items: flex-start;
    border-bottom: 2px solid #0f172a;
    padding-bottom: 10px;
    margin-bottom: 14px;
  }
  .school { font-size: 18px; font-weight: 800; }
  .subtitle {
    font-size: 11.5px;
    font-weight: 700;
    color: #1d4ed8;
    text-transform: uppercase;
    letter-spacing: 0.05em;
    margin-top: 2px;
  }
  .meta { text-align: right; color: #475569; font-size: 10.5px; }
  table { width: 100%; border-collapse: collapse; border: 1px solid #cbd5e1; }
  th {
    background: #f8fafc;
    color: #334155;
    font-size: 10px;
    font-weight: 700;
    text-transform: uppercase;
    letter-spacing: 0.03em;
    text-align: left;
    padding: 7px 8px;
    border-bottom: 1px solid #cbd5e1;
    border-right: 1px solid #e2e8f0;
  }
  td {
    padding: 6px 8px;
    border-bottom: 1px solid #e2e8f0;
    border-right: 1px solid #e2e8f0;
    vertical-align: top;
  }
  tr:nth-child(even) td { background: #fcfcfd; }
  td:last-child, th:last-child { border-right: none; }
  .num { font-variant-numeric: tabular-nums; white-space: nowrap; }
  @media print {
    body { margin: 10mm; }
    th, tr:nth-child(even) td { -webkit-print-color-adjust: exact; print-color-adjust: exact; }
  }
</style>
</head>
<body>
  <header class="header">
    <div>
      <div class="school">${_escHtml(resolvedSchoolName)}</div>
      <div class="subtitle">${_escHtml(cohortTitle)}</div>
    </div>
    <div class="meta">
      <div><strong>Academic Year ${ecs.activeAcademicYear}</strong></div>
      <div>Scope: ${_escHtml(scopeLine)}</div>
      <div>Total: ${learners.length} &middot; Printed ${_escHtml(printedDate)}</div>
    </div>
  </header>
  ${learners.isEmpty ? '<p>No learners match the selected filters.</p>' : '''
  <table>
    <thead>
      <tr>
        <th style="width:5%">#</th>
        <th style="width:13%">Adm No.</th>
        <th style="width:23%">Learner Name</th>
        <th style="width:17%">Grade / Stream</th>
        <th style="width:13%">Status</th>
        <th style="width:19%">Guardian Contact</th>
        <th style="width:10%">Date</th>
      </tr>
    </thead>
    <tbody>
      $rows
    </tbody>
  </table>'''}
</body>
</html>''';
}

/// Builds a print-ready HTML Class Register attendance summary and learner roll
/// sheet suitable for browser print / Save-as-PDF export.
String buildClassRegisterReportHtml(
  SchoolEcsState ecs,
  ClassroomEntity? classroom,
  String date,
  List<LearnerEntity> learners,
  List<AttendanceRecordEntity> records, {
  bool showUniform = true,
  String? schoolName,
}) {
  final resolvedSchoolName =
      (schoolName != null && schoolName.trim().isNotEmpty)
          ? schoolName.trim()
          : ecs.displaySchoolName;
  final printedDate = DateTime.now().toIso8601String().substring(0, 10);
  final classTeacher = classroom?.classTeacherId == null
      ? null
      : ecs.teachers.where((t) => t.id == classroom!.classTeacherId).firstOrNull;
  final recByLearner = {
    for (final r in records)
      if (r.date == date) r.learnerId: r,
  };

  var present = 0;
  var late = 0;
  var absent = 0;
  var excused = 0;
  final rows = StringBuffer();

  for (var i = 0; i < learners.length; i++) {
    final l = learners[i];
    final rec = recByLearner[l.id];
    final status = rec?.status ?? AttendanceStatus.present;
    switch (status) {
      case AttendanceStatus.present:
        present++;
      case AttendanceStatus.late:
        late++;
      case AttendanceStatus.absent:
        absent++;
      case AttendanceStatus.excused:
        excused++;
    }
    final statusCls = switch (status) {
      AttendanceStatus.present => 'present',
      AttendanceStatus.late => 'late',
      AttendanceStatus.absent => 'absent',
      AttendanceStatus.excused => 'excused',
    };
    final uniformOk = (rec?.customFields['uniform_compliant'] as bool?) ?? true;
    final remark = rec?.remark.trim().isNotEmpty == true ? rec!.remark.trim() : '-';

    rows.writeln('''
      <tr>
        <td class="num">${i + 1}</td>
        <td class="num">${_escHtml(l.admissionNo)}</td>
        <td><strong>${_escHtml(l.name)}</strong></td>
        <td><span class="badge $statusCls">${_escHtml(status.label)}</span></td>
        ${showUniform ? '<td>${uniformOk ? 'Compliant' : 'Needs Follow-up'}</td>' : ''}
        <td>${_escHtml(remark)}</td>
      </tr>''');
  }

  final attendancePct = learners.isEmpty
      ? 0
      : (((present + late) / learners.length) * 100).round();

  return '''<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<title>Class Register - ${_escHtml(classroom?.name ?? 'Stream')} - ${_escHtml(date)}</title>
<style>
  * { box-sizing: border-box; }
  body {
    font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, Helvetica, Arial, sans-serif;
    color: #0f172a;
    margin: 22px;
    font-size: 11px;
    line-height: 1.4;
  }
  .header {
    display: flex;
    justify-content: space-between;
    align-items: flex-start;
    border-bottom: 2px solid #0f172a;
    padding-bottom: 10px;
    margin-bottom: 12px;
  }
  .school { font-size: 18px; font-weight: 800; }
  .subtitle {
    font-size: 11.5px;
    font-weight: 700;
    color: #1d4ed8;
    text-transform: uppercase;
    letter-spacing: 0.05em;
    margin-top: 2px;
  }
  .meta { text-align: right; color: #475569; font-size: 10.5px; }
  .summary-grid {
    display: grid;
    grid-template-columns: repeat(5, minmax(0, 1fr));
    gap: 8px;
    margin-bottom: 14px;
  }
  .stat {
    border: 1px solid #cbd5e1;
    border-radius: 5px;
    padding: 7px 10px;
    background: #f8fafc;
  }
  .stat-label { font-size: 9.5px; text-transform: uppercase; color: #64748b; font-weight: 700; }
  .stat-val { font-size: 15px; font-weight: 800; color: #0f172a; font-variant-numeric: tabular-nums; }
  table { width: 100%; border-collapse: collapse; border: 1px solid #cbd5e1; }
  th {
    background: #f8fafc;
    color: #334155;
    font-size: 10px;
    font-weight: 700;
    text-transform: uppercase;
    text-align: left;
    padding: 7px 8px;
    border-bottom: 1px solid #cbd5e1;
    border-right: 1px solid #e2e8f0;
  }
  td {
    padding: 6px 8px;
    border-bottom: 1px solid #e2e8f0;
    border-right: 1px solid #e2e8f0;
    vertical-align: top;
  }
  td:last-child, th:last-child { border-right: none; }
  .num { font-variant-numeric: tabular-nums; white-space: nowrap; }
  .badge {
    display: inline-block;
    padding: 1px 6px;
    border-radius: 4px;
    font-size: 10px;
    font-weight: 700;
    border: 1px solid transparent;
  }
  .badge.present { background: #ecfdf5; color: #047857; border-color: #a7f3d0; }
  .badge.late { background: #fffbeb; color: #b45309; border-color: #fde68a; }
  .badge.absent { background: #fef2f2; color: #b91c1c; border-color: #fecaca; }
  .badge.excused { background: #eff6ff; color: #1d4ed8; border-color: #bfdbfe; }
  @media print {
    body { margin: 10mm; }
    .stat, .badge, th { -webkit-print-color-adjust: exact; print-color-adjust: exact; }
  }
</style>
</head>
<body>
  <header class="header">
    <div>
      <div class="school">${_escHtml(resolvedSchoolName)}</div>
      <div class="subtitle">Daily Class Attendance Register &middot; ${_escHtml(classroom?.name ?? 'All Streams')}</div>
    </div>
    <div class="meta">
      <div><strong>Roll Call Date: ${_escHtml(date)}</strong></div>
      <div>Class Teacher: ${_escHtml(classTeacher?.name ?? 'Assigned Staff')}</div>
      <div>Printed: ${_escHtml(printedDate)}</div>
    </div>
  </header>

  <section class="summary-grid">
    <div class="stat"><div class="stat-label">Enrolled</div><div class="stat-val">${learners.length}</div></div>
    <div class="stat"><div class="stat-label">Present</div><div class="stat-val">$present ($attendancePct%)</div></div>
    <div class="stat"><div class="stat-label">Late</div><div class="stat-val">$late</div></div>
    <div class="stat"><div class="stat-label">Absent</div><div class="stat-val">$absent</div></div>
    <div class="stat"><div class="stat-label">Excused</div><div class="stat-val">$excused</div></div>
  </section>

  ${learners.isEmpty ? '<p>No learners assigned to this classroom.</p>' : '''
  <table>
    <thead>
      <tr>
        <th style="width:6%">#</th>
        <th style="width:14%">Adm No.</th>
        <th style="width:26%">Learner Name</th>
        <th style="width:14%">Status</th>
        ${showUniform ? '<th style="width:16%">Uniform</th>' : ''}
        <th>Remark</th>
      </tr>
    </thead>
    <tbody>
      $rows
    </tbody>
  </table>'''}
</body>
</html>''';
}


