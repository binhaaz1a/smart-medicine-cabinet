part of 'main.dart';

String two(int n) => n.toString().padLeft(2, '0');
String dayText(DateTime d) => two(d.day) + '/' + two(d.month);
DateTime dateOnly(DateTime d) => DateTime.utc(d.year, d.month, d.day);
bool warning(Entry e) => [
  'missed',
  'auth_timeout',
  'button_override',
  'auth_fail',
  'fail',
  'error',
  'offline',
].contains(e.type);
bool usable(Vital v) =>
    v.valid && v.hr >= 30 && v.hr <= 220 && v.spo2 >= 50 && v.spo2 <= 100;
const weekdays = ['T2', 'T3', 'T4', 'T5', 'T6', 'T7', 'CN'];
(DateTime, Dose)? upcoming(List<Dose> doses, DateTime now) {
  final sorted = List.of(doses)..sort((a, b) => a.time.compareTo(b.time));
  for (int i = 0; i <= 7; i++) {
    final day = dateOnly(now).add(Duration(days: i));
    for (final d in sorted) {
      if (!d.enabled ||
          !d.days.contains(day.weekday.toString()) ||
          !RegExp(r'^([01][0-9]|2[0-3]):[0-5][0-9]$').hasMatch(d.time))
        continue;
      final t = day.add(
        Duration(
          hours: int.parse(d.time.substring(0, 2)),
          minutes: int.parse(d.time.substring(3)),
        ),
      );
      if (t.isAfter(now)) return (t, d);
    }
  }
  return null;
}

class FamilyShell extends StatefulWidget {
  final String uid;
  final List<String> ids;
  final Map profile;
  const FamilyShell({
    super.key,
    required this.uid,
    required this.ids,
    required this.profile,
  });
  @override
  State<FamilyShell> createState() => _FamilyShellState();
}

class _FamilyShellState extends State<FamilyShell> {
  String? current;
  void refreshProfile() => setState(() {});
  String name(String id) => field(id, "name").isNotEmpty
      ? field(id, "name")
      : (widget.profile['profiles']?[id] ?? 'Người thân')
            .toString()
            .replaceFirst(' · Mô phỏng', '');
  String photoKey(String id) => widget.uid + '-' + id;
  Widget portrait(String id) {
    final src = pref(photoKey(id));
    return CircleAvatar(
      radius: 20,
      backgroundColor: isSimulation(id)
          ? const Color(0xffe8ddff)
          : const Color(0xffdbeaff),
      backgroundImage: src.isEmpty ? null : MemoryImage(base64Decode(src)),
      child: src.isEmpty
          ? Text(
              name(id).isEmpty ? '?' : name(id).characters.first,
              style: const TextStyle(
                color: Color(0xff214990),
                fontWeight: FontWeight.bold,
              ),
            )
          : null,
    );
  }

  void family() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheet) => StatefulBuilder(
        builder: (ctx, refresh) => SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Gia đình của tôi',
                  style: Theme.of(ctx).textTheme.headlineSmall,
                ),
                const SizedBox(height: 14),
                for (final id in widget.ids)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        children: [
                          Row(
                            children: [
                              portrait(id),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  name(id) +
                                      '\n' +
                                      (isSimulation(id) ? 'Mô phỏng · ' : '') +
                                      [
                                        cabinetName(id),
                                        field(id, 'relation'),
                                        if (field(id, 'age').isNotEmpty)
                                          field(id, 'age') + ' tuổi',
                                      ].where((t) => t.isNotEmpty).join(' · '),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              IconButton(
                                tooltip: "Sửa hồ sơ",
                                icon: const Icon(Icons.edit_outlined),
                                onPressed: () => customize(id, refresh, ctx),
                              ),
                              if (kIsWeb)
                                IconButton(
                                  tooltip: 'Đổi ảnh trên máy này',
                                  icon: const Icon(Icons.add_a_photo_outlined),
                                  onPressed: () async {
                                    try {
                                      final src = await photo();
                                      if (src.isNotEmpty) {
                                        save(photoKey(id), src);
                                        if (mounted) setState(() {});
                                        if (ctx.mounted) refresh(() {});
                                      }
                                    } catch (_) {
                                      if (mounted)
                                        ScaffoldMessenger.of(context)
                                            .showSnackBar(
                                              const SnackBar(
                                                content: Text(
                                                  'Không lưu được ảnh. Hãy chọn ảnh khác.',
                                                ),
                                              ),
                                            );
                                    }
                                  },
                                ),
                              if (pref(photoKey(id)).isNotEmpty)
                                IconButton(
                                  tooltip: 'Gỡ ảnh',
                                  onPressed: () {
                                    save(photoKey(id), '');
                                    refresh(() {});
                                    setState(() {});
                                  },
                                  icon: const Icon(Icons.close),
                                ),
                            ],
                          ),
                          StreamBuilder(
                            stream: Backend().db
                                .doc('cabinets/' + id)
                                .snapshots(),
                            builder: (_, snap) {
                              final m = snap.data?.data();
                              if (m == null)
                                return Text(
                                  snap.hasError
                                      ? 'Không đọc được tủ'
                                      : 'Đang tải hồ sơ…',
                                );
                              final n = upcoming(
                                [
                                  for (final d in m['items'] ?? [])
                                    Dose.fromMap(Map<String, dynamic>.from(d)),
                                ],
                                DateTime.now().toUtc().add(
                                  const Duration(hours: 7),
                                ),
                              );
                              return ListTile(
                                contentPadding: EdgeInsets.zero,
                                title: Text(
                                  m['online'] == true
                                      ? !isSimulation(id) &&
                                                (m['statusTime'] == null ||
                                                    DateTime.now()
                                                            .difference(
                                                              (m['statusTime']
                                                                      as Timestamp)
                                                                  .toDate(),
                                                            )
                                                            .inMinutes >=
                                                        5)
                                            ? 'Cần cập nhật'
                                            : 'Trực tuyến'
                                      : m['online'] == false
                                      ? 'Ngoại tuyến'
                                      : 'Chưa có trạng thái',
                                ),
                                subtitle: Text(
                                  n == null
                                      ? 'Chưa có lịch'
                                      : 'Tiếp theo · ' +
                                            dayText(n.$1) +
                                            '  ' +
                                            n.$2.time,
                                ),
                                trailing: const Icon(Icons.chevron_right),
                                onTap: () {
                                  Navigator.pop(sheet);
                                  setState(() => current = id);
                                },
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
                const Text(
                  'Ảnh đại diện chỉ lưu trên thiết bị này.',
                  style: TextStyle(fontSize: 13),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.ids.contains(current) ? current! : widget.ids.first;
    return Home(
      key: ValueKey(widget.uid + id),
      cabinetId: id,
      canEdit: (widget.profile['editableCabinetIds'] as List? ?? []).contains(
        id,
      ),
      selector: InkWell(
        onTap: family,
        borderRadius: BorderRadius.circular(20),
        child: Row(
          children: [
            portrait(id),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name(id),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(
                    (isSimulation(id) ? 'Mô phỏng · ' : '') + cabinetName(id),
                    style: Theme.of(context).textTheme.bodySmall,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const Icon(Icons.expand_more),
          ],
        ),
      ),
    );
  }
}

extension Screens on _HomeState {
  Color bright(Color c) => Theme.of(context).brightness == Brightness.dark
      ? Color.lerp(c, Colors.white, .54)!
      : c;
  Widget overview(CabinetData d) {
    final t = now, n = upcoming(d.doses, t);
    final latest = d.vitals.where(usable).firstOrNull;
    final alerts = d.events
        .where((e) => warning(e) && dateOnly(e.time) == dateOnly(t))
        .toList();
    final minutes = n == null ? 0 : (n.$1.difference(t).inSeconds / 60).ceil();
    final days = n == null ? 0 : dateOnly(n.$1).difference(dateOnly(t)).inDays;
    final when = days == 0
        ? 'Hôm nay'
        : days == 1
        ? 'Ngày mai'
        : dayText(n!.$1);
    final listToday =
        d.doses
            .where((x) => x.enabled && x.days.contains(t.weekday.toString()))
            .toList()
          ..sort((a, b) => a.time.compareTo(b.time));
    return list([
      Row(
        children: [
          Expanded(
            child: Text(
              (t.weekday == 7
                      ? 'Chủ nhật'
                      : 'Thứ ' + (t.weekday + 1).toString()) +
                  ' · ' +
                  dayText(t),
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
          Icon(
            Icons.circle,
            size: 9,
            color: d.online == true && !stale ? Colors.teal : Colors.grey,
          ),
          const SizedBox(width: 6),
          Text(
            d.online == true
                ? stale
                      ? 'Cần cập nhật'
                      : 'Trực tuyến'
                : d.online == false
                ? 'Ngoại tuyến'
                : 'Chưa cập nhật',
          ),
        ],
      ),
      if (statusAt != null && !isSimulation(widget.cabinetId))
        Text(
          'Trạng thái tủ cập nhật lúc ' + stamp(statusAt!),
          style: Theme.of(context).textTheme.bodySmall,
        ),
      const SizedBox(height: 12),
      Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          gradient: const LinearGradient(
            colors: [Color(0xff103d95), Color(0xff1965cf)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          children: [
            const Positioned(
              right: 12,
              bottom: 14,
              child: Icon(
                Icons.medication_outlined,
                size: 84,
                color: Color(0x24ffffff),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(20),
              child: DefaultTextStyle(
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 15,
                  height: 1.35,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(
                          Icons.alarm_rounded,
                          color: Colors.white,
                          size: 19,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            n == null
                                ? 'Lịch nhắc thuốc'
                                : 'Tiếp theo · ' + when,
                          ),
                        ),
                      ],
                    ),
                    Text(
                      n?.$2.time ?? 'Chưa có lịch',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: n == null ? 26 : 40,
                        letterSpacing: -1,
                      ),
                    ),
                    if (n != null)
                      Text(
                        n.$2.display +
                            '  ·  Còn ' +
                            (minutes >= 60
                                ? (minutes ~/ 60).toString() + ' giờ '
                                : '') +
                            (minutes % 60).toString() +
                            ' phút',
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
      if (alerts.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Material(
            color: bright(const Color(0xffc54730)).withValues(alpha: .11),
            borderRadius: BorderRadius.circular(16),
            child: ListTile(
              leading: Icon(
                Icons.notification_important_outlined,
                color: bright(const Color(0xffb53824)),
              ),
              title: Text(
                [
                  label(alerts.first.type),
                  displayMed(alerts.first.med),
                ].where((s) => s.isNotEmpty).join(' · '),
                style: TextStyle(
                  color: bright(const Color(0xffad3524)),
                  fontWeight: FontWeight.bold,
                ),
              ),
              subtitle: Text(
                'Lúc ' +
                    stamp(alerts.first.time).split(' ').last +
                    '  ·  ' +
                    alerts.length.toString() +
                    ' cảnh báo hôm nay',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => inbox(d.events),
            ),
          ),
        ),
      Row(
        children: [
          Expanded(child: heading('Sinh hiệu gần nhất')),
          if (latest != null)
            Text(
              stamp(latest.time),
              style: Theme.of(context).textTheme.bodySmall,
            ),
        ],
      ),
      Row(
        children: [
          metric(true, latest),
          const SizedBox(width: 10),
          metric(false, latest),
        ],
      ),
      if (isSimulation(widget.cabinetId))
        panel(
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: const Text('Trình diễn một lượt cấp'),
            subtitle: const Text('Chỉ trên màn hình này · Không gửi đến tủ'),
            children: [
              if (listToday.isEmpty)
                const Text('Hãy tạo lịch mẫu cho hôm nay.'),
              for (final d in listToday)
                Column(
                  children: [
                    Text(d.display + ' · ' + d.time),
                    if (d.time.compareTo(stamp(t).split(' ').last) > 0)
                      const Text('Chọn giờ đã qua để xem tiến độ.'),
                    Wrap(
                      children: [
                        TextButton(
                          onPressed: () => simulate('dispensed', d),
                          child: const Text('Đã cấp'),
                        ),
                        TextButton(
                          onPressed: () => simulate('missed', d),
                          child: const Text('Bỏ lỡ'),
                        ),
                        TextButton(
                          onPressed: () => simulate('clear', d),
                          child: const Text('Đặt lại'),
                        ),
                      ],
                    ),
                  ],
                ),
            ],
          ),
        ),
      progressToday(listToday),
      if (listToday.isEmpty) const Text('Hôm nay không có lịch.'),
      for (final dose in listToday) doseCard(dose, state: resultFor(dose)),
      heading('Sự kiện gần đây'),
      for (final e in d.events.take(3)) entry(e),
      if (d.events.isEmpty) const Text('Chưa có sự kiện.'),
      const Text('Số đo cảm biến chỉ mang tính tham khảo.'),
    ]);
  }

  Widget metric(bool heart, Vital? v) => Expanded(
    child: InkWell(
      onTap: () => navigate(3, heart: heart),
      child: panel(
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  heart ? Icons.favorite_rounded : Icons.water_drop,
                  color: heart ? Colors.pinkAccent : Colors.blue,
                  size: 18,
                ),
                const SizedBox(width: 5),
                Expanded(child: Text(heart ? 'Nhịp tim' : 'SpO₂')),
                const Icon(Icons.chevron_right, size: 16),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              v == null
                  ? '—'
                  : heart
                  ? '${v.hr.round()} bpm'
                  : '${v.spo2.round()}%',
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 23),
            ),
          ],
        ),
      ),
    ),
  );

  Widget calendar(List<Dose> doses) {
    final today = dateOnly(now),
        day = picked ?? today,
        start = day.subtract(Duration(days: day.weekday - 1));
    final rows =
        doses
            .where((d) => d.enabled && d.days.contains(day.weekday.toString()))
            .toList()
          ..sort((a, b) => a.time.compareTo(b.time));
    return panel(
      Column(
        children: [
          Row(
            children: [
              IconButton(
                tooltip: 'Tuần trước',
                onPressed: () => choose(day.subtract(const Duration(days: 7))),
                icon: const Icon(Icons.chevron_left),
              ),
              Expanded(
                child: Center(
                  child: Text(
                    dayText(start) +
                        ' – ' +
                        dayText(start.add(const Duration(days: 6))),
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ),
              TextButton(
                onPressed: () => choose(null),
                child: const Text('Hôm nay'),
              ),
              IconButton(
                tooltip: 'Tuần sau',
                onPressed: () => choose(day.add(const Duration(days: 7))),
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
          Row(
            children: List.generate(7, (i) {
              final d = start.add(Duration(days: i)), active = d == day;
              return Expanded(
                child: Semantics(
                  selected: active,
                  button: true,
                  label: dayText(d),
                  child: InkWell(
                    onTap: () => choose(d),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      padding: const EdgeInsets.symmetric(vertical: 9),
                      decoration: BoxDecoration(
                        color: active ? const Color(0xff1859bd) : null,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Column(
                        children: [
                          Text(
                            weekdays[i],
                            style: TextStyle(
                              fontSize: 12,
                              color: active ? Colors.white : null,
                            ),
                          ),
                          Text(
                            two(d.day),
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: active ? Colors.white : null,
                            ),
                          ),
                          Icon(
                            Icons.circle,
                            size: 5,
                            color:
                                doses.any(
                                  (x) =>
                                      x.enabled &&
                                      x.days.contains(d.weekday.toString()),
                                )
                                ? active
                                      ? Colors.white
                                      : Colors.blue
                                : Colors.transparent,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            }),
          ),
          const Divider(height: 26),
          if (rows.isEmpty) const Text('Ngày này không có lịch.'),
          for (final d in rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Text(
                    d.time,
                    style: TextStyle(
                      color: bright(const Color(0xff1556aa)),
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(child: Text(d.display)),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget history(List<Entry> events) {
    final rows = events
        .where(
          (e) =>
              (!onlyAlerts || warning(e)) &&
              (!authOnly || e.type.startsWith('auth_')) &&
              (filterDate == null || dateOnly(e.time) == filterDate) &&
              e.med
                  .toLowerCase()
                  .replaceAll('thuốc', 'thuoc')
                  .contains(query.toLowerCase().replaceAll('thuốc', 'thuoc')),
        )
        .toList();
    return list([
      heading('Dòng thời gian'),
      Row(
        children: [
          Expanded(
            child: TextFormField(
              initialValue: query,
              onChanged: search,
              decoration: const InputDecoration(
                hintText: 'Tìm tên thuốc',
                prefixIcon: Icon(Icons.search),
                isDense: true,
              ),
            ),
          ),
          IconButton(
            tooltip: 'Chọn ngày',
            icon: const Icon(Icons.calendar_month),
            onPressed: () async {
              final d = await showDatePicker(
                context: context,
                initialDate: filterDate ?? now,
                firstDate: DateTime(2000),
                lastDate: now,
              );
              if (d != null && mounted) filterDay(dateOnly(d));
            },
          ),
        ],
      ),
      if (filterDate != null)
        InputChip(
          label: Text(dayText(filterDate!)),
          onDeleted: () => filterDay(null),
        ),

      Wrap(
        spacing: 8,
        children: [
          for (final f in [false, true])
            ChoiceChip(
              label: Text(f ? 'Cảnh báo' : 'Tất cả'),
              selected: !authOnly && onlyAlerts == f,
              onSelected: (_) => filters(alerts: f),
            ),
          ChoiceChip(
            label: const Text("Xác thực"),
            selected: authOnly,
            onSelected: (_) => filters(auth: true),
          ),
        ],
      ),
      Text(
        rows.length.toString() +
            ' sự kiện · ' +
            rows.where(warning).length.toString() +
            ' cảnh báo',
      ),
      if (kIsWeb && rows.isNotEmpty)
        exports([
          ['Thời gian VN', 'Sự kiện', 'Thuốc', 'Ngăn', 'Mã lượt'],
          for (final e in rows)
            [
              e.time.year.toString() + ' ' + stamp(e.time),
              label(e.type),
              e.med,
              e.slot,
              e.id,
            ],
        ], 'Nhật ký'),
      if (rows.isEmpty)
        const Padding(
          padding: EdgeInsets.all(20),
          child: Text('Chưa có sự kiện phù hợp.'),
        ),
      for (int i = 0; i < rows.length; i++) ...[
        if (i == 0 || dateOnly(rows[i].time) != dateOnly(rows[i - 1].time))
          heading(
            dateOnly(rows[i].time) == dateOnly(now)
                ? 'Hôm nay'
                : dayText(rows[i].time) + '/' + rows[i].time.year.toString(),
          ),
        IntrinsicHeight(
          child: Row(
            children: [
              SizedBox(
                width: 46,
                child: Text(
                  stamp(rows[i].time).split(' ').last,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Column(
                children: [
                  Expanded(
                    child: VerticalDivider(
                      width: 12,
                      color: Theme.of(context).dividerColor,
                    ),
                  ),
                  Icon(
                    Icons.circle,
                    size: 9,
                    color: bright(eventStyle(rows[i].type).$2),
                  ),
                  Expanded(
                    child: VerticalDivider(
                      width: 12,
                      color: Theme.of(context).dividerColor,
                    ),
                  ),
                ],
              ),
              const SizedBox(width: 8),
              Expanded(child: entry(rows[i], compact: true)),
            ],
          ),
        ),
      ],
    ]);
  }

  Widget vitalsView(List<Vital> values) {
    final from = dateOnly(now).subtract(Duration(days: range - 1));
    final rows = values
        .where((v) => !v.time.isBefore(from) && !v.time.isAfter(now))
        .toList();
    final points = rows.where(usable).toList().reversed.toList();
    final numbers = points.map((v) => showHeart ? v.hr : v.spo2).toList();
    final point = points.isEmpty
        ? null
        : points[(cursor ?? points.length - 1).clamp(0, points.length - 1)];
    final color = bright(
      showHeart ? const Color(0xffc62c59) : const Color(0xff0963c9),
    );
    return list([
      heading('Xu hướng sinh hiệu'),
      Wrap(
        spacing: 6,
        children: [
          for (final n in [1, 7, 30])
            ChoiceChip(
              selected: range == n,
              label: Text(n == 1 ? 'Hôm nay' : '$n ngày'),
              onSelected: (_) => chart(n, showHeart),
            ),
        ],
      ),
      const SizedBox(height: 10),
      panel(
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: true, label: Text('Nhịp tim')),
                ButtonSegment(value: false, label: Text('SpO₂')),
              ],
              selected: {showHeart},
              showSelectedIcon: false,
              onSelectionChanged: (v) => chart(range, v.first),
            ),
            const SizedBox(height: 15),
            if (point == null)
              const Text('Chưa có số đo hợp lệ trong khoảng này.')
            else ...[
              Text(
                showHeart
                    ? '${point.hr.round()} bpm'
                    : '${point.spo2.round()}%',
                style: TextStyle(
                  fontSize: 30,
                  color: color,
                  fontWeight: FontWeight.bold,
                ),
              ),
              Text(stamp(point.time)),
              const SizedBox(height: 10),
              Wrap(
                spacing: 16,
                runSpacing: 6,
                children: [
                  for (final item in {
                    'Thấp nhất': numbers.reduce(math.min),
                    'Trung bình':
                        numbers.reduce((a, b) => a + b) / numbers.length,
                    'Cao nhất': numbers.reduce(math.max),
                  }.entries)
                    Column(
                      children: [
                        Text(
                          item.key,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        Text(
                          item.value
                              .toStringAsFixed(item.key == 'Trung bình' ? 1 : 0)
                              .replaceAll('.', ','),
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                ],
              ),
              Text(
                '${points.length}/${rows.length} lần đo hợp lệ · ${points.map((v) => dateOnly(v.time)).toSet().length}/$range ngày có dữ liệu',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 14),
              LayoutBuilder(
                builder: (_, bounds) {
                  final chart = Trend(
                    from,
                    range,
                    points,
                    showHeart,
                    color,
                    point,
                    Theme.of(context).colorScheme.onSurfaceVariant,
                  );
                  void pick(double x) {
                    final w = bounds.maxWidth;
                    int best = 0;
                    for (int i = 1; i < points.length; i++) {
                      if ((chart.x(points[i], w) - x).abs() <
                          (chart.x(points[best], w) - x).abs())
                        best = i;
                    }
                    selectPoint(best);
                  }

                  return GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapDown: (d) => pick(d.localPosition.dx),
                    onHorizontalDragUpdate: (d) => pick(d.localPosition.dx),
                    child: CustomPaint(
                      size: Size(bounds.maxWidth, 150),
                      painter: chart,
                    ),
                  );
                },
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  for (final txt
                      in range == 1
                          ? ['00 h', '12 h', '24 h']
                          : [
                              dayText(from),
                              dayText(from.add(Duration(days: range ~/ 2))),
                              dayText(dateOnly(now)),
                            ])
                    Text(txt, style: const TextStyle(fontSize: 12)),
                ],
              ),
              if (points.length > 1)
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconButton(
                      tooltip: 'Lần trước',
                      onPressed: point == points.first
                          ? null
                          : () => selectPoint(points.indexOf(point) - 1),
                      icon: const Icon(Icons.chevron_left),
                    ),
                    Text(stamp(point.time)),
                    IconButton(
                      tooltip: 'Lần sau',
                      onPressed: point == points.last
                          ? null
                          : () => selectPoint(points.indexOf(point) + 1),
                      icon: const Icon(Icons.chevron_right),
                    ),
                  ],
                ),
              Text(
                points.length == 1
                    ? 'Có một lần đo hợp lệ.'
                    : 'Chạm hoặc kéo để xem từng lần đo.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ],
        ),
      ),
      const Text('Số đo tham khảo · Tối đa 500 lần đo gần nhất'),
      if (kIsWeb && rows.isNotEmpty)
        exports([
          ['Thời gian VN', 'Nhịp tim (bpm)', 'SpO₂ (%)', 'Hợp lệ'],
          for (final v in rows)
            [
              v.time.year.toString() + ' ' + stamp(v.time),
              usable(v) ? v.hr.toString() : '',
              usable(v) ? v.spo2.toString() : '',
              usable(v) ? 'Có' : 'Không',
            ],
        ], 'Sinh hiệu'),
      heading('Lịch sử đo'),
      for (final v in rows)
        panel(
          Row(
            children: [
              Expanded(child: Text(stamp(v.time))),
              Text(
                usable(v)
                    ? '${v.hr.round()} bpm  ·  ${v.spo2.round()}%'
                    : 'Không hợp lệ',
              ),
            ],
          ),
        ),
    ]);
  }
}

class Trend extends CustomPainter {
  final List<Vital> points;
  final bool heart;
  final Color color, ink;
  final Vital selected;
  final DateTime from;
  final int range;
  Trend(
    this.from,
    this.range,
    this.points,
    this.heart,
    this.color,
    this.selected,
    this.ink,
  );
  double x(Vital v, double width) =>
      36 + (width - 46) * v.time.difference(from).inSeconds / (86400 * range);
  @override
  void paint(Canvas c, Size size) {
    double value(Vital v) => heart ? v.hr : v.spo2;
    final low = points.map(value).reduce(math.min).floor() - 1;
    final step = ((points.map(value).reduce(math.max) + 1 - low) / 2).ceil();
    final high = low + step * 2;
    Offset pos(Vital v) =>
        Offset(x(v, size.width), 12 + 124 * (high - value(v)) / (high - low));
    for (int i = 0; i <= 2; i++) {
      final y = 12.0 + 62 * i;
      c.drawLine(
        Offset(35, y),
        Offset(size.width, y),
        Paint()..color = ink.withValues(alpha: .18),
      );
      final text = TextPainter(
        text: TextSpan(
          text: (high - i * step).toString(),
          style: TextStyle(fontSize: 11, color: ink),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      text.paint(c, Offset(0, y - 7));
    }
    final line = Paint()
      ..color = color
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round;
    final fill = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [color.withValues(alpha: .26), color.withValues(alpha: 0)],
      ).createShader(Offset.zero & size);
    for (int i = 0; i < points.length; i++) {
      final p = pos(points[i]);
      if (i > 0 &&
          dateOnly(points[i].time)
                  .difference(dateOnly(points[i - 1].time))
                  .inDays <=
              1) {
        final a = pos(points[i - 1]);
        c.drawPath(
          Path()
            ..moveTo(a.dx, a.dy)
            ..lineTo(p.dx, p.dy)
            ..lineTo(p.dx, 136)
            ..lineTo(a.dx, 136)
            ..close(),
          fill,
        );
        c.drawLine(a, p, line);
      }
      c.drawCircle(p, 2.6, Paint()..color = color);
    }
    c.drawCircle(
      pos(selected),
      10,
      Paint()..color = color.withValues(alpha: .2),
    );
    c.drawCircle(pos(selected), 5, Paint()..color = color);
  }

  @override
  bool shouldRepaint(Trend old) => true;
}
