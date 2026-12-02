// '한 종목씩' 보기: 현재 종목 카드 하나를 PageView로 보여 주고, 위에 진행 줄, 아래에 이전/다음 버튼을 둔다.
// 마지막 세트를 끝내도 자동으로 넘기지 않고 '다음 종목' 버튼만 강조한다.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/dto.dart';
import '../../core/theme.dart';
import '../../l10n/gen/app_localizations.dart';
import '../exercise_picker/exercise_labels.dart';
import 'current_set.dart';
import 'fatigue_banner.dart';

class OneExerciseView extends ConsumerStatefulWidget {
  const OneExerciseView({
    super.key,
    required this.session,
    required this.exercises,
    required this.cardBuilder,
    required this.onAdd,
  });
  final Session session;
  final Map<String, Exercise> exercises;

  /// 기존 종목 카드를 그려 주는 함수(순서 변경 손잡이 없이).
  final Widget Function(BuildContext context, SessionExercise se, int index) cardBuilder;
  final VoidCallback onAdd;

  @override
  ConsumerState<OneExerciseView> createState() => _OneExerciseViewState();
}

class _OneExerciseViewState extends ConsumerState<OneExerciseView> {
  late final PageController _pc;
  int _index = 0;

  List<SessionExercise> get _list => widget.session.exercises;

  @override
  void initState() {
    super.initState();
    final cur = currentSetOf(widget.session);
    final i = cur == null ? 0 : _list.indexWhere((e) => e.id == cur.se.id);
    _index = i < 0 ? 0 : i;
    _pc = PageController(initialPage: _index);
  }

  @override
  void didUpdateWidget(covariant OneExerciseView old) {
    super.didUpdateWidget(old);
    final n = _list.length;
    var target = _index;
    if (n > old.session.exercises.length) {
      target = n - 1; // 새로 추가한 종목으로 이동
    } else if (target >= n) {
      target = n - 1;
    }
    if (target < 0) target = 0;
    if (target != _index) {
      _index = target;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _pc.hasClients) _pc.jumpToPage(_index);
      });
    }
  }

  @override
  void dispose() {
    _pc.dispose();
    super.dispose();
  }

  void _go(int i) {
    if (i < 0 || i >= _list.length) return;
    _pc.animateToPage(i, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final colors = AppColors.of(context);
    final session = widget.session;
    final n = _list.length;
    if (n == 0) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
        children: [
          Padding(
            padding: const EdgeInsets.all(32),
            child: Center(child: Text(l.sessionEmptyExercises)),
          ),
          OutlinedButton.icon(
            key: const Key('add-exercise'),
            icon: const Icon(Icons.add),
            label: Text(l.sessionAddExercise),
            onPressed: widget.onAdd,
          ),
        ],
      );
    }
    final i = _index.clamp(0, n - 1);
    final se = _list[i];
    final ex = widget.exercises[se.exerciseId];
    final name = ex == null ? '…' : exerciseDisplayName(context, ex);
    final p = exerciseProgress(se);
    final finished = p.total > 0 && p.done == p.total;
    final hasNext = i + 1 < n;
    const btnSize = Size.fromHeight(48);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 4, 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '${l.sessionExPosition(i + 1, n)} · $name',
                  key: const Key('session-ex-position'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
              IconButton(
                key: const Key('add-exercise'),
                tooltip: l.sessionAddExercise,
                icon: const Icon(Icons.add),
                onPressed: widget.onAdd,
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: LinearProgressIndicator(
              key: const Key('session-ex-bar'),
              value: (i + 1) / n,
              minHeight: 4,
              backgroundColor: colors.surface2,
              color: colors.fg2,
            ),
          ),
        ),
        Expanded(
          child: PageView.builder(
            key: const Key('session-ex-pages'),
            controller: _pc,
            itemCount: n,
            onPageChanged: (v) => setState(() => _index = v),
            itemBuilder: (context, k) => SingleChildScrollView(
              key: PageStorageKey('single-${_list[k].id}'),
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
              child: Column(
                children: [
                  if (session.isProgram) DeloadBanner(session: session),
                  widget.cardBuilder(context, _list[k], k),
                ],
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  key: const Key('session-prev-ex'),
                  style: OutlinedButton.styleFrom(minimumSize: btnSize),
                  onPressed: i > 0 ? () => _go(i - 1) : null,
                  child: Text(l.sessionPrevEx, maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: finished && hasNext
                    ? FilledButton(
                        key: const Key('session-next-ex'),
                        style: FilledButton.styleFrom(minimumSize: btnSize),
                        onPressed: () => _go(i + 1),
                        child: Text(l.sessionNextEx, maxLines: 1, overflow: TextOverflow.ellipsis),
                      )
                    : OutlinedButton(
                        key: const Key('session-next-ex'),
                        style: OutlinedButton.styleFrom(minimumSize: btnSize),
                        onPressed: hasNext ? () => _go(i + 1) : null,
                        child: Text(l.sessionNextEx, maxLines: 1, overflow: TextOverflow.ellipsis),
                      ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
