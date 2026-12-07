// B3 소유. 세션 화면 하단에 붙이는 휴식 타이머 막대: 원형 카운트다운 링 안에 남은 시간(누르면 큰 화면), +30초, 건너뛰기.
// 휴식이 아닐 때는 진행 중 세션이면 "세트 진행 중 00:42" 띠를 보여 준다.
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/dto.dart' show Session;
import '../../core/clock.dart';
import '../../l10n/gen/app_localizations.dart';
import '../session/session_controller.dart' show activeSessionProvider;
import 'rest_ring.dart';
import 'rest_timer_controller.dart';
import 'rest_timer_sheet.dart';

String formatRestRemaining(Duration d) {
  // 올림해서 "00:00"이 남은 시간 0.4초 동안 보이지 않게 한다.
  final secs = (d.inMilliseconds / 1000).ceil();
  final mm = (secs ~/ 60).toString().padLeft(2, '0');
  final ss = (secs % 60).toString().padLeft(2, '0');
  return '$mm:$ss';
}

/// 현재 세트가 진행된 시간. 기준(마지막 휴식 종료·마지막 세트 완료)이 없으면 null.
Duration? currentSetElapsed(RestTimerState r, Session s, DateTime now) {
  DateTime? lastDone;
  for (final e in s.exercises) {
    for (final w in e.sets) {
      final c = w.completedAt;
      if (c != null && (lastDone == null || c.isAfter(lastDone))) lastDone = c;
    }
  }
  final at = r.setStartedAt(
    sessionStartedAt: s.startedAt,
    lastSetCompletedAt: lastDone,
  );
  if (at == null) return null;
  final d = now.difference(at);
  return d.isNegative ? Duration.zero : d;
}

class RestTimerBar extends ConsumerStatefulWidget {
  const RestTimerBar({super.key, this.nextText});

  /// 휴식 중에 보여줄 "다음 세트" 안내(없으면 생략).
  final String? nextText;
  @override
  ConsumerState<RestTimerBar> createState() => _RestTimerBarState();
}

class _RestTimerBarState extends ConsumerState<RestTimerBar> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (!mounted) return;
      // 휴식 중이면 매번, 세트 진행 띠는 초가 바뀔 때만 다시 그린다.
      if (ref.read(restTimerProvider).running || DateTime.now().millisecond < 250) {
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
    final s = ref.watch(restTimerProvider);
    if (!s.running) return _SetElapsedStrip(state: s);
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final now = ref.read(clockProvider)();
    final left = s.remaining(now);
    final ctrl = ref.read(restTimerProvider.notifier);

    final warning = s.inWarning(now);
    final pulseOn = !warning || (now.millisecondsSinceEpoch ~/ 500).isEven;
    final timeText = Text(
      formatRestRemaining(left),
      key: const Key('restTimerRemaining'),
      style: Theme.of(context).textTheme.headlineMedium?.copyWith(
        fontWeight: FontWeight.bold,
        fontFeatures: const [FontFeature.tabularFigures()],
        color: warning ? scheme.error : scheme.onSecondaryContainer,
      ),
    );
    final ring = AnimatedOpacity(
      key: const Key('restTimerPulse'),
      opacity: pulseOn ? 1 : 0.5,
      duration: const Duration(milliseconds: 150),
      child: InkResponse(
        key: const Key('restTimerOpen'),
        onTap: () => showRestTimerSheet(context, nextText: widget.nextText),
        radius: 52,
        child: RestRing(
          key: const Key('restTimerProgress'),
          size: 96,
          strokeWidth: 8,
          fraction: 1 - s.progress(now),
          color: warning ? scheme.error : scheme.primary,
          trackColor: scheme.onSecondaryContainer.withValues(alpha: 0.15),
          child: timeText,
        ),
      ),
    );

    return Material(
      color: scheme.secondaryContainer,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
          child: Row(
            children: [
              ring,
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (s.label != null && s.label!.isNotEmpty)
                      Text(
                        s.label!,
                        style: Theme.of(context).textTheme.labelMedium,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    if (widget.nextText != null && widget.nextText!.isNotEmpty)
                      Text(
                        widget.nextText!,
                        key: const Key('restTimerNext'),
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: scheme.onSecondaryContainer,
                          fontWeight: FontWeight.w600,
                        ),
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 4),
              IntrinsicWidth(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    OutlinedButton(
                      key: const Key('restTimerPlus'),
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                      ),
                      onPressed: () => ctrl.addSeconds(30),
                      child: Text(l10n.timerAddSeconds(30)),
                    ),
                    const SizedBox(height: 4),
                    FilledButton.tonal(
                      key: const Key('restTimerSkip'),
                      style: FilledButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                      ),
                      onPressed: ctrl.stop,
                      child: Text(l10n.timerSkip),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 휴식이 아닐 때 진행 중 세션이면 "세트 진행 중 00:42"(마지막 휴식이 끝난 뒤, 휴식이 없었으면 마지막 세트 완료 뒤).
class _SetElapsedStrip extends ConsumerWidget {
  const _SetElapsedStrip({required this.state});
  final RestTimerState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(activeSessionProvider).value;
    if (session == null) return const SizedBox.shrink();
    final d = currentSetElapsed(state, session, ref.read(clockProvider)());
    if (d == null) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.secondaryContainer,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.timer_outlined,
                size: 18,
                color: scheme.onSecondaryContainer,
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  AppLocalizations.of(context)
                      .revASetElapsed(formatRestRemaining(d)),
                  key: const Key('setElapsedText'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    color: scheme.onSecondaryContainer,
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
