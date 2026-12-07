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
const _overlap = Duration(days: 7); // 늦게 동기화·뒤늦게 채워지는 값을 놓치지 않으려고 겹쳐 읽는다(upsert 라 중복 없음).
const _limitedHistoryDays = 29; // 과거 기록 읽기 권한이 없으면 Health Connect 는 약 30일 전까지만 읽게 한다.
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

/// 묶는 동안 센 값: 건너뛴 이유별 개수.
class HealthGroupStats {
  int own = 0; // 우리 앱이 쓴 값
  int outOfRange = 0; // 범위 밖·숫자 아님
  int tombstoned = 0; // 사용자가 지운 기록(묶음 수)
}

/// 기록들을 분 단위로 묶어 측정 기록으로 만든다.
/// 우리 앱이 쓴 값, 범위 밖 값, 지운 기록(묘비) id 는 뺀다. 같은 분에 같은 항목이 둘이면 더 늦은 값.
/// 반환은 측정 시각 오름차순. [stats]를 주면 건너뛴 값을 센다.
List<BodyMeasurement> groupHealthRecords(
  List<HealthRecord> records, {
  required String userId,
  required String source,
  Set<String> tombstones = const {},
  String ownPackage = ownHealthPackage,
  HealthGroupStats? stats,
}) {
  final groups = <DateTime, Map<BodyField, ({double v, DateTime at})>>{};
  for (final r in records) {
    if (r.originPackage == ownPackage) {
      stats?.own++;
      continue;
    }
    final f = _fieldOf(r.metric);
    if (f == null || !r.value.isFinite) {
      stats?.outOfRange++;
      continue;
    }
    final v = f.isInt ? r.value.roundToDouble() : (r.value * 100).roundToDouble() / 100;
    if (!f.inRange(v)) {
      stats?.outOfRange++;
      continue;
    }
    final slot = groups.putIfAbsent(healthMinute(r.time), () => {});
    final prev = slot[f];
    if (prev == null || r.time.isAfter(prev.at)) slot[f] = (v: v, at: r.time);
  }
  final minutes = groups.keys.toList()..sort();
  final out = <BodyMeasurement>[];
  for (final min in minutes) {
    final id = healthRecordId(userId, source, min);
    if (tombstones.contains(id)) {
      stats?.tombstoned++;
      continue;
    }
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

/// 가져오는 항목(표시·진단 순서).
const healthReadMetrics = [
  HealthMetric.weight,
  HealthMetric.bodyFat,
  HealthMetric.leanBodyMass,
  HealthMetric.bodyWater,
  HealthMetric.bmr,
];

/// 쓴 앱의 패키지 이름 → 친절한 이름 구분. 모르면 [other].
enum HealthOrigin { samsungHealth, inbody, googleFit, ownApp, other, unknown }

HealthOrigin healthOriginOf(String? pkg) {
  if (pkg == null || pkg.isEmpty) return HealthOrigin.unknown;
  if (pkg == ownHealthPackage) return HealthOrigin.ownApp;
  if (pkg == 'com.sec.android.app.shealth') return HealthOrigin.samsungHealth;
  if (pkg.startsWith('com.inbody')) return HealthOrigin.inbody;
  if (pkg == 'com.google.android.apps.fitness') return HealthOrigin.googleFit;
  return HealthOrigin.other;
}

/// 항목 하나를 읽은 결과.
class HealthTypeReport {
  const HealthTypeReport({
    required this.metric,
    required this.granted,
    this.raw = 0,
    this.error,
    this.newest,
    this.sources = const {},
  });
  final HealthMetric metric;
  final bool granted;

  /// Health Connect 가 돌려준 값 개수(걸러내기 전).
  final int raw;

  /// 읽다가 난 오류(있으면). 이 항목만 건너뛰고 나머지는 가져왔다.
  final String? error;
  final DateTime? newest;

  /// 쓴 앱 패키지 → 값 개수.
  final Map<String, int> sources;
}

/// 가져오기 한 번의 설명: 무엇을 얼마나 읽고, 몇 건이 새로/이미/건너뜀인지.
class HealthImportReport {
  const HealthImportReport({
    required this.at,
    required this.from,
    required this.to,
    required this.types,
    this.created = 0,
    this.filled = 0,
    this.alreadyImported = 0,
    this.skippedOutOfRange = 0,
    this.skippedOwn = 0,
    this.skippedDeleted = 0,
    this.watermarkKept = false,
  });
  final DateTime at, from, to;
  final List<HealthTypeReport> types;

  /// 새로 만든 기록 수 / 이미 있는 기록의 빈 항목을 채운 수 / 이미 가져와 바뀔 게 없던 수.
  final int created, filled, alreadyImported;

  /// 걸러낸 값 수(범위 밖·우리 앱이 쓴 값)와 지운 기록이라 건너뛴 묶음 수.
  final int skippedOutOfRange, skippedOwn, skippedDeleted;

  /// 항목 읽기 오류가 있어 다음 번에 같은 구간을 다시 읽도록 워터마크를 올리지 않았다.
  final bool watermarkKept;

  int get rawTotal => types.fold(0, (a, t) => a + t.raw);
  List<HealthMetric> get missingPermission => [for (final t in types) if (!t.granted) t.metric];
  List<HealthMetric> get failed => [for (final t in types) if (t.error != null) t.metric];
  bool get anyGranted => types.any((t) => t.granted);

  DateTime? get newest {
    DateTime? n;
    for (final t in types) {
      if (t.newest != null && (n == null || t.newest!.isAfter(n))) n = t.newest;
    }
    return n;
  }

  /// 패키지 → 값 개수(모든 항목 합).
  Map<String, int> get sources {
    final m = <String, int>{};
    for (final t in types) {
      t.sources.forEach((k, v) => m[k] = (m[k] ?? 0) + v);
    }
    return m;
  }

  /// 복사해서 보낼 수 있는 진단 글. 개인 식별 값은 없고 개수·패키지 이름·시각만 담는다.
  String toDiagnosticText() {
    String iso(DateTime? t) => t == null ? '-' : t.toUtc().toIso8601String();
    final b = StringBuffer()
      ..writeln('FitLog Health Connect diagnostics')
      ..writeln('run: ${iso(at)}')
      ..writeln('range: ${iso(from)} .. ${iso(to)}');
    for (final t in types) {
      b.writeln(
        '${t.metric.name}: permission=${t.granted ? 'yes' : 'NO'} raw=${t.raw} newest=${iso(t.newest)}'
        '${t.error == null ? '' : ' error=${t.error}'}',
      );
    }
    final src = sources;
    b.writeln('sources: ${src.isEmpty ? '-' : src.entries.map((e) => '${e.key}=${e.value}').join(', ')}');
    b.writeln('newest: ${iso(newest)}');
    b.writeln(
      'created=$created filled=$filled alreadyImported=$alreadyImported '
      'skippedOutOfRange=$skippedOutOfRange skippedOwnApp=$skippedOwn skippedDeleted=$skippedDeleted',
    );
    if (watermarkKept) b.writeln('watermark: kept (some types failed)');
    return b.toString().trimRight();
  }
}

class HealthImportResult {
  const HealthImportResult(this.status, {this.count = 0, this.report});
  final HealthImportStatus status;

  /// 새로 만들거나 채운 기록 수.
  final int count;

  /// 어떻게 읽었는지 설명(가져오기를 실제로 시도했을 때만).
  final HealthImportReport? report;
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

  /// 한 항목을 읽는다. 오래된 구간이라 실패하면(과거 기록 권한 없음) 최근 약 30일로 한 번 더 읽는다.
  Future<List<HealthRecord>> _readOne(HealthMetric m, DateTime from, DateTime to) async {
    try {
      return await source.readMetric(m, from, to);
    } catch (_) {
      final limited = to.subtract(const Duration(days: _limitedHistoryDays));
      if (!from.isBefore(limited)) rethrow;
      return source.readMetric(m, limited, to);
    }
  }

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
      // 일부 항목만 허용해도 허용된 항목은 가져온다. 하나도 없을 때만 권한 없음.
      final granted = await source.grantedMetrics();
      final earliest = t.subtract(const Duration(days: _firstImportDays));
      var from = prefs.watermark == null ? earliest : prefs.watermark!.subtract(_overlap);
      if (from.isBefore(earliest)) from = earliest;

      final reports = <HealthTypeReport>[];
      final records = <HealthRecord>[];
      for (final m in healthReadMetrics) {
        if (!granted.contains(m)) {
          reports.add(HealthTypeReport(metric: m, granted: false));
          continue;
        }
        try {
          final rs = await _readOne(m, from, t);
          records.addAll(rs);
          final src = <String, int>{};
          DateTime? newest;
          for (final r in rs) {
            final k = (r.originPackage == null || r.originPackage!.isEmpty) ? 'unknown' : r.originPackage!;
            src[k] = (src[k] ?? 0) + 1;
            if (newest == null || r.time.isAfter(newest)) newest = r.time;
          }
          reports.add(HealthTypeReport(metric: m, granted: true, raw: rs.length, newest: newest, sources: src));
        } catch (e) {
          reports.add(HealthTypeReport(metric: m, granted: true, error: e.runtimeType.toString()));
        }
      }
      HealthImportReport mk({int created = 0, int filled = 0, int already = 0, HealthGroupStats? st, bool kept = false}) =>
          HealthImportReport(
            at: t,
            from: from,
            to: t,
            types: reports,
            created: created,
            filled: filled,
            alreadyImported: already,
            skippedOutOfRange: st?.outOfRange ?? 0,
            skippedOwn: st?.own ?? 0,
            skippedDeleted: st?.tombstoned ?? 0,
            watermarkKept: kept,
          );
      if (granted.isEmpty) {
        return HealthImportResult(HealthImportStatus.noPermission, report: mk());
      }
      if (reports.where((r) => r.granted).every((r) => r.error != null)) {
        return HealthImportResult(HealthImportStatus.failed, report: mk());
      }

      final st = HealthGroupStats();
      final grouped = groupHealthRecords(
        records,
        userId: uid,
        source: source.sourceName,
        tombstones: await body.tombstoneIds(),
        ownPackage: ownPackage,
        stats: st,
      );
      final existing = {for (final m in await body.watchMeasurements().first) m.id: m};
      var created = 0, filled = 0, already = 0;
      for (final m in grouped) {
        final cur = existing[m.id];
        final merged = mergeImported(cur, m);
        if (merged == null) {
          already++;
          continue;
        }
        await body.add(merged);
        cur == null ? created++ : filled++;
      }
      final count = created + filled;

      // 항목 읽기에 실패한 것이 있으면 워터마크를 올리지 않아 다음에 같은 구간을 다시 읽는다.
      final anyFailed = reports.any((r) => r.error != null);
      DateTime? mark = prefs.watermark;
      if (!anyFailed) {
        for (final r in records) {
          if (r.originPackage == ownPackage) continue;
          final rt = r.time.toUtc();
          if (mark == null || rt.isAfter(mark)) mark = rt;
        }
      }
      await prefs
          .copyWith(
            lastRunAt: t,
            watermark: mark,
            lastCount: count,
            lastImportedAt: count > 0 ? t : prefs.lastImportedAt,
          )
          .save();
      return HealthImportResult(
        HealthImportStatus.done,
        count: count,
        report: mk(created: created, filled: filled, already: already, st: st, kept: anyFailed),
      );
    } catch (_) {
      return const HealthImportResult(HealthImportStatus.failed);
    }
  }
}
