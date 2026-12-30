import 'package:schola_ecs/features/assessment_books/domain/assessment_entry.dart';

import '../../../core/ecs/ecs_providers.dart';
import '../../../features/class_register/domain/attendance_record.dart';
import '../domain/cbe_assessment_book_system.dart';
import '../domain/term_report_models.dart';

String _esc(String raw) => raw
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&#39;');

String _masteryBadgeClass(MasteryLevel? m) => switch (m) {
  MasteryLevel.exceeding => 'ee',
  MasteryLevel.meeting => 'me',
  MasteryLevel.approaching => 'ae',
  MasteryLevel.developing => 'be',
  null => 'pending',
};

String _buildSingleReportSectionHtml({
  required SchoolEcsState ecs,
  required TermReportRecord record,
  LearnerCbeReport? cbeReport,
  bool addPageBreak = false,
}) {
  final printedDate = DateTime.now().toIso8601String().substring(0, 10);
  final schoolName = ecs.displaySchoolName;
  final rows = StringBuffer();

  if (cbeReport != null && cbeReport.subjects.isNotEmpty) {
    for (final subj in cbeReport.subjects) {
      var renderedForSubject = false;
      for (final strand in subj.strands) {
        for (final sub in strand.substrands) {
          final asm = sub.assessment;
          final badge = asm == null
              ? '<span class="badge pending">Pending</span>'
              : '<span class="badge ${_masteryBadgeClass(asm.mastery)}">${_esc(asm.mastery.shortCode)} (${asm.scorePercent}%)</span>';
          rows.writeln('''
          <tr>
            <td><strong>${renderedForSubject ? '' : _esc(subj.subjectName)}</strong></td>
            <td>${_esc(sub.substrandCode)} ${_esc(sub.substrandTitle)}</td>
            <td class="num">$badge</td>
            <td>${_esc(asm?.performanceComment ?? 'Awaiting assessment')}</td>
          </tr>''');
          renderedForSubject = true;
        }
      }
    }
  } else {
    rows.writeln('''
      <tr>
        <td colspan="4" class="empty">No formative assessments recorded for this learner yet.</td>
      </tr>''');
  }

  final attendancePct = record.totalDays > 0
      ? '${record.attendanceRate}%'
      : 'N/A';
  final closingText = (record.closingDate?.trim().isNotEmpty ?? false)
      ? record.closingDate!.trim()
      : 'TBD';
  final openingText = (record.openingDate?.trim().isNotEmpty ?? false)
      ? record.openingDate!.trim()
      : 'TBD';
  final teacherNote = (record.teacherComment?.trim().isNotEmpty ?? false)
      ? record.teacherComment!.trim()
      : 'No class teacher remarks recorded yet.';
  final headNote = (record.headteacherComment?.trim().isNotEmpty ?? false)
      ? record.headteacherComment!.trim()
      : 'No headteacher remarks recorded yet.';
  final breakClass = addPageBreak ? ' report-page page-break' : ' report-page';

  return '''
  <section class="$breakClass">
    <header class="hdr">
      <div>
        <div class="school">${_esc(schoolName)}</div>
        <div class="subtitle">Official End-of-Term Learner Progress Report Card</div>
      </div>
      <div class="meta-right">
        <div><strong>${_esc(record.term)} · ${_esc(record.academicYear)}</strong></div>
        <div>Status: ${record.published ? 'Published' : 'Draft'}</div>
        <div>Issued: ${_esc(printedDate)}</div>
      </div>
    </header>

    <div class="info-grid">
      <div><span>Learner Name</span><strong>${_esc(record.learnerName)}</strong></div>
      <div><span>Admission No</span><strong>${_esc(record.admissionNo)}</strong></div>
      <div><span>Class Stream</span><strong>${_esc(record.classroomName)}</strong></div>
      <div><span>Closing / Next Term</span><strong>${_esc(closingText)} / ${_esc(openingText)}</strong></div>
    </div>

    <div class="kpi-row">
      <div class="kpi"><span>Overall Average</span><strong>${record.overallAverageScore.round()}%</strong></div>
      <div class="kpi"><span>Proficient Rate</span><strong>${record.proficientRate.round()}%</strong></div>
      <div class="kpi"><span>Attendance Rate</span><strong>$attendancePct</strong></div>
      <div class="kpi"><span>Days (P / A / L)</span><strong>${record.presentDays} / ${record.absentDays} / ${record.lateDays}</strong></div>
    </div>

    <table>
      <thead>
        <tr>
          <th style="width:20%;">Learning Area</th>
          <th style="width:30%;">Sub-Strand</th>
          <th style="width:16%;">Mastery</th>
          <th style="width:34%;">Remarks / Feedback</th>
        </tr>
      </thead>
      <tbody>
        ${rows.toString()}
      </tbody>
    </table>

    <div class="remarks-grid">
      <div class="remark-box">
        <div class="remark-title">Class Teacher Remarks</div>
        <p>${_esc(teacherNote)}</p>
        <div class="sig-line">Signature: ________________________</div>
      </div>
      <div class="remark-box">
        <div class="remark-title">Headteacher Remarks</div>
        <p>${_esc(headNote)}</p>
        <div class="sig-line">Signature &amp; Stamp: ________________</div>
      </div>
    </div>

    <footer class="ftr">
      EE: Exceeding Expectations · ME: Meeting Expectations · AE: Approaching Expectations · BE: Below Expectations
    </footer>
  </section>''';
}

/// Builds a printable branded single-learner or multi-learner class packet HTML
/// document for end-of-term report cards.
String buildTermReportPacketHtml({
  required SchoolEcsState ecs,
  required List<({TermReportRecord record, LearnerCbeReport? cbeReport})> items,
}) {
  final bodySections = StringBuffer();
  for (var i = 0; i < items.length; i++) {
    bodySections.writeln(
      _buildSingleReportSectionHtml(
        ecs: ecs,
        record: items[i].record,
        cbeReport: items[i].cbeReport,
        addPageBreak: i < items.length - 1,
      ),
    );
  }
  final title = items.length == 1
      ? 'Term Report - ${items.first.record.learnerName}'
      : 'Class Term Reports Packet (${items.length})';

  return '''<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8" />
  <title>${_esc(title)}</title>
  <style>
    * { box-sizing: border-box; }
    body {
      margin: 0;
      padding: 20px;
      font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif;
      color: #111827;
      background: #f3f4f6;
      font-size: 12px;
      line-height: 1.45;
    }
    .report-page {
      max-width: 820px;
      margin: 0 auto 24px auto;
      background: #ffffff;
      border: 1px solid #d1d5db;
      border-radius: 8px;
      padding: 24px;
    }
    .page-break { page-break-after: always; }
    .hdr {
      display: flex;
      justify-content: space-between;
      align-items: flex-start;
      border-bottom: 2px solid #111827;
      padding-bottom: 12px;
      margin-bottom: 14px;
    }
    .school { font-size: 20px; font-weight: 800; letter-spacing: -0.02em; }
    .subtitle { font-size: 12px; color: #4b5563; margin-top: 2px; }
    .meta-right { text-align: right; font-size: 11px; color: #374151; }
    .info-grid {
      display: grid;
      grid-template-columns: repeat(2, 1fr);
      gap: 8px 16px;
      margin-bottom: 14px;
      padding: 10px 12px;
      background: #f9fafb;
      border: 1px solid #e5e7eb;
      border-radius: 6px;
    }
    .info-grid span { display: block; font-size: 10px; text-transform: uppercase; color: #6b7280; }
    .info-grid strong { font-size: 12px; }
    .kpi-row {
      display: grid;
      grid-template-columns: repeat(4, 1fr);
      gap: 8px;
      margin-bottom: 14px;
    }
    .kpi {
      border: 1px solid #e5e7eb;
      border-radius: 6px;
      padding: 8px 10px;
      text-align: center;
    }
    .kpi span { display: block; font-size: 10px; color: #6b7280; text-transform: uppercase; }
    .kpi strong { font-size: 15px; font-variant-numeric: tabular-nums; }
    table {
      width: 100%;
      border-collapse: collapse;
      margin-bottom: 16px;
    }
    th, td {
      border: 1px solid #e5e7eb;
      padding: 6px 8px;
      text-align: left;
      vertical-align: top;
      font-size: 11px;
    }
    th { background: #f3f4f6; font-weight: 700; text-transform: uppercase; font-size: 10px; color: #374151; }
    td.num { text-align: center; white-space: nowrap; }
    td.empty { text-align: center; color: #6b7280; padding: 14px; }
    .badge {
      display: inline-block;
      padding: 2px 6px;
      border-radius: 999px;
      font-size: 10px;
      font-weight: 700;
      border: 1px solid transparent;
    }
    .badge.ee { background: #ecfdf5; color: #047857; border-color: #a7f3d0; }
    .badge.me { background: #eff6ff; color: #1d4ed8; border-color: #bfdbfe; }
    .badge.ae { background: #fffbeb; color: #b45309; border-color: #fde68a; }
    .badge.be { background: #fef2f2; color: #b91c1c; border-color: #fecaca; }
    .badge.pending { background: #f3f4f6; color: #6b7280; border-color: #d1d5db; }
    .remarks-grid {
      display: grid;
      grid-template-columns: repeat(2, 1fr);
      gap: 12px;
      margin-bottom: 12px;
    }
    .remark-box {
      border: 1px solid #d1d5db;
      border-radius: 6px;
      padding: 10px 12px;
      min-height: 92px;
      display: flex;
      flex-direction: column;
      justify-content: space-between;
    }
    .remark-title { font-size: 10px; font-weight: 700; text-transform: uppercase; color: #374151; }
    .remark-box p { margin: 6px 0 12px 0; font-size: 11px; color: #1f2937; }
    .sig-line { font-size: 10.5px; color: #4b5563; }
    .ftr {
      border-top: 1px solid #e5e7eb;
      padding-top: 8px;
      font-size: 10px;
      color: #6b7280;
      text-align: center;
    }
    @media print {
      body { background: #ffffff; padding: 0; }
      .report-page { border: none; border-radius: 0; margin: 0; padding: 12px 16px; max-width: none; }
    }
  </style>
</head>
<body>
  ${bodySections.toString()}
</body>
</html>''';
}

/// Computes attendance counts for a learner in the active academic year.
({int present, int absent, int late, int total}) summarizeLearnerAttendance(
  List<AttendanceRecordEntity> records,
  String learnerId,
) {
  var present = 0;
  var absent = 0;
  var late = 0;
  var total = 0;
  for (final r in records) {
    if (r.learnerId != learnerId) continue;
    total++;
    switch (r.status) {
      case AttendanceStatus.present:
        present++;
      case AttendanceStatus.late:
        late++;
      case AttendanceStatus.absent:
        absent++;
      case AttendanceStatus.excused:
        present++;
    }
  }
  return (present: present, absent: absent, late: late, total: total);
}

/// Plain-text WhatsApp summary for a single learner's term report (no emojis).
String buildTermReportWhatsAppText({
  required String schoolName,
  required TermReportRecord record,
}) {
  final buffer = StringBuffer()
    ..writeln('$schoolName - ${record.term} ${record.academicYear} Report Card')
    ..writeln('Learner: ${record.learnerName} (${record.admissionNo})')
    ..writeln('Class: ${record.classroomName}')
    ..writeln(
      'Average: ${record.overallAverageScore.round()}% | Proficient: ${record.proficientRate.round()}%',
    )
    ..writeln(
      'Attendance: ${record.totalDays > 0 ? '${record.attendanceRate}%' : 'N/A'} '
      '(${record.presentDays} present, ${record.absentDays} absent, ${record.lateDays} late)',
    );
  if (record.teacherComment?.trim().isNotEmpty ?? false) {
    buffer.writeln('Class Teacher: ${record.teacherComment!.trim()}');
  }
  if (record.headteacherComment?.trim().isNotEmpty ?? false) {
    buffer.writeln('Headteacher: ${record.headteacherComment!.trim()}');
  }
  if (record.openingDate?.trim().isNotEmpty ?? false) {
    buffer.writeln('Next term opens: ${record.openingDate!.trim()}');
  }
  return buffer.toString().trim();
}
