import 'package:cloud_firestore/cloud_firestore.dart';

const List<String> kFeeTerms = ['Term 1', 'Term 2', 'Term 3'];

const List<String> kFeeCategories = [
  'tuition',
  'transport',
  'lunch',
  'activity',
  'boarding',
  'uniform',
  'other',
];

String normalizeFeeSlug(String raw) {
  final clean = raw.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_');
  final stripped = clean.replaceAll(RegExp(r'^_+|_+$'), '');
  return stripped.isEmpty ? 'item' : stripped;
}

String normalizePhoneDigits(String raw) {
  final digits = raw.replaceAll(RegExp(r'[^0-9]'), '');
  if (digits.startsWith('254') && digits.length >= 12) {
    return '0${digits.substring(3)}';
  }
  if (digits.startsWith('7') && digits.length == 9) {
    return '0$digits';
  }
  if (digits.startsWith('1') && digits.length == 9) {
    return '0$digits';
  }
  return digits;
}

String formatKes(num amount) {
  final neg = amount < 0;
  final rounded = amount.abs().round();
  final s = rounded.toString();
  final buf = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) {
      buf.write(',');
    }
    buf.write(s[i]);
  }
  return neg ? '-KES ${buf.toString()}' : 'KES ${buf.toString()}';
}

class FeeLineItem {
  const FeeLineItem({
    required this.label,
    required this.amount,
    this.category = 'tuition',
  });

  final String label;
  final double amount;
  final String category;

  factory FeeLineItem.fromMap(Map<String, dynamic> map) {
    return FeeLineItem(
      label: (map['label'] as String? ?? 'Fee Item').trim(),
      amount: (map['amount'] as num?)?.toDouble() ?? 0.0,
      category: (map['category'] as String? ?? 'other').trim(),
    );
  }

  Map<String, dynamic> toMap() => {
        'label': label.trim(),
        'amount': amount,
        'category': category.trim().isEmpty ? 'other' : category.trim(),
      };
}

class FeeStructureEntity {
  const FeeStructureEntity({
    required this.id,
    required this.academicYear,
    required this.term,
    required this.gradeLevel,
    required this.lines,
    required this.totalAmount,
    this.notes,
    this.updatedBy,
    this.updatedAt,
  });

  final String id;
  final String academicYear;
  final String term;
  final String gradeLevel;
  final List<FeeLineItem> lines;
  final double totalAmount;
  final String? notes;
  final String? updatedBy;
  final DateTime? updatedAt;

  static String buildId({
    required String academicYear,
    required String term,
    required String gradeLevel,
  }) {
    final yr = academicYear.trim().replaceAll(RegExp(r'[^0-9]'), '');
    return '${yr}_${normalizeFeeSlug(term)}_${normalizeFeeSlug(gradeLevel)}';
  }

  factory FeeStructureEntity.fromMap(String id, Map<String, dynamic> map) {
    DateTime? parseTs(dynamic v) {
      if (v is Timestamp) return v.toDate();
      if (v is String) return DateTime.tryParse(v);
      return null;
    }

    final rawLines = map['lines'] as List<dynamic>? ?? const [];
    final parsedLines = [
      for (final item in rawLines)
        if (item is Map)
          FeeLineItem.fromMap(Map<String, dynamic>.from(item)),
    ];
    final computedTotal =
        parsedLines.fold<double>(0, (acc, l) => acc + l.amount);

    return FeeStructureEntity(
      id: id,
      academicYear: (map['academicYear'] as String? ?? '').trim(),
      term: (map['term'] as String? ?? 'Term 1').trim(),
      gradeLevel: (map['gradeLevel'] as String? ?? '').trim(),
      lines: parsedLines,
      totalAmount: (map['totalAmount'] as num?)?.toDouble() ?? computedTotal,
      notes: (map['notes'] as String?)?.trim(),
      updatedBy: (map['updatedBy'] as String?)?.trim(),
      updatedAt: parseTs(map['updatedAt']),
    );
  }

  Map<String, dynamic> toFirestoreWriteMap({required String actorName}) {
    final cleanLines = [
      for (final l in lines)
        if (l.label.trim().isNotEmpty && l.amount >= 0) l.toMap(),
    ];
    final total = cleanLines.fold<double>(
      0,
      (acc, l) => acc + ((l['amount'] as num).toDouble()),
    );
    final map = <String, dynamic>{
      'academicYear': academicYear.trim(),
      'term': term.trim(),
      'gradeLevel': gradeLevel.trim(),
      'lines': cleanLines,
      'totalAmount': total,
      'updatedBy': actorName.trim().isNotEmpty ? actorName.trim() : 'Admin',
      'updatedAt': FieldValue.serverTimestamp(),
    };
    if (notes != null && notes!.trim().isNotEmpty) {
      map['notes'] = notes!.trim();
    }
    return map;
  }
}

enum FeeInvoiceStatus {
  unpaid('unpaid', 'Unpaid'),
  partial('partial', 'Partial'),
  paid('paid', 'Paid');

  const FeeInvoiceStatus(this.key, this.label);
  final String key;
  final String label;

  static FeeInvoiceStatus fromAmounts(double totalDue, double amountPaid) {
    if (totalDue <= 0 || amountPaid >= totalDue) return FeeInvoiceStatus.paid;
    if (amountPaid > 0) return FeeInvoiceStatus.partial;
    return FeeInvoiceStatus.unpaid;
  }

  static FeeInvoiceStatus fromKey(String? raw) {
    return FeeInvoiceStatus.values.firstWhere(
      (s) => s.key == raw,
      orElse: () => FeeInvoiceStatus.unpaid,
    );
  }
}

class FeeInvoiceEntity {
  const FeeInvoiceEntity({
    required this.id,
    required this.academicYear,
    required this.term,
    required this.learnerId,
    required this.learnerName,
    required this.admissionNo,
    required this.classroomId,
    required this.classroomName,
    required this.gradeLevel,
    required this.guardianPhone,
    required this.lines,
    required this.totalDue,
    required this.amountPaid,
    required this.balance,
    required this.status,
    this.dueDate,
    this.notes,
    this.updatedBy,
    this.updatedAt,
  });

  final String id;
  final String academicYear;
  final String term;
  final String learnerId;
  final String learnerName;
  final String admissionNo;
  final String classroomId;
  final String classroomName;
  final String gradeLevel;
  final String guardianPhone;
  final List<FeeLineItem> lines;
  final double totalDue;
  final double amountPaid;
  final double balance;
  final FeeInvoiceStatus status;
  final String? dueDate;
  final String? notes;
  final String? updatedBy;
  final DateTime? updatedAt;

  static String buildId({
    required String academicYear,
    required String term,
    required String learnerId,
  }) {
    final yr = academicYear.trim().replaceAll(RegExp(r'[^0-9]'), '');
    final cleanLearner =
        learnerId.trim().replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    return '${yr}_${normalizeFeeSlug(term)}_$cleanLearner';
  }

  FeeInvoiceEntity copyWith({
    double? totalDue,
    double? amountPaid,
    double? balance,
    FeeInvoiceStatus? status,
    List<FeeLineItem>? lines,
    String? dueDate,
    String? notes,
    String? updatedBy,
    DateTime? updatedAt,
  }) {
    return FeeInvoiceEntity(
      id: id,
      academicYear: academicYear,
      term: term,
      learnerId: learnerId,
      learnerName: learnerName,
      admissionNo: admissionNo,
      classroomId: classroomId,
      classroomName: classroomName,
      gradeLevel: gradeLevel,
      guardianPhone: guardianPhone,
      lines: lines ?? this.lines,
      totalDue: totalDue ?? this.totalDue,
      amountPaid: amountPaid ?? this.amountPaid,
      balance: balance ?? this.balance,
      status: status ?? this.status,
      dueDate: dueDate ?? this.dueDate,
      notes: notes ?? this.notes,
      updatedBy: updatedBy ?? this.updatedBy,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  factory FeeInvoiceEntity.fromMap(String id, Map<String, dynamic> map) {
    DateTime? parseTs(dynamic v) {
      if (v is Timestamp) return v.toDate();
      if (v is String) return DateTime.tryParse(v);
      return null;
    }

    final rawLines = map['lines'] as List<dynamic>? ?? const [];
    final parsedLines = [
      for (final item in rawLines)
        if (item is Map)
          FeeLineItem.fromMap(Map<String, dynamic>.from(item)),
    ];
    final total = (map['totalDue'] as num?)?.toDouble() ?? 0.0;
    final paid = (map['amountPaid'] as num?)?.toDouble() ?? 0.0;
    final bal = (map['balance'] as num?)?.toDouble() ?? (total - paid);

    return FeeInvoiceEntity(
      id: id,
      academicYear: (map['academicYear'] as String? ?? '').trim(),
      term: (map['term'] as String? ?? 'Term 1').trim(),
      learnerId: (map['learnerId'] as String? ?? '').trim(),
      learnerName: (map['learnerName'] as String? ?? 'Learner').trim(),
      admissionNo: (map['admissionNo'] as String? ?? '').trim(),
      classroomId: (map['classroomId'] as String? ?? '').trim(),
      classroomName: (map['classroomName'] as String? ?? 'Class').trim(),
      gradeLevel: (map['gradeLevel'] as String? ?? '').trim(),
      guardianPhone: (map['guardianPhone'] as String? ?? '').trim(),
      lines: parsedLines,
      totalDue: total,
      amountPaid: paid,
      balance: bal,
      status: FeeInvoiceStatus.fromKey(map['status'] as String?),
      dueDate: (map['dueDate'] as String?)?.trim(),
      notes: (map['notes'] as String?)?.trim(),
      updatedBy: (map['updatedBy'] as String?)?.trim(),
      updatedAt: parseTs(map['updatedAt']),
    );
  }

  Map<String, dynamic> toFirestoreWriteMap({required String actorName}) {
    final safeTotal = totalDue < 0 ? 0.0 : totalDue;
    final safePaid = amountPaid < 0 ? 0.0 : amountPaid;
    final safeBalance = safeTotal - safePaid;
    final computedStatus = FeeInvoiceStatus.fromAmounts(safeTotal, safePaid);
    final map = <String, dynamic>{
      'academicYear': academicYear.trim(),
      'term': term.trim(),
      'learnerId': learnerId.trim(),
      'learnerName':
          learnerName.trim().isNotEmpty ? learnerName.trim() : 'Learner',
      'admissionNo': admissionNo.trim(),
      'classroomId': classroomId.trim(),
      'classroomName':
          classroomName.trim().isNotEmpty ? classroomName.trim() : 'Class',
      'gradeLevel': gradeLevel.trim(),
      'guardianPhone': guardianPhone.trim(),
      'lines': [for (final l in lines) l.toMap()],
      'totalDue': safeTotal,
      'amountPaid': safePaid,
      'balance': safeBalance,
      'status': computedStatus.key,
      'updatedBy': actorName.trim().isNotEmpty ? actorName.trim() : 'Admin',
      'updatedAt': FieldValue.serverTimestamp(),
    };
    if (dueDate != null && dueDate!.trim().isNotEmpty) {
      map['dueDate'] = dueDate!.trim();
    }
    if (notes != null && notes!.trim().isNotEmpty) {
      map['notes'] = notes!.trim();
    }
    return map;
  }
}

enum FeePaymentMethod {
  mpesa('mpesa', 'M-Pesa'),
  bank('bank', 'Bank Transfer'),
  cash('cash', 'Cash');

  const FeePaymentMethod(this.key, this.label);
  final String key;
  final String label;

  static FeePaymentMethod fromKey(String? raw) {
    final clean = (raw ?? '').trim().toLowerCase();
    return FeePaymentMethod.values.firstWhere(
      (m) => m.key == clean,
      orElse: () => FeePaymentMethod.mpesa,
    );
  }
}

class FeePaymentEntity {
  const FeePaymentEntity({
    required this.id,
    required this.invoiceId,
    required this.learnerId,
    required this.learnerName,
    required this.admissionNo,
    required this.academicYear,
    required this.term,
    required this.amount,
    required this.method,
    required this.referenceCode,
    required this.paidDate,
    required this.receiptNo,
    required this.recordedBy,
    required this.status,
    required this.createdAt,
    this.payerPhone,
    this.payerName,
    this.notes,
  });

  final String id;
  final String invoiceId;
  final String learnerId;
  final String learnerName;
  final String admissionNo;
  final String academicYear;
  final String term;
  final double amount;
  final FeePaymentMethod method;
  final String referenceCode;
  final String? payerPhone;
  final String? payerName;
  final String paidDate;
  final String? notes;
  final String receiptNo;
  final String recordedBy;
  final String status;
  final DateTime createdAt;

  /// Deterministic document ID for non-cash references prevents duplicate posting.
  static String buildDocId({
    required FeePaymentMethod method,
    required String referenceCode,
    required DateTime now,
  }) {
    final cleanRef = referenceCode
        .trim()
        .toUpperCase()
        .replaceAll(RegExp(r'[^A-Z0-9_-]'), '');
    if (method != FeePaymentMethod.cash && cleanRef.isNotEmpty) {
      return 'ref_${method.key}_$cleanRef';
    }
    return 'cash_${now.microsecondsSinceEpoch}';
  }

  static String buildReceiptNo({
    required String academicYear,
    required String referenceCode,
    required DateTime now,
  }) {
    final yr = academicYear.trim().replaceAll(RegExp(r'[^0-9]'), '');
    final tail = referenceCode
        .trim()
        .toUpperCase()
        .replaceAll(RegExp(r'[^A-Z0-9]'), '');
    final suffix = tail.length >= 6
        ? tail.substring(tail.length - 6)
        : '${now.millisecondsSinceEpoch % 1000000}'.padLeft(6, '0');
    return 'RCP-${yr.isEmpty ? now.year : yr}-$suffix';
  }

  factory FeePaymentEntity.fromMap(String id, Map<String, dynamic> map) {
    DateTime parseTs(dynamic v) {
      if (v is Timestamp) return v.toDate();
      if (v is String) return DateTime.tryParse(v) ?? DateTime.now();
      return DateTime.now();
    }

    return FeePaymentEntity(
      id: id,
      invoiceId: (map['invoiceId'] as String? ?? '').trim(),
      learnerId: (map['learnerId'] as String? ?? '').trim(),
      learnerName: (map['learnerName'] as String? ?? 'Learner').trim(),
      admissionNo: (map['admissionNo'] as String? ?? '').trim(),
      academicYear: (map['academicYear'] as String? ?? '').trim(),
      term: (map['term'] as String? ?? 'Term 1').trim(),
      amount: (map['amount'] as num?)?.toDouble() ?? 0.0,
      method: FeePaymentMethod.fromKey(map['method'] as String?),
      referenceCode: (map['referenceCode'] as String? ?? '').trim(),
      payerPhone: (map['payerPhone'] as String?)?.trim(),
      payerName: (map['payerName'] as String?)?.trim(),
      paidDate: (map['paidDate'] as String? ?? '').trim(),
      notes: (map['notes'] as String?)?.trim(),
      receiptNo: (map['receiptNo'] as String? ?? id).trim(),
      recordedBy: (map['recordedBy'] as String? ?? 'Admin').trim(),
      status: (map['status'] as String? ?? 'confirmed').trim(),
      createdAt: parseTs(map['createdAt']),
    );
  }

  Map<String, dynamic> toCreateFirestoreMap() {
    final map = <String, dynamic>{
      'invoiceId': invoiceId.trim(),
      'learnerId': learnerId.trim(),
      'learnerName':
          learnerName.trim().isNotEmpty ? learnerName.trim() : 'Learner',
      'admissionNo': admissionNo.trim(),
      'academicYear': academicYear.trim(),
      'term': term.trim(),
      'amount': amount,
      'method': method.key,
      'referenceCode': referenceCode.trim().toUpperCase(),
      'paidDate': paidDate.trim(),
      'receiptNo': receiptNo.trim(),
      'recordedBy': recordedBy.trim().isNotEmpty ? recordedBy.trim() : 'Admin',
      'status': 'confirmed',
      'createdAt': FieldValue.serverTimestamp(),
    };
    if (payerPhone != null && payerPhone!.trim().isNotEmpty) {
      map['payerPhone'] = payerPhone!.trim();
    }
    if (payerName != null && payerName!.trim().isNotEmpty) {
      map['payerName'] = payerName!.trim();
    }
    if (notes != null && notes!.trim().isNotEmpty) {
      map['notes'] = notes!.trim();
    }
    return map;
  }
}

class MpesaCsvMatchRow {
  const MpesaCsvMatchRow({
    required this.lineNumber,
    required this.referenceCode,
    required this.accountOrAdm,
    required this.phone,
    required this.payerName,
    required this.amount,
    required this.paidDate,
    this.matchedInvoice,
    this.error,
  });

  final int lineNumber;
  final String referenceCode;
  final String accountOrAdm;
  final String phone;
  final String payerName;
  final double amount;
  final String paidDate;
  final FeeInvoiceEntity? matchedInvoice;
  final String? error;

  bool get isValid => matchedInvoice != null && error == null && amount > 0;
}

List<String> _splitCsvLine(String line) {
  final out = <String>[];
  final cur = StringBuffer();
  var inQuotes = false;
  for (var i = 0; i < line.length; i++) {
    final ch = line[i];
    if (ch == '"') {
      if (inQuotes && i + 1 < line.length && line[i + 1] == '"') {
        cur.write('"');
        i++;
      } else {
        inQuotes = !inQuotes;
      }
    } else if ((ch == ',' || ch == '\t') && !inQuotes) {
      out.add(cur.toString().trim());
      cur.clear();
    } else {
      cur.write(ch);
    }
  }
  out.add(cur.toString().trim());
  return out;
}

/// Parses M-Pesa statement CSV/TSV rows and matches invoices by admission no or phone.
/// Expected columns (case-insensitive header): reference/receipt, amount, date,
/// account/admission_no (optional), phone (optional), payer/name (optional).
List<MpesaCsvMatchRow> parseMpesaCsvRows({
  required String rawCsv,
  required List<FeeInvoiceEntity> invoices,
  required Set<String> existingReferenceCodes,
}) {
  final lines = rawCsv
      .split(RegExp(r'\r?\n'))
      .map((l) => l.trim())
      .where((l) => l.isNotEmpty)
      .toList();
  if (lines.isEmpty) return const [];

  final headers = _splitCsvLine(lines.first)
      .map((h) => h.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), ''))
      .toList();

  int findCol(List<String> aliases) {
    for (final alias in aliases) {
      final idx = headers.indexWhere((h) => h.contains(alias));
      if (idx >= 0) return idx;
    }
    return -1;
  }

  final hasHeader = findCol(const ['amount', 'ref', 'receipt', 'code']) >= 0;
  final refCol = hasHeader
      ? findCol(const ['reference', 'receipt', 'mpesacode', 'transid', 'code'])
      : 0;
  final amtCol = hasHeader ? findCol(const ['amount', 'paid', 'value']) : 1;
  final dateCol = hasHeader ? findCol(const ['date', 'time']) : 2;
  final admCol = hasHeader
      ? findCol(const ['admission', 'adm', 'account', 'student', 'billref'])
      : 3;
  final phoneCol = hasHeader ? findCol(const ['phone', 'msisdn', 'mobile']) : 4;
  final nameCol =
      hasHeader ? findCol(const ['payer', 'sender', 'name', 'customer']) : 5;

  final existingUpper = existingReferenceCodes
      .map((r) => r.trim().toUpperCase())
      .where((r) => r.isNotEmpty)
      .toSet();
  final seenInFile = <String>{};

  final byAdm = <String, FeeInvoiceEntity>{};
  final byPhone = <String, List<FeeInvoiceEntity>>{};
  for (final inv in invoices) {
    final adm = inv.admissionNo.trim().toUpperCase();
    if (adm.isNotEmpty) byAdm[adm] = inv;
    final ph = normalizePhoneDigits(inv.guardianPhone);
    if (ph.length >= 9) {
      byPhone.putIfAbsent(ph, () => []).add(inv);
    }
  }

  final todayIso = DateTime.now().toIso8601String().substring(0, 10);
  final results = <MpesaCsvMatchRow>[];
  final startRow = hasHeader ? 1 : 0;

  for (var i = startRow; i < lines.length; i++) {
    final cols = _splitCsvLine(lines[i]);
    String colAt(int idx) => (idx >= 0 && idx < cols.length) ? cols[idx] : '';

    final ref = colAt(refCol).trim().toUpperCase();
    final rawAmt =
        colAt(amtCol).replaceAll(RegExp(r'[^0-9.]'), '');
    final amount = double.tryParse(rawAmt) ?? 0.0;
    final rawDate = colAt(dateCol).trim();
    final paidDate = rawDate.length >= 10 ? rawDate.substring(0, 10) : todayIso;
    final adm = colAt(admCol).trim().toUpperCase();
    final phone = colAt(phoneCol).trim();
    final payer = colAt(nameCol).trim();

    if (ref.isEmpty) {
      results.add(
        MpesaCsvMatchRow(
          lineNumber: i + 1,
          referenceCode: '',
          accountOrAdm: adm,
          phone: phone,
          payerName: payer,
          amount: amount,
          paidDate: paidDate,
          error: 'Missing M-Pesa reference code',
        ),
      );
      continue;
    }
    if (amount <= 0) {
      results.add(
        MpesaCsvMatchRow(
          lineNumber: i + 1,
          referenceCode: ref,
          accountOrAdm: adm,
          phone: phone,
          payerName: payer,
          amount: amount,
          paidDate: paidDate,
          error: 'Invalid payment amount',
        ),
      );
      continue;
    }
    if (existingUpper.contains(ref) || seenInFile.contains(ref)) {
      results.add(
        MpesaCsvMatchRow(
          lineNumber: i + 1,
          referenceCode: ref,
          accountOrAdm: adm,
          phone: phone,
          payerName: payer,
          amount: amount,
          paidDate: paidDate,
          error: 'Duplicate reference code',
        ),
      );
      continue;
    }

    FeeInvoiceEntity? matched = adm.isNotEmpty ? byAdm[adm] : null;
    if (matched == null && phone.isNotEmpty) {
      final norm = normalizePhoneDigits(phone);
      final candidates = byPhone[norm] ?? const [];
      if (candidates.length == 1) {
        matched = candidates.first;
      } else if (candidates.length > 1) {
        results.add(
          MpesaCsvMatchRow(
            lineNumber: i + 1,
            referenceCode: ref,
            accountOrAdm: adm,
            phone: phone,
            payerName: payer,
            amount: amount,
            paidDate: paidDate,
            error: 'Multiple learners share this phone; include admission no',
          ),
        );
        continue;
      }
    }

    if (matched == null) {
      results.add(
        MpesaCsvMatchRow(
          lineNumber: i + 1,
          referenceCode: ref,
          accountOrAdm: adm,
          phone: phone,
          payerName: payer,
          amount: amount,
          paidDate: paidDate,
          error: 'No matching invoice for admission no or phone',
        ),
      );
      continue;
    }

    seenInFile.add(ref);
    results.add(
      MpesaCsvMatchRow(
        lineNumber: i + 1,
        referenceCode: ref,
        accountOrAdm: adm,
        phone: phone,
        payerName: payer,
        amount: amount,
        paidDate: paidDate,
        matchedInvoice: matched,
      ),
    );
  }
  return results;
}
