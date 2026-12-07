import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/dto.dart';
import '../../core/clock.dart';
import '../../core/routes.dart';
import '../../core/theme.dart';
import '../../l10n/gen/app_localizations.dart';
import '../exercise_picker/exercise_labels.dart';
import '../rest_timer/rest_ring.dart';
import '../rest_timer/rest_timer_bar.dart' show currentSetElapsed, formatRestRemaining;
import '../rest_timer/rest_timer_controller.dart';
import '../session/session_controller.dart';
import '../trainer/trainer_providers.dart' show trainerEnabledProvider;
import '../web/web_mode.dart';
import '../web/web_shell.dart';

/// 하단 4탭(오늘·기록·프로그램·나) 셸. 진행 중 세션이 있으면 내비 위에 미니바를 붙인다.
///
/// 웹([isWebProvider])에서는 5개 목적지의 웹 셸([WebShell])을 대신 보인다.
class AppShell extends ConsumerWidget {
  const AppShell({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(isWebProvider)) return WebShell(navigationShell: navigationShell);
    final l = AppLocalizations.of(context);
    final trainer = ref.watch(trainerEnabledProvider); // v2.0: 트레이너 모드면 오른쪽 끝에 '회원' 탭
    return Scaffold(
      body: navigationShell,
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const ActiveSessionMiniBar(),
          NavigationBar(
            key: const Key('app-nav'),
            selectedIndex: navigationShell.currentIndex.clamp(0, trainer ? 4 : 3),
            onDestinationSelected: (i) => navigationShell.goBranch(i, initialLocation: i == navigationShell.currentIndex),
            destinations: [
              NavigationDestination(
                key: const Key('nav-today'),
                icon: const Icon(Icons.today_outlined),
                selectedIcon: const Icon(Icons.today),
                label: l.shellNavToday,
              ),
              NavigationDestination(
                key: const Key('nav-history'),
                icon: const Icon(Icons.history),
                label: l.shellNavHistory,
              ),
              NavigationDestination(
                key: const Key('nav-programs'),
                icon: const Icon(Icons.view_list_outlined),
                selectedIcon: const Icon(Icons.view_list),
                label: l.shellNavPrograms,
              ),
              NavigationDestination(
                key: const Key('nav-me'),
                icon: const Icon(Icons.person_outline),
                selectedIcon: const Icon(Icons.person),
                label: l.shellNavMe,
              ),
              if (trainer)
                NavigationDestination(
                  key: const Key('nav-members'),
                  icon: const Icon(Icons.groups_outlined),
                  selectedIcon: const Icon(Icons.groups),
                  label: l.trainerNavMembers,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// "진행 중 · 벤치 프레스 3/8세트 · 휴식 1:12". 누르면 진행 중 세션 화면.
class ActiveSessionMiniBar extends ConsumerStatefulWidget {
  const ActiveSessionMiniBar({super.key});

  @override
  ConsumerState<ActiveSessionMiniBar> createState() => _ActiveSessionMiniBarState();
}

class _ActiveSessionMiniBarState extends ConsumerState<ActiveSessionMiniBar> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (mounted && (ref.read(restTimerProvider).running || ref.read(activeSessionProvider).value != null)) {
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(activeSessionProvider).value;
    if (session == null) return const SizedBox.shrink();
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final names = ref.watch(exerciseMapProvider).value ?? const <String, Exercise>{};
    final rest = ref.watch(restTimerProvider);

    final total = session.exercises.fold<int>(0, (a, e) => a + e.sets.length);
    final done = session.exercises.fold<int>(0, (a, e) => a + e.sets.where((s) => s.completedAt != null).length);
    SessionExercise? current;
    for (final e in session.exercises) {
      if (e.sets.any((s) => s.completedAt == null)) {
        current = e;
        break;
      }
    }
    current ??= session.exercises.isEmpty ? null : session.exercises.last;
    final ex = current == null ? null : names[current.exerciseId];
    final name = ex == null ? '' : exerciseDisplayName(context, ex);

    final text = name.isEmpty
        ? l.shellMiniActive('', done, total).replaceAll('  ', ' ')
        : l.shellMiniActive(name, done, total);
    final now = ref.read(clockProvider)();
    final left = rest.running ? rest.remaining(now) : Duration.zero;
    final resting = rest.running && left > Duration.zero;
    final warning = resting && rest.inWarning(now);
    final setElapsed = resting ? null : currentSetElapsed(rest, session, now);
    final scheme = Theme.of(context).colorScheme;
    final timeColor = warning ? scheme.error : c.accentStrong;
    final tabular = const [FontFeature.tabularFigures()];
    final restText = resting ? l.shellMiniRest(_mmss(left)) : null;
    final elapsedText = setElapsed == null ? null : l.revASetElapsed(formatRestRemaining(setElapsed));
    return Material(
      color: c.accentSoft,
      child: InkWell(
        key: const Key('active-mini-bar'),
        onTap: () => context.push(Routes.session),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: resting ? 60 : 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                Icon(Icons.fitness_center, size: 18, color: c.accentStrong),
                const SizedBox(width: 10),
                Expanded(
                  child: Semantics(
                    label: '${l.shellMiniOpen}. $text${restText != null ? ' · $restText' : ''}${elapsedText != null ? ' · $elapsedText' : ''}',
                    excludeSemantics: true,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          text,
                          key: const Key('mini-status'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontWeight: FontWeight.w600, fontSize: resting ? 12 : 14, color: c.accentStrong),
                        ),
                        if (elapsedText != null)
                          Text(
                            elapsedText,
                            key: const Key('mini-set-elapsed'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14, color: c.accentStrong, fontFeatures: tabular),
                          ),
                      ],
                    ),
                  ),
                ),
                if (resting) ...[
                  const SizedBox(width: 8),
                  RestRing(
                    key: const Key('mini-rest-ring'),
                    size: 32,
                    strokeWidth: 4,
                    fraction: 1 - rest.progress(now),
                    color: timeColor,
                    trackColor: c.accentStrong.withValues(alpha: 0.15),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    _mmss(left),
                    key: const Key('mini-rest-time'),
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: timeColor,
                      fontFeatures: tabular,
                    ),
                  ),
                ],
                Icon(Icons.chevron_right, color: c.accentStrong),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static String _mmss(Duration d) => formatRestRemaining(d).replaceFirst(RegExp(r'^0'), '');
}
