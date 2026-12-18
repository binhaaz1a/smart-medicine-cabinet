part of 'main.dart';

class MemberPage extends StatefulWidget {
  final String device;
  const MemberPage({super.key, required this.device});
  @override
  State<MemberPage> createState() => _MemberPageState();
}

class _MemberPageState extends State<MemberPage> {
  final email = TextEditingController();
  bool busy = false;
  String role = 'view', msg = '';
  late final db = FirebaseFirestore.instance;
  late final profile = db
      .doc('users/' + FirebaseAuth.instance.currentUser!.uid)
      .snapshots();
  late final roster = db.doc('familyRoster/' + widget.device).snapshots();
  @override
  void dispose() {
    email.dispose();
    super.dispose();
  }

  Future<void> perform(String op, {Map? row, String? newRole}) async {
    final target = row == null
        ? email.text.trim().toLowerCase()
        : ['role', 'remove', 'transfer'].contains(op)
        ? row['uid']
        : row['email'];
    final chosen = newRole ?? row?['role'] ?? role;
    if (op == 'invite' &&
        !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(target)) {
      setState(() => msg = 'Nhập email người nhận.');
      return;
    }
    final verb = {
      'invite': 'Tạo mã mời',
      'cancel': 'Hủy lời mời',
      'approve': 'Phê duyệt',
      'deny': 'Từ chối',
      'role': 'Đổi quyền',
      'remove': 'Thu hồi quyền',
      'transfer': 'Chuyển quyền sở hữu',
    }[op]!;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(verb),
        content: Text(
          cabinetLabel(widget.device) +
              '\n\n' +
              (row?['email'] ?? target).toString() +
              '\n' +
              (op == 'transfer'
                  ? 'Người nhận sẽ quản lý toàn bộ tủ và thành viên. Bạn chỉ còn quyền xem.'
                  : op == 'remove'
                  ? 'Thành viên sẽ mất quyền xem và chỉnh lịch tủ này.'
                  : roleName(chosen)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Quay lại'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(verb),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() {
      busy = true;
      msg = '';
    });
    try {
      final res = await task(
        op,
        device: widget.device,
        target: target,
        role: chosen,
        ticket: row?['ticket'] ?? '',
      );
      if (!mounted) return;
      if (op == 'invite') {
        email.clear();
        final until = (res['until'] as Timestamp).toDate();

        final code = res['code'] as String;
        var matrix = List<String>.from(res['qr']);
        if (kIsWeb) {
          try {
            matrix = makeInviteMatrix(code);
          } catch (_) {}
        }
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Mã mời gia đình'),
            scrollable: true,
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(target),
                Text(cabinetLabel(widget.device)),
                Text(roleName(chosen)),
                gap,
                SizedBox.square(
                  dimension: 294,
                  child: CustomPaint(painter: InvitePainter(matrix)),
                ),
                gap,
                SelectableText(
                  code,
                  style: const TextStyle(
                    fontSize: 30,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 4,
                  ),
                ),
                Text(
                  'Hết hạn lúc ' +
                      two(until.hour) +
                      ':' +
                      two(until.minute) +
                      ':' +
                      two(until.second),
                ),
                const Text(
                  'Dùng Camera iPhone hoặc chọn Quét mã QR trong ứng dụng. Chủ tủ cần duyệt sau khi liên kết.',
                  textAlign: TextAlign.center,
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: code));
                  if (ctx.mounted) Navigator.pop(ctx);
                },
                child: const Text('Sao chép mã'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Đóng'),
              ),
            ],
          ),
        );
      }
      msg = op == 'invite'
          ? 'Đã tạo lời mời. Nếu mất mã, tạo lại để thay mã cũ.'
          : 'Đã cập nhật thành viên.';
    } catch (e) {
      msg = e.toString();
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Quản lý thành viên')),
    body: SafeArea(
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: StreamBuilder(
            stream: profile,
            builder: (context, p) {
              if (p.hasError)
                return const Center(
                  child: Text('Không đọc được quyền tài khoản.'),
                );
              if (!p.hasData)
                return const Center(child: CircularProgressIndicator());
              final u = p.data?.data() ?? {};
              final owner = (u['ownedCabinetIds'] ?? []).contains(
                widget.device,
              );
              final editor = (u['editableCabinetIds'] ?? []).contains(
                widget.device,
              );
              return ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 36),
                children: [
                  Text(
                    cabinetLabel(widget.device),
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const CircleAvatar(
                      child: Icon(Icons.person_outline),
                    ),
                    title: Text(FirebaseAuth.instance.currentUser?.email ?? ''),
                    subtitle: Text(
                      owner
                          ? 'Chủ tủ'
                          : editor
                          ? 'Xem và chỉnh lịch'
                          : 'Chỉ xem',
                    ),
                  ),
                  if (!owner)
                    const Text(
                      'Chỉ chủ tủ được mời, duyệt và thay đổi quyền thành viên.',
                    )
                  else ...[
                    Card(
                      margin: EdgeInsets.zero,
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              'Mời người thân',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            gap,
                            TextField(
                              controller: email,
                              keyboardType: TextInputType.emailAddress,
                              autocorrect: false,
                              decoration: const InputDecoration(
                                labelText: 'Email người nhận',
                                prefixIcon: Icon(Icons.mail_outline),
                              ),
                            ),
                            gap,
                            SegmentedButton<String>(
                              showSelectedIcon: false,
                              segments: const [
                                ButtonSegment(
                                  value: 'view',
                                  label: Text('Chỉ xem'),
                                ),
                                ButtonSegment(
                                  value: 'edit',
                                  label: Text('Xem và chỉnh lịch'),
                                ),
                              ],
                              selected: {role},
                              onSelectionChanged: (v) =>
                                  setState(() => role = v.first),
                            ),
                            gap,
                            Text(
                              role == 'view'
                                  ? 'Xem lịch, nhật ký và sinh hiệu.'
                                  : 'Cho phép thay đổi lịch của tủ này. Chỉ cấp cho người bạn tin cậy.',
                            ),
                            gap,
                            primary(
                              'Tạo mã mời và QR',
                              busy ? null : () => perform('invite'),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (busy) const LinearProgressIndicator(),
                    if (msg.isNotEmpty) notice(msg),
                    StreamBuilder(
                      stream: roster,
                      builder: (context, s) {
                        if (s.hasError)
                          return const Text(
                            'Không đọc được danh sách. Hãy mở lại ứng dụng.',
                          );
                        if (!s.hasData) return const LinearProgressIndicator();
                        final data = s.data?.data() ?? {};
                        final invites = (data['invites'] as List? ?? [])
                            .where(
                              (x) => (x['until'] as Timestamp).toDate().isAfter(
                                DateTime.now(),
                              ),
                            )
                            .toList();
                        final people = (data['members'] as List? ?? [])
                            .where((x) => x['role'] != 'owner')
                            .toList();
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            gap,
                            Text(
                              'Lời mời và yêu cầu',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            gap,
                            if (invites.isEmpty)
                              const Text('Chưa có lời mời đang hoạt động.'),
                            for (final i in invites)
                              Card(
                                child: Padding(
                                  padding: const EdgeInsets.all(14),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        i['email'],
                                        style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                      Text(
                                        roleName(i['role']) +
                                            (i['state'] == 'waiting'
                                                ? ' · Chờ duyệt'
                                                : ' · Đã tạo mã'),
                                      ),
                                      if (i['state'] == 'waiting')
                                        Wrap(
                                          spacing: 10,
                                          children: [
                                            FilledButton(
                                              onPressed: busy
                                                  ? null
                                                  : () => perform(
                                                      'approve',
                                                      row: i,
                                                    ),
                                              child: const Text('Duyệt'),
                                            ),
                                            TextButton(
                                              onPressed: busy
                                                  ? null
                                                  : () =>
                                                        perform('deny', row: i),
                                              child: const Text('Từ chối'),
                                            ),
                                          ],
                                        )
                                      else
                                        TextButton(
                                          onPressed: busy
                                              ? null
                                              : () => perform('cancel', row: i),
                                          child: const Text('Hủy lời mời'),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            gap,
                            Text(
                              'Người thân đã liên kết',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            gap,
                            if (people.isEmpty)
                              const Text('Chưa có thành viên khác.'),
                            for (final m in people)
                              Card(
                                child: ListTile(
                                  title: Text(m['email']),
                                  subtitle: Text(roleName(m['role'])),
                                  trailing: PopupMenuButton<String>(
                                    enabled: !busy,
                                    onSelected: (v) => perform(
                                      v == 'transfer'
                                          ? 'transfer'
                                          : v == 'remove'
                                          ? 'remove'
                                          : 'role',
                                      row: m,
                                      newRole: v == 'remove' || v == 'transfer'
                                          ? 'view'
                                          : v,
                                    ),
                                    itemBuilder: (_) => [
                                      if (m['role'] != 'view')
                                        const PopupMenuItem(
                                          value: 'view',
                                          child: Text('Chỉ xem'),
                                        ),
                                      if (m['role'] != 'edit')
                                        const PopupMenuItem(
                                          value: 'edit',
                                          child: Text('Xem và chỉnh lịch'),
                                        ),
                                      const PopupMenuItem(
                                        value: 'transfer',
                                        child: Text('Chuyển quyền sở hữu'),
                                      ),
                                      const PopupMenuItem(
                                        value: 'remove',
                                        child: Text('Thu hồi quyền'),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                  ],
                ],
              );
            },
          ),
        ),
      ),
    ),
  );
}

class InvitePainter extends CustomPainter {
  final List<String> matrix;
  InvitePainter(this.matrix);
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..isAntiAlias = false
      ..color = Colors.white;
    canvas.drawRect(Offset.zero & size, p);
    p.color = Colors.black;
    final step = size.shortestSide / matrix.length;
    for (int y = 0; y < matrix.length; y++) {
      for (int x = 0; x < matrix.length; x++) {
        if (matrix[y][x] == '1')
          canvas.drawRect(
            Rect.fromLTRB(
              (x * step).roundToDouble(),
              (y * step).roundToDouble(),
              ((x + 1) * step).roundToDouble(),
              ((y + 1) * step).roundToDouble(),
            ),
            p,
          );
      }
    }
  }

  @override
  bool shouldRepaint(InvitePainter old) => old.matrix != matrix;
}
