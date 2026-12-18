part of 'main.dart';

bool isSimulation(String? id) =>
    id == 'demo02' || (id?.startsWith('sim_') ?? false);
Future<void> openSetup(BuildContext context, bool simulation) async {
  await Navigator.of(context)
      .push(MaterialPageRoute(builder: (_) => SetupPage(simulation)));
}

class SetupPage extends StatefulWidget {
  final bool simulation;
  const SetupPage(this.simulation, {super.key});
  @override
  State<SetupPage> createState() => _SetupState();
}

class _SetupState extends State<SetupPage> {
  final device = TextEditingController(), code = TextEditingController();
  bool busy = false, ready = false, show = false;
  String msg = '';
  @override
  void dispose() {
    device.dispose();
    code.dispose();
    super.dispose();
  }

  Future<void> run() async {
    if (busy) return;
    final id = device.text.trim(),
        pin = code.text.replaceAll(RegExp(r'[\s-]'), '').toUpperCase();
    if ((!widget.simulation || ready) &&
        (!RegExp(r'^[a-zA-Z0-9_-]{1,64}$').hasMatch(id) ||
            !RegExp(r'^[A-F0-9]{16}$').hasMatch(pin))) {
      setState(
        () => msg = 'Kiểm tra ID và mã kích hoạt 16 ký tự trên phiếu thiết bị.',
      );
      return;
    }
    setState(() {
      busy = true;
      msg = '';
    });
    try {
      if (widget.simulation && !ready) {
        final r = await task('prepare');
        if (!mounted) return;
        device.text = r['device'];
        code.text = r['activation'];
        ready = true;
        show = true;
      } else {
        await task('claim', device: id, code: pin);
        if (!mounted) return;
        Navigator.of(context).popUntil((r) => r.isFirst);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Bạn đã là chủ tủ $id. Chạm tên người thân để chọn tủ.',
            ),
          ),
        );
      }
    } catch (e) {
      msg = e.toString();
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => authPanel(
    context,
    widget.simulation ? Icons.science_outlined : Icons.devices_other,
    widget.simulation ? 'Tủ mô phỏng riêng' : 'Kích hoạt tủ mới',
    widget.simulation
        ? 'Tạo thiết bị thử có lịch mẫu riêng. Bạn có thể mời người thân và thử phân quyền. Không điều khiển phần cứng.'
        : 'Quét tem QR hoặc nhập ID trên vỏ tủ. Sau đó nhập mã dùng một lần đi kèm thiết bị. Không dùng mã mời 6 số.',
    [
      if (!widget.simulation && kIsWeb) ...[
        OutlinedButton.icon(
          onPressed: busy
              ? null
              : () async {
                  try {
                    final id = await scanDevice();
                    if (!mounted || id.isEmpty) return;
                    if (id == 'invalid') throw 'invalid';
                    setState(() {
                      device.text = id;
                      msg = '';
                    });
                  } catch (_) {
                    if (mounted)
                      setState(
                        () => msg = 'Không đọc được tem. Hãy nhập ID thiết bị.',
                      );
                  }
                },
          icon: const Icon(Icons.qr_code_scanner),
          label: const Text('Quét QR thiết bị'),
        ),
        gap,
      ],
      if (ready || !widget.simulation) ...[
        TextField(
          controller: device,
          readOnly: ready,
          enabled: !busy,
          autocorrect: false,
          decoration: const InputDecoration(
            labelText: 'ID thiết bị',
            hintText: 'cabinet02',
          ),
        ),
        gap,
        TextField(
          controller: code,
          readOnly: ready,
          enabled: !busy,
          obscureText: !show,
          autocorrect: false,
          enableSuggestions: false,
          decoration: InputDecoration(
            labelText: 'Mã kích hoạt',
            suffixIcon: IconButton(
              onPressed: () => setState(() => show = !show),
              icon: Icon(show ? Icons.visibility_off : Icons.visibility),
            ),
          ),
        ),
        if (ready)
          notice(
            'Đã điền mã thử có hiệu lực 10 phút. Nhấn kích hoạt để trở thành chủ tủ.',
          ),
        gap,
      ],
      if (msg.isNotEmpty) notice(msg),
      primary(
        busy
            ? 'Đang xử lý…'
            : widget.simulation && !ready
            ? 'Tạo thiết bị thử'
            : 'Kích hoạt và làm chủ tủ',
        busy ? null : run,
      ),
      if (ready)
        TextButton(
          onPressed: busy
              ? null
              : () {
                  setState(() => ready = false);
                  run();
                },
          child: const Text('Tạo lại nếu mã đã hết hạn'),
        ),
    ],
    back: true,
  );
}

class DevicePage extends StatefulWidget {
  final String id;
  const DevicePage(this.id, {super.key});
  @override
  State<DevicePage> createState() => _DeviceState();
}

class _DeviceState extends State<DevicePage> {
  late final uid = FirebaseAuth.instance.currentUser!.uid;
  late final profile = FirebaseFirestore.instance
      .doc('users/' + uid)
      .snapshots();
  late final cabinet = FirebaseFirestore.instance
      .doc('cabinets/' + widget.id)
      .snapshots();
  bool busy = false;
  String msg = '';
  Future<void> manage(bool reset, bool owner) async {
    final id = widget.id;
    final title = reset ? 'Khôi phục cài đặt' : 'Hủy liên kết';
    final reason = reset
        ? 'Đặt lại hồ sơ và ảnh lưu trên máy này. ' +
              (id.startsWith('sim_')
                  ? 'Lịch mô phỏng sẽ trở về hai lịch mẫu.'
                  : 'Giữ nguyên lịch, nhật ký, quyền và cấu hình phần cứng.')
        : owner
        ? 'Tủ sẽ được lưu trữ, mã cũ không thể kích hoạt lại. Muốn giữ tủ hoạt động, hãy chuyển quyền cho thành viên trước. Thao tác này không dừng lịch trên ESP32.'
        : 'Bạn sẽ mất quyền truy cập. Muốn tham gia lại, cần có lời mời mới.';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text('$id\n\n$reason'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Quay lại'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(title),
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
      await task(reset ? 'reset' : 'unlink', device: id);
      if (kIsWeb) {
        for (final suffix in ['', '-name', '-relation', '-age', '-device']) {
          save('$uid-$id$suffix', '');
        }
      }
      if (!mounted) return;
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(reset ? 'Đã khôi phục cài đặt.' : 'Đã hủy liên kết.'),
        ),
      );
    } catch (e) {
      msg = e.toString();
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Thiết bị của tôi')),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 540),
          child: StreamBuilder(
            stream: profile,
            builder: (context, p) {
              final u = p.data?.data() ?? {};
              final owner = (u['ownedCabinetIds'] ?? []).contains(widget.id);
              return ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Text(
                    cabinetLabel(widget.id),
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  gap,
                  StreamBuilder(
                    stream: cabinet,
                    builder: (context, s) {
                      final d = s.data?.data() ?? {};
                      final time = (d['statusTime'] as Timestamp?)
                          ?.toDate()
                          .toLocal();
                      final sim = isSimulation(widget.id);
                      return Card(
                        child: Column(
                          children: [
                            ListTile(
                              leading: const Icon(Icons.memory),
                              title: Text(
                                d['model'] ?? (sim ? 'Mô phỏng' : 'ESP32-S3'),
                              ),
                              subtitle: Text(
                                owner
                                    ? 'Chủ tủ'
                                    : (u['editableCabinetIds'] ?? []).contains(
                                        widget.id,
                                      )
                                    ? 'Xem và chỉnh lịch'
                                    : 'Chỉ xem',
                              ),
                            ),
                            ListTile(
                              leading: const Icon(Icons.wifi),
                              title: Text(
                                sim
                                    ? 'Thiết bị mô phỏng'
                                    : time == null
                                    ? 'Chưa nhận trạng thái'
                                    : d['online'] != true
                                    ? 'Ngoại tuyến'
                                    : DateTime.now()
                                              .difference(time)
                                              .inMinutes >=
                                          5
                                    ? 'Cần cập nhật'
                                    : 'Trực tuyến',
                              ),
                              subtitle: Text(
                                sim
                                    ? 'Không gửi lệnh MQTT'
                                    : time == null
                                    ? 'Kiểm tra gateway và Wi-Fi'
                                    : 'Cập nhật gần nhất · ' +
                                          time.toString().substring(0, 16),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                  ListTile(
                    leading: const Icon(Icons.group_outlined),
                    title: const Text('Quản lý thành viên'),
                    subtitle: owner
                        ? const Text('Mời, phân quyền hoặc chuyển quyền sở hữu')
                        : null,
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => MemberPage(device: widget.id),
                      ),
                    ),
                  ),
                  if (owner)
                    ListTile(
                      leading: const Icon(Icons.restore),
                      title: const Text('Khôi phục cài đặt'),
                      onTap: busy ? null : () => manage(true, true),
                    ),
                  ListTile(
                    leading: const Icon(Icons.link_off),
                    title: const Text('Hủy liên kết'),
                    onTap: busy ? null : () => manage(false, owner),
                  ),
                  if (busy) const LinearProgressIndicator(),
                  if (msg.isNotEmpty) notice(msg),
                  gap,
                  primary('Thêm tủ thật', () => openSetup(context, false)),
                  gap,
                  OutlinedButton(
                    onPressed: () => openSetup(context, true),
                    child: const Text('Tạo tủ mô phỏng riêng'),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    ),
  );
}
