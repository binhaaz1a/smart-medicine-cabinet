import 'dart:async';

import 'package:flutter/services.dart';

import 'dart:convert';
import 'dart:math' as math;

import 'prefs_stub.dart' if (dart.library.js_interop) 'prefs.dart';

import 'package:cloud_firestore/cloud_firestore.dart';

import 'push_stub.dart' if (dart.library.js_interop) 'push.dart';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';

import 'backend.dart';
import 'models.dart';

part 'family_ui.dart';
part 'care.dart';
part 'access.dart';
part 'devices.dart';
part 'member_page.dart';

final appearance = ValueNotifier(
  ThemeMode.values.firstWhere(
    (m) => m.name == pref('theme'),
    orElse: () => ThemeMode.system,
  ),
);
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  String? error;
  if (Backend.configured) {
    try {
      await Backend.initialize();
      await FirebaseAuth.instance.setLanguageCode('vi');
    } catch (e) {
      error = e.toString();
    }
  }
  runApp(CabinetApp(error: error));
}

class CabinetApp extends StatelessWidget {
  final String? error;
  const CabinetApp({super.key, this.error});
  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: appearance,
    builder: (context, mode, _) => MaterialApp(
      themeMode: mode,
      darkTheme: ThemeData(
        navigationBarTheme: const NavigationBarThemeData(
          backgroundColor: Color(0xff101d31),
          indicatorColor: Color(0xff214d88),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xff185bbe),
            foregroundColor: Colors.white,
          ),
        ),
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xff0b1220),
        colorScheme: ColorScheme.fromSeed(
          seedColor: Colors.blue,
          brightness: Brightness.dark,
        ),
        cardTheme: const CardThemeData(elevation: 0, color: Color(0xff172337)),
        appBarTheme: const AppBarTheme(backgroundColor: Color(0xff0b1220)),
      ),
      debugShowCheckedModeBanner: false,
      title: 'Tủ thuốc',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff2563eb)),
        useMaterial3: true,
        cardTheme: CardThemeData(
          color: Colors.white,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
        ),
        navigationBarTheme: const NavigationBarThemeData(
          backgroundColor: Colors.white,
          indicatorColor: Color(0xffdceaff),
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xfff4f7fc),
          centerTitle: false,
        ),
        scaffoldBackgroundColor: const Color(0xfff3f6fb),
        inputDecorationTheme: const InputDecorationTheme(
          border: OutlineInputBorder(),
        ),
      ),
      home: error != null
          ? Scaffold(
              body: Center(child: Text('Không thể khởi tạo Firebase: $error')),
            )
          : Backend.configured
          ? const AuthGate()
          : const Home(),
    ),
  );
}

class AuthGate extends StatefulWidget {
  const AuthGate({super.key});
  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  late final auth = FirebaseAuth.instance.authStateChanges();
  @override
  Widget build(BuildContext context) => StreamBuilder<User?>(
    stream: auth,
    builder: (context, snap) {
      if (snap.connectionState == ConnectionState.waiting)
        return const Scaffold(body: Center(child: CircularProgressIndicator()));
      final user = snap.data;
      if (user == null) return const Login();
      return ProfileGate(key: ValueKey(user.uid), user: user);
    },
  );
}

class ProfileGate extends StatefulWidget {
  final User user;
  const ProfileGate({super.key, required this.user});
  @override
  State<ProfileGate> createState() => _ProfileGateState();
}

class _ProfileGateState extends State<ProfileGate> {
  late Future<User> session = refresh();
  bool retried = false;
  late final String incoming = takeInvite();
  bool opened = false;
  int generation = 0;
  Future<User> refresh() async {
    final current = FirebaseAuth.instance.currentUser;
    if (current == null || current.uid != widget.user.uid)
      throw StateError('Session changed');
    await current.reload().timeout(const Duration(seconds: 12));
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || user.uid != current.uid)
      throw StateError('Session changed');
    if (user.emailVerified) {
      final result = await user
          .getIdTokenResult(true)
          .timeout(const Duration(seconds: 12));
      if (result.claims?['email_verified'] != true)
        throw StateError('Verification pending');
    }
    return user;
  }

  void retry() {
    if (mounted)
      setState(() {
        generation++;
        session = refresh();
      });
  }

  Widget recovery(BuildContext context) => authPanel(
    context,
    Icons.sync_problem_outlined,
    'Cần cập nhật phiên đăng nhập',
    'Hãy kiểm tra Internet và thử lại. Nếu vẫn không đọc được quyền truy cập, đăng xuất rồi đăng nhập lại bằng email đã xác minh.',
    [primary('Thử lại', retry), leave()],
  );
  @override
  Widget build(BuildContext context) => FutureBuilder<User>(
    future: session,
    builder: (context, status) {
      if (status.connectionState != ConnectionState.done)
        return const Scaffold(body: Center(child: CircularProgressIndicator()));
      if (status.hasError || !status.hasData) return recovery(context);
      final user = status.data!;
      if (!user.emailVerified)
        return VerifyEmail(user: user, onVerified: retry);
      return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        key: ValueKey(generation),
        stream: FirebaseFirestore.instance
            .collection('users')
            .doc(user.uid)
            .snapshots(),
        builder: (context, s) {
          if (s.hasError) {
            if (!retried &&
                s.error is FirebaseException &&
                (s.error as FirebaseException).code == 'permission-denied') {
              retried = true;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) retry();
              });
              return const Scaffold(
                body: Center(child: CircularProgressIndicator()),
              );
            }
            return recovery(context);
          }
          if (s.connectionState == ConnectionState.waiting)
            return const Scaffold(
              body: Center(child: CircularProgressIndicator()),
            );
          final u = s.data?.data() ?? {};
          final ids =
              {
                    if (u['cabinetId'] is String) u['cabinetId'] as String,
                    ...(u['cabinetIds'] as List? ?? []).whereType<String>(),
                  }
                  .where((id) => RegExp(r'^[a-zA-Z0-9_-]{1,64}$').hasMatch(id))
                  .toList();
          if (ids.isEmpty) {
            opened = true;
            return JoinPage(waiting: u['waitingInvite'], initial: incoming);
          }
          if (incoming.isNotEmpty && !opened) {
            opened = true;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted)
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => JoinPage(extra: true, initial: incoming),
                  ),
                );
            });
          }
          return FamilyShell(
            key: ValueKey(user.uid),
            uid: user.uid,
            ids: ids,
            profile: u,
          );
        },
      );
    },
  );
}

class Home extends StatefulWidget {
  final String? cabinetId;
  final Widget? selector;
  final bool canEdit;
  const Home({super.key, this.cabinetId, this.selector, this.canEdit = false});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  int tab = 0, range = 7;
  bool showHeart = true;
  int? cursor;
  List<Entry> records = [];
  final mockEvents = <Entry>[];
  void simulate(String type, Dose d) {
    final time = now;
    final due = dateOnly(time).add(
      Duration(
        hours: int.parse(d.time.split(':').first),
        minutes: int.parse(d.time.split(':').last),
      ),
    );
    setState(() {
      mockEvents.removeWhere((e) => e.slot == d.slot && e.due == due);
      if (type != 'clear')
        mockEvents.insert(
          0,
          Entry(
            time,
            type,
            d.display,
            'demo-' + d.slot,
            d.slot,
            due,
            'Mô phỏng',
          ),
        );
    });
  }

  String query = '';
  DateTime? filterDate, statusAt;
  bool authOnly = false;
  String get localKey => demo
      ? 'sample'
      : (FirebaseAuth.instance.currentUser?.uid ?? '') +
            '-' +
            widget.cabinetId!;
  void redraw() => setState(() {});
  void filters({bool alerts = false, bool auth = false}) => setState(() {
    onlyAlerts = alerts;
    authOnly = auth;
  });
  void filterDay(DateTime? d) => setState(() => filterDate = d);
  void search(String v) => setState(() => query = v);
  void choose(DateTime? day) => setState(() => picked = day);
  void navigate(int i, {bool filter = false, bool? heart}) => setState(() {
    tab = i;
    onlyAlerts = filter;
    authOnly = false;
    if (filter) {
      query = '';
      filterDate = null;
    }
    if (heart != null) {
      showHeart = heart;
      cursor = null;
    }
  });
  void chart(int n, bool heart) => setState(() {
    range = n;
    showHeart = heart;
    cursor = null;
  });
  void selectPoint(int i) => setState(() => cursor = i);

  DateTime? picked;
  bool onlyAlerts = false;
  late Timer clock;
  DateTime get now => DateTime.now().toUtc().add(const Duration(hours: 7));
  @override
  void dispose() {
    clock.cancel();
    super.dispose();
  }

  String? pushStatus;
  List<Dose>? demoSchedule;
  String? foregroundAlert;
  bool get demo => widget.cabinetId == null;
  @override
  void initState() {
    super.initState();
    clock = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
    if (!demo && !kIsWeb) enablePush();
  }

  Future<void> enablePush() async {
    try {
      final messaging = FirebaseMessaging.instance;
      FirebaseMessaging.onMessage.listen((message) {
        if (mounted)
          setState(
            () => foregroundAlert =
                message.notification?.body ?? 'Có cảnh báo mới từ tủ.',
          );
      });
      final permission = await messaging.requestPermission();
      if (permission.authorizationStatus == AuthorizationStatus.denied) return;
      final token = await messaging.getToken();
      if (token != null) await Backend().registerToken(token);
      messaging.onTokenRefresh.listen((t) async {
        try {
          await Backend().registerToken(t);
        } catch (_) {}
      });
    } catch (_) {
      if (mounted)
        setState(() => pushStatus = 'Chưa đăng ký được thông báo đẩy.');
    }
  }

  late final doc = FirebaseFirestore.instance
      .collection('cabinets')
      .doc(widget.cabinetId!);
  late final cabinetStream = doc.snapshots();
  late final requestStream = doc
      .collection('requests')
      .doc('schedule')
      .snapshots();
  late final eventStream = Backend().events(widget.cabinetId!);
  late final vitalStream = Backend().vitals(widget.cabinetId!);
  int version = 0;
  Future<void> alerts(bool on) async {
    try {
      final result = await push(on);
      final sub = FirebaseFirestore.instance
          .collection('subscriptions')
          .doc(FirebaseAuth.instance.currentUser!.uid);
      if (on) {
        await sub.set({'subscription': result});
      } else {
        await sub.delete();
      }
      if (mounted)
        setState(
          () => pushStatus = on
              ? 'Đã đăng ký thông báo trên thiết bị này.'
              : 'Đã tắt thông báo.',
        );
    } catch (_) {
      if (mounted)
        setState(
          () => pushStatus = 'Mở từ Màn hình chính trên iOS 16.4 trở lên và cho phép thông báo.',
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final now = this.now;
    final sampleEvents = [
      Entry(
        now.subtract(const Duration(minutes: 25)),
        'dispensed',
        'Thuốc buổi sáng',
      ),
      Entry(now.subtract(const Duration(days: 1)), 'missed', 'Thuốc buổi tối'),
    ];
    final sampleVitals = [
      for (int i = 0; i < 7; i++)
        Vital(
          now.subtract(Duration(days: i)),
          74 + i.toDouble(),
          98 - (i % 2).toDouble(),
          true,
        ),
    ];
    if (demo) return shell(sampleEvents, sampleVitals);
    return StreamBuilder(
      stream: eventStream,
      builder: (_, e) {
        if (e.hasError)
          return authPanel(
            context,
            Icons.sync_problem,
            'Chưa tải được nhật ký',
            'Hãy kiểm tra mạng và quyền truy cập tủ.',
            [
              primary(
                'Thử lại',
                () => context
                    .findAncestorStateOfType<_ProfileGateState>()
                    ?.retry(),
              ),
              leave(),
            ],
          );
        if (!e.hasData)
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        return shell([...mockEvents, ...e.data!], sampleVitals);
      },
    );
  }

  Widget shell(List<Entry> events, List<Vital> samples) {
    records = events;
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 70,
        titleSpacing: 16,
        title: widget.selector ?? const Text('Tủ thuốc thông minh'),
        actions: [
          if (!demo && kIsWeb)
            IconButton(
              tooltip: 'Trung tâm thông báo',
              icon: Badge.count(
                count: unread(events),
                isLabelVisible: unread(events) > 0,
                child: const Icon(Icons.notifications_outlined),
              ),
              onPressed: () => inbox(events),
            ),
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_horiz),
            tooltip: 'Tuỳ chọn',
            onSelected: (v) async {
              if (v == 'device') {
                await Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => DevicePage(widget.cabinetId!),
                  ),
                );
                return;
              }
              if (v == 'family' || v == 'link') {
                final id = widget.cabinetId!;
                await Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => v == 'link'
                        ? const JoinPage(extra: true)
                        : MemberPage(device: id),
                  ),
                );
                return;
              }
              if (v == 'out') {
                if (kIsWeb) {
                  try {
                    await push(false);
                  } catch (_) {}
                }
                await FirebaseAuth.instance.signOut();
                return;
              }
              appearance.value = ThemeMode.values.byName(v);
              save('theme', v);
            },
            itemBuilder: (_) => [
              if (!demo) ...[
                const PopupMenuItem(
                  value: 'device',
                  child: Text('Thiết bị và quyền sở hữu'),
                ),
                const PopupMenuItem(
                  value: 'family',
                  child: Text('Quản lý thành viên'),
                ),
                const PopupMenuItem(
                  value: 'link',
                  child: Text('Liên kết thêm tủ'),
                ),
                const PopupMenuDivider(),
              ],
              for (final m in ThemeMode.values)
                CheckedPopupMenuItem(
                  value: m.name,
                  checked: m == appearance.value,
                  child: Text(
                    [
                      'Theo hệ thống',
                      'Giao diện sáng',
                      'Giao diện tối',
                    ][m.index],
                  ),
                ),
              if (!demo)
                const PopupMenuItem(value: 'out', child: Text('Đăng xuất')),
            ],
          ),
        ],
      ),
      body: demo
          ? pages(CabinetData(true, demoSchedule ?? demoDoses, events, samples))
          : StreamBuilder(
              stream: cabinetStream,
              builder: (context, c) => StreamBuilder(
                stream: vitalStream,
                builder: (context, v) {
                  if (c.hasError || v.hasError)
                    return const Center(
                      child: Text(
                        'Không đọc được tủ. Kiểm tra quyền truy cập.',
                      ),
                    );
                  if (!c.hasData || !v.hasData)
                    return const Center(child: CircularProgressIndicator());
                  final m = c.data!.data();
                  if (m == null)
                    return const Center(child: Text('Chưa có dữ liệu tủ.'));
                  version = m['scheduleVersion'] ?? 0;
                  statusAt = m['statusTime'] == null
                      ? null
                      : Backend().parseTime(m['statusTime']);

                  final items = [
                    for (final row in m['items'] ?? [])
                      Dose.fromMap(Map<String, dynamic>.from(row)),
                  ];
                  final data = CabinetData(m['online'], items, events, v.data!);
                  return pages(data);
                },
              ),
            ),
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (tab == 1 && (demo || widget.canEdit))
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xff165acb),
                  foregroundColor: Colors.white,
                  minimumSize: const Size.fromHeight(48),
                ),
                onPressed: () {
                  if (activeDoses != null) editSchedule(activeDoses!);
                },
                icon: const Icon(Icons.edit_outlined),
                label: const Text('Chỉnh lịch'),
              ),
            ),
          ColoredBox(
            color:
                Theme.of(context).navigationBarTheme.backgroundColor ??
                Theme.of(context).colorScheme.surface,
            child: Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.paddingOf(context).bottom == 0 ? 14 : 0,
              ),
              child: NavigationBar(
                height: 68,
                selectedIndex: tab,
                onDestinationSelected: (i) => navigate(i),
                destinations: [
                  NavigationDestination(
                    icon: Icon(Icons.dashboard_outlined),
                    label: 'Tổng quan',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.schedule),
                    label: 'Lịch',
                  ),
                  NavigationDestination(
                    icon: Badge.count(
                      count: unread(events),
                      isLabelVisible: unread(events) > 0,
                      child: const Icon(Icons.history),
                    ),
                    label: 'Nhật ký',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.monitor_heart_outlined),
                    label: 'Sinh hiệu',
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<Dose>? activeDoses;
  Widget panel(Widget child) => Card(
    margin: const EdgeInsets.only(bottom: 8),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: child,
    ),
  );
  Widget heading(String title) => Padding(
    padding: const EdgeInsets.only(top: 18, bottom: 6),
    child: Text(
      title,
      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
    ),
  );
  Widget list(List<Widget> children) => ListView(
    padding: const EdgeInsets.fromLTRB(16, 10, 16, 20),
    children: [
      if (demo || isSimulation(widget.cabinetId))
        Row(
          children: [
            Icon(
              Icons.science_outlined,
              size: 18,
              color: bright(const Color(0xff1656ab)),
            ),
            SizedBox(width: 6),
            Text(
              'Dữ liệu mô phỏng',
              style: TextStyle(
                color: bright(const Color(0xff1656ab)),
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      if (demo || isSimulation(widget.cabinetId)) const SizedBox(height: 10),
      if (foregroundAlert != null)
        Card(
          child: ListTile(
            leading: const Icon(Icons.notifications_active),
            title: Text(foregroundAlert!),
            trailing: IconButton(
              icon: const Icon(Icons.close),
              onPressed: () => setState(() => foregroundAlert = null),
            ),
          ),
        ),
      if (pushStatus != null) Text(pushStatus!),
      ...children,
    ],
  );
  String stamp(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}  ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  String label(String t) =>
      const {
        'dispensed': 'Đã cấp thuốc',
        'online': 'Tủ kết nối',
        'offline': 'Mất kết nối',
        'error': 'Lỗi thiết bị',
        'missed': 'Bỏ lỡ',
        'auth_timeout': 'Hết thời gian xác thực',
        'button_override': 'Dùng nút dự phòng',
        'due': 'Đến giờ nhắc',
        'ok': 'Xác thực đạt',
        'fail': 'Xác thực không đạt',
        'auth_ok': 'Xác thực đạt',
        'auth_fail': 'Xác thực không đạt',
      }[t] ??
      t;
  Widget pages(CabinetData data) {
    activeDoses = data.doses;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 620),
        child: AnimatedSwitcher(
          duration: Duration(
            milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 260,
          ),
          transitionBuilder: (child, anim) => FadeTransition(
            opacity: anim,
            child: SlideTransition(
              position: Tween(
                begin: const Offset(.035, 0),
                end: Offset.zero,
              ).animate(anim),
              child: child,
            ),
          ),
          child: KeyedSubtree(
            key: ValueKey(tab),
            child: switch (tab) {
              0 => overview(data),
              1 => schedule(data.doses),
              2 => history(data.events),
              _ => vitalsView(data.vitals),
            },
          ),
        ),
      ),
    );
  }

  Widget doseCard(Dose dose, {String? state}) => panel(
    Row(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.primaryContainer,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                (int.tryParse(dose.time.split(':').first) ?? 0) < 18
                    ? Icons.wb_sunny_outlined
                    : Icons.nightlight_outlined,
                size: 16,
                color: Theme.of(context).colorScheme.onPrimaryContainer,
              ),
              Text(
                dose.time,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 17,
                  color: Theme.of(context).colorScheme.onPrimaryContainer,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                dose.display,
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 16,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                dose.enabled ? dose.description : "Đã tạm dừng",
                style: TextStyle(
                  fontSize: 14,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              if (state != null)
                Text(
                  state,
                  style: TextStyle(
                    color: stateColor(state),
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
            ],
          ),
        ),
      ],
    ),
  );
  Widget entry(Entry e, {bool compact = false}) {
    final (icon, tone) = eventStyle(e.type);
    return InkWell(
      onTap: () => detail(e),
      child: panel(
        Row(
          children: [
            CircleAvatar(
              radius: 19,
              backgroundColor: tone.withValues(alpha: 0.09),
              child: Icon(icon, color: bright(tone), size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label(e.type),
                    style: TextStyle(
                      color: bright(tone),
                      fontWeight: FontWeight.w700,
                      fontSize: 16,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    [
                      displayMed(e.med),
                      if (!compact) stamp(e.time),
                    ].where((s) => s.isNotEmpty).join(' · '),
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                      fontSize: 14,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget schedule(List<Dose> doses) => list([
    heading('Lịch uống thuốc'),
    GestureDetector(
      onHorizontalDragEnd: (d) {
        final speed = d.primaryVelocity ?? 0;
        if (speed.abs() > 80)
          choose(
            (picked ?? dateOnly(now)).add(Duration(days: speed < 0 ? 7 : -7)),
          );
      },
      child: calendar(doses),
    ),
    heading('Lịch lặp lại'),
    for (final d in doses)
      InkWell(
        onTap: demo || widget.canEdit
            ? () => editSchedule(doses, doses.indexOf(d))
            : null,
        child: doseCard(d),
      ),
    inventory(doses),
    const SizedBox(height: 12),
    if (!demo && kIsWeb)
      StreamBuilder(
        stream: requestStream,
        builder: (context, s) {
          final raw = s.data?.data();
          final state =
              raw?['state'] == 'published' &&
                  raw?['acknowledged'] == true &&
                  raw?['version'] == version
              ? 'applied'
              : raw?['state'];
          if (s.data?.metadata.hasPendingWrites == true)
            return const Text("Đang gửi lịch…");
          return Text(
            s.hasError
                ? 'Không đọc được trạng thái lịch.'
                : const {
                        'failed': 'ESP32 báo lỗi áp dụng lịch',
                        'applied': 'ESP32 đã xác nhận áp dụng lịch',
                        'simulated': 'Đã lưu lịch mô phỏng',
                        'pending': 'Đã lưu trên Firebase · Chờ laptop xử lý',
                        'published': 'MQTT đã nhận • Chưa có xác nhận từ tủ',
                        'rejected':
                            'Lịch bị từ chối. Kiểm tra ngăn, tên thuốc và giờ.',
                      }[state] ??
                      'Giờ Việt Nam • Tối đa 3 ngăn',
          );
        },
      ),
    const SizedBox(height: 14),
    const SizedBox(height: 12),
  ]);
  Future<void> editSchedule(List<Dose> doses, [int? index]) async {
    final base = version;
    final result = await showDialog<List<Dose>>(
      context: context,
      builder: (_) => ScheduleDialog(initial: doses, index: index),
    );
    if (result == null || !mounted) return;
    if (base != version) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Lịch vừa thay đổi. Hãy mở lại để chỉnh.'),
        ),
      );
      return;
    }
    if (!demo && !isSimulation(widget.cabinetId)) {
      final confirm = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text('Gửi lịch đến ' + widget.cabinetId! + '?'),
          content: SingleChildScrollView(
            child: Text(
              result
                  .map(
                    (x) =>
                        x.display +
                        ' · ' +
                        (x.enabled
                            ? x.time + ' · ' + x.description
                            : 'Tạm dừng'),
                  )
                  .join('\n'),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Hủy'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Gửi lịch'),
            ),
          ],
        ),
      );
      if (confirm != true || !mounted) return;
    }
    try {
      if (widget.cabinetId?.startsWith('sim_') == true) {
        await task(
          'simSave',
          device: widget.cabinetId!,
          base: base,
          items: result.map((d) => d.toMap()).toList(),
        );
      } else if (!demo && kIsWeb) {
        await doc.collection('requests').doc('schedule').set({
          'uid': FirebaseAuth.instance.currentUser!.uid,
          'sent': FieldValue.serverTimestamp(),
          'base': base,
          'items': result.map((d) => d.toMap()).toList(),
          'state': 'pending',
        });
      } else if (!demo) {
        await Backend().saveSchedule(widget.cabinetId!, result);
      }
      if (demo && mounted) setState(() => demoSchedule = result);
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              demo || widget.cabinetId?.startsWith('sim_') == true
                  ? 'Đã lưu lịch mô phỏng.'
                  : 'Đã gửi yêu cầu. Xem trạng thái trong Lịch.',
            ),
          ),
        );
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Lịch đang chờ hoặc đã thay đổi. Tải lại và kiểm tra quyền.',
            ),
          ),
        );
    }
  }
}

class ScheduleDialog extends StatefulWidget {
  final List<Dose> initial;
  final int? index;
  const ScheduleDialog({super.key, required this.initial, this.index});
  @override
  State<ScheduleDialog> createState() => _ScheduleDialogState();
}

class _ScheduleDialogState extends State<ScheduleDialog> {
  @override
  void initState() {
    super.initState();
    if (widget.index != null)
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) edit(widget.index!);
      });
  }

  String? issue;
  late final List<Dose> items = List.of(widget.initial);
  static const names = ['T2', 'T3', 'T4', 'T5', 'T6', 'T7', 'CN'];
  Future<void> edit(int i) async {
    final d = items[i];
    var med = d.med;
    var slot = d.slot;
    final parts = d.time.split(':').map((x) => int.tryParse(x) ?? 0).toList();
    var time = TimeOfDay(
      hour: (parts[0]).clamp(0, 23),
      minute: (parts.length > 1 ? parts[1] : 0).clamp(0, 59),
    );
    var days = d.days.split('').toSet();
    final result = await showDialog<Dose>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: const Text('Chỉnh ngăn'),
          content: SingleChildScrollView(
            child: Column(
              children: [
                TextFormField(
                  initialValue: slot,
                  onChanged: (v) => slot = v,
                  decoration: const InputDecoration(
                    labelText: 'Mã ngăn trên tủ',
                  ),
                ),
                TextFormField(
                  initialValue: med,
                  onChanged: (v) => med = v,
                  decoration: const InputDecoration(labelText: 'Tên thuốc'),
                ),
                ListTile(
                  title: Text(
                    '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}',
                  ),
                  trailing: const Icon(Icons.access_time),
                  onTap: () async {
                    final t = await showTimePicker(
                      context: ctx,
                      initialTime: time,
                    );
                    if (t != null) set(() => time = t);
                  },
                ),
                Wrap(
                  children: [
                    for (int n = 1; n <= 7; n++)
                      FilterChip(
                        label: Text(names[n - 1]),
                        selected: days.contains('$n'),
                        onSelected: (yes) => set(() {
                          yes ? days.add('$n') : days.remove('$n');
                        }),
                      ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Hủy'),
            ),
            FilledButton(
              onPressed: () {
                if (slot.trim().isEmpty || med.trim().isEmpty || days.isEmpty) {
                  showDialog<void>(
                    context: ctx,
                    builder: (x) => AlertDialog(
                      content: const Text(
                        'Nhập mã ngăn, tên thuốc và chọn ít nhất một ngày.',
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(x),
                          child: const Text('Đóng'),
                        ),
                      ],
                    ),
                  );
                  return;
                }
                final sorted = days.toList()..sort();
                Navigator.pop(
                  ctx,
                  Dose(
                    slot.trim(),
                    med.trim(),
                    '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}',
                    sorted.join(),
                    d.enabled,
                  ),
                );
              },
              child: const Text('Xong'),
            ),
          ],
        ),
      ),
    );

    if (result != null && mounted) setState(() => items[i] = result);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 24),
    contentPadding: const EdgeInsets.all(8),
    title: const Text('Chỉnh lịch'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (int i = 0; i < items.length; i++)
            ListTile(
              contentPadding: EdgeInsets.zero,
              onTap: () => edit(i),
              leading: Switch(
                value: items[i].enabled,
                onChanged: (on) {
                  final d = items[i];
                  setState(
                    () => items[i] = Dose(d.slot, d.med, d.time, d.days, on),
                  );
                },
              ),
              title: Text(items[i].display),
              subtitle: Text(items[i].time + ' · ' + items[i].description),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: 'Xóa khỏi bản lịch',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () async {
                      final sure = await showDialog<bool>(
                        context: context,
                        builder: (c) => AlertDialog(
                          title: Text(
                            'Xóa ' + items[i].display + ' khỏi lịch?',
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(c, false),
                              child: const Text('Hủy'),
                            ),
                            FilledButton(
                              onPressed: () => Navigator.pop(c, true),
                              child: const Text('Xóa'),
                            ),
                          ],
                        ),
                      );
                      if (sure == true && mounted)
                        setState(() => items.removeAt(i));
                    },
                  ),
                ],
              ),
            ),
          if (issue != null)
            Text(issue!, style: const TextStyle(color: Colors.red)),
          const Text(
            'Chạm vào tên để chỉnh. Nhập tên có dấu. LCD dùng bản không dấu. Giữ ít nhất một ngăn bật.',
          ),
          if (items.length < 3)
            TextButton(
              onPressed: () {
                setState(
                  () => items.add(
                    Dose(
                      'ngan${items.length + 1}',
                      'Thuoc moi',
                      '08:00',
                      '1234567',
                    ),
                  ),
                );
              },
              child: const Text('Thêm ngăn'),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Hủy'),
      ),
      FilledButton(
        onPressed: () {
          final used = <String>{};
          if (!items.any((d) => d.enabled) ||
              items.map((d) => d.slot).toSet().length != items.length ||
              items.any(
                (d) =>
                    !RegExp(r'^[a-zA-Z0-9_]{1,20}$').hasMatch(d.slot) ||
                    d.med.length > 40 ||
                    d.med.trim().isEmpty ||
                    (d.enabled &&
                        d.days.split('').any((day) => !used.add(day + d.time))),
              )) {
            setState(
              () => issue = 'Bật ít nhất một ngăn. Kiểm tra mã ngăn, tên thuốc (tối đa 40 ký tự) và giờ trùng.',
            );
            return;
          }
          Navigator.pop(context, items);
        },
        child: const Text('Lưu'),
      ),
    ],
  );
}
