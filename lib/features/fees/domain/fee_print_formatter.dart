import 'fee_models.dart';

String _esc(String raw) => raw
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&#39;');

String buildFeeReceiptHtml({
  required String schoolName,
  required FeePaymentEntity payment,
  FeeInvoiceEntity? invoice,
}) {
  final balLine = invoice == null
      ? ''
      : '<div class="row"><span>Remaining Balance</span><strong>${_esc(formatKes(invoice.balance))}</strong></div>';
  return '''<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8" />
  <title>Fee Receipt ${_esc(payment.receiptNo)}</title>
  <style>
    * { box-sizing: border-box; }
    body { margin: 0; padding: 24px; font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif; color: #111827; background: #f3f4f6; font-size: 13px; }
    .sheet { max-width: 580px; margin: 0 auto; background: #fff; border: 1px solid #d1d5db; border-radius: 8px; padding: 24px; }
    .hdr { border-bottom: 2px solid #111827; padding-bottom: 12px; margin-bottom: 16px; display: flex; justify-content: space-between; align-items: flex-start; }
    .school { font-size: 20px; font-weight: 800; }
    .sub { color: #4b5563; font-size: 12px; }
    .right { text-align: right; font-size: 12px; }
    .amount-box { background: #ecfdf5; border: 1px solid #a7f3d0; border-radius: 6px; padding: 14px; text-align: center; margin: 16px 0; }
    .amount-box span { display: block; font-size: 11px; text-transform: uppercase; color: #047857; font-weight: 700; }
    .amount-box strong { font-size: 24px; color: #047857; font-variant-numeric: tabular-nums; }
    .row { display: flex; justify-content: space-between; padding: 7px 0; border-bottom: 1px solid #e5e7eb; }
    .row span { color: #4b5563; }
    .ftr { margin-top: 20px; padding-top: 12px; border-top: 1px solid #e5e7eb; font-size: 11px; color: #6b7280; display: flex; justify-content: space-between; }
    @media print { body { background: #fff; padding: 0; } .sheet { border: none; max-width: none; } }
  </style>
</head>
<body>
  <div class="sheet">
    <header class="hdr">
      <div>
        <div class="school">${_esc(schoolName)}</div>
        <div class="sub">Official School Fees Receipt</div>
      </div>
      <div class="right">
        <div><strong>${_esc(payment.receiptNo)}</strong></div>
        <div>Date: ${_esc(payment.paidDate)}</div>
        <div>Status: Confirmed</div>
      </div>
    </header>

    <div class="amount-box">
      <span>Amount Received</span>
      <strong>${_esc(formatKes(payment.amount))}</strong>
    </div>

    <div class="row"><span>Learner</span><strong>${_esc(payment.learnerName)}</strong></div>
    <div class="row"><span>Admission No</span><strong>${_esc(payment.admissionNo)}</strong></div>
    <div class="row"><span>Term / Year</span><strong>${_esc(payment.term)} ${_esc(payment.academicYear)}</strong></div>
    <div class="row"><span>Payment Method</span><strong>${_esc(payment.method.label)}</strong></div>
    <div class="row"><span>Reference Code</span><strong>${_esc(payment.referenceCode)}</strong></div>
    ${payment.payerName != null && payment.payerName!.isNotEmpty ? '<div class="row"><span>Payer</span><strong>${_esc(payment.payerName!)}</strong></div>' : ''}
    ${payment.payerPhone != null && payment.payerPhone!.isNotEmpty ? '<div class="row"><span>Phone</span><strong>${_esc(payment.payerPhone!)}</strong></div>' : ''}
    $balLine
    <div class="row"><span>Recorded By</span><strong>${_esc(payment.recordedBy)}</strong></div>

    <footer class="ftr">
      <span>Computer-generated receipt</span>
      <span>Keep this copy for school records</span>
    </footer>
  </div>
</body>
</html>''';
}

String buildFeeStatementHtml({
  required String schoolName,
  required List<({FeeInvoiceEntity invoice, List<FeePaymentEntity> payments})>
      items,
}) {
  final sections = StringBuffer();
  for (var i = 0; i < items.length; i++) {
    final inv = items[i].invoice;
    final pays = items[i].payments;
    final chargeRows = inv.lines.isEmpty
        ? '<tr><td>School Fees</td><td class="num">${_esc(formatKes(inv.totalDue))}</td></tr>'
        : [
            for (final l in inv.lines)
              '<tr><td>${_esc(l.label)}</td><td class="num">${_esc(formatKes(l.amount))}</td></tr>',
          ].join();
    final payRows = pays.isEmpty
        ? '<tr><td colspan="4" class="empty">No payments recorded for this invoice yet.</td></tr>'
        : [
            for (final p in pays)
              '<tr><td>${_esc(p.paidDate)}</td><td>${_esc(p.method.label)}</td><td>${_esc(p.referenceCode)}</td><td class="num">${_esc(formatKes(p.amount))}</td></tr>',
          ].join();
    final brk = i < items.length - 1 ? ' page-break' : '';
    sections.writeln('''
    <section class="sheet$brk">
      <header class="hdr">
        <div>
          <div class="school">${_esc(schoolName)}</div>
          <div class="sub">Learner Fee Statement</div>
        </div>
        <div class="right">
          <div><strong>${_esc(inv.term)} ${_esc(inv.academicYear)}</strong></div>
          <div>Status: ${_esc(inv.status.label)}</div>
        </div>
      </header>
      <div class="meta">
        <div><span>Learner</span><strong>${_esc(inv.learnerName)}</strong></div>
        <div><span>Admission No</span><strong>${_esc(inv.admissionNo)}</strong></div>
        <div><span>Class</span><strong>${_esc(inv.classroomName)}</strong></div>
        <div><span>Due Date</span><strong>${_esc(inv.dueDate ?? 'End of Term')}</strong></div>
      </div>
      <div class="kpi">
        <div><span>Total Billed</span><strong>${_esc(formatKes(inv.totalDue))}</strong></div>
        <div><span>Total Paid</span><strong>${_esc(formatKes(inv.amountPaid))}</strong></div>
        <div><span>Balance</span><strong>${_esc(formatKes(inv.balance))}</strong></div>
      </div>
      <h3>Fee Breakdown</h3>
      <table><thead><tr><th>Description</th><th class="num">Amount</th></tr></thead><tbody>$chargeRows</tbody></table>
      <h3>Payment History</h3>
      <table><thead><tr><th>Date</th><th>Method</th><th>Reference</th><th class="num">Amount</th></tr></thead><tbody>$payRows</tbody></table>
    </section>''');
  }

  return '''<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8" />
  <title>Fee Statements (${items.length})</title>
  <style>
    * { box-sizing: border-box; }
    body { margin: 0; padding: 20px; font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif; color: #111827; background: #f3f4f6; font-size: 12px; }
    .sheet { max-width: 780px; margin: 0 auto 20px auto; background: #fff; border: 1px solid #d1d5db; border-radius: 8px; padding: 24px; }
    .page-break { page-break-after: always; }
    .hdr { border-bottom: 2px solid #111827; padding-bottom: 10px; margin-bottom: 12px; display: flex; justify-content: space-between; }
    .school { font-size: 19px; font-weight: 800; }
    .sub { color: #4b5563; font-size: 12px; }
    .right { text-align: right; font-size: 11.5px; }
    .meta { display: grid; grid-template-columns: repeat(2, 1fr); gap: 8px 16px; background: #f9fafb; border: 1px solid #e5e7eb; padding: 10px 12px; border-radius: 6px; margin-bottom: 12px; }
    .meta span, .kpi span { display: block; font-size: 10px; text-transform: uppercase; color: #6b7280; }
    .kpi { display: grid; grid-template-columns: repeat(3, 1fr); gap: 8px; margin-bottom: 14px; }
    .kpi div { border: 1px solid #e5e7eb; border-radius: 6px; padding: 8px; text-align: center; }
    .kpi strong { font-size: 15px; font-variant-numeric: tabular-nums; }
    h3 { font-size: 12px; text-transform: uppercase; color: #374151; margin: 12px 0 6px 0; }
    table { width: 100%; border-collapse: collapse; margin-bottom: 10px; }
    th, td { border: 1px solid #e5e7eb; padding: 6px 8px; text-align: left; }
    th { background: #f3f4f6; font-size: 10px; text-transform: uppercase; }
    .num { text-align: right; font-variant-numeric: tabular-nums; }
    .empty { text-align: center; color: #6b7280; padding: 10px; }
    @media print { body { background: #fff; padding: 0; } .sheet { border: none; max-width: none; margin: 0; } }
  </style>
</head>
<body>
  ${sections.toString()}
</body>
</html>''';
}

/// Plain-text fee balance reminder for WhatsApp (zero emojis).
String buildFeeReminderWhatsAppText({
  required String schoolName,
  required FeeInvoiceEntity invoice,
}) {
  final buf = StringBuffer()
    ..writeln('$schoolName - Fee Balance Reminder')
    ..writeln(
      'Dear Parent/Guardian, this is a reminder for ${invoice.learnerName} (Adm ${invoice.admissionNo}, ${invoice.classroomName}) for ${invoice.term} ${invoice.academicYear}.',
    )
    ..writeln('Total Billed: ${formatKes(invoice.totalDue)}')
    ..writeln('Amount Paid: ${formatKes(invoice.amountPaid)}')
    ..writeln('Outstanding Balance: ${formatKes(invoice.balance)}');
  if (invoice.dueDate?.trim().isNotEmpty ?? false) {
    buf.writeln('Due Date: ${invoice.dueDate!.trim()}');
  }
  buf.writeln(
    'Please include admission number ${invoice.admissionNo} as the payment reference.',
  );
  return buf.toString().trim();
}
