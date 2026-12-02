// 넓은 웹 셸의 빠른 검색(Ctrl/Cmd+K). 화면·종목·프로그램·최근 기록·동작을 한 곳에서 찾아 연다.
// 데이터는 이미 있는 로컬 저장소·공급자에서만 읽는다.
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/routes.dart';
import '../../../core/theme.dart';
import '../../../l10n/gen/app_localizations.dart';
import '../../analysis/analysis_text.dart';
import '../../exercise_picker/exercise_controller.dart';
import '../../exercise_picker/exercise_labels.dart';
import '../../programs/programs_providers.dart';
import '../../session/session_controller.dart';
import 'palette_items.dart';

class OpenWebPaletteIntent extends Intent {
  const OpenWebPaletteIntent();
}

/// Ctrl+K / Cmd+K 를 [onOpen]에 묶는다. 셸의 본문을 감싸서 쓴다(Ctrl+S 등 다른 키는 건드리지 않는다).
class WebPaletteShortcuts extends StatelessWidget {
  const WebPaletteShortcuts({super.key, required this.onOpen, required this.child});
  final VoidCallback onOpen;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Shortcuts(
      shortcuts: const {
        SingleActivator(LogicalKeyboardKey.keyK, control: true): OpenWebPaletteIntent(),
        SingleActivator(LogicalKeyboardKey.keyK, meta: true): OpenWebPaletteIntent(),
      },
      child: Actions(
        actions: {
          OpenWebPaletteIntent: CallbackAction<OpenWebPaletteIntent>(
            onInvoke: (_) {
              onOpen();
              return null;
            },
          ),
        },
        // 포커스가 아무 데도 없을 때도 키가 이 아래로 오도록 자동 포커스를 둔다.
        child: Focus(autofocus: true, skipTraversal: true, canRequestFocus: false, child: child),
      ),
    );
  }
}

bool _open = false;

/// 빠른 검색을 연다. 이미 열려 있으면 아무것도 하지 않는다. 고른 항목으로 이동한다.
Future<void> showWebPalette(BuildContext context) async {
  if (_open) return;
  _open = true;
  try {
    final picked = await showDialog<PaletteItem>(
      context: context,
      barrierLabel: AppLocalizations.of(context).webPaletteSearch,
      builder: (_) => const _PaletteDialog(),
    );
    if (picked == null || !context.mounted) return;
    paletteRememberPick(picked.id);
    if (picked.go) {
      context.go(picked.path);
    } else {
      context.push(picked.path);
    }
  } finally {
    _open = false;
  }
}

String _date(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

class _PaletteDialog extends ConsumerStatefulWidget {
  const _PaletteDialog();

  @override
  ConsumerState<_PaletteDialog> createState() => _PaletteDialogState();
}

class _PaletteDialogState extends ConsumerState<_PaletteDialog> {
  final _ctrl = TextEditingController();
  final _scroll = ScrollController();
  int _sel = 0;
  String _q = '';
  List<PaletteItem> _shown = const [];
  final _selKey = GlobalKey();

  @override
  void dispose() {
    _ctrl.dispose();
    _scroll.dispose();
    super.dispose();
  }

  List<PaletteItem> _build(AppLocalizations l) {
    final items = <PaletteItem>[];
    void screen(String id, String title, String path, IconData icon, {List<String> kw = const []}) =>
        items.add(PaletteItem(id: 'screen:$id', section: PaletteSection.screen, title: title, path: path, icon: icon, keywords: kw, go: true));
    screen('week', l.webNavWeek, Routes.week, Icons.today_outlined);
    screen('plan', l.webNavPlan, Routes.plan, Icons.calendar_month_outlined);
    screen('programs', l.webNavPrograms, Routes.programs, Icons.view_list_outlined);
    screen('history', l.webNavHistory, Routes.history, Icons.history);
    screen('analysis', l.webNavAnalysis, Routes.analysis, Icons.insights_outlined);
    for (final t in AnalysisTool.values) {
      items.add(PaletteItem(
        id: 'screen:analysis:${t.slug}',
        section: PaletteSection.screen,
        title: t.label(l),
        subtitle: l.webNavAnalysis,
        path: t.path,
        icon: Icons.insights_outlined,
        keywords: [l.webNavAnalysis],
        go: true,
      ));
    }
    screen('big3', l.big3Title, Routes.big3, Icons.fitness_center, kw: [l.webMy, '1RM']);
    screen('me', l.webMy, Routes.me, Icons.person_outline);
    screen('settings', l.settingsTitle, Routes.settings, Icons.settings_outlined, kw: ['settings']);

    for (final e in ref.watch(allExercisesProvider).asData?.value ?? const []) {
      items.add(PaletteItem(
        id: 'exercise:${e.id}',
        section: PaletteSection.exercise,
        title: exerciseDisplayName(context, e),
        subtitle: l.webPaletteExerciseSub,
        path: Routes.exerciseRecords(e.id),
        icon: Icons.fitness_center,
        keywords: [e.nameKo, if (e.nameEn != null) e.nameEn!],
      ));
    }
    for (final p in ref.watch(programListProvider).asData?.value ?? const []) {
      if (p.builtIn) continue;
      items.add(PaletteItem(
        id: 'program:${p.id}',
        section: PaletteSection.program,
        title: p.name,
        subtitle: l.webPaletteProgramSub,
        path: Routes.programEditorFor(programId: p.id),
        icon: Icons.view_list_outlined,
      ));
    }
    for (final i in ref.watch(instanceListProvider).asData?.value ?? const []) {
      items.add(PaletteItem(
        id: 'instance:${i.id}',
        section: PaletteSection.program,
        title: i.name,
        subtitle: l.webPaletteInstanceSub,
        path: Routes.instanceDetail(i.id),
        icon: Icons.play_circle_outline,
      ));
    }
    for (final s in ref.watch(recentSessionsProvider).asData?.value ?? const []) {
      if (s.endedAt == null) continue;
      final d = s.startedAt.toLocal();
      items.add(PaletteItem(
        id: 'session:${s.id}',
        section: PaletteSection.session,
        title: l.webPaletteSessionTitle(_date(d)),
        subtitle: l.webPaletteSessionMeta(s.exerciseCount, s.setCount),
        path: Routes.sessionDetail(s.id),
        icon: Icons.event_note_outlined,
        keywords: ['${d.month}/${d.day}', '${d.month}월 ${d.day}일'],
      ));
    }
    items.add(PaletteItem(
      id: 'action:scheduledNew',
      section: PaletteSection.action,
      title: l.webPaletteActionNewScheduled,
      path: Routes.scheduledNew,
      icon: Icons.add_circle_outline,
    ));
    items.add(PaletteItem(
      id: 'action:export',
      section: PaletteSection.action,
      title: l.webPaletteActionExport,
      path: Routes.export,
      icon: Icons.file_download_outlined,
      keywords: ['CSV', 'export'],
    ));
    return items;
  }

  String _sectionLabel(AppLocalizations l, PaletteSection s) => switch (s) {
    PaletteSection.screen => l.webPaletteSectionScreen,
    PaletteSection.exercise => l.webPaletteSectionExercise,
    PaletteSection.program => l.webPaletteSectionProgram,
    PaletteSection.session => l.webPaletteSectionSession,
    PaletteSection.action => l.webPaletteSectionAction,
  };

  void _move(int d) {
    if (_shown.isEmpty) return;
    setState(() => _sel = (_sel + d).clamp(0, _shown.length - 1));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final c = _selKey.currentContext;
      if (c != null) Scrollable.ensureVisible(c, duration: const Duration(milliseconds: 80), alignment: 0.5);
    });
  }

  bool _picked = false;

  void _pick(int i) {
    if (_picked || i < 0 || i >= _shown.length) return;
    _picked = true;
    Navigator.of(context).pop(_shown[i]);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final all = _build(l);
    final recent = paletteRecentIds;
    final result = paletteFilter(_q, all, recent: recent);
    _shown = result.length > 60 ? result.sublist(0, 60) : result;
    if (_sel >= _shown.length) _sel = _shown.isEmpty ? 0 : _shown.length - 1;
    final recentN = _q.trim().isEmpty ? _shown.where((i) => recent.contains(i.id)).length : 0;

    final rows = <Widget>[];
    String? lastHeader;
    for (var i = 0; i < _shown.length; i++) {
      final it = _shown[i];
      final header = i < recentN ? l.webPaletteSectionRecent : _sectionLabel(l, it.section);
      if (header != lastHeader) {
        lastHeader = header;
        rows.add(Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
          child: Text(header, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c.fg2)),
        ));
      }
      final selected = i == _sel;
      rows.add(Material(
        key: selected ? _selKey : null,
        color: selected ? c.accentSoft : Colors.transparent,
        child: InkWell(
          key: Key('web-palette-item-$i'),
          onTap: () => _pick(i),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
            child: Row(
              children: [
                Icon(it.icon, size: 18, color: selected ? c.accentStrong : c.fg2),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(it.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: selected ? FontWeight.w700 : FontWeight.w500)),
                ),
                if (it.subtitle != null) ...[
                  const SizedBox(width: 12),
                  Text(it.subtitle!, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: c.fg2)),
                ],
              ],
            ),
          ),
        ),
      ));
    }

    return Dialog(
      key: const Key('web-palette'),
      alignment: Alignment.topCenter,
      insetPadding: const EdgeInsets.fromLTRB(16, 96, 16, 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640, maxHeight: 520),
        child: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.arrowDown): () => _move(1),
            const SingleActivator(LogicalKeyboardKey.arrowUp): () => _move(-1),
            const SingleActivator(LogicalKeyboardKey.enter): () => _pick(_sel),
            const SingleActivator(LogicalKeyboardKey.numpadEnter): () => _pick(_sel),
          },
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: TextField(
                  key: const Key('web-palette-field'),
                  controller: _ctrl,
                  autofocus: true,
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    hintText: l.webPaletteHint,
                    prefixIcon: const Icon(Icons.search, size: 20),
                    border: InputBorder.none,
                  ),
                  onSubmitted: (_) => _pick(_sel),
                  onChanged: (v) => setState(() {
                    _q = v;
                    _sel = 0;
                  }),
                ),
              ),
              Divider(height: 1, color: c.line),
              Flexible(
                child: _shown.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.all(28),
                        child: Center(child: Text(l.webPaletteEmpty, style: TextStyle(color: c.fg2))),
                      )
                    : ListView(key: const Key('web-palette-list'), controller: _scroll, shrinkWrap: true, padding: const EdgeInsets.only(bottom: 8), children: rows),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
