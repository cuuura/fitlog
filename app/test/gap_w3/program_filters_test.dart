import 'package:fitlog/core/api/analysis_dto.dart';
import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/core/api/program_dto.dart';
import 'package:fitlog/core/auth/auth_controller.dart';
import 'package:fitlog/core/clock.dart';
import 'package:fitlog/core/settings/settings_controller.dart';
import 'package:fitlog/data/memory/memory_repositories.dart';
import 'package:fitlog/data/providers.dart';
import 'package:fitlog/features/programs/program_add_sheet.dart';
import 'package:fitlog/features/programs/program_filters.dart';
import 'package:fitlog/features/programs/program_recommend.dart';
import 'package:fitlog/features/session/session_controller.dart'
    show deviceTimezoneProvider;
import 'package:fitlog/l10n/gen/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/fixed_providers.dart';

ProgramSummary _s(String id, {int? weeks, List<String>? equipment}) =>
    ProgramSummary(
      id: id,
      name: 'P-$id',
      builtIn: true,
      dayCount: 3,
      category: 'POWERLIFTING',
      totalWeeks: weeks,
      equipment: equipment,
    );

Program _p(String id, {int? weeks, List<String>? equipment}) => Program(
  id: id,
  name: 'P-$id',
  builtIn: true,
  dayCount: 3,
  category: 'POWERLIFTING',
  totalWeeks: weeks,
  equipment: equipment,
  definition: const {
    'schemaVersion': 1,
    'name': 'x',
    'lifts': <String, Object?>{},
    'days': <Object?>[],
  },
);

Future<void> _pump(
  WidgetTester t, {
  required List<Program> programs,
  List<GymLocation> locations = const [],
  Size size = const Size(800, 1600),
  double scale = 1.0,
}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
  final repo = MemoryProgramRepository();
  for (final p in programs) {
    repo.programs[p.id] = p;
  }
  final loc = MemoryLocationRepository()..items.addAll(locations);
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        authControllerProvider.overrideWith(
          () => FixedAuthStatus(AuthStatus.signedIn),
        ),
        settingsProvider.overrideWith(() => FixedSettings(const Settings())),
        programRepositoryProvider.overrideWithValue(repo),
        locationRepositoryProvider.overrideWithValue(loc),
        planCacheProvider.overrideWithValue(MemoryPlanCache(repo)),
        exerciseRepositoryProvider.overrideWithValue(
          MemoryExerciseRepository(seed: []),
        ),
        sessionRepositoryProvider.overrideWithValue(MemorySessionRepository()),
        scheduledWorkoutRepositoryProvider.overrideWithValue(
          MemoryScheduledWorkoutRepository(),
        ),
        syncServiceProvider.overrideWithValue(NoopSyncService()),
        clockProvider.overrideWithValue(() => DateTime.utc(2026, 11, 30, 3)),
        deviceTimezoneProvider.overrideWithValue(() async => 'Asia/Seoul'),
        recommendInputsProvider.overrideWith(
          (ref) async => throw StateError('no data'),
        ),
      ],
      child: MaterialApp(
        localizationsDelegates: [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('ko'),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: const Scaffold(body: ProgramAddSheet()),
      ),
    ),
  );
  await t.pumpAndSettle();
}

Finder _k(String k) => find.byKey(Key(k));

/// 가로로 스크롤되는 칩 줄이라 화면 밖에 있을 수 있다.
Future<void> _tapChip(WidgetTester t, String key) async {
  await t.ensureVisible(_k(key));
  await t.tap(_k(key));
  await t.pumpAndSettle();
}

void main() {
  group('programDurationMatches', () {
    test('null 은 전부, 경계값 8·9·12·13', () {
      expect(programDurationMatches(_s('a'), null), isTrue);
      expect(programDurationMatches(_s('a'), ProgramDuration.none), isTrue);
      expect(
        programDurationMatches(_s('a', weeks: 8), ProgramDuration.none),
        isFalse,
      );
      expect(
        programDurationMatches(_s('a', weeks: 8), ProgramDuration.upTo8),
        isTrue,
      );
      expect(
        programDurationMatches(_s('a', weeks: 9), ProgramDuration.upTo8),
        isFalse,
      );
      expect(
        programDurationMatches(_s('a', weeks: 9), ProgramDuration.from9To12),
        isTrue,
      );
      expect(
        programDurationMatches(_s('a', weeks: 12), ProgramDuration.from9To12),
        isTrue,
      );
      expect(
        programDurationMatches(_s('a', weeks: 13), ProgramDuration.from9To12),
        isFalse,
      );
      expect(
        programDurationMatches(_s('a', weeks: 13), ProgramDuration.over12),
        isTrue,
      );
      expect(programDurationMatches(_s('a'), ProgramDuration.over12), isFalse);
    });
  });

  group('programAvailableAt', () {
    const gym = GymLocation(
      id: 'g',
      name: '집',
      equipment: ['DUMBBELL', 'BENCH'],
    );
    test('장소 기구의 부분집합이면 가능, 아니면 불가', () {
      expect(programAvailableAt(_s('a', equipment: ['DUMBBELL']), gym), isTrue);
      expect(
        programAvailableAt(_s('a', equipment: ['BENCH', 'DUMBBELL']), gym),
        isTrue,
      );
      expect(
        programAvailableAt(_s('a', equipment: ['BARBELL', 'RACK']), gym),
        isFalse,
      );
      expect(programAvailableAt(_s('a', equipment: const []), gym), isTrue);
    });
    test('장소 없음·장소 기구 비어 있음·서버가 기구를 안 보냄은 가능', () {
      expect(programAvailableAt(_s('a', equipment: ['BARBELL']), null), isTrue);
      expect(
        programAvailableAt(
          _s('a', equipment: ['BARBELL']),
          const GymLocation(id: 'g', name: '집'),
        ),
        isTrue,
      );
      expect(programAvailableAt(_s('a'), gym), isTrue);
    });
  });

  test('ProgramSummary.fromJson 은 equipment 가 없거나 모양이 틀려도 파싱된다', () {
    Map<String, Object?> base() => {
      'id': 'x',
      'name': 'n',
      'builtIn': true,
      'dayCount': 3,
    };
    expect(ProgramSummary.fromJson(base()).equipment, isNull);
    expect(
      ProgramSummary.fromJson({...base(), 'equipment': 'BARBELL'}).equipment,
      isNull,
    );
    expect(
      ProgramSummary.fromJson({
        ...base(),
        'equipment': ['BARBELL', 3, 'RACK'],
      }).equipment,
      ['BARBELL', 'RACK'],
    );
    expect(
      ProgramSummary.fromJson({...base(), 'equipment': <Object?>[]}).equipment,
      isEmpty,
    );
  });

  testWidgets('기간 칩이 totalWeeks 로 목록을 좁힌다', (t) async {
    await _pump(
      t,
      programs: [
        _p('none'),
        _p('w6', weeks: 6),
        _p('w12', weeks: 12),
        _p('w16', weeks: 16),
      ],
    );
    expect(_k('programs-duration-filter'), findsOneWidget);
    for (final id in ['none', 'w6', 'w12', 'w16']) {
      expect(_k('program-$id'), findsOneWidget, reason: id);
    }
    await _tapChip(t, 'programs-duration-upTo8');
    expect(_k('program-w6'), findsOneWidget);
    expect(_k('program-w12'), findsNothing);
    await _tapChip(t, 'programs-duration-from9To12');
    expect(_k('program-w12'), findsOneWidget);
    expect(_k('program-w6'), findsNothing);
    await _tapChip(t, 'programs-duration-over12');
    expect(_k('program-w16'), findsOneWidget);
    expect(_k('program-w12'), findsNothing);
    await _tapChip(t, 'programs-duration-none');
    expect(_k('program-none'), findsOneWidget);
    expect(_k('program-w16'), findsNothing);
    await _tapChip(t, 'programs-duration-none'); // 다시 누르면 해제
    expect(_k('program-w16'), findsOneWidget);
    expect(_k('program-w6'), findsOneWidget);
  });

  testWidgets('장소가 없으면 기구 토글이 안 보인다', (t) async {
    await _pump(
      t,
      programs: [
        _p('a', equipment: ['BARBELL']),
      ],
    );
    expect(_k('programs-filter-location'), findsNothing);
  });

  testWidgets('장소가 있으면 토글이 보이고 켜면 그 장소 기구로 가능한 것만 남는다', (t) async {
    await _pump(
      t,
      programs: [
        _p('db', equipment: ['DUMBBELL']),
        _p('bb', equipment: ['BARBELL', 'RACK']),
        _p('old'), // 옛 서버: 기구 모름 -> 가능
        _p('bw', equipment: const []),
      ],
      locations: const [
        GymLocation(
          id: 'g',
          name: '집',
          isDefault: true,
          equipment: ['DUMBBELL', 'BENCH'],
        ),
      ],
    );
    expect(_k('programs-filter-location'), findsOneWidget);
    expect(find.textContaining('집'), findsWidgets);
    expect(_k('program-bb'), findsOneWidget); // 기본은 꺼짐
    await _tapChip(t, 'programs-filter-location');
    expect(_k('program-bb'), findsNothing);
    expect(_k('program-db'), findsOneWidget);
    expect(_k('program-old'), findsOneWidget);
    expect(_k('program-bw'), findsOneWidget);
    await _tapChip(t, 'programs-filter-location');
    expect(_k('program-bb'), findsOneWidget);
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('360x780 글씨 $scale배: 새 필터 줄이 넘치지 않고 눌린다', (t) async {
      await _pump(
        t,
        size: const Size(360, 780),
        scale: scale,
        programs: [
          _p('db', weeks: 6, equipment: ['DUMBBELL']),
          _p('bb', weeks: 12, equipment: ['BARBELL']),
        ],
        locations: const [
          GymLocation(
            id: 'g',
            name: '우리 집 지하 헬스장',
            isDefault: true,
            equipment: ['DUMBBELL'],
          ),
        ],
      );
      expect(t.takeException(), isNull);
      await _tapChip(t, 'programs-filter-location');
      await _tapChip(t, 'programs-duration-upTo8');
      expect(t.takeException(), isNull);
      expect(_k('program-db'), findsOneWidget);
      expect(_k('program-bb'), findsNothing);
    });
  }
}
