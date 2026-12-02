// v2.0 TRN-3 피드백 말풍선·입력. 회원의 내 세션 상세와 트레이너의 회원 세션 상세가 같이 쓴다.
// [FeedbackKey.memberId] 가 null 이면 내(회원) 쪽, 있으면 그 회원을 보는 트레이너 쪽이다.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/trainer_dto.dart';
import '../../core/theme.dart';
import '../../core/ui/confirm.dart';
import '../../core/ui/form_sheet.dart';
import '../../core/ui/row_menu.dart';
import '../../l10n/gen/app_localizations.dart';
import 'trainer_providers.dart';

/// 어느 세션의 피드백인지(+ 누구 시점인지).
class FeedbackKey {
  const FeedbackKey({this.memberId, required this.sessionId});
  final String? memberId;
  final String sessionId;

  bool get isTrainer => memberId != null;

  @override
  bool operator ==(Object other) => other is FeedbackKey && other.memberId == memberId && other.sessionId == sessionId;
  @override
  int get hashCode => Object.hash(memberId, sessionId);
}

/// 세션 하나의 피드백 전부(세션·종목·세트 대상). 읽으면서 상대가 쓴 안 읽은 것을 읽음 처리한다.
/// 읽지 못하면(오프라인·구버전 서버) 빈 목록으로 두고 화면을 막지 않는다.
final sessionFeedbackProvider = FutureProvider.autoDispose.family<List<TrainerFeedback>, FeedbackKey>((ref, k) async {
  final repo = ref.watch(trainerRepositoryProvider);
  List<TrainerFeedback> list;
  try {
    list = k.isTrainer
        ? await repo.memberFeedback(k.memberId!, sessionId: k.sessionId)
        : await repo.myFeedback(sessionId: k.sessionId);
  } catch (_) {
    return const [];
  }
  list = [...list]..sort((a, b) => (a.createdAt ?? DateTime(0)).compareTo(b.createdAt ?? DateTime(0)));
  // 상대가 쓴 것: 회원 시점에선 트레이너 글, 트레이너 시점에선 회원 글.
  final unread = [for (final f in list) if (!f.read && f.author.isTrainer != k.isTrainer) f.id];
  if (unread.isNotEmpty) {
    Future<void>(() async {
      try {
        await repo.markRead(unread);
        ref.invalidate(unreadFeedbackProvider);
        if (k.isTrainer) ref.invalidate(membersProvider);
      } catch (_) {}
    });
  }
  return list;
});

/// 대상 하나(세션·종목·세트)의 피드백 목록.
List<TrainerFeedback> feedbackFor(List<TrainerFeedback> all, TrainerFeedbackTarget type, String targetId) => [
  for (final f in all)
    if (f.targetType == type && f.targetId == targetId) f,
];

String _time(DateTime? t) => t == null ? '' : DateFormat('M/d HH:mm').format(t.toLocal());

/// 말풍선 한 개. 내 글이면 오른쪽, 상대 글이면 왼쪽.
class FeedbackBubble extends StatelessWidget {
  const FeedbackBubble({super.key, required this.feedback, required this.mine, this.onEdit, this.onDelete});
  final TrainerFeedback feedback;
  final bool mine;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final bubble = Container(
      constraints: const BoxConstraints(maxWidth: 420),
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      decoration: BoxDecoration(
        color: mine ? c.accentSoft : c.surface2,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: feedback.read ? null : Border.all(color: c.accent),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            [
              if (feedback.author.displayName.isNotEmpty) feedback.author.displayName,
              if (feedback.author.isTrainer) l.trainerFeedbackTrainerTag,
              _time(feedback.createdAt),
            ].where((e) => e.isNotEmpty).join(' · '),
            style: TextStyle(fontSize: 12, color: c.fg2),
          ),
          const SizedBox(height: 2),
          Text(feedback.body, key: Key('feedback-body-${feedback.id}')),
        ],
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        mainAxisAlignment: mine ? MainAxisAlignment.end : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Flexible(child: bubble),
          if (mine && (onEdit != null || onDelete != null))
            RowMenu<String>(
              items: [
                if (onEdit != null) RowMenuItem(value: 'edit', label: l.commonEdit, key: Key('feedback-edit-${feedback.id}')),
                if (onDelete != null)
                  RowMenuItem(value: 'delete', label: l.commonDelete, destructive: true, key: Key('feedback-delete-${feedback.id}')),
              ],
              onSelected: (v) => v == 'edit' ? onEdit?.call() : onDelete?.call(),
            ),
        ],
      ),
    );
  }
}

/// 대상 하나의 말풍선들과 입력칸. 회원은 트레이너가 쓴 글이 있을 때만 답글을 쓸 수 있다(서버도 답글만 허용).
class FeedbackThread extends ConsumerStatefulWidget {
  const FeedbackThread({super.key, required this.fkey, required this.type, required this.targetId});
  final FeedbackKey fkey;
  final TrainerFeedbackTarget type;
  final String targetId;

  @override
  ConsumerState<FeedbackThread> createState() => _FeedbackThreadState();
}

class _FeedbackThreadState extends ConsumerState<FeedbackThread> {
  final _ctrl = TextEditingController();
  bool _busy = false;
  String? _error;

  String get _tag => '${widget.type.name}-${widget.targetId}';

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _refresh() => ref.invalidate(sessionFeedbackProvider(widget.fkey));

  Future<void> _send(List<TrainerFeedback> mine) async {
    final body = _ctrl.text.trim();
    if (body.isEmpty || _busy) return;
    final l = AppLocalizations.of(context);
    final repo = ref.read(trainerRepositoryProvider);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (widget.fkey.isTrainer) {
        // 이미 이 대상에 쓴 글이 있으면 그 글(최상위)에 이어서 쓴다.
        final roots = [for (final f in mine) if (f.parentId == null) f];
        await repo.postMemberFeedback(
          widget.fkey.memberId!,
          targetType: widget.type,
          targetId: widget.targetId,
          parentId: roots.isEmpty ? null : roots.last.id,
          body: body,
        );
      } else {
        final roots = [for (final f in mine) if (f.parentId == null) f];
        if (roots.isEmpty) return;
        await repo.reply(roots.last.id, body);
      }
      if (!mounted) return;
      _ctrl.clear();
      _refresh();
    } catch (_) {
      if (mounted) _error = l.trainerFeedbackSendFailed;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _edit(TrainerFeedback f) async {
    final l = AppLocalizations.of(context);
    final ctrl = TextEditingController(text: f.body);
    final repo = ref.read(trainerRepositoryProvider);
    final saved = await showFormSheet<String>(
      context,
      builder: (_) => FormSheet<String>(
        title: l.trainerFeedbackEditTitle,
        submitLabel: l.commonSave,
        submitKey: const Key('feedback-edit-save'),
        failureMessage: (_) => l.trainerFeedbackSendFailed,
        onSubmit: () async {
          final t = ctrl.text.trim();
          if (t.isEmpty) return null;
          await repo.editFeedback(f.id, t);
          return t;
        },
        children: [TextField(key: const Key('feedback-edit-input'), controller: ctrl, autofocus: true, minLines: 1, maxLines: 6, maxLength: 2000)],
      ),
    );
    ctrl.dispose();
    if (saved != null && mounted) _refresh();
  }

  Future<void> _delete(TrainerFeedback f) async {
    final l = AppLocalizations.of(context);
    final repo = ref.read(trainerRepositoryProvider);
    final ok = await confirmAction(
      context,
      title: l.trainerFeedbackDeleteTitle,
      body: l.trainerFeedbackDeleteBody,
      action: l.commonDelete,
      destructive: true,
      confirmKey: const Key('feedback-delete-confirm'),
    );
    if (!ok || !mounted) return;
    try {
      await repo.deleteFeedback(f.id);
      if (mounted) _refresh();
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l.trainerFeedbackSendFailed)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final all = ref.watch(sessionFeedbackProvider(widget.fkey)).value ?? const <TrainerFeedback>[];
    final list = feedbackFor(all, widget.type, widget.targetId);
    final canWrite = widget.fkey.isTrainer || list.any((f) => f.parentId == null);
    return Column(
      key: Key('feedback-thread-$_tag'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final f in list)
          FeedbackBubble(
            feedback: f,
            mine: f.author.isTrainer == widget.fkey.isTrainer,
            onEdit: f.author.isTrainer == widget.fkey.isTrainer ? () => _edit(f) : null,
            onDelete: f.author.isTrainer == widget.fkey.isTrainer ? () => _delete(f) : null,
          ),
        if (canWrite)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    key: Key('feedback-input-$_tag'),
                    controller: _ctrl,
                    minLines: 1,
                    maxLines: 4,
                    maxLength: 2000,
                    buildCounter: (_, {required currentLength, required isFocused, maxLength}) => null,
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: widget.fkey.isTrainer ? l.trainerFeedbackHintTrainer : l.trainerFeedbackHintMember,
                      border: const OutlineInputBorder(),
                    ),
                    onSubmitted: (_) => _send(list),
                  ),
                ),
                IconButton(
                  key: Key('feedback-send-$_tag'),
                  tooltip: l.trainerFeedbackSend,
                  onPressed: _busy ? null : () => _send(list),
                  icon: const Icon(Icons.send),
                ),
              ],
            ),
          ),
        if (_error != null) Text(_error!, style: TextStyle(color: AppColors.of(context).fail)),
      ],
    );
  }
}

/// 세션 상세에서 한 줄(세션 제목·종목 제목·세트 줄)에 붙는 피드백 슬롯.
/// [builder] 가 줄을 그리고, 피드백이 있거나 트레이너면 줄 끝에 말풍선 버튼을 건네 준다. 누르면 줄 아래에 스레드가 열린다.
class FeedbackSlot extends ConsumerStatefulWidget {
  const FeedbackSlot({
    super.key,
    required this.fkey,
    required this.type,
    required this.targetId,
    required this.builder,
    this.alwaysOpen = false,
  });
  final FeedbackKey fkey;
  final TrainerFeedbackTarget type;
  final String targetId;
  final Widget Function(BuildContext context, Widget? button) builder;

  /// true 면 버튼 없이 스레드를 항상 연다(세션 전체 피드백). 내용이 없고 쓸 수도 없으면 아무것도 안 그린다.
  final bool alwaysOpen;

  @override
  ConsumerState<FeedbackSlot> createState() => _FeedbackSlotState();
}

class _FeedbackSlotState extends ConsumerState<FeedbackSlot> {
  bool? _open;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final all = ref.watch(sessionFeedbackProvider(widget.fkey)).value ?? const <TrainerFeedback>[];
    final list = feedbackFor(all, widget.type, widget.targetId);
    final show = widget.fkey.isTrainer || list.isNotEmpty;
    final open = widget.alwaysOpen ? show : (_open ?? list.isNotEmpty);
    final tag = '${widget.type.name}-${widget.targetId}';
    Widget? button;
    if (!widget.alwaysOpen && show) {
      final unread = list.any((f) => !f.read);
      button = IconButton(
        key: Key('feedback-toggle-$tag'),
        tooltip: l.trainerFeedbackToggle,
        visualDensity: VisualDensity.compact,
        constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
        onPressed: () => setState(() => _open = !open),
        icon: Badge(
          isLabelVisible: list.isNotEmpty,
          label: Text('${list.length}'),
          backgroundColor: unread ? AppColors.of(context).accent : AppColors.of(context).fg2,
          child: Icon(open ? Icons.chat_bubble : Icons.chat_bubble_outline, size: 20),
        ),
      );
    }
    final line = widget.alwaysOpen ? const SizedBox.shrink() : widget.builder(context, button);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        line,
        if (open) Padding(padding: const EdgeInsets.only(bottom: 6), child: FeedbackThread(fkey: widget.fkey, type: widget.type, targetId: widget.targetId)),
      ],
    );
  }
}
