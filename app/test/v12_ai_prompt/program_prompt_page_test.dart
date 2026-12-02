import 'package:fitlog/core/api/ai_dto.dart';
import 'package:fitlog/core/api/ai_prompt_dto.dart';
import 'package:fitlog/core/routes.dart';
import 'package:fitlog/data/memory/memory_repositories.dart';
import 'package:fitlog/data/providers.dart';
import 'package:fitlog/features/ai_prompt/ai_prompt_repository.dart';
import 'package:fitlog/features/ai_prompt/program_prompt_page.dart';
import 'package:fitlog/l10n/gen/app_localizations.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

class _Failing extends MemoryAiPromptRepository {
  bool fail = true;
  @override
  Future<ProgramPromptResult> programPrompt(ProgramPromptRequest req) async {
    if (fail) throw Exception('offline');
    return super.programPrompt(req);
  }
}

Future<void> _pump(WidgetTester tester, AiPromptRepository repo, {bool connected = false}) async {
  tester.view.physicalSize = const Size(800, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final ai = MemoryAiConnectionRepository();
  if (connected) {
    // 연결 1개 이상이면 MCP가 기본이다.
    ai.list.add(AiConnection(id: 'c1', clientName: 'Claude', scopes: const ['fitlog.read'], createdAt: DateTime(2026, 11, 1)));
  }
  final router = GoRouter(
    initialLocation: Routes.aiProgramPrompt,
    routes: [
      GoRoute(path: Routes.aiProgramPrompt, builder: (_, _) => const ProgramPromptPage()),
      GoRoute(path: Routes.importJson, builder: (_, _) => const Scaffold(body: Text('stub-import'))),
    ],
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        aiPromptRepositoryProvider.overrideWithValue(repo),
        aiConnectionRepositoryProvider.overrideWithValue(ai),
      ],
      child: MaterialApp.router(
        routerConfig: router,
        localizationsDelegates: [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('ko'),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

void main() {
  testWidgets('연결이 없으면 JSON이 기본이고 요청 본문이 폼에서 만들어진다', (tester) async {
    final repo = MemoryAiPromptRepository();
    await _pump(tester, repo);
    expect(repo.requests.last.mode, 'JSON');
    expect(find.byKey(const Key('aiprompt-include-oneRm')), findsOneWidget);
    expect(find.textContaining('MEMORY PROMPT JSON'), findsOneWidget);

    await tester.tap(find.byKey(const Key('aiprompt-goal-HYPERTROPHY')));
    await tester.tap(find.byKey(const Key('aiprompt-days-4')));
    await tester.tap(find.byKey(const Key('aiprompt-weeks-8')));
    await tester.tap(find.byKey(const Key('aiprompt-avoid-SHOULDER')));
    await tester.pump(const Duration(milliseconds: 100));
    final before = repo.requests.length;
    await tester.pump(const Duration(milliseconds: 500)); // 디바운스는 한 번만 요청
    await tester.pump();
    expect(repo.requests.length, before + 1);
    final j = repo.requests.last.toJson();
    expect(j['goal'], 'HYPERTROPHY');
    expect(j['daysPerWeek'], 4);
    expect(j['weeks'], 8);
    expect(j['minutesPerSession'], 60);
    expect(j['avoid'], ['SHOULDER']);
    expect(j['include'], {'oneRm': true, 'gym': true, 'programs': false});
    expect(find.byKey(const Key('aiprompt-chars')), findsOneWidget);
  });

  testWidgets('AI 연결이 있으면 MCP가 기본이고 내 정보 칩은 숨는다', (tester) async {
    final repo = MemoryAiPromptRepository();
    await _pump(tester, repo, connected: true);
    expect(repo.requests.last.mode, 'MCP');
    expect(find.byKey(const Key('aiprompt-include-oneRm')), findsNothing);
    expect(find.textContaining('make_program'), findsOneWidget);
  });

  testWidgets('복사하면 클립보드와 스낵바', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String?;
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await _pump(tester, MemoryAiPromptRepository());
    await tester.tap(find.byKey(const Key('aiprompt-copy')));
    await tester.pump();
    expect(copied, startsWith('MEMORY PROMPT JSON'));
    expect(find.textContaining('복사했어요'), findsOneWidget);
  });

  testWidgets('오류면 안내와 다시 시도, 복사 비활성', (tester) async {
    final repo = _Failing();
    await _pump(tester, repo);
    expect(find.byKey(const Key('aiprompt-error')), findsOneWidget);
    expect(tester.widget<FilledButton>(find.byKey(const Key('aiprompt-copy'))).onPressed, isNull);
    repo.fail = false;
    await tester.tap(find.byKey(const Key('aiprompt-retry')));
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const Key('aiprompt-error')), findsNothing);
    expect(find.textContaining('MEMORY PROMPT'), findsOneWidget);
  });

  testWidgets('JSON 가져오기 링크', (tester) async {
    await _pump(tester, MemoryAiPromptRepository());
    await tester.scrollUntilVisible(find.byKey(const Key('aiprompt-import-link')), 200, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.byKey(const Key('aiprompt-import-link')));
    await tester.pumpAndSettle();
    expect(find.text('stub-import'), findsOneWidget);
  });
}
