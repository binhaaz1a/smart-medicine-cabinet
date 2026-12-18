part of 'main.dart';

const gap = SizedBox(height: 16);
String roleName(String role) => role == 'owner'
    ? 'Chủ tủ'
    : role == 'edit'
    ? 'Xem và chỉnh lịch'
    : 'Chỉ xem';
String cabinetLabel(String id) =>
    isSimulation(id) ? 'Mô phỏng · ' + id : 'Tủ thuốc · ' + id;
String authError(Object e) =>
    switch (e is FirebaseAuthException ? e.code : '') {
      'email-already-in-use' =>
        'Email đã đăng ký. Hãy đăng nhập hoặc đặt lại mật khẩu.',
      'invalid-email' => 'Địa chỉ email chưa đúng.',
      'weak-password' => 'Hãy chọn mật khẩu mạnh hơn.',
      'too-many-requests' => 'Bạn đã thử nhiều lần. Hãy đợi rồi thử lại.',
      'invalid-credential' ||
      'wrong-password' ||
      'user-not-found' => 'Email hoặc mật khẩu chưa đúng.',
      'network-request-failed' => 'Kiểm tra kết nối Internet.',
      _ => 'Chưa thực hiện được. Vui lòng thử lại sau.',
    };
Widget authPanel(
  BuildContext context,
  IconData icon,
  String title,
  String sub,
  List<Widget> content, {
  bool back = false,
}) => Scaffold(
  appBar: back ? AppBar() : null,
  body: SafeArea(
    child: Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(18),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 430),
          child: Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: CircleAvatar(
                      radius: 28,
                      backgroundColor: Theme.of(context)
                          .colorScheme
                          .primaryContainer,
                      child: Icon(icon, size: 29),
                    ),
                  ),
                  gap,
                  Text(
                    title,
                    style: Theme.of(context).textTheme.headlineSmall
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    sub,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(height: 24),
                  ...content,
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  ),
);
Widget primary(String label, VoidCallback? tap) => FilledButton(
  style: FilledButton.styleFrom(minimumSize: const Size(0, 50)),
  onPressed: tap,
  child: Text(label),
);
Widget leave() => TextButton.icon(
  onPressed: () => FirebaseAuth.instance.signOut(),
  icon: const Icon(Icons.logout),
  label: const Text('Đăng xuất'),
);
Widget notice(String msg) => Semantics(
  liveRegion: true,
  child: Padding(
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: Text(msg, style: const TextStyle(fontWeight: FontWeight.w600)),
  ),
);

class Login extends StatefulWidget {
  const Login({super.key});
  @override
  State<Login> createState() => _LoginState();
}

class _LoginState extends State<Login> {
  final email = TextEditingController(),
      pass = TextEditingController(),
      repeat = TextEditingController();
  bool register = false, busy = false, shown = false;
  String msg = '';
  @override
  void dispose() {
    for (final x in [email, pass, repeat]) {
      x.dispose();
    }
    super.dispose();
  }

  Future<void> submit([bool reset = false]) async {
    if (busy) return;
    final address = email.text.trim();
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(address)) {
      setState(() => msg = 'Nhập địa chỉ email hợp lệ.');
      return;
    }
    if (!reset && (pass.text.isEmpty || register && pass.text.length < 8)) {
      setState(
        () => msg = register
            ? 'Mật khẩu cần ít nhất 8 ký tự.'
            : 'Hãy nhập mật khẩu.',
      );
      return;
    }
    if (register && pass.text != repeat.text) {
      setState(() => msg = 'Hai mật khẩu chưa khớp.');
      return;
    }
    setState(() {
      busy = true;
      msg = '';
    });
    try {
      final auth = FirebaseAuth.instance;
      if (reset) {
        await auth.sendPasswordResetEmail(email: address);
        msg = 'Nếu có tài khoản, bạn sẽ nhận được thư đặt lại mật khẩu.';
      } else if (register) {
        await auth.createUserWithEmailAndPassword(
          email: address,
          password: pass.text,
        );
      } else {
        await auth.signInWithEmailAndPassword(
          email: address,
          password: pass.text,
        );
      }
    } catch (e) {
      msg = authError(e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => authPanel(
    context,
    Icons.medical_services_outlined,
    register ? 'Tạo tài khoản' : 'Tủ thuốc gia đình',
    register
        ? 'Dùng email của bạn để nhận thư xác minh và lời mời từ chủ tủ.'
        : 'Đăng nhập để theo dõi lịch và thông báo của gia đình.',
    [
      TextField(
        controller: email,
        keyboardType: TextInputType.emailAddress,
        autocorrect: false,
        textInputAction: TextInputAction.next,
        decoration: const InputDecoration(
          labelText: 'Email',
          prefixIcon: Icon(Icons.mail_outline),
        ),
      ),
      gap,
      TextField(
        controller: pass,
        obscureText: !shown,
        autocorrect: false,
        enableSuggestions: false,
        onSubmitted: register ? null : (_) => submit(),
        decoration: InputDecoration(
          labelText: 'Mật khẩu',
          helperText: register ? 'Ít nhất 8 ký tự' : null,
          prefixIcon: const Icon(Icons.lock_outline),
          suffixIcon: IconButton(
            tooltip: shown ? 'Ẩn mật khẩu' : 'Hiện mật khẩu',
            icon: Icon(
              shown ? Icons.visibility_off_outlined : Icons.visibility_outlined,
            ),
            onPressed: () => setState(() => shown = !shown),
          ),
        ),
      ),
      if (register) ...[
        gap,
        TextField(
          controller: repeat,
          obscureText: !shown,
          autocorrect: false,
          enableSuggestions: false,
          onSubmitted: (_) => submit(),
          decoration: const InputDecoration(
            labelText: 'Nhập lại mật khẩu',
            prefixIcon: Icon(Icons.lock_reset),
          ),
        ),
      ],
      if (!register)
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(
            onPressed: busy ? null : () => submit(true),
            child: const Text('Quên mật khẩu?'),
          ),
        ),
      if (msg.isNotEmpty) notice(msg),
      gap,
      primary(
        busy
            ? 'Đang xử lý…'
            : register
            ? 'Đăng ký'
            : 'Đăng nhập',
        busy ? null : () => submit(),
      ),
      TextButton(
        onPressed: busy
            ? null
            : () => setState(() {
                register = !register;
                shown = false;
                msg = '';
                pass.clear();
                repeat.clear();
              }),
        child: Text(
          register ? 'Đã có tài khoản · Đăng nhập' : 'Tạo tài khoản mới',
        ),
      ),
    ],
  );
}

class VerifyEmail extends StatefulWidget {
  final User user;
  final VoidCallback onVerified;
  const VerifyEmail({super.key, required this.user, required this.onVerified});
  @override
  State<VerifyEmail> createState() => _VerifyEmailState();
}

class _VerifyEmailState extends State<VerifyEmail> {
  String msg = '';
  bool busy = false;
  int remaining = 0;
  Timer? timer;
  @override
  void initState() {
    super.initState();
    send();
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  Future<void> send() async {
    busy = true;
    try {
      await widget.user.sendEmailVerification().timeout(
        const Duration(seconds: 15),
      );
      msg = 'Đã gửi thư. Nếu chưa thấy, hãy kiểm tra thư rác.';
      remaining = 60;
      if (mounted)
        timer = Timer.periodic(const Duration(seconds: 1), (t) {
          if (!mounted || remaining <= 1) t.cancel();
          if (mounted) setState(() => remaining--);
        });
    } catch (e) {
      msg = authError(e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> check() async {
    setState(() => busy = true);
    try {
      await widget.user.reload().timeout(const Duration(seconds: 12));
      final user = FirebaseAuth.instance.currentUser;
      if (user?.emailVerified == true) {
        if (mounted) widget.onVerified();
      } else {
        msg = 'Chưa xác minh. Hãy mở liên kết trong email và thử lại.';
      }
    } catch (e) {
      msg = authError(e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => authPanel(
    context,
    Icons.mark_email_unread_outlined,
    'Xác minh email',
    'Mở thư gửi đến ' +
        (widget.user.email ?? '') +
        ', nhấn liên kết rồi quay lại đây.',
    [
      notice(msg),
      primary('Tôi đã xác minh', busy ? null : check),
      TextButton(
        onPressed: busy || remaining > 0
            ? null
            : () {
                setState(() {});
                send();
              },
        child: Text(
          remaining > 0 ? 'Gửi lại sau $remaining giây' : 'Gửi lại thư',
        ),
      ),
      leave(),
    ],
  );
}

DateTime? lastTask;
Future<Map<String, dynamic>> task(
  String action, {
  String target = '',
  String role = 'view',
  String device = '',
  String ticket = '',
  String code = '',
  List? items,
  int? base,
}) async {
  final u = FirebaseAuth.instance.currentUser!;
  final previous = lastTask;
  lastTask = DateTime.now();
  if (previous != null && lastTask!.difference(previous).inMilliseconds < 1400)
    await Future<void>.delayed(const Duration(milliseconds: 1400));
  final ref = FirebaseFirestore.instance.doc('familyTasks/' + u.uid);
  final nonce =
      DateTime.now().microsecondsSinceEpoch.toString() +
      '-' +
      math.Random.secure().nextInt(1 << 30).toString();
  try {
    await ref
        .set({
          'state': 'pending',
          'at': FieldValue.serverTimestamp(),
          'email': u.email,
          'nonce': nonce,
          'action': action,
          'target': target,
          'device': device,
          'role': role,
          'ticket': ticket,
          'code': code,
          if (items != null) ...{'items': items, 'base': base},
        })
        .timeout(const Duration(seconds: 10));
    final res =
        (await ref
                .snapshots()
                .firstWhere(
                  (s) =>
                      s.data()?['nonce'] == nonce &&
                      s.data()?['state'] != 'pending',
                )
                .timeout(const Duration(seconds: 22)))
            .data()!;
    lastTask = DateTime.now();
    if (res['state'] == 'error') throw res['message'].toString();
    return res;
  } on TimeoutException {
    throw 'Chưa có phản hồi. Kiểm tra Internet và dịch vụ thành viên trên laptop. Yêu cầu có thể vẫn đang xử lý.';
  } on FirebaseException {
    throw 'Yêu cầu trước đang xử lý hoặc bạn chưa có quyền. Hãy đợi rồi thử lại.';
  }
}

class JoinPage extends StatefulWidget {
  final Map? waiting;
  final bool extra;
  final String initial;
  const JoinPage({
    super.key,
    this.waiting,
    this.extra = false,
    this.initial = '',
  });
  @override
  State<JoinPage> createState() => _JoinPageState();
}

class _JoinPageState extends State<JoinPage> {
  late final code = TextEditingController(text: widget.initial);
  String msg = '';
  bool busy = false;
  Map? preview;
  @override
  void dispose() {
    code.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (code.text.length != 6) {
      setState(() => msg = 'Mã mời gồm đúng 6 chữ số.');
      return;
    }
    setState(() {
      busy = true;
      msg = '';
    });
    try {
      if (preview == null) {
        preview = await task('check', code: code.text);
      } else {
        await task('join', code: code.text, ticket: preview!['ticket']);
        if (!mounted) return;
        if (widget.extra) {
          Navigator.pop(context);
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Đã gửi yêu cầu đến chủ tủ.')),
          );
        }
        preview = null;
        msg = '';
        code.clear();
      }
    } catch (e) {
      msg = e.toString();
      preview = null;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final wait = widget.waiting;
    final waiting =
        wait != null &&
        (wait['until'] as Timestamp).toDate().isAfter(DateTime.now());
    return authPanel(
      context,
      Icons.qr_code_scanner,
      waiting ? 'Đang chờ chủ tủ duyệt' : 'Liên kết tủ thuốc',
      waiting
          ? 'Yêu cầu cho ' +
                wait['device'] +
                ' đã gửi. Màn hình sẽ tự cập nhật khi được duyệt.'
          : 'Tài khoản ' +
                (FirebaseAuth.instance.currentUser?.email ?? '') +
                '. Chọn cách kết nối hoặc nhập mã mời có hiệu lực 10 phút.',
      [
        if (!waiting && preview == null && widget.initial.isEmpty) ...[
          primary(
            'Thêm tủ của tôi',
            busy ? null : () => openSetup(context, false),
          ),
          gap,
          OutlinedButton.icon(
            onPressed: busy ? null : () => openSetup(context, true),
            icon: const Icon(Icons.science_outlined),
            label: const Text('Tạo tủ mô phỏng riêng'),
          ),
          gap,
          const Divider(),
          notice('Tôi là người thân · Dùng lời mời'),
        ],
        if (preview == null) ...[
          if (widget.initial.isNotEmpty && code.text == widget.initial)
            const Text('Đã nhận mã QR. Nhấn Kiểm tra mã để xem thông tin tủ.'),
          TextField(
            controller: code,
            enabled: !busy,
            keyboardType: TextInputType.number,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 25,
              letterSpacing: 6,
              fontWeight: FontWeight.bold,
            ),
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(6),
            ],
            decoration: const InputDecoration(
              labelText: 'Mã mời',
              hintText: '000000',
            ),
          ),
          if (kIsWeb)
            TextButton.icon(
              icon: const Icon(Icons.qr_code_scanner),
              label: const Text('Quét mã QR'),
              onPressed: busy
                  ? null
                  : () async {
                      FocusScope.of(context).unfocus();
                      String s;
                      try {
                        s = await scanInvite();
                      } catch (_) {
                        s = 'invalid';
                      }
                      if (!mounted || s.isEmpty) return;
                      if (s == 'invalid') {
                        setState(
                          () => msg = 'Không đọc được mã. Chụp rõ toàn bộ QR hoặc nhập 6 số.',
                        );
                        return;
                      }
                      code.text = s;
                      await submit();
                    },
            ),
        ] else ...[
          Text(
            cabinetLabel(preview!['device']),
            style: Theme.of(context).textTheme.titleLarge,
          ),
          notice(roleName(preview!['role'])),
          TextButton(
            onPressed: busy ? null : () => setState(() => preview = null),
            child: const Text('Dùng mã khác'),
          ),
        ],
        if (msg.isNotEmpty) notice(msg),
        gap,
        primary(
          busy
              ? 'Đang xử lý…'
              : preview == null
              ? 'Kiểm tra mã'
              : 'Xác nhận liên kết',
          busy ? null : submit,
        ),
        if (!widget.extra) leave(),
      ],
      back: widget.extra,
    );
  }
}
