// B1 소유. 프로그램 화면의 읽기 Provider (온라인 전용, 화면을 벗어나면 버린다).
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/program_dto.dart';
import '../../data/providers.dart';
import '../../domain/repositories.dart' show ExerciseRepository, ProgramRepository;
import '../trainer/trainer_providers.dart' show memberProgramRepositoryProvider;
import 'program_common.dart';

final programListProvider = FutureProvider.autoDispose<List<ProgramSummary>>(
  (ref) => ref.watch(programRepositoryProvider).listPrograms(),
);

/// ACTIVE·PAUSED 인스턴스만.
final instanceListProvider = FutureProvider.autoDispose<List<Instance>>((ref) async {
  final all = await ref.watch(programRepositoryProvider).listInstances();
  return [
    for (final i in all)
      if (i.status != InstanceStatus.FINISHED) i,
  ];
});

/// v1.2 2차: 끝난(FINISHED) 인스턴스. 끝난 시각이 늦은 것부터.
final finishedInstanceListProvider = FutureProvider.autoDispose<List<Instance>>((ref) async {
  final all = await ref.watch(programRepositoryProvider).listInstances();
  final done = [
    for (final i in all)
      if (i.status == InstanceStatus.FINISHED) i,
  ];
  done.sort((a, b) => (b.finishedAt ?? b.startDate).compareTo(a.finishedAt ?? a.startDate));
  return done;
});

class ProgramView {
  const ProgramView(this.program, this.lifts);
  final Program program;
  final Map<String, LiftRef> lifts;
}

final programViewProvider = FutureProvider.autoDispose.family<ProgramView, String>((ref, id) async {
  final p = await ref.watch(programRepositoryProvider).getProgram(id);
  final lifts = await loadLiftRefs(ref.watch(exerciseRepositoryProvider), p.definition);
  return ProgramView(p, lifts);
});

/// 진행 중·일시정지 인스턴스와 그 프로그램 정의의 운동 요일(겹침 확인용).
class RunningProgram {
  const RunningProgram(this.instance, this.weekdays);
  final Instance instance;
  final List<String> weekdays;
}

class StartView {
  const StartView(this.program, this.lifts, this.suggestions, {this.running = const []});
  final Program program;
  final Map<String, LiftRef> lifts;
  final List<SuggestItem> suggestions;
  final List<RunningProgram> running;
}

/// 프로그램 상세에서 '약 N kg' 예상 무게를 보이려고 읽는 제안값. 실패하면 빈 목록(부가 정보).
final programSuggestProvider = FutureProvider.autoDispose.family<List<SuggestItem>, String>((ref, id) async {
  try {
    return await ref.watch(programRepositoryProvider).suggest(id);
  } catch (_) {
    return const [];
  }
});

final startViewProvider = FutureProvider.autoDispose.family<StartView, String>(
  (ref, id) => loadStartView(ref.watch(programRepositoryProvider), ref.watch(exerciseRepositoryProvider), id),
);

/// v2.0 트레이너가 회원에게 시작할 때의 시작 화면 읽기(원본 프로그램은 내 계정, 겹침 안내는 회원 인스턴스).
final memberStartViewProvider = FutureProvider.autoDispose.family<StartView, ({String memberId, String programId})>(
  (ref, k) => loadStartView(ref.watch(memberProgramRepositoryProvider(k.memberId)), ref.watch(exerciseRepositoryProvider), k.programId),
);

/// 시작 화면용 읽기. [repo] 만 바꾸면 회원 시작(v2.0 트레이너 배정)도 같은 화면을 쓴다.
Future<StartView> loadStartView(ProgramRepository repo, ExerciseRepository exRepo, String id) async {
  final p = await repo.getProgram(id);
  final suggestions = await repo.suggest(id);
  final lifts = await loadLiftRefs(exRepo, p.definition);
  // 겹침 안내는 부가 정보라서, 못 읽어도 시작은 막지 않는다.
  final running = <RunningProgram>[];
  try {
    final defs = <String, List<String>>{id: programWeekdays(p.definition)};
    for (final i in await repo.listInstances()) {
      if (i.status == InstanceStatus.FINISHED) continue;
      var days = defs[i.programId];
      if (days == null) {
        try {
          days = programWeekdays((await repo.getProgram(i.programId)).definition);
        } catch (_) {
          days = const [];
        }
        defs[i.programId] = days;
      }
      running.add(RunningProgram(i, days));
    }
  } catch (_) {}
  return StartView(p, lifts, suggestions, running: running);
}

class InstanceView {
  const InstanceView({
    required this.instance,
    required this.program,
    required this.lifts,
    required this.plan,
    required this.accessories,
    required this.exerciseNames,
  });
  final Instance instance;
  final Program program;
  final Map<String, LiftRef> lifts;
  final List<PlannedWorkout> plan;
  final List<Accessory> accessories;

  /// 보조운동·계획 종목 id → 종목(없으면 null).
  final Map<String, LiftRef> exerciseNames;
}

final instanceViewProvider = FutureProvider.autoDispose.family<InstanceView, String>((ref, id) async {
  final repo = ref.watch(programRepositoryProvider);
  final exRepo = ref.watch(exerciseRepositoryProvider);
  final inst = await repo.getInstance(id);
  final program = await repo.getProgram(inst.programId);
  final plan = await repo.plan(id, count: 5);
  final acc = await repo.accessories(id);
  final lifts = await loadLiftRefs(exRepo, inst.definition ?? program.definition);
  final ids = <String>{
    for (final a in acc) a.exerciseId,
    for (final w in plan) for (final e in w.exercises) ?e.exerciseId,
  };
  final names = <String, LiftRef>{};
  for (final eid in ids) {
    names[eid] = LiftRef(await exRepo.byId(eid), eid);
  }
  return InstanceView(
    instance: inst,
    program: program,
    lifts: lifts,
    plan: plan,
    accessories: acc,
    exerciseNames: names,
  );
});
