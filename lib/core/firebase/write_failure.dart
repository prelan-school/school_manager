import 'package:cloud_firestore/cloud_firestore.dart';
import 'firestore_error_mapper.dart';

/// Thrown when a save to the database is rejected. [message] is written for
/// the person using the app (no technical jargon).
class WriteFailure implements Exception {
  const WriteFailure(this.message);

  final String message;

  factory WriteFailure.from(Object error) {
    if (error is WriteFailure) return error;
    return WriteFailure(
      'Your change was not saved. ${FirestoreErrorMapper.toUserMessage(error)} '
      'The screen has been put back to what is stored.',
    );
  }

  @override
  String toString() => message;
}

bool isFirestoreFailure(Object error) =>
    error is FirebaseException || error is WriteFailure;
