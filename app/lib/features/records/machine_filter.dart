// 종목–기구 연동 3단계(gym-machine-stage3.md 3-1): 종목 기록·추이 화면이 함께 쓰는 기구 칩·점 색·주의 문구.
// 웹도 같은 화면(ExerciseRecordsPage·ExerciseProgressPage)을 쓰므로 이 위젯이 그대로 적용된다(3-5).
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/program_dto.dart' show RecordMachine, noMachineKey;
import '../../core/api/stats_dto.dart' show ProgressPoint;
import '../../core/theme.dart';
import '../../l10n/gen/app_localizations.dart';

/// 기구 묶음 하나. [key]는 기구 id 또는 'none'(기구 미지정).
class MachineGroup {
  const MachineGroup({required this.key, required this.name});
  final String key;

  /// 기구 이름 스냅샷. 미지정이면 빈 문자열(표시는 화면이 '기구 미지정'으로).
  final String name;
  bool get isNone => key == noMachineKey;
  String label(AppLocalizations l) => isNone ? l.machFilterNone : (name.isEmpty ? l.machOneRmLabel : name);
}

/// 선택한 칩(종목별). null = 전체, 아니면 기구 id 또는 'none'. 기록 화면과 추이 화면이 공유한다.
class MachineFilter extends Notifier<String?> {
  MachineFilter(this.exerciseId);
  final String exerciseId;
  @override
  String? build() => null;
  void select(String? key) => state = key;
}

final machineFilterProvider = NotifierProvider.family<MachineFilter, String?, String>(MachineFilter.new);

/// 칩 줄을 보일지: 기구가 지정된 묶음이 하나라도 있을 때만(기구 없는 종목은 지금과 같게 칩 없음).
bool hasMachineChips(List<MachineGroup> groups) => groups.any((g) => !g.isNone);

/// 기구들(최근 순) 다음에 '기구 미지정'(있을 때).
List<MachineGroup> _ordered(List<MachineGroup> recentFirst) => [
  ...recentFirst.where((g) => !g.isNone),
  ...recentFirst.where((g) => g.isNone),
];

/// records.machines → 칩 묶음(서버가 최근 순으로 준다).
List<MachineGroup> groupsFromRecords(List<RecordMachine> machines) => _ordered([
  for (final m in machines) MachineGroup(key: m.key, name: m.machineName),
]);

/// 추이 점 → 칩 묶음(그 묶음의 가장 최근 점이 최근 순). 옛 서버처럼 기구 필드가 없으면 모두 'none' 하나.
List<MachineGroup> groupsFromPoints(List<ProgressPoint> points) {
  final last = <String, ProgressPoint>{};
  for (final p in points) {
    final k = p.machineId ?? noMachineKey;
    final prev = last[k];
    if (prev == null || !p.startedAt.isBefore(prev.startedAt)) last[k] = p;
  }
  final keys = last.keys.toList()..sort((a, b) => last[b]!.startedAt.compareTo(last[a]!.startedAt));
  return _ordered([for (final k in keys) MachineGroup(key: k, name: last[k]!.machineName ?? '')]);
}

/// 점 색 팔레트(밝은·어두운 배경 모두에서 보이는 중간 명도). PR 별(호박색)과 겹치지 않게 호박·노랑 계열은 뺐다.
const machinePalette = <Color>[
  Color(0xFF2A9D8F),
  Color(0xFF3B82F6),
  Color(0xFF8B5CF6),
  Color(0xFFEC4899),
  Color(0xFF8D6E63),
  Color(0xFF64748B),
];

/// 묶음 키 → 색. [chronological]은 그래프에 처음 나온 순서라 새 기록이 쌓여도 색이 바뀌지 않는다.
Map<String, Color> machineColors(Iterable<String> chronological) {
  final out = <String, Color>{};
  for (final k in chronological) {
    out.putIfAbsent(k, () => machinePalette[out.length % machinePalette.length]);
  }
  return out;
}

/// 위쪽 칩 줄: 전체 / 기구들 / 기구 미지정. [colors]를 주면 칩 앞에 점 색을 보인다.
class MachineChips extends ConsumerWidget {
  const MachineChips({super.key, required this.exerciseId, required this.groups, this.colors});
  final String exerciseId;
  final List<MachineGroup> groups;
  final Map<String, Color>? colors;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final sel = ref.watch(machineFilterProvider(exerciseId));
    void pick(String? k) => ref.read(machineFilterProvider(exerciseId).notifier).select(k);
    return SingleChildScrollView(
      key: const Key('machine-chips'),
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Row(
        children: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ChoiceChip(
              key: const Key('machine-chip-all'),
              label: Text(l.machFilterAll),
              selected: sel == null,
              materialTapTargetSize: MaterialTapTargetSize.padded,
              onSelected: (_) => pick(null),
            ),
          ),
          for (final g in groups)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                key: Key('machine-chip-${g.key}'),
                avatar: colors?[g.key] == null
                    ? null
                    : Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(color: colors![g.key], shape: BoxShape.circle),
                      ),
                label: Text(g.label(l)),
                selected: sel == g.key,
                materialTapTargetSize: MaterialTapTargetSize.padded,
                onSelected: (_) => pick(g.key),
              ),
            ),
        ],
      ),
    );
  }
}

/// "기구가 다르면 무게를 바로 비교할 수 없어요" 한 줄(전체 보기, 묶음이 둘 이상일 때).
class MachineCaution extends StatelessWidget {
  const MachineCaution({super.key});
  @override
  Widget build(BuildContext context) => Text(
    AppLocalizations.of(context).machFilterCaution,
    key: const Key('machine-caution'),
    style: TextStyle(fontSize: 13, color: AppColors.of(context).fg2),
  );
}

/// 근거 기록에 기구가 둘 이상 섞였다는 한 줄(정체 보기·TM 제안 시트).
class MachineMixedNote extends StatelessWidget {
  const MachineMixedNote({super.key, this.noteKey = const Key('machine-mixed-note')});
  final Key noteKey;
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(Icons.info_outline, size: 14, color: AppColors.of(context).fg2),
      const SizedBox(width: 4),
      Flexible(
        child: Text(
          AppLocalizations.of(context).machMixedRecords,
          key: noteKey,
          style: TextStyle(fontSize: 12.5, color: AppColors.of(context).fg2),
        ),
      ),
    ],
  );
}
