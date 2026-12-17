import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';

import 'models.dart';

class Backend {
  static const monitorOnly = bool.fromEnvironment('MONITOR_ONLY');
  static const domain = String.fromEnvironment('FIREBASE_AUTH_DOMAIN');
  static const apiKey = String.fromEnvironment('FIREBASE_API_KEY');
  static const appId = String.fromEnvironment('FIREBASE_APP_ID');
  static const projectId = String.fromEnvironment('FIREBASE_PROJECT_ID');
  static const senderId = String.fromEnvironment('FIREBASE_SENDER_ID');
  static bool get configured =>
      [apiKey, appId, projectId, senderId].every((s) => s.isNotEmpty);
  static Future<void> initialize() async {
    await Firebase.initializeApp(
      options: const FirebaseOptions(
        authDomain: domain == '' ? null : domain,
        apiKey: apiKey,
        appId: appId,
        projectId: projectId,
        messagingSenderId: senderId,
      ),
    );
  }

  FirebaseAuth get auth => FirebaseAuth.instance;
  FirebaseFirestore get db => FirebaseFirestore.instance;
  FirebaseFunctions get functions => FirebaseFunctions.instance;
  Stream<String?> cabinet(String uid) => db
      .collection('users')
      .doc(uid)
      .snapshots()
      .map((s) => s.data()?['cabinetId'] as String?);
  Future<void> pair(String code) async {
    await functions.httpsCallable('pairCabinet').call({'code': code});
  }

  Future<void> saveSchedule(String id, List<Dose> doses) async {
    await functions.httpsCallable('saveSchedule').call({
      'cabinetId': id,
      'items': doses.map((d) => d.toMap()).toList(),
    });
  }

  Future<void> registerToken(String token) async {
    await functions.httpsCallable('registerToken').call({'token': token});
  }

  DateTime parseTime(dynamic v) =>
      (v is Timestamp
              ? v.toDate()
              : DateTime.tryParse(v?.toString() ?? '') ??
                    DateTime.fromMillisecondsSinceEpoch(0))
          .toUtc()
          .add(const Duration(hours: 7));
  Stream<bool?> online(String id) => db
      .collection('cabinets')
      .doc(id)
      .snapshots()
      .map((s) => s.data()?['online'] as bool?);
  Stream<List<Dose>> doses(String id) => db
      .collection('cabinets')
      .doc(id)
      .snapshots()
      .map(
        (s) => ((s.data()?['items'] as List?) ?? [])
            .whereType<Map>()
            .map((m) => Dose.fromMap(Map<String, dynamic>.from(m)))
            .toList(),
      );
  Stream<List<Entry>> events(String id) => db
      .collection('cabinets')
      .doc(id)
      .collection('events')
      .orderBy('time', descending: true)
      .limit(500)
      .snapshots()
      .map(
        (s) => s.docs
            .map(
              (d) => Entry(
                parseTime(d.data()['time']),
                '${d.data()['type'] ?? ''}',
                '${d.data()['med'] ?? ''}',
                d.data()['eventId']?.toString() ?? d.id,
                d.data()['slot']?.toString() ?? '',
                d.data()['dueTime'] == null
                    ? null
                    : parseTime(d.data()['dueTime']),
                d.data()['method']?.toString() ?? '',
              ),
            )
            .toList(),
      );
  Stream<List<Vital>> vitals(String id) => db
      .collection('cabinets')
      .doc(id)
      .collection('vitals')
      .orderBy('time', descending: true)
      .limit(500)
      .snapshots()
      .map(
        (s) => s.docs
            .map(
              (d) => Vital(
                parseTime(d.data()['time']),
                (d.data()['hr'] as num?)?.toDouble() ?? 0,
                (d.data()['spo2'] as num?)?.toDouble() ?? 0,
                d.data()['valid'] == true,
              ),
            )
            .toList(),
      );
}
