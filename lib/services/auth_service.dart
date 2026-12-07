import 'package:firebase_auth/firebase_auth.dart';

/// Silent owner identity for AquaSmart.
///
/// The app has no login screen: it reuses the persisted Firebase user, or
/// creates an anonymous one on first launch. All tank data stays under
/// `users/{uid}/...`, so the existing locked-down rules still apply.
class AuthService {
  AuthService({FirebaseAuth? auth}) : _auth = auth ?? FirebaseAuth.instance;

  final FirebaseAuth _auth;

  User? get currentUser => _auth.currentUser;

  Future<User> ensureSignedIn() async {
    final existing = _auth.currentUser;
    if (existing != null) return existing;
    final credential = await _auth.signInAnonymously();
    final user = credential.user;
    if (user == null) {
      throw StateError('Anonymous sign-in returned no user.');
    }
    return user;
  }

  /// Human-friendly message for the no-login error state.
  static String messageFor(Object error) {
    if (error is FirebaseAuthException) {
      switch (error.code) {
        case 'operation-not-allowed':
        case 'admin-restricted-operation':
          return 'Anonymous sign-in is disabled. Enable it in Firebase '
              'Console > Authentication > Sign-in method.';
        case 'network-request-failed':
          return 'No connection. Connect to the internet once to create '
              'this tank, then it works offline.';
        case 'too-many-requests':
          return 'Too many attempts. Wait a moment and retry.';
        default:
          return error.message ?? 'Could not open the tank.';
      }
    }
    return error.toString();
  }
}
