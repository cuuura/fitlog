// v1.2 이력 화면 공통: 오류 문구, 시각 표시, 변경 한 줄 요약(순수 함수라 테스트하기 쉽다).
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/api/api_client.dart';
import '../../../core/api/dto.dart' show WeightUnit;
import '../../../core/api/history_dto.dart';
import '../../../core/errors.dart';
import '../../../core/theme.dart';
import '../../../core/units.dart';
import '../../../l10n/gen/app_localizations.dart';

const kHistoryUnsupported = '서버가 아직 지원하지 않아요';
const kHistoryConflict = '다른 곳에서 먼저 바뀌었어요. 새로고침해 주세요';

/// 옛 서버는 새 이력 경로가 404.
bool isHistoryUnsupported(Object e) => e is ApiException && e.statusCode == 404;

/// 이력 화면 오류 한 줄(서버 메시지는 쓰지 않는다).
String historyErrorText(AppLocalizations l, Object e) {
  if (isHistoryUnsupported(e)) return kHistoryUnsupported;
  if (e is ApiException && e.statusCode == 409) return kHistoryConflict;
  return errorMessage(l, e);
}

/// 기기 시간대 기준 '12/2 14:30'. 없으면 빈 문자열.
String historyTime(DateTime? t) => t == null ? '' : DateFormat('M/d HH:mm').format(t.toLocal());

String changeKindLabel(InstanceChangeKind k) => switch (k) {
  InstanceChangeKind.start => '시작',
  InstanceChangeKind.definition => '정의 변경',
  InstanceChangeKind.swap => '종목 교체',
  InstanceChangeKind.adjust => '무게 조정',
  InstanceChangeKind.status => '상태 변경',
  InstanceChangeKind.revert => '되돌리기',
  InstanceChangeKind.other => '변경',
};

String _statusText(Object? s) => switch (s) {
  'ACTIVE' => '진행 중',
  'PAUSED' => '일시정지',
  'FINISHED' => '끝남',
  _ => '$s',
};

String _policyText(Object? s) => switch (s) {
  'SHIFT' => '날짜 밀기',
  'FIXED_DATE' => '날짜 고정',
  _ => '$s',
};

String _num(double kg, WeightUnit unit) => Units.format(kg, unit, withUnit: false);

/// 변경 한 줄 요약. ADJUST는 '스쿼트 작업 무게 100 → 105kg'(종목 단위로 표시), 나머지는 짧은 말.
/// 요약할 게 없으면 null.
String? describeChange(
  InstanceChange c, {
  required String Function(String liftKey) liftName,
  required WeightUnit Function(String liftKey) unitOf,
}) {
  switch (c.kind) {
    case InstanceChangeKind.adjust:
      const groups = [('working', '작업 무게'), ('tm', 'TM'), ('e1rm', '추정 1RM')];
      final lines = <String>[];
      for (final (g, label) in groups) {
        final after = c.after?[g];
        if (after is! Map) continue;
        final before = c.before?[g];
        for (final e in after.entries) {
          final k = '${e.key}';
          if (e.value is! num) continue;
          final unit = unitOf(k);
          final to = '${_num((e.value as num).toDouble(), unit)}${Units.unitName(unit)}';
          final from = before is Map && before[k] is num ? _num((before[k] as num).toDouble(), unit) : null;
          lines.add('${liftName(k)} $label ${from == null ? to : '$from → $to'}');
        }
      }
      return lines.isEmpty ? null : lines.join('\n');
    case InstanceChangeKind.status:
      final parts = <String>[];
      final fromStatus = c.before?['status'], toStatus = c.after?['status'];
      if (toStatus != null && fromStatus != toStatus) {
        parts.add(fromStatus == null ? _statusText(toStatus) : '${_statusText(fromStatus)} → ${_statusText(toStatus)}');
      }
      final fromPolicy = c.before?['skipPolicy'], toPolicy = c.after?['skipPolicy'];
      if (toPolicy != null && fromPolicy != toPolicy) {
        parts.add(fromPolicy == null ? _policyText(toPolicy) : '${_policyText(fromPolicy)} → ${_policyText(toPolicy)}');
      }
      return parts.isEmpty ? null : parts.join(', ');
    case InstanceChangeKind.swap:
      final k = c.after?['liftKey'] ?? c.before?['liftKey'];
      return k is String ? '${liftName(k)} 종목 교체' : null;
    case InstanceChangeKind.definition:
      final from = c.before?['definitionRevision'], to = c.after?['definitionRevision'];
      if (to is num) return from is num ? '프로그램 정의 r${from.toInt()} → r${to.toInt()}' : '프로그램 정의 r${to.toInt()}';
      return null;
    case InstanceChangeKind.start:
    case InstanceChangeKind.revert:
    case InstanceChangeKind.other:
      return null;
  }
}

/// 이력 목록의 빈 상태·오류 상태 한 줄.
class HistoryMessage extends StatelessWidget {
  const HistoryMessage(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Text(text, textAlign: TextAlign.center, style: TextStyle(color: AppColors.of(context).fg2)),
    ),
  );
}
