import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';

const String firebaseDatabaseUrl =
    'https://fish-thesis-562f7-default-rtdb.asia-southeast1.firebasedatabase.app';

Future<void> ensureCameraUserSignedIn({FirebaseAuth? auth}) async {
  final instance = auth ?? FirebaseAuth.instance;
  if (instance.currentUser != null) return;
  await instance.signInAnonymously();
}

class CloudCameraSession {
  const CloudCameraSession({
    required this.sessionId,
    required this.hostId,
    required this.hostName,
    required this.startedAt,
    required this.heartbeatAt,
    this.offer,
    this.answer,
  });

  static const Duration staleAfter = Duration(seconds: 20);

  final String sessionId;
  final String hostId;
  final String hostName;
  final int startedAt;
  final int heartbeatAt;
  final String? offer;
  final String? answer;

  bool isFresh({DateTime? now, Duration maxAge = staleAfter}) {
    final age = (now ?? DateTime.now()).difference(
      DateTime.fromMillisecondsSinceEpoch(heartbeatAt),
    );
    return age < maxAge;
  }

  Map<String, Object> toMap() => {
        'sessionId': sessionId,
        'hostId': hostId,
        'hostName': hostName,
        'startedAt': startedAt,
        'heartbeatAt': heartbeatAt,
        if (offer != null && offer!.isNotEmpty) 'offer': offer!,
        if (answer != null && answer!.isNotEmpty) 'answer': answer!,
      };

  factory CloudCameraSession.fromMap(Map<dynamic, dynamic> map) {
    String text(String key) => (map[key] as String?)?.trim() ?? '';
    int number(String key) {
      final value = map[key];
      if (value is int) return value;
      if (value is num) return value.toInt();
      return 0;
    }

    final offer = text('offer');
    final answer = text('answer');
    return CloudCameraSession(
      sessionId: text('sessionId'),
      hostId: text('hostId'),
      hostName: text('hostName'),
      startedAt: number('startedAt'),
      heartbeatAt: number('heartbeatAt'),
      offer: offer.isEmpty ? null : offer,
      answer: answer.isEmpty ? null : answer,
    );
  }
}

class CameraClaim {
  const CameraClaim({required this.claimed, this.active});

  final bool claimed;
  final CloudCameraSession? active;
}

bool canClaimCameraSession({
  required CloudCameraSession next,
  CloudCameraSession? existing,
  bool override = false,
  String? replaceSessionId,
  DateTime? now,
  Duration staleAfter = CloudCameraSession.staleAfter,
}) {
  if (existing == null) return true;
  if (override) return replaceSessionId == existing.sessionId;
  if (existing.isFresh(now: now, maxAge: staleAfter) &&
      existing.hostId != next.hostId) {
    return false;
  }
  return true;
}

class CloudCameraRoom {
  CloudCameraRoom({required this.roomId, FirebaseDatabase? database})
      : _db = database ??
            FirebaseDatabase.instanceFor(
              app: Firebase.app(),
              databaseURL: firebaseDatabaseUrl,
            );

  final String roomId;
  final FirebaseDatabase _db;

  DatabaseReference get _active => _db.ref('cameraRooms/$roomId/active');

  Stream<CloudCameraSession?> watchActive() {
    return _active.onValue.map((event) {
      final value = event.snapshot.value;
      return value is Map ? CloudCameraSession.fromMap(value) : null;
    });
  }

  Future<CloudCameraSession?> readActive() async {
    final snapshot = await _active.get();
    final value = snapshot.value;
    return value is Map ? CloudCameraSession.fromMap(value) : null;
  }

  Future<CameraClaim> claim(
    CloudCameraSession session, {
    bool override = false,
    String? replaceSessionId,
    Duration staleAfter = CloudCameraSession.staleAfter,
  }) async {
    final result = await _active.runTransaction((value) {
      final existing = value is Map ? CloudCameraSession.fromMap(value) : null;
      if (!canClaimCameraSession(
        next: session,
        existing: existing,
        override: override,
        replaceSessionId: replaceSessionId,
        staleAfter: staleAfter,
      )) {
        return Transaction.abort();
      }
      return Transaction.success(session.toMap());
    });
    final value = result.snapshot.value;
    final active = value is Map ? CloudCameraSession.fromMap(value) : null;
    return CameraClaim(claimed: result.committed, active: active);
  }

  Future<bool> publishOffer(String sessionId, String offer) {
    return _update(sessionId, (current) {
      current['offer'] = offer;
      current.remove('answer');
      return current;
    });
  }

  Future<bool> publishAnswer(String sessionId, String answer) {
    return _update(sessionId, (current) {
      final existing = (current['answer'] as String?)?.trim() ?? '';
      if (existing.isNotEmpty) {
        throw StateError('This camera already has a viewer.');
      }
      current['answer'] = answer;
      return current;
    });
  }

  Future<bool> heartbeat(String sessionId) {
    return _update(sessionId, (current) {
      current['heartbeatAt'] = DateTime.now().millisecondsSinceEpoch;
      return current;
    });
  }

  Future<bool> stop(String sessionId) async {
    final result = await _active.runTransaction((value) {
      if (value is! Map || value['sessionId'] != sessionId) {
        return Transaction.abort();
      }
      return Transaction.success(null);
    });
    return result.committed;
  }

  Future<bool> _update(
    String sessionId,
    Map<String, Object> Function(Map<String, Object> current) update,
  ) async {
    final result = await _active.runTransaction((value) {
      if (value is! Map) return Transaction.abort();
      final current = Map<String, Object>.from(value);
      if (current['sessionId'] != sessionId) return Transaction.abort();
      try {
        return Transaction.success(update(current));
      } on StateError {
        return Transaction.abort();
      }
    });
    return result.committed;
  }
}
