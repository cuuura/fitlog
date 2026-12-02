// 건강 앱 가져오기(v2.0 body-composition.md §3): 같은 분의 값을 한 기록으로 묶고, 결정적 UUIDv5 로 upsert 한다.
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../../core/api/dto.dart';
import '../../core/body_fields.dart';
import '../../domain/repositories.dart';
import 'health_source.dart';

/// 건강 앱 기록 id 용 고정 네임스페이스(바꾸면 이미 가져온 기록이 중복된다).
const healthNamespace = '7c3d2a64-5f0e-4b8a-9a41-6d1f0c2b8e17';

/// 우리 앱 패키지(android applicationId). 이 앱이 쓴 값은 가져오지 않는다.
const ownHealthPackage = 'com.fitlog.fitlog';

const _firstImportDays = 365;
const _overlap = Duration(days: 1); // 늦게 동기화돼 들어오는 값을 놓치지 않으려고 겹쳐 읽는다(upsert 라 중복 없음).
const minImportInterval = Duration(hours: 1);

/// 분 단위로 자른 UTC 시각. 문자열 `2026-11-30T00:12Z`.
DateTime healthMinute(DateTime t) {
  final u = t.toUtc();
  return DateTime.utc(u.year, u.month, u.day, u.hour, u.minute);
}

String healthMinuteIso(DateTime minuteUtc) {
  String p(int n, [int w = 2]) => n.toString().padLeft(w, '0');
  final m = healthMinute(minuteUtc);
  return '${p(m.year, 4)}-${p(m.month)}-${p(m.day)}T${p(m.hour)}:${p(m.minute)}Z';
}

/// `"{userId}|{source}|{분 ISO UTC}"` 의 UUIDv5.
String healthRecordId(String userId, String source, DateTime minuteUtc) =>
    const Uuid().v5(healthNamespace, '$userId|$source|${healthMinuteIso(minuteUtc)}');

String healthExternalKey(String source, DateTime minuteUtc) => '$source:${healthMinuteIso(minuteUtc)}';

BodyField? _fieldOf(HealthMetric m) => switch (m) {
  HealthMetric.weight => BodyField.weight,
  HealthMetric.bodyFat => BodyField.bodyFat,
  HealthMetric.leanBodyMass => BodyField.leanBodyMass,
  HealthMetric.boneMass => BodyField.boneMass,
  HealthMetric.bodyWater => BodyField.totalBodyWater,
  HealthMetric.bmr => BodyField.bmr,
};

/// 기록들을 분 단위로 묶어 측정 기록으로 만든다.
/// 우리 앱이 쓴 값, 범위 밖 값, 지운 기록(묘비) id 는 뺀다. 같은 분에 같은 항목이 둘이면 더 늦은 값.
/// 반환은 측정 시각 오름차순.
List<BodyMeasurement> groupHealthRecords(
  List<HealthRecord> records, {
  required String userId,
  required String source,
  Set<String> tombstones = const {},
  String ownPackage = ownHealthPackage,
}) {
  final groups = <DateTime, Map<BodyField, ({double v, DateTime at})>>{};
  for (final r in records) {
    if (r.originPackage == ownPackage) continue;
    final f = _fieldOf(r.metric);
    if (f == null || !r.value.isFinite) continue;
    final v = f.isInt ? r.value.roundToDouble() : (r.value * 100).roundToDouble() / 100;
    if (!f.inRange(v)) continue;
    final slot = groups.putIfAbsent(healthMinute(r.time), () => {});
    final prev = slot[f];
    if (prev == null || r.time.isAfter(prev.at)) slot[f] = (v: v, at: r.time);
  }
  final minutes = groups.keys.toList()..sort();
  final out = <BodyMeasurement>[];
  for (final min in minutes) {
    final id = healthRecordId(userId, source, min);
    if (tombstones.contains(id)) continue;
    out.add(
      bodyMeasurementFrom(
        id: id,
        measuredAt: min,
        values: {for (final e in groups[min]!.entries) e.key: e.value.v},
        source: source == 'HEALTHKIT' ? MeasurementSource.HEALTHKIT : MeasurementSource.HEALTH_CONNECT,
        externalKey: healthExternalKey(source, min),
      ),
    );
  }
  return out;
}

/// 이미 있는 기록에는 비어 있는 항목만 채운다(사용자가 고친 값을 덮지 않음). 달라진 게 없으면 null.
BodyMeasurement? mergeImported(BodyMeasurement? existing, BodyMeasurement incoming) {
  if (existing == null) return incoming;
  var changed = false;
  final values = <BodyField, double>{};
  for (final f in BodyField.values) {
    final cur = f.of(existing);
    final inc = f.of(incoming);
    if (cur != null) {
      values[f] = cur;
    } else if (inc != null) {
      values[f] = inc;
      changed = true;
    }
  }
  if (!changed) return null;
  return bodyMeasurementFrom(
    id: existing.id,
    measuredAt: existing.measuredAt,
    values: values,
    source: existing.source,
    externalKey: existing.externalKey ?? incoming.externalKey,
    importBatchId: existing.importBatchId,
  );
}

// ---------- 설정·워터마크(SharedPreferences) ----------

class HealthPrefs {
  const HealthPrefs({this.enabled = false, this.lastRunAt, this.watermark, this.lastCount = 0, this.lastImportedAt});

  /// 사용자가 켠 상태.
  final bool enabled;

  /// 마지막으로 가져오기를 시도해 끝낸 시각(1시간 간격 판단).
  final DateTime? lastRunAt;

  /// 읽은 기록 중 가장 늦은 측정 시각. 다음엔 여기서 [_overlap] 앞부터 읽는다.
  final DateTime? watermark;

  /// 마지막 실행에서 새로 만들거나 채운 기록 수.
  final int lastCount;

  /// 마지막으로 1개 이상 가져온 시각(설정 화면 표시용).
  final DateTime? lastImportedAt;

  static const _kEnabled = 'health.enabled';
  static const _kRun = 'health.lastRunAt';
  static const _kMark = 'health.watermark';
  static const _kCount = 'health.lastCount';
  static const _kImported = 'health.lastImportedAt';

  static DateTime? _dt(String? s) => s == null ? null : DateTime.tryParse(s)?.toUtc();

  static Future<HealthPrefs> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      return HealthPrefs(
        enabled: p.getBool(_kEnabled) ?? false,
        lastRunAt: _dt(p.getString(_kRun)),
        watermark: _dt(p.getString(_kMark)),
        lastCount: p.getInt(_kCount) ?? 0,
        lastImportedAt: _dt(p.getString(_kImported)),
      );
    } catch (_) {
      return const HealthPrefs();
    }
  }

  Future<void> save() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setBool(_kEnabled, enabled);
      Future<void> s(String k, DateTime? v) async =>
          v == null ? await p.remove(k) : await p.setString(k, v.toUtc().toIso8601String());
      await s(_kRun, lastRunAt);
      await s(_kMark, watermark);
      await s(_kImported, lastImportedAt);
      await p.setInt(_kCount, lastCount);
    } catch (_) {}
  }

  HealthPrefs copyWith({bool? enabled, DateTime? lastRunAt, DateTime? watermark, int? lastCount, DateTime? lastImportedAt}) =>
      HealthPrefs(
        enabled: enabled ?? this.enabled,
        lastRunAt: lastRunAt ?? this.lastRunAt,
        watermark: watermark ?? this.watermark,
        lastCount: lastCount ?? this.lastCount,
        lastImportedAt: lastImportedAt ?? this.lastImportedAt,
      );
}

enum HealthImportStatus { done, skippedRecently, noPermission, unavailable, failed }

class HealthImportResult {
  const HealthImportResult(this.status, {this.count = 0});
  final HealthImportStatus status;
  final int count;
}

class HealthImportService {
  HealthImportService({
    required this.source,
    required this.body,
    required this.userId,
    required this.now,
    this.ownPackage = ownHealthPackage,
  });

  final HealthSource source;
  final BodyRepository body;
  final String Function() userId;
  final DateTime Function() now;
  final String ownPackage;

  /// 가져온다. [force]가 아니면 마지막 실행 후 [minImportInterval]이 지나야 한다(앱이 앞으로 올 때 자동 실행용).
  Future<HealthImportResult> importNow({bool force = false}) async {
    final prefs = await HealthPrefs.load();
    final t = now().toUtc();
    if (!force) {
      if (!prefs.enabled) return const HealthImportResult(HealthImportStatus.skippedRecently);
      final last = prefs.lastRunAt;
      if (last != null && t.difference(last) < minImportInterval) {
        return const HealthImportResult(HealthImportStatus.skippedRecently);
      }
    }
    final uid = userId();
    if (uid.isEmpty) return const HealthImportResult(HealthImportStatus.failed);
    try {
      if (await source.availability() != HealthAvailability.available) {
        return const HealthImportResult(HealthImportStatus.unavailable);
      }
      if (!await source.hasPermissions()) return const HealthImportResult(HealthImportStatus.noPermission);

      final earliest = t.subtract(const Duration(days: _firstImportDays));
      var from = prefs.watermark == null ? earliest : prefs.watermark!.subtract(_overlap);
      if (from.isBefore(earliest)) from = earliest;
      final records = await source.read(from, t);

      final grouped = groupHealthRecords(
        records,
        userId: uid,
        source: source.sourceName,
        tombstones: await body.tombstoneIds(),
        ownPackage: ownPackage,
      );
      final existing = {for (final m in await body.watchMeasurements().first) m.id: m};
      var count = 0;
      for (final m in grouped) {
        final merged = mergeImported(existing[m.id], m);
        if (merged == null) continue;
        await body.add(merged);
        count++;
      }

      DateTime? mark = prefs.watermark;
      for (final r in records) {
        if (r.originPackage == ownPackage) continue;
        final rt = r.time.toUtc();
        if (mark == null || rt.isAfter(mark)) mark = rt;
      }
      await prefs
          .copyWith(
            lastRunAt: t,
            watermark: mark,
            lastCount: count,
            lastImportedAt: count > 0 ? t : prefs.lastImportedAt,
          )
          .save();
      return HealthImportResult(HealthImportStatus.done, count: count);
    } catch (_) {
      return const HealthImportResult(HealthImportStatus.failed);
    }
  }
}
