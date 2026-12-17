class Dose {
  final String slot, med, time, days;
  const Dose(this.slot, this.med, this.time, this.days, [this.enabled = true]);
  final bool enabled;
  String get display => med
      .replaceFirst(RegExp(r'^Thuoc '), 'Thuốc ')
      .replaceFirst(RegExp(r'^Mau '), 'Mẫu ');
  String get description {
    const names = ['T2', 'T3', 'T4', 'T5', 'T6', 'T7', 'CN'];
    final selected = [
      for (int i = 0; i < 7; i++)
        if (days.contains((i + 1).toString())) names[i],
    ];
    final repeat = selected.length == 7 ? 'Hằng ngày' : selected.join(', ');
    final h = int.tryParse(time.split(':').first) ?? 0;
    final period = h < 5
        ? 'Ban đêm'
        : h < 11
        ? 'Buổi sáng'
        : h < 14
        ? 'Buổi trưa'
        : h < 18
        ? 'Buổi chiều'
        : 'Buổi tối';
    return [period, repeat].where((s) => s.isNotEmpty).join(' · ');
  }

  factory Dose.fromMap(Map<String, dynamic> m) => Dose(
    '${m['slot'] ?? ''}',
    '${m['med'] ?? ''}',
    '${m['time'] ?? '08:00'}',
    '${m['days'] ?? '1234567'}',
    m['enabled'] != false,
  );
  Map<String, dynamic> toMap() => {
    'slot': slot,
    'med': med,
    'time': time,
    'days': days,
    'enabled': enabled,
  };
}

class Entry {
  final DateTime time;
  final String type, med;
  const Entry(
    this.time,
    this.type,
    this.med, [
    this.id = "",
    this.slot = "",
    this.due,
    this.method = "",
  ]);
  final String id, slot, method;
  final DateTime? due;
}

class Vital {
  final DateTime time;
  final double hr, spo2;
  final bool valid;
  const Vital(this.time, this.hr, this.spo2, this.valid);
}

class CabinetData {
  final bool? online;
  final List<Dose> doses;
  final List<Entry> events;
  final List<Vital> vitals;
  const CabinetData(this.online, this.doses, this.events, this.vitals);
}

const demoDoses = [
  Dose('sang', 'Thuốc buổi sáng', '08:00', '1234567'),
  Dose('trua', 'Thuốc buổi trưa', '12:00', '1234567'),
  Dose('toi', 'Thuốc buổi tối', '20:00', '1234567'),
];
