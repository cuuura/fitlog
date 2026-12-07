// 휴식 타이머 큰 화면: 220dp 링 + 아주 큰 남은 시간 + -30초/+30초/건너뛰기. 휴식이 끝나면 스스로 닫힌다.
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/clock.dart';
import '../../l10n/gen/app_localizations.dart';
import 'rest_ring.dart';
import 'rest_timer_bar.dart' show formatRestRemaining;
import 'rest_timer_controller.dart';

Future<void> showRestTimerSheet(BuildContext context, {String? nextText}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => RestTimerSheet(nextText: nextText),
  );
}

class RestTimerSheet extends ConsumerStatefulWidget {
  const RestTimerSheet({super.key, this.nextText});
  final String? nextText;

  @override
  ConsumerState<RestTimerSheet> createState() => _RestTimerSheetState();
}

class _RestTimerSheetState extends ConsumerState<RestTimerSheet> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (mounted && ref.read(restTimerProvider).running) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(restTimerProvider.select((s) => s.running), (prev, running) {
      if (!running) Navigator.of(context).maybePop();
    });
    final s = ref.watch(restTimerProvider);
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final now = ref.read(clockProvider)();
    final ctrl = ref.read(restTimerProvider.notifier);
    final warning = s.inWarning(now);
    final pulseOn = !warning || (now.millisecondsSinceEpoch ~/ 500).isEven;
    final color = warning ? scheme.error : scheme.primary;

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (s.label != null && s.label!.isNotEmpty)
              Text(s.label!, style: text.titleMedium, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis),
            const SizedBox(height: 12),
            AnimatedOpacity(
              opacity: pulseOn ? 1 : 0.5,
              duration: const Duration(milliseconds: 150),
              child: RestRing(
                key: const Key('restSheetRing'),
                size: 220,
                strokeWidth: 12,
                fraction: s.running ? 1 - s.progress(now) : 0,
                color: color,
                trackColor: scheme.surfaceContainerHighest,
                child: Text(
                  formatRestRemaining(s.remaining(now)),
                  key: const Key('restSheetRemaining'),
                  style: text.displayLarge?.copyWith(
                    fontSize: 64,
                    fontWeight: FontWeight.bold,
                    fontFeatures: const [FontFeature.tabularFigures()],
                    color: warning ? scheme.error : scheme.onSurface,
                  ),
                ),
              ),
            ),
            if (widget.nextText != null && widget.nextText!.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                widget.nextText!,
                key: const Key('restSheetNext'),
                style: text.bodyLarge?.copyWith(fontWeight: FontWeight.w600),
                textAlign: TextAlign.center,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
              ),
            ],
            const SizedBox(height: 20),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton(
                  key: const Key('restSheetMinus'),
                  onPressed: () => ctrl.addSeconds(-30),
                  child: Text(l10n.revARestMinus(30)),
                ),
                OutlinedButton(
                  key: const Key('restSheetPlus'),
                  onPressed: () => ctrl.addSeconds(30),
                  child: Text(l10n.timerAddSeconds(30)),
                ),
                FilledButton(
                  key: const Key('restSheetSkip'),
                  onPressed: ctrl.stop,
                  child: Text(l10n.timerSkip),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
