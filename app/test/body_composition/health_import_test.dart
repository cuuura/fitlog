// Health Connect 가져오기(v2.0 body-composition.md §3): 분 단위 묶기, 결정적 UUIDv5, 자기 패키지·묘비 건너뛰기,
// 워터마크(처음 365일·이후 겹침), 1시간 간격, 사용자 수정값 보존.
import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/core/body_fields.dart';
import 'package:fitlog/data/memory/memory_repositories.dart';
import 'package:fitlog/features/health/health_import.dart';
import 'package:fitlog/features/health/health_source.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FakeHealthSource implements HealthSource {
  FakeHealthSource({this.records = const [], this.avail = HealthAvailability.available, this.permitted = true});
  List<HealthRecord> records;
  HealthAvailability avail;
  bool permitted;
  bool grantOnRequest = true;
  bool failRead = false;

  @override
  String get sourceName => 'HEALTH_CONNECT';
  @override
  Future<HealthAvailability> availability() async => avail;
  /// 일부 항목만 허용/읽기 실패시키는 테스트용.
  final denied = <HealthMetric>{};
  final failMetrics = <HealthMetric>{};
  final calls = <({HealthMetric metric, DateTime from, DateTime to})>[];

  /// 체중 읽기 호출만(가져오기 한 번에 하나).
  List<({DateTime from, DateTime to})> get reads => [
    for (final c in calls)
      if (c.metric == HealthMetric.weight) (from: c.from, to: c.to),
  ];

  @override
  Future<bool> hasPermissions() async => (await grantedMetrics()).isNotEmpty;
  @override
  Future<Set<HealthMetric>> grantedMetrics() async => permitted ? {...HealthMetric.values}.difference(denied) : {};
  @override
  Future<bool> requestPermissions() async => permitted = grantOnRequest;
  @override
  Future<List<HealthRecord>> readMetric(HealthMetric metric, DateTime from, DateTime to) async {
    calls.add((metric: metric, from: from, to: to));
    if (failRead || failMetrics.contains(metric)) throw StateError('boom');
    return [
      for (final r in records)
        if (r.metric == metric && !r.time.isBefore(from) && r.time.isBefore(to)) r,
    ];
  }

  bool installOpened = false;
  @override
  Future<void> openInstall() async => installOpened = true;
}

HealthRecord rec(HealthMetric m, double v, DateTime t, {String? origin = 'com.inbody.app'}) =>
    HealthRecord(metric: m, value: v, time: t, originPackage: origin);

void main() {
  const user = 'user-1';
  final t0 = DateTime.utc(2026, 11, 30, 0, 12, 20);

  group('UUIDv5 · 묶기', () {
    test('같은 입력은 같은 id, 사용자·출처·분이 다르면 다른 id, 버전 5', () {
      final a = healthRecordId(user, 'HEALTH_CONNECT', DateTime.utc(2026, 11, 30, 0, 12));
      expect(a, healthRecordId(user, 'HEALTH_CONNECT', DateTime.utc(2026, 11, 30, 0, 12, 59)), reason: '초는 잘린다');
      expect(a, isNot(healthRecordId('user-2', 'HEALTH_CONNECT', DateTime.utc(2026, 11, 30, 0, 12))));
      expect(a, isNot(healthRecordId(user, 'HEALTHKIT', DateTime.utc(2026, 11, 30, 0, 12))));
      expect(a, isNot(healthRecordId(user, 'HEALTH_CONNECT', DateTime.utc(2026, 11, 30, 0, 13))));
      expect(a[14], '5', reason: 'UUID 버전 nibble');
      expect(RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-5[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$').hasMatch(a), isTrue);
    });

    test('분 ISO 형식과 externalKey', () {
      expect(healthMinuteIso(DateTime.utc(2026, 1, 2, 3, 4, 59)), '2026-01-02T03:04Z');
      expect(healthMinuteIso(DateTime.parse('2026-11-30T09:12:30+09:00')), '2026-11-30T00:12Z');
      expect(healthExternalKey('HEALTH_CONNECT', t0), 'HEALTH_CONNECT:2026-11-30T00:12Z');
    });

    test('같은 분의 값은 한 기록으로 묶이고 다른 분은 따로', () {
      final out = groupHealthRecords(
        [
          rec(HealthMetric.weight, 72.3, t0),
          rec(HealthMetric.bodyFat, 18.5, t0.add(const Duration(seconds: 10))),
          rec(HealthMetric.leanBodyMass, 58.9, t0.add(const Duration(seconds: 30))),
          rec(HealthMetric.bodyWater, 43.2, t0.add(const Duration(seconds: 35))),
          rec(HealthMetric.bmr, 1612, t0.add(const Duration(seconds: 39))),
          rec(HealthMetric.weight, 71.8, DateTime.utc(2026, 12, 1, 8, 0, 5)),
        ],
        userId: user,
        source: 'HEALTH_CONNECT',
      );
      expect(out, hasLength(2));
      final first = out.first;
      expect(first.measuredAt, DateTime.utc(2026, 11, 30, 0, 12));
      expect(first.weightKg, 72.3);
      expect(first.bodyFatPct, 18.5);
      expect(first.leanBodyMassKg, 58.9);
      expect(first.totalBodyWaterKg, 43.2);
      expect(first.bmrKcal, 1612);
      expect(first.source, MeasurementSource.HEALTH_CONNECT);
      expect(first.externalKey, 'HEALTH_CONNECT:2026-11-30T00:12Z');
      expect(first.id, healthRecordId(user, 'HEALTH_CONNECT', DateTime.utc(2026, 11, 30, 0, 12)));
      expect(out.last.weightKg, 71.8);
      expect(out.last.bodyFatPct, isNull);
    });

    test('같은 분 같은 항목이 둘이면 더 늦은 값, 범위 밖 값은 버린다', () {
      final out = groupHealthRecords(
        [
          rec(HealthMetric.weight, 70, t0),
          rec(HealthMetric.weight, 71, t0.add(const Duration(seconds: 20))),
          rec(HealthMetric.bodyFat, 99, t0), // 범위 밖(3~60)
          rec(HealthMetric.bodyWater, 1, t0), // 범위 밖(5~100)
        ],
        userId: user,
        source: 'HEALTH_CONNECT',
      );
      expect(out.single.weightKg, 71);
      expect(out.single.bodyFatPct, isNull);
      expect(out.single.totalBodyWaterKg, isNull);
    });

    test('우리 앱이 쓴 값과 묘비 id 는 건너뛴다', () {
      final id = healthRecordId(user, 'HEALTH_CONNECT', DateTime.utc(2026, 11, 30, 0, 12));
      final out = groupHealthRecords(
        [
          rec(HealthMetric.weight, 70, t0, origin: ownHealthPackage),
          rec(HealthMetric.weight, 71, t0.add(const Duration(minutes: 5))),
          rec(HealthMetric.weight, 72, t0.add(const Duration(minutes: 10)), origin: null),
        ],
        userId: user,
        source: 'HEALTH_CONNECT',
        tombstones: {healthRecordId(user, 'HEALTH_CONNECT', DateTime.utc(2026, 11, 30, 0, 17))},
      );
      expect(out.map((m) => m.weightKg), [72], reason: '우리 패키지·묘비 제외, origin 모르면 포함');
      expect(out.single.id, isNot(id));
    });
  });

  group('mergeImported', () {
    test('없던 기록은 그대로, 있던 기록은 빈 항목만 채우고 사용자 값은 지킨다', () {
      final inc = groupHealthRecords(
        [rec(HealthMetric.weight, 70, t0), rec(HealthMetric.bodyFat, 20, t0)],
        userId: user,
        source: 'HEALTH_CONNECT',
      ).single;
      expect(mergeImported(null, inc), same(inc));
      final edited = bodyMeasurementFrom(
        id: inc.id,
        measuredAt: inc.measuredAt,
        values: {BodyField.weight: 69.5},
        source: MeasurementSource.HEALTH_CONNECT,
      );
      final merged = mergeImported(edited, inc)!;
      expect(merged.weightKg, 69.5, reason: '고친 값 유지');
      expect(merged.bodyFatPct, 20, reason: '빈 항목은 채움');
      expect(mergeImported(merged, inc), isNull, reason: '더 채울 게 없으면 null');
    });
  });

  group('HealthImportService', () {
    late MemoryBodyRepository body;
    late FakeHealthSource src;
    late DateTime now;
    late HealthImportService svc;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      body = MemoryBodyRepository();
      src = FakeHealthSource();
      now = DateTime.utc(2026, 12, 2, 3, 0);
      svc = HealthImportService(source: src, body: body, userId: () => user, now: () => now);
    });

    Future<void> enable() => const HealthPrefs(enabled: true).save();

    test('처음에는 최근 365일을 읽고 워터마크·개수를 저장한다', () async {
      src.records = [
        rec(HealthMetric.weight, 70, DateTime.utc(2026, 1, 5, 1, 0)),
        rec(HealthMetric.bodyFat, 19, DateTime.utc(2026, 1, 5, 1, 0)),
        rec(HealthMetric.weight, 69, DateTime.utc(2024, 1, 5, 1, 0)), // 365일 밖
        rec(HealthMetric.weight, 68, DateTime.utc(2026, 11, 30, 0, 12)),
      ];
      final r = await svc.importNow(force: true);
      expect(r.status, HealthImportStatus.done);
      expect(r.count, 2);
      expect(src.reads.single.from, now.subtract(const Duration(days: 365)));
      final list = await body.watchMeasurements().first;
      expect(list.map((m) => m.weightKg), [68, 70]);
      final p = await HealthPrefs.load();
      expect(p.watermark, DateTime.utc(2026, 11, 30, 0, 12));
      expect(p.lastCount, 2);
      expect(p.lastImportedAt, now);
    });

    test('두 번째는 워터마크 7일 전부터 읽고, 같은 id 로 upsert 라 중복이 없다', () async {
      src.records = [rec(HealthMetric.weight, 70, DateTime.utc(2026, 11, 30, 0, 12))];
      await svc.importNow(force: true);
      now = now.add(const Duration(hours: 2));
      src.records = [...src.records, rec(HealthMetric.weight, 69, DateTime.utc(2026, 12, 1, 22, 0))];
      final r = await svc.importNow(force: true);
      expect(src.reads.last.from, DateTime.utc(2026, 11, 30, 0, 12).subtract(const Duration(days: 7)));
      expect(r.count, 1, reason: '이미 있는 기록은 새로 세지 않는다');
      expect(await body.watchMeasurements().first, hasLength(2));
    });

    test('지운 기록(묘비)은 다시 살리지 않는다', () async {
      src.records = [rec(HealthMetric.weight, 70, DateTime.utc(2026, 11, 30, 0, 12))];
      await svc.importNow(force: true);
      final id = (await body.watchMeasurements().first).single.id;
      await body.delete(id);
      now = now.add(const Duration(hours: 2));
      final r = await svc.importNow(force: true);
      expect(r.count, 0);
      expect(await body.watchMeasurements().first, isEmpty);
    });

    test('자동 실행은 켜 둔 때만, 마지막 실행 후 1시간이 지나야 한다', () async {
      src.records = [rec(HealthMetric.weight, 70, DateTime.utc(2026, 11, 30, 0, 12))];
      expect((await svc.importNow()).status, HealthImportStatus.skippedRecently, reason: '꺼져 있음');
      await enable();
      expect((await svc.importNow()).status, HealthImportStatus.done);
      now = now.add(const Duration(minutes: 59));
      expect((await svc.importNow()).status, HealthImportStatus.skippedRecently);
      now = now.add(const Duration(minutes: 2));
      expect((await svc.importNow()).status, HealthImportStatus.done);
      expect(src.reads, hasLength(2));
    });

    test('권한 없음·미지원·읽기 실패는 워터마크를 올리지 않는다', () async {
      src.records = [rec(HealthMetric.weight, 70, DateTime.utc(2026, 11, 30, 0, 12))];
      src.permitted = false;
      expect((await svc.importNow(force: true)).status, HealthImportStatus.noPermission);
      src.permitted = true;
      src.avail = HealthAvailability.unavailable;
      expect((await svc.importNow(force: true)).status, HealthImportStatus.unavailable);
      src.avail = HealthAvailability.available;
      src.failRead = true;
      expect((await svc.importNow(force: true)).status, HealthImportStatus.failed);
      expect((await HealthPrefs.load()).watermark, isNull);
      expect(await body.watchMeasurements().first, isEmpty);
    });

    test('사용자 id 가 아직 없으면 가져오지 않는다', () async {
      final s = HealthImportService(source: src, body: body, userId: () => '', now: () => now);
      expect((await s.importNow(force: true)).status, HealthImportStatus.failed);
      expect(src.calls, isEmpty);
    });

    test('일부 항목만 허용해도 허용된 항목은 가져온다(권한 없음으로 끝내지 않는다)', () async {
      src.denied.addAll({HealthMetric.bmr, HealthMetric.bodyWater});
      src.records = [
        rec(HealthMetric.weight, 70, DateTime.utc(2026, 11, 30, 0, 12)),
        rec(HealthMetric.bmr, 1600, DateTime.utc(2026, 11, 30, 0, 12)),
      ];
      final r = await svc.importNow(force: true);
      expect(r.status, HealthImportStatus.done);
      expect(r.count, 1);
      expect(r.report!.missingPermission, [HealthMetric.bodyWater, HealthMetric.bmr]);
      expect((await body.watchMeasurements().first).single.bmrKcal, isNull);
      // 하나도 허용 안 됐을 때만 noPermission(보고서에는 모두 권한 없음).
      src.denied.addAll(HealthMetric.values);
      final r2 = await svc.importNow(force: true);
      expect(r2.status, HealthImportStatus.noPermission);
      expect(r2.report!.anyGranted, isFalse);
    });

    test('한 항목 읽기가 실패해도 나머지는 가져오고, 워터마크는 올리지 않는다', () async {
      src.failMetrics.add(HealthMetric.bodyFat);
      src.records = [
        rec(HealthMetric.weight, 70, DateTime.utc(2026, 11, 30, 0, 12)),
        rec(HealthMetric.bodyFat, 19, DateTime.utc(2026, 11, 30, 0, 12)),
      ];
      final r = await svc.importNow(force: true);
      expect(r.status, HealthImportStatus.done);
      expect(r.count, 1);
      expect(r.report!.failed, [HealthMetric.bodyFat]);
      expect(r.report!.watermarkKept, isTrue);
      expect((await HealthPrefs.load()).watermark, isNull);
    });

    test('과거 기록 권한이 없어 365일 읽기가 실패하면 최근 29일로 다시 읽는다', () async {
      final recent = DateTime.utc(2026, 11, 30, 0, 12);
      src.records = [rec(HealthMetric.weight, 70, recent)];
      var first = true;
      final guarded = _LimitedHistory(src, onFirst: () => first, markUsed: () => first = false);
      final s = HealthImportService(source: guarded, body: body, userId: () => user, now: () => now);
      final r = await s.importNow(force: true);
      expect(r.status, HealthImportStatus.done);
      expect(r.count, 1);
    });

    test('늦게 채워진 값: 워터마크보다 6일 앞선 값도 다시 읽는다', () async {
      src.records = [rec(HealthMetric.weight, 70, DateTime.utc(2026, 11, 30, 0, 12))];
      await svc.importNow(force: true);
      now = now.add(const Duration(hours: 2));
      src.records = [...src.records, rec(HealthMetric.weight, 69, DateTime.utc(2026, 11, 24, 3, 0))];
      final r = await svc.importNow(force: true);
      expect(r.count, 1);
      expect(await body.watchMeasurements().first, hasLength(2));
    });

    test('보고서: 항목별 개수·쓴 앱·가장 최근·새로/이미/건너뜀', () async {
      final tm = DateTime.utc(2026, 11, 30, 0, 12);
      src.records = [
        rec(HealthMetric.weight, 70, tm, origin: 'com.sec.android.app.shealth'),
        rec(HealthMetric.bodyFat, 19, tm.add(const Duration(seconds: 5)), origin: 'com.sec.android.app.shealth'),
        rec(HealthMetric.weight, 500, DateTime.utc(2026, 11, 29, 1, 0), origin: 'com.inbody.app'), // 범위 밖
        rec(HealthMetric.weight, 71, DateTime.utc(2026, 11, 28, 1, 0), origin: ownHealthPackage), // 이 앱
      ];
      final r1 = await svc.importNow(force: true);
      final rep = r1.report!;
      expect(rep.types.firstWhere((t) => t.metric == HealthMetric.weight).raw, 3);
      expect(rep.types.firstWhere((t) => t.metric == HealthMetric.bodyFat).raw, 1);
      expect(rep.types.firstWhere((t) => t.metric == HealthMetric.bmr).raw, 0);
      expect(rep.rawTotal, 4);
      expect(rep.sources, {'com.sec.android.app.shealth': 2, 'com.inbody.app': 1, ownHealthPackage: 1});
      expect(rep.newest, tm.add(const Duration(seconds: 5)));
      expect(rep.created, 1);
      expect(rep.alreadyImported, 0);
      expect(rep.skippedOutOfRange, 1);
      expect(rep.skippedOwn, 1);
      now = now.add(const Duration(hours: 2));
      final r2 = await svc.importNow(force: true);
      expect(r2.report!.created, 0);
      expect(r2.report!.alreadyImported, 1);
    });

    test('0건: 보고서에 원시 값 0개, 진단 글에는 개수·패키지·시각만', () async {
      final r = await svc.importNow(force: true);
      expect(r.status, HealthImportStatus.done);
      expect(r.report!.rawTotal, 0);
      final txt = r.report!.toDiagnosticText();
      expect(txt, contains('weight: permission=yes raw=0'));
      expect(txt, contains('sources: -'));
      expect(txt, contains('created=0'));
      expect(txt, isNot(contains(user)));
    });

    test('쓴 앱 패키지 구분', () {
      expect(healthOriginOf('com.sec.android.app.shealth'), HealthOrigin.samsungHealth);
      expect(healthOriginOf('com.inbody.inbodyapp'), HealthOrigin.inbody);
      expect(healthOriginOf('com.google.android.apps.fitness'), HealthOrigin.googleFit);
      expect(healthOriginOf(ownHealthPackage), HealthOrigin.ownApp);
      expect(healthOriginOf(null), HealthOrigin.unknown);
      expect(healthOriginOf('x.y'), HealthOrigin.other);
    });
  });
}

/// 오래된 구간(30일 넘게 과거)을 읽으면 실패하는 출처(과거 기록 권한 없음).
class _LimitedHistory implements HealthSource {
  _LimitedHistory(this.inner, {required this.onFirst, required this.markUsed});
  final FakeHealthSource inner;
  final bool Function() onFirst;
  final void Function() markUsed;
  @override
  String get sourceName => inner.sourceName;
  @override
  Future<HealthAvailability> availability() => inner.availability();
  @override
  Future<bool> hasPermissions() => inner.hasPermissions();
  @override
  Future<Set<HealthMetric>> grantedMetrics() => inner.grantedMetrics();
  @override
  Future<bool> requestPermissions() => inner.requestPermissions();
  @override
  Future<void> openInstall() => inner.openInstall();
  @override
  Future<List<HealthRecord>> readMetric(HealthMetric metric, DateTime from, DateTime to) {
    if (to.difference(from) > const Duration(days: 30)) throw StateError('too old');
    return inner.readMetric(metric, from, to);
  }
}
