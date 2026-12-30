import 'document_models.dart';

String _esc(String raw) => raw
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&#39;');

String buildIssuedDocumentHtml({
  required String schoolName,
  required IssuedDocumentEntity doc,
}) {
  final parentName = (doc.payload['parentName'] as String? ?? 'Parent / Guardian').trim();
  final destinationSchool =
      (doc.payload['destinationSchool'] as String? ?? '').trim();
  final exitReason = (doc.payload['exitReason'] as String? ?? '').trim();
  final reportingDate = (doc.payload['reportingDate'] as String? ?? '').trim();
  final notes = (doc.payload['notes'] as String? ?? '').trim();

  final String bodyHtml;
  switch (doc.docType) {
    case IssuedDocumentType.admissionLetter:
      bodyHtml = '''
        <p>Dear <strong>${_esc(parentName)}</strong>,</p>
        <p>We are pleased to confirm that <strong>${_esc(doc.learnerName)}</strong>
        (Admission No: <strong>${_esc(doc.admissionNo)}</strong>) has been offered
        admission to <strong>${_esc(schoolName)}</strong> in
        <strong>${_esc(doc.classroomName)}</strong> for the
        <strong>${_esc(doc.academicYear)}</strong> academic year.</p>
        ${reportingDate.isNotEmpty ? '<p>Expected reporting date: <strong>${_esc(reportingDate)}</strong>.</p>' : ''}
        <p>Please bring a copy of the learner birth certificate, previous school report (if transferring),
        and completed guardian contact details during registration.</p>
        ${notes.isNotEmpty ? '<p>Additional note: ${_esc(notes)}</p>' : ''}
        <p>We look forward to welcoming your family to our school community.</p>''';
    case IssuedDocumentType.leavingCertificate:
      bodyHtml = '''
        <p>This is to certify that <strong>${_esc(doc.learnerName)}</strong>
        (Admission No: <strong>${_esc(doc.admissionNo)}</strong>) was a registered learner at
        <strong>${_esc(schoolName)}</strong> and completed studies in
        <strong>${_esc(doc.classroomName)}</strong> during the
        <strong>${_esc(doc.academicYear)}</strong> academic year.</p>
        ${exitReason.isNotEmpty ? '<p>Status / Remark: ${_esc(exitReason)}.</p>' : ''}
        ${notes.isNotEmpty ? '<p>Additional note: ${_esc(notes)}</p>' : ''}
        <p>We commend the learner for their participation in school life and wish them continued success.</p>''';
    case IssuedDocumentType.transferCertificate:
      bodyHtml = '''
        <p>This is to certify that <strong>${_esc(doc.learnerName)}</strong>
        (Admission No: <strong>${_esc(doc.admissionNo)}</strong>) was enrolled at
        <strong>${_esc(schoolName)}</strong> in <strong>${_esc(doc.classroomName)}</strong>
        during the <strong>${_esc(doc.academicYear)}</strong> academic year.</p>
        ${destinationSchool.isNotEmpty ? '<p>Destination School: <strong>${_esc(destinationSchool)}</strong>.</p>' : ''}
        ${exitReason.isNotEmpty ? '<p>Reason for Transfer: ${_esc(exitReason)}.</p>' : ''}
        ${notes.isNotEmpty ? '<p>Clearance / Remarks: ${_esc(notes)}</p>' : ''}
        <p>The learner is officially cleared to transfer and enroll at the receiving institution.</p>''';
    case IssuedDocumentType.feeReceipt:
    case IssuedDocumentType.reportCard:
      bodyHtml = '''
        <p>Official archived snapshot for <strong>${_esc(doc.learnerName)}</strong>
        (Admission No: <strong>${_esc(doc.admissionNo)}</strong>,
        Class: <strong>${_esc(doc.classroomName)}</strong>).</p>
        ${doc.summary != null && doc.summary!.isNotEmpty ? '<p>${_esc(doc.summary!)}</p>' : ''}
        ${notes.isNotEmpty ? '<p>${_esc(notes)}</p>' : ''}''';
  }

  return '''<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8" />
  <title>${_esc(doc.title)} - ${_esc(doc.referenceNo)}</title>
  <style>
    * { box-sizing: border-box; }
    body { margin: 0; padding: 28px; font-family: Georgia, "Times New Roman", serif; color: #111827; background: #f3f4f6; line-height: 1.65; }
    .sheet { max-width: 720px; margin: 0 auto; background: #fff; border: 2px solid #111827; padding: 36px 40px; }
    .hdr { text-align: center; border-bottom: 2px solid #111827; padding-bottom: 14px; margin-bottom: 22px; }
    .school { font-size: 24px; font-weight: 700; letter-spacing: 0.02em; text-transform: uppercase; }
    .doc-title { font-size: 16px; font-weight: 700; margin-top: 6px; text-transform: uppercase; letter-spacing: 0.06em; }
    .meta { display: flex; justify-content: space-between; font-size: 12.5px; color: #374151; margin-bottom: 22px; font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif; }
    .body { font-size: 14.5px; min-height: 240px; }
    .sig { margin-top: 44px; display: grid; grid-template-columns: 1fr 1fr; gap: 36px; font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif; font-size: 12px; }
    .sig-line { border-top: 1px solid #111827; padding-top: 6px; }
    @media print { body { background: #fff; padding: 0; } .sheet { border: 1px solid #111827; max-width: none; } }
  </style>
</head>
<body>
  <article class="sheet">
    <header class="hdr">
      <div class="school">${_esc(schoolName)}</div>
      <div class="doc-title">${_esc(doc.docType.label)}</div>
    </header>
    <div class="meta">
      <div><strong>Ref:</strong> ${_esc(doc.referenceNo)}</div>
      <div><strong>Date Issued:</strong> ${_esc(doc.issueDate)}</div>
    </div>
    <section class="body">
      $bodyHtml
    </section>
    <div class="sig">
      <div>
        <div class="sig-line">Issued By: ${_esc(doc.issuedBy)}</div>
      </div>
      <div>
        <div class="sig-line">Headteacher Signature &amp; Official Stamp</div>
      </div>
    </div>
  </article>
</body>
</html>''';
}
