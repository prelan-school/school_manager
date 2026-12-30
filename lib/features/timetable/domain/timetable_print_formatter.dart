import '../../../core/ecs/ecs_seed_data.dart';
import '../../../core/ecs/school_entity.dart';
import 'timetable_slot.dart';

String _esc(String raw) => raw
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&#39;');

String _wrapPrintableHtml({
  required String schoolName,
  required String title,
  required String subtitle,
  required String body,
}) {
  return '''
<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8" />
  <title>${_esc(title)}</title>
  <style>
    @page { size: landscape; margin: 12mm; }
    * { box-sizing: border-box; }
    body {
      font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, Arial, sans-serif;
      color: #16191f;
      margin: 0;
      padding: 16px;
      background: #ffffff;
    }
    .header {
      display: flex;
      justify-content: space-between;
      align-items: flex-end;
      border-bottom: 2px solid #16191f;
      padding-bottom: 10px;
      margin-bottom: 14px;
    }
    .header h1 {
      font-size: 20px;
      margin: 0 0 3px 0;
      letter-spacing: -0.2px;
    }
    .header .sub {
      font-size: 12px;
      color: #4f5866;
    }
    .meta {
      font-size: 11px;
      color: #5b6472;
      text-align: right;
    }
    table {
      width: 100%;
      border-collapse: collapse;
      table-layout: fixed;
      margin-bottom: 16px;
    }
    th, td {
      border: 1px solid #cbd3df;
      padding: 6px 8px;
      vertical-align: top;
      text-align: left;
      font-size: 11px;
    }
    th {
      background: #f2f5f9;
      font-weight: 700;
      color: #1e293b;
    }
    .period-col {
      width: 82px;
      background: #f8fafc;
      font-weight: 700;
      color: #334155;
    }
    .slot-title {
      font-weight: 700;
      font-size: 11.5px;
      margin-bottom: 2px;
    }
    .slot-meta {
      font-size: 10px;
      color: #475569;
    }
    .non-teaching {
      background: #fef7e6;
      color: #7c4a03;
    }
    .empty-cell {
      color: #94a3b8;
      font-style: italic;
      font-size: 10px;
    }
    .day-heading {
      font-size: 14px;
      font-weight: 700;
      margin: 14px 0 6px 0;
      color: #0f172a;
    }
    .footer {
      font-size: 10px;
      color: #64748b;
      margin-top: 8px;
      display: flex;
      justify-content: space-between;
    }
    @media print {
      body { padding: 0; }
    }
  </style>
</head>
<body>
  <div class="header">
    <div>
      <h1>${_esc(title)}</h1>
      <div class="sub">${_esc(subtitle)}</div>
    </div>
    <div class="meta">${_esc(schoolName)}</div>
  </div>
  $body
  <div class="footer">
    <span>Generated from ${_esc(schoolName)} Weekly Timetable</span>
    <span>Use Print / Save as PDF in your browser dialog</span>
  </div>
</body>
</html>
''';
}

String buildClassTimetableHtml({
  required SchoolEcsState ecs,
  required ClassroomEntity classroom,
  required List<ScheduleDayEntity> days,
  required List<TimetableSlotEntity> slots,
}) {
  final subjectById = {for (final s in ecs.subjects) s.id: s};
  final teacherById = {for (final t in ecs.teachers) t.id: t};
  final sortedDays = [...days]..sort((a, b) => a.order.compareTo(b.order));
  final periods = ({
    for (final s in slots) s.period,
  }.toList()
    ..sort());
  final effectivePeriods = periods.isEmpty ? [1, 2, 3, 4, 5, 6] : periods;

  final buf = StringBuffer();
  if (sortedDays.isEmpty) {
    buf.writeln('<p>No active days mapped for this class yet.</p>');
  } else {
    buf.writeln('<table><thead><tr><th class="period-col">Period</th>');
    for (final d in sortedDays) {
      buf.writeln('<th>${_esc(d.label)}</th>');
    }
    buf.writeln('</tr></thead><tbody>');
    for (final p in effectivePeriods) {
      buf.writeln('<tr><td class="period-col">Period $p</td>');
      for (final d in sortedDays) {
        final matched = slots
            .where(
              (s) =>
                  s.period == p &&
                  s.day.toLowerCase() == d.code.toLowerCase(),
            )
            .toList();
        if (matched.isEmpty) {
          buf.writeln('<td class="empty-cell">-</td>');
        } else {
          final isNonTeaching = matched.every((s) => !s.isTeachingBlock);
          buf.writeln(
            '<td class="${isNonTeaching ? 'non-teaching' : ''}">',
          );
          for (final slot in matched) {
            if (!slot.isTeachingBlock) {
              buf.writeln(
                '<div class="slot-title">${_esc(slot.displayTitle)}</div>'
                '<div class="slot-meta">${_esc(slot.blockTypeLabel)} · ${_esc(slot.timeRange)}'
                '${slot.room.trim().isNotEmpty ? ' · ${_esc(slot.room.trim())}' : ''}</div>',
              );
            } else {
              final subj = subjectById[slot.subjectId];
              final tch = teacherById[slot.effectiveTeacherId];
              final coverLabel = slot.hasSubstituteCover ? ' (Cover)' : '';
              buf.writeln(
                '<div class="slot-title">${_esc(subj?.name ?? slot.subjectId)}</div>'
                '<div class="slot-meta">${_esc(slot.timeRange)}'
                '${tch != null ? ' · ${_esc(tch.name)}$coverLabel' : ''}'
                '${slot.room.trim().isNotEmpty ? ' · Room ${_esc(slot.room.trim())}' : ''}</div>',
              );
            }
          }
          buf.writeln('</td>');
        }
      }
      buf.writeln('</tr>');
    }
    buf.writeln('</tbody></table>');
  }

  final classTeacher = classroom.classTeacherId == null
      ? null
      : teacherById[classroom.classTeacherId];
  final subtitleParts = <String>[
    'Academic Year ${ecs.activeAcademicYear}',
    if (classroom.roomCode.trim().isNotEmpty) 'Home Room ${classroom.roomCode}',
    if (classTeacher != null) 'Class Teacher: ${classTeacher.name}',
  ];

  return _wrapPrintableHtml(
    schoolName: ecs.displaySchoolName,
    title: '${classroom.name} — Weekly Timetable',
    subtitle: subtitleParts.join(' · '),
    body: buf.toString(),
  );
}

String buildTeacherTimetableHtml({
  required SchoolEcsState ecs,
  required TeacherEntity teacher,
  required List<ScheduleDayEntity> days,
  required List<TimetableSlotEntity> slots,
}) {
  final subjectById = {for (final s in ecs.subjects) s.id: s};
  final classById = {for (final c in ecs.classrooms) c.id: c};
  final teachingSlots = slots
      .where((s) => s.isTeachingBlock && s.involvesTeacher(teacher.id))
      .toList();
  final sortedDays = [...days]..sort((a, b) => a.order.compareTo(b.order));
  final periods = ({
    for (final s in teachingSlots) s.period,
  }.toList()
    ..sort());
  final effectivePeriods = periods.isEmpty ? [1, 2, 3, 4, 5, 6] : periods;

  final buf = StringBuffer();
  buf.writeln('<table><thead><tr><th class="period-col">Period</th>');
  for (final d in sortedDays) {
    buf.writeln('<th>${_esc(d.label)}</th>');
  }
  buf.writeln('</tr></thead><tbody>');
  for (final p in effectivePeriods) {
    buf.writeln('<tr><td class="period-col">Period $p</td>');
    for (final d in sortedDays) {
      final matched = teachingSlots
          .where(
            (s) =>
                s.period == p && s.day.toLowerCase() == d.code.toLowerCase(),
          )
          .toList();
      if (matched.isEmpty) {
        buf.writeln('<td class="empty-cell">Free</td>');
      } else {
        buf.writeln('<td>');
        for (final slot in matched) {
          final subj = subjectById[slot.subjectId];
          final cls = classById[slot.classroomId];
          final isCover =
              slot.hasSubstituteCover && slot.substituteTeacherId == teacher.id;
          buf.writeln(
            '<div class="slot-title">${_esc(cls?.name ?? slot.classroomId)} · ${_esc(subj?.name ?? slot.subjectId)}${isCover ? ' (Cover)' : ''}</div>'
            '<div class="slot-meta">${_esc(slot.timeRange)}'
            '${slot.room.trim().isNotEmpty ? ' · Room ${_esc(slot.room.trim())}' : ''}</div>',
          );
        }
        buf.writeln('</td>');
      }
    }
    buf.writeln('</tr>');
  }
  buf.writeln('</tbody></table>');

  return _wrapPrintableHtml(
    schoolName: ecs.displaySchoolName,
    title: '${teacher.name} — Teaching Timetable',
    subtitle:
        'Academic Year ${ecs.activeAcademicYear} · ${teachingSlots.length} teaching periods per week',
    body: buf.toString(),
  );
}

String buildMasterSchoolGridHtml({
  required SchoolEcsState ecs,
  required List<ScheduleDayEntity> days,
  required List<TimetableSlotEntity> slots,
}) {
  final subjectById = {for (final s in ecs.subjects) s.id: s};
  final teacherById = {for (final t in ecs.teachers) t.id: t};
  final sortedDays = [...days]..sort((a, b) => a.order.compareTo(b.order));
  final sortedClasses = sortClassroomsByGrade(ecs.classrooms);

  final buf = StringBuffer();
  for (final d in sortedDays) {
    final daySlots = slots
        .where((s) => s.day.toLowerCase() == d.code.toLowerCase())
        .toList();
    final periods = ({
      for (final s in daySlots) s.period,
    }.toList()
      ..sort());
    buf.writeln('<div class="day-heading">${_esc(d.label)}</div>');
    if (periods.isEmpty) {
      buf.writeln('<p class="empty-cell">No periods scheduled on this day.</p>');
      continue;
    }
    buf.writeln('<table><thead><tr><th class="period-col">Class</th>');
    for (final p in periods) {
      buf.writeln('<th>P$p</th>');
    }
    buf.writeln('</tr></thead><tbody>');
    for (final cls in sortedClasses) {
      if (!d.classroomIds.contains(cls.id)) continue;
      buf.writeln('<tr><td class="period-col">${_esc(cls.name)}</td>');
      for (final p in periods) {
        final slot = daySlots
            .where((s) => s.classroomId == cls.id && s.period == p)
            .firstOrNull;
        if (slot == null) {
          buf.writeln('<td class="empty-cell">-</td>');
        } else if (!slot.isTeachingBlock) {
          buf.writeln(
            '<td class="non-teaching">'
            '<div class="slot-title">${_esc(slot.displayTitle)}</div>'
            '<div class="slot-meta">${_esc(slot.timeRange)}</div></td>',
          );
        } else {
          final subj = subjectById[slot.subjectId];
          final tch = teacherById[slot.effectiveTeacherId];
          buf.writeln(
            '<td><div class="slot-title">${_esc(subj?.code ?? subj?.name ?? slot.subjectId)}</div>'
            '<div class="slot-meta">${_esc(tch?.name ?? '')}'
            '${slot.room.trim().isNotEmpty ? ' · ${_esc(slot.room.trim())}' : ''}</div></td>',
          );
        }
      }
      buf.writeln('</tr>');
    }
    buf.writeln('</tbody></table>');
  }

  return _wrapPrintableHtml(
    schoolName: ecs.displaySchoolName,
    title: 'Master School Timetable',
    subtitle:
        'Academic Year ${ecs.activeAcademicYear} · ${sortedClasses.length} class streams',
    body: buf.toString(),
  );
}
