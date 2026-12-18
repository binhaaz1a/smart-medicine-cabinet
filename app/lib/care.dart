part of 'main.dart';

(IconData, Color) eventStyle(String type) => switch (type) {
  'missed' ||
  'error' ||
  'offline' => (Icons.warning_amber_rounded, const Color(0xffb42330)),
  'dispensed' ||
  'online' => (Icons.check_circle_rounded, const Color(0xff08754c)),
  'auth_timeout' ||
  'button_override' ||
  'auth_fail' ||
  'fail' => (Icons.error_outline_rounded, const Color(0xff995000)),
  'auth_ok' || 'ok' => (Icons.verified_user_outlined, const Color(0xff1656ab)),
  _ => (Icons.access_time_rounded, const Color(0xff466184)),
};

String displayMed(String text) => text
    .replaceFirst(RegExp(r'^Thuoc '), 'Thuốc ')
    .replaceFirst(RegExp(r'^Mau '), 'Mẫu ');

extension Care on _HomeState {
  bool get stale =>
      !demo &&
      !isSimulation(widget.cabinetId) &&
      (statusAt == null || now.difference(statusAt!).inMinutes >= 5);
  String resultFor(Dose d) {
    if (!RegExp(r'^[0-9]{2}:[0-9]{2}$').hasMatch(d.time)) return 'Kiểm tra giờ';
    final due = dateOnly(now).add(
      Duration(
        hours: int.parse(d.time.substring(0, 2)),
        minutes: int.parse(d.time.substring(3)),
      ),
    );
    if (due.isAfter(now)) return 'Sắp tới';
    final outcomes = records
        .where(
          (e) =>
              e.slot == d.slot &&
              e.due != null &&
              e.due!.difference(due).inSeconds.abs() < 60 &&
              ['dispensed', 'missed'].contains(e.type),
        )
        .map((e) => e.type)
        .toSet();
    if (outcomes.length > 1) return 'Cần đối chiếu';
    return outcomes.isEmpty ? 'Chưa xác nhận' : label(outcomes.first);
  }

  Color stateColor(String s) => bright(
    eventStyle(
      s == 'Đã cấp thuốc'
          ? 'dispensed'
          : s == 'Bỏ lỡ'
          ? 'missed'
          : 'due',
    ).$2,
  );
  Widget progressToday(List<Dose> doses) {
    final ok = doses.where((d) => resultFor(d) == 'Đã cấp thuốc').length;
    final missed = doses.where((d) => resultFor(d) == 'Bỏ lỡ').length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        heading('Lịch hôm nay'),
        if (doses.isNotEmpty)
          panel(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Đã cấp $ok/${doses.length} liều   ·   ${(100 * ok / doses.length).round()}%',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 10),
                LinearProgressIndicator(
                  value: ok / doses.length,
                  minHeight: 7,
                  borderRadius: BorderRadius.circular(8),
                  color: Colors.teal,
                ),
                const SizedBox(height: 8),
                Text(
                  '$missed bỏ lỡ · Chỉ tính lượt khớp giờ hẹn và ngăn',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
      ],
    );
  }

  String get readKey => 'seen-' + localKey;
  int unread(List<Entry> rows) => rows
      .where(
        (e) =>
            warning(e) &&
            e.time.millisecondsSinceEpoch > (int.tryParse(pref(readKey)) ?? 0),
      )
      .length;
  void inbox(List<Entry> events) {
    final rows = events.where(warning).toList();
    showModalBottomSheet(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(ctx).height * .72,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                'Trung tâm thông báo',
                style: Theme.of(ctx).textTheme.titleLarge,
              ),
              if (kIsWeb && !demo && !isSimulation(widget.cabinetId))
                Wrap(
                  children: [
                    for (final b in [true, false])
                      TextButton(
                        onPressed: () {
                          alerts(b);
                          Navigator.pop(ctx);
                        },
                        child: Text(b ? 'Bật thông báo' : 'Tắt thông báo'),
                      ),
                  ],
                ),
              if (rows.isEmpty) const Text('Chưa có cảnh báo.'),
              if (rows.isNotEmpty)
                OutlinedButton(
                  onPressed: () {
                    save(
                      readKey,
                      rows.first.time.millisecondsSinceEpoch.toString(),
                    );
                    redraw();
                    Navigator.pop(ctx);
                  },
                  child: const Text('Đánh dấu tất cả đã đọc'),
                ),
              for (final e in rows) entry(e),
            ],
          ),
        ),
      ),
    );
  }

  void detail(Entry e) {
    final linked = records.where((x) => x.id == e.id && e.id.isNotEmpty);
    final auth = linked.where((x) => x.type.startsWith('auth_')).firstOrNull;
    final fields = {
      'Thuốc': displayMed(e.med),
      'Ngăn': e.slot,
      'Giờ hẹn': e.due == null ? '' : stamp(e.due!),
      'Ghi nhận': stamp(e.time),
      'Phương thức': e.method.isNotEmpty
          ? e.method
          : linked.any((x) => x.type == 'button_override')
          ? 'Nút dự phòng'
          : '',
      'Xác thực': auth == null ? '' : label(auth.type),
      'Tủ': widget.cabinetId ?? 'Mô phỏng',
      'Mã lượt': e.id,
    };
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.all(18),
          children: [
            Text(label(e.type), style: Theme.of(ctx).textTheme.titleLarge),
            const Divider(),
            for (final field in fields.entries)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 7),
                child: Row(
                  children: [
                    Expanded(child: Text(field.key)),
                    Expanded(
                      child: Text(
                        field.value.isEmpty ? 'Chưa ghi nhận' : field.value,
                        textAlign: TextAlign.end,
                      ),
                    ),
                  ],
                ),
              ),
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Đóng'),
            ),
          ],
        ),
      ),
    );
  }

  Widget inventory(List<Dose> doses) => panel(
    ExpansionTile(
      tilePadding: EdgeInsets.zero,
      leading: const Icon(Icons.inventory_2_outlined),
      title: const Text('Số lượng còn lại'),
      subtitle: const Text('Nhập thủ công trên máy này'),
      children: [
        for (final d in doses)
          Builder(
            builder: (ctx) {
              final key = 'stock-' + localKey + '-' + d.slot + '-' + d.med;
              final n = int.tryParse(pref(key));
              void update(int k) {
                save(key, k.toString());
                redraw();
              }

              return Row(
                children: [
                  Expanded(child: Text(d.display)),
                  IconButton(
                    onPressed: (n ?? 0) > 0 ? () => update(n! - 1) : null,
                    icon: const Icon(Icons.remove),
                  ),
                  Text(n?.toString() ?? '—'),
                  IconButton(
                    onPressed: () => update((n ?? 0) + 1),
                    icon: const Icon(Icons.add),
                  ),
                ],
              );
            },
          ),
      ],
    ),
  );
  Widget exports(List<List<String>> rows, String title) => Wrap(
    spacing: 8,
    children: [
      for (final format in ['CSV', 'PDF'])
        OutlinedButton.icon(
          icon: Icon(
            format == 'CSV' ? Icons.download : Icons.print_outlined,
            size: 18,
          ),
          label: Text(format == 'CSV' ? 'Tải CSV' : 'In / PDF'),
          onPressed: () => report(
            jsonEncode({
              'title':
                  title +
                  ' · ' +
                  (isSimulation(widget.cabinetId)
                      ? 'Mô phỏng'
                      : widget.cabinetId ?? 'Mẫu'),
              'rows': rows,
              'format': format,
            }),
          ),
        ),
    ],
  );
}

extension ProfileForm on _FamilyShellState {
  String field(String id, String key) => pref(photoKey(id) + '-' + key);
  String cabinetName(String id) =>
      field(id, 'device').isEmpty ? id : field(id, 'device');
  Future<void> customize(
    String id,
    StateSetter refresh,
    BuildContext sheet,
  ) async {
    final data = {
      'name': name(id),
      'age': field(id, 'age'),
      'relation': field(id, 'relation'),
      'device': cabinetName(id),
    };
    final titles = {
      'name': 'Tên người thân',
      'age': 'Tuổi',
      'relation': 'Quan hệ',
      'device': 'Tên tủ',
    };
    final form = GlobalKey<FormState>();
    final done = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Hồ sơ trên máy này'),
        content: SingleChildScrollView(
          child: Form(
            key: form,
            child: Column(
              children: [
                for (final k in data.keys)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: TextFormField(
                      initialValue: data[k],
                      decoration: InputDecoration(labelText: titles[k]),
                      keyboardType: k == 'age'
                          ? TextInputType.number
                          : TextInputType.text,
                      validator: (v) {
                        final t = v!.trim();
                        if (k == 'age' &&
                            t.isNotEmpty &&
                            ((int.tryParse(t) ?? -1) < 0 || int.parse(t) > 130))
                          return 'Kiểm tra tuổi';
                        return ['name', 'device'].contains(k) && t.isEmpty
                            ? 'Cần nhập tên'
                            : null;
                      },
                      onChanged: (v) => data[k] = v.trim(),
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () {
              if (form.currentState!.validate()) Navigator.pop(ctx, true);
            },
            child: const Text('Lưu'),
          ),
        ],
      ),
    );
    if (done == true && mounted) {
      for (final kv in data.entries) {
        save(photoKey(id) + '-' + kv.key, kv.value);
      }
      if (sheet.mounted) refresh(() {});
      refreshProfile();
    }
  }
}
