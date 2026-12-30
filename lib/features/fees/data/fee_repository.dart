import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/legacy.dart';

import '../../../core/ecs/school_entity.dart';
import '../../auth/data/firebase_auth_repository.dart';
import '../../auth/domain/auth_user.dart';
import '../../learners/domain/learner.dart';
import '../domain/fee_models.dart';

class FeeState {
  const FeeState({
    this.structures = const [],
    this.invoices = const [],
    this.payments = const [],
    this.loading = false,
    this.loadedKey,
    this.error,
  });

  final List<FeeStructureEntity> structures;
  final List<FeeInvoiceEntity> invoices;
  final List<FeePaymentEntity> payments;
  final bool loading;
  final String? loadedKey;
  final String? error;

  FeeState copyWith({
    List<FeeStructureEntity>? structures,
    List<FeeInvoiceEntity>? invoices,
    List<FeePaymentEntity>? payments,
    bool? loading,
    String? loadedKey,
    String? error,
    bool clearError = false,
  }) {
    return FeeState(
      structures: structures ?? this.structures,
      invoices: invoices ?? this.invoices,
      payments: payments ?? this.payments,
      loading: loading ?? this.loading,
      loadedKey: loadedKey ?? this.loadedKey,
      error: clearError ? null : (error ?? this.error),
    );
  }
}

class FeeRepository extends StateNotifier<FeeState> {
  FeeRepository({
    required FirebaseFirestore? db,
    required AuthUser? currentUser,
    required bool firebaseReady,
  })  : _db = db,
        _currentUser = currentUser,
        _firebaseReady = firebaseReady,
        super(const FeeState());

  final FirebaseFirestore? _db;
  final AuthUser? _currentUser;
  final bool _firebaseReady;

  bool get isLive => _firebaseReady && _db != null;

  String get _actorName {
    final clean = _currentUser?.displayName.trim() ?? '';
    return clean.isNotEmpty ? clean : 'Admin';
  }

  Future<void> loadAdminData({
    required String academicYear,
    required String term,
    bool forceRefresh = false,
  }) async {
    final user = _currentUser;
    if (user == null || user.role != PortalRole.admin) return;
    final key = 'admin|$academicYear|$term';
    if (!forceRefresh && state.loadedKey == key) return;
    if (!isLive) {
      state = state.copyWith(loading: false, loadedKey: key, clearError: true);
      return;
    }

    state = state.copyWith(loading: true, clearError: true);
    try {
      final results = await Future.wait([
        _db!
            .collection('fee_structures')
            .where('academicYear', isEqualTo: academicYear.trim())
            .where('term', isEqualTo: term.trim())
            .get(),
        _db
            .collection('fee_invoices')
            .where('academicYear', isEqualTo: academicYear.trim())
            .where('term', isEqualTo: term.trim())
            .get(),
        _db
            .collection('fee_payments')
            .where('academicYear', isEqualTo: academicYear.trim())
            .where('term', isEqualTo: term.trim())
            .get(),
      ]);

      final structures = [
        for (final doc in results[0].docs)
          FeeStructureEntity.fromMap(doc.id, doc.data()),
      ]..sort((a, b) => a.gradeLevel.compareTo(b.gradeLevel));

      final invoices = [
        for (final doc in results[1].docs)
          FeeInvoiceEntity.fromMap(doc.id, doc.data()),
      ]..sort((a, b) => a.learnerName.compareTo(b.learnerName));

      final payments = [
        for (final doc in results[2].docs)
          FeePaymentEntity.fromMap(doc.id, doc.data()),
      ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));

      if (!mounted) return;
      state = state.copyWith(
        structures: structures,
        invoices: invoices,
        payments: payments,
        loading: false,
        loadedKey: key,
        clearError: true,
      );
    } catch (err) {
      if (!mounted) return;
      state = state.copyWith(
        loading: false,
        error: 'Could not load fee records: $err',
      );
    }
  }

  Future<void> loadParentData({
    required List<String> learnerIds,
    bool forceRefresh = false,
  }) async {
    final cleanIds = learnerIds
        .map((id) => id.trim())
        .where((id) => id.isNotEmpty)
        .toSet()
        .toList();
    final key = 'parent|${cleanIds.join(',')}';
    if (!forceRefresh && state.loadedKey == key) return;
    if (cleanIds.isEmpty || !isLive) {
      state = state.copyWith(loading: false, loadedKey: key, clearError: true);
      return;
    }

    state = state.copyWith(loading: true, clearError: true);
    try {
      final invList = <FeeInvoiceEntity>[];
      final payList = <FeePaymentEntity>[];
      for (var i = 0; i < cleanIds.length; i += 10) {
        final end = (i + 10) < cleanIds.length ? (i + 10) : cleanIds.length;
        final chunk = cleanIds.sublist(i, end);
        // No orderBy with whereIn to match rules cleanly without extra index dependencies.
        final res = await Future.wait([
          _db!
              .collection('fee_invoices')
              .where('learnerId', whereIn: chunk)
              .get(),
          _db
              .collection('fee_payments')
              .where('learnerId', whereIn: chunk)
              .get(),
        ]);
        for (final doc in res[0].docs) {
          invList.add(FeeInvoiceEntity.fromMap(doc.id, doc.data()));
        }
        for (final doc in res[1].docs) {
          payList.add(FeePaymentEntity.fromMap(doc.id, doc.data()));
        }
      }
      invList.sort((a, b) {
        final yrCmp = b.academicYear.compareTo(a.academicYear);
        return yrCmp != 0 ? yrCmp : b.term.compareTo(a.term);
      });
      payList.sort((a, b) => b.createdAt.compareTo(a.createdAt));

      if (!mounted) return;
      state = state.copyWith(
        invoices: invList,
        payments: payList,
        loading: false,
        loadedKey: key,
        clearError: true,
      );
    } catch (err) {
      if (!mounted) return;
      state = state.copyWith(
        loading: false,
        error: 'Could not load your fee statements: $err',
      );
    }
  }

  Future<String?> saveStructure(FeeStructureEntity structure) async {
    if (_currentUser?.role != PortalRole.admin) {
      return 'Only administrators can manage fee structures.';
    }
    final cleanLines = structure.lines
        .where((l) => l.label.trim().isNotEmpty && l.amount >= 0)
        .toList();
    if (cleanLines.isEmpty) {
      return 'Add at least one fee line item.';
    }
    final total = cleanLines.fold<double>(0, (acc, l) => acc + l.amount);
    final normalized = FeeStructureEntity(
      id: structure.id.isNotEmpty
          ? structure.id
          : FeeStructureEntity.buildId(
              academicYear: structure.academicYear,
              term: structure.term,
              gradeLevel: structure.gradeLevel,
            ),
      academicYear: structure.academicYear,
      term: structure.term,
      gradeLevel: structure.gradeLevel.trim(),
      lines: cleanLines,
      totalAmount: total,
      notes: structure.notes?.trim(),
      updatedBy: _actorName,
      updatedAt: DateTime.now(),
    );

    if (isLive) {
      try {
        await _db!
            .collection('fee_structures')
            .doc(normalized.id)
            .set(normalized.toFirestoreWriteMap(actorName: _actorName));
      } catch (err) {
        return 'Failed to save fee structure: $err';
      }
    }

    if (mounted) {
      final next = [
        for (final s in state.structures)
          if (s.id != normalized.id) s,
        normalized,
      ]..sort((a, b) => a.gradeLevel.compareTo(b.gradeLevel));
      state = state.copyWith(structures: next, clearError: true);
    }
    return null;
  }

  Future<String?> deleteStructure(FeeStructureEntity structure) async {
    if (_currentUser?.role != PortalRole.admin) {
      return 'Only administrators can delete fee structures.';
    }
    if (isLive) {
      try {
        await _db!.collection('fee_structures').doc(structure.id).delete();
      } catch (err) {
        return 'Failed to delete fee structure: $err';
      }
    }
    if (mounted) {
      state = state.copyWith(
        structures: state.structures.where((s) => s.id != structure.id).toList(),
        clearError: true,
      );
    }
    return null;
  }

  Future<({int created, int skipped, String? error})> generateInvoices({
    required FeeStructureEntity structure,
    required List<LearnerEntity> targetLearners,
    required Map<String, ClassroomEntity> classroomsById,
    String? dueDate,
  }) async {
    if (_currentUser?.role != PortalRole.admin) {
      return (
        created: 0,
        skipped: 0,
        error: 'Only administrators can generate invoices.',
      );
    }
    if (targetLearners.isEmpty) {
      return (created: 0, skipped: 0, error: 'No matching learners found.');
    }

    final existingIds = state.invoices.map((i) => i.id).toSet();
    final toCreate = <FeeInvoiceEntity>[];
    var skipped = 0;

    for (final learner in targetLearners) {
      final id = FeeInvoiceEntity.buildId(
        academicYear: structure.academicYear,
        term: structure.term,
        learnerId: learner.id,
      );
      if (existingIds.contains(id)) {
        skipped++;
        continue;
      }
      final cls = classroomsById[learner.classroomId];
      final clsName = (cls?.name.trim().isNotEmpty ?? false)
          ? cls!.name.trim()
          : 'Class';
      toCreate.add(
        FeeInvoiceEntity(
          id: id,
          academicYear: structure.academicYear,
          term: structure.term,
          learnerId: learner.id,
          learnerName:
              learner.name.trim().isNotEmpty ? learner.name.trim() : 'Learner',
          admissionNo: learner.admissionNo,
          classroomId: learner.classroomId,
          classroomName: clsName,
          gradeLevel: structure.gradeLevel,
          guardianPhone: learner.guardianPhone,
          lines: structure.lines,
          totalDue: structure.totalAmount,
          amountPaid: 0,
          balance: structure.totalAmount,
          status: FeeInvoiceStatus.fromAmounts(structure.totalAmount, 0),
          dueDate: dueDate?.trim(),
          updatedBy: _actorName,
          updatedAt: DateTime.now(),
        ),
      );
    }

    if (toCreate.isEmpty) {
      return (created: 0, skipped: skipped, error: null);
    }

    if (isLive) {
      try {
        const chunkSize = 300;
        for (var i = 0; i < toCreate.length; i += chunkSize) {
          final end =
              (i + chunkSize) < toCreate.length ? (i + chunkSize) : toCreate.length;
          final slice = toCreate.sublist(i, end);
          final batch = _db!.batch();
          for (final inv in slice) {
            batch.set(
              _db.collection('fee_invoices').doc(inv.id),
              inv.toFirestoreWriteMap(actorName: _actorName),
            );
          }
          await batch.commit();
        }
      } catch (err) {
        return (
          created: 0,
          skipped: skipped,
          error: 'Failed to generate invoices: $err',
        );
      }
    }

    if (mounted) {
      final merged = [...state.invoices, ...toCreate]
        ..sort((a, b) => a.learnerName.compareTo(b.learnerName));
      state = state.copyWith(invoices: merged, clearError: true);
    }
    return (created: toCreate.length, skipped: skipped, error: null);
  }

  Future<({FeePaymentEntity? payment, String? error})> recordPayment({
    required FeeInvoiceEntity invoice,
    required double amount,
    required FeePaymentMethod method,
    required String referenceCode,
    required String paidDate,
    String? payerPhone,
    String? payerName,
    String? notes,
  }) async {
    if (_currentUser?.role != PortalRole.admin) {
      return (
        payment: null,
        error: 'Only administrators can record fee payments.',
      );
    }
    if (amount <= 0) {
      return (payment: null, error: 'Payment amount must be greater than zero.');
    }

    final now = DateTime.now();
    final cleanRef = referenceCode.trim().isNotEmpty
        ? referenceCode.trim().toUpperCase()
        : 'CASH-${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}-${now.millisecondsSinceEpoch % 100000}';
    final payId = FeePaymentEntity.buildDocId(
      method: method,
      referenceCode: cleanRef,
      now: now,
    );
    final receiptNo = FeePaymentEntity.buildReceiptNo(
      academicYear: invoice.academicYear,
      referenceCode: cleanRef,
      now: now,
    );

    final payment = FeePaymentEntity(
      id: payId,
      invoiceId: invoice.id,
      learnerId: invoice.learnerId,
      learnerName: invoice.learnerName,
      admissionNo: invoice.admissionNo,
      academicYear: invoice.academicYear,
      term: invoice.term,
      amount: amount,
      method: method,
      referenceCode: cleanRef,
      payerPhone: payerPhone?.trim(),
      payerName: payerName?.trim(),
      paidDate: paidDate.trim().isNotEmpty
          ? paidDate.trim()
          : now.toIso8601String().substring(0, 10),
      notes: notes?.trim(),
      receiptNo: receiptNo,
      recordedBy: _actorName,
      status: 'confirmed',
      createdAt: now,
    );

    FeeInvoiceEntity updatedInvoice = invoice;
    if (isLive) {
      try {
        await _db!.runTransaction((tx) async {
          final payRef = _db.collection('fee_payments').doc(payId);
          final invRef = _db.collection('fee_invoices').doc(invoice.id);
          final existingPay = await tx.get(payRef);
          if (existingPay.exists) {
            throw StateError(
              'Reference code $cleanRef has already been recorded.',
            );
          }
          final invSnap = await tx.get(invRef);
          if (!invSnap.exists) {
            throw StateError('Invoice no longer exists.');
          }
          final currentInv =
              FeeInvoiceEntity.fromMap(invSnap.id, invSnap.data()!);
          final nextPaid = currentInv.amountPaid + amount;
          final nextBalance = currentInv.totalDue - nextPaid;
          updatedInvoice = currentInv.copyWith(
            amountPaid: nextPaid,
            balance: nextBalance,
            status: FeeInvoiceStatus.fromAmounts(currentInv.totalDue, nextPaid),
            updatedBy: _actorName,
            updatedAt: now,
          );
          tx.set(payRef, payment.toCreateFirestoreMap());
          tx.set(
            invRef,
            updatedInvoice.toFirestoreWriteMap(actorName: _actorName),
          );
        });
      } catch (err) {
        return (
          payment: null,
          error: err is StateError ? err.message : 'Failed to record payment: $err',
        );
      }
    } else {
      if (state.payments.any(
        (p) => p.referenceCode.toUpperCase() == cleanRef && p.method == method,
      )) {
        return (
          payment: null,
          error: 'Reference code $cleanRef has already been recorded.',
        );
      }
      final nextPaid = invoice.amountPaid + amount;
      updatedInvoice = invoice.copyWith(
        amountPaid: nextPaid,
        balance: invoice.totalDue - nextPaid,
        status: FeeInvoiceStatus.fromAmounts(invoice.totalDue, nextPaid),
        updatedBy: _actorName,
        updatedAt: now,
      );
    }

    if (mounted) {
      final nextInvoices = [
        for (final i in state.invoices)
          if (i.id == updatedInvoice.id) updatedInvoice else i,
      ];
      final nextPayments = [payment, ...state.payments];
      state = state.copyWith(
        invoices: nextInvoices,
        payments: nextPayments,
        clearError: true,
      );
    }
    return (payment: payment, error: null);
  }

  Future<({int imported, int failed, String? lastError})> importMpesaRows(
    List<MpesaCsvMatchRow> validRows,
  ) async {
    var imported = 0;
    var failed = 0;
    String? lastError;
    for (final row in validRows) {
      if (!row.isValid || row.matchedInvoice == null) continue;
      final latestInvoice = state.invoices
              .where((i) => i.id == row.matchedInvoice!.id)
              .firstOrNull ??
          row.matchedInvoice!;
      final res = await recordPayment(
        invoice: latestInvoice,
        amount: row.amount,
        method: FeePaymentMethod.mpesa,
        referenceCode: row.referenceCode,
        paidDate: row.paidDate,
        payerPhone: row.phone,
        payerName: row.payerName,
        notes: 'Imported from M-Pesa statement CSV',
      );
      if (res.error != null) {
        failed++;
        lastError = res.error;
      } else {
        imported++;
      }
    }
    return (imported: imported, failed: failed, lastError: lastError);
  }

  Future<String?> deleteUnpaidInvoice(FeeInvoiceEntity invoice) async {
    if (_currentUser?.role != PortalRole.admin) {
      return 'Only administrators can delete invoices.';
    }
    if (invoice.amountPaid > 0) {
      return 'Invoices with confirmed payments cannot be deleted.';
    }
    if (isLive) {
      try {
        await _db!.collection('fee_invoices').doc(invoice.id).delete();
      } catch (err) {
        return 'Failed to delete invoice: $err';
      }
    }
    if (mounted) {
      state = state.copyWith(
        invoices: state.invoices.where((i) => i.id != invoice.id).toList(),
        clearError: true,
      );
    }
    return null;
  }
}

final feeProvider = StateNotifierProvider<FeeRepository, FeeState>((ref) {
  final ready = ref.watch(firebaseReadyProvider);
  final user = ref.watch(currentUserProvider).value;
  final db = ready ? ref.watch(activeFirestoreProvider) : null;
  return FeeRepository(
    db: db,
    currentUser: user,
    firebaseReady: ready,
  );
});
