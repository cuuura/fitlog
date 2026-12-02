// v2.0 트레이너 모드 Provider. 화면은 이것만 읽는다(테스트는 trainerRepositoryProvider 를 대체).
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_client.dart';
import '../../core/api/api_providers.dart';
import '../../core/api/dto.dart' show Session;
import '../../core/api/trainer_dto.dart';
import '../../core/auth/auth_controller.dart';
import '../../data/remote/member_program_repository.dart';
import '../../data/remote/remote_trainer_repository.dart';
import '../../domain/repositories.dart' show ProgramRepository;
import '../../domain/trainer_repository.dart';

final trainerRepositoryProvider = Provider<TrainerRepository>(
  (ref) => RemoteTrainerRepository(ref.watch(apiClientProvider)),
);

/// 트레이너 모드 상태: [enabled] 면 회원 탭을 보이고, [selfEnable] 이 false 면 설정에서 켜기를 숨긴다.
class TrainerModeState {
  const TrainerModeState({this.enabled = false, this.selfEnable = false});
  final bool enabled;
  final bool selfEnable;

  /// 설정에 줄을 보일지: 이미 켜져 있거나(끄기 위해) 스스로 켤 수 있을 때.
  bool get showToggle => enabled || selfEnable;
}

class TrainerModeNotifier extends Notifier<TrainerModeState> {
  @override
  TrainerModeState build() {
    ref.watch(authControllerProvider);
    final me = ref.read(authControllerProvider.notifier).me;
    return TrainerModeState(enabled: me?.trainerEnabled ?? false, selfEnable: me?.trainerSelfEnable ?? false);
  }

  /// 켜기·끄기. 서버 오류(HAS_ACTIVE_MEMBERS 409 등)는 ApiException 으로 올린다.
  Future<void> setEnabled(bool enabled) async {
    final result = await ref.read(trainerRepositoryProvider).setTrainerMode(enabled);
    if (!ref.mounted) return;
    final selfEnable = state.selfEnable;
    ref.read(authControllerProvider.notifier).applyTrainerEnabled(result);
    state = TrainerModeState(enabled: result, selfEnable: selfEnable);
  }
}

final trainerModeProvider = NotifierProvider<TrainerModeNotifier, TrainerModeState>(TrainerModeNotifier.new);

/// 회원 탭을 보일지.
final trainerEnabledProvider = Provider<bool>((ref) => ref.watch(trainerModeProvider).enabled);

// ---- 회원 쪽
final myTrainersProvider = FutureProvider.autoDispose<List<MyTrainer>>(
  (ref) => ref.watch(trainerRepositoryProvider).myTrainers(),
);

/// 홈 "새 피드백 N" 칩용. 못 읽어도(오프라인·구버전 서버) 0 으로 두고 화면을 막지 않는다.
final unreadFeedbackProvider = FutureProvider.autoDispose<int>((ref) async {
  try {
    return await ref.watch(trainerRepositoryProvider).unreadFeedbackCount();
  } catch (_) {
    return 0;
  }
});

// ---- 트레이너 쪽
final membersProvider = FutureProvider.autoDispose<List<MemberSummary>>(
  (ref) => ref.watch(trainerRepositoryProvider).members(),
);
final invitesProvider = FutureProvider.autoDispose<List<Invite>>(
  (ref) => ref.watch(trainerRepositoryProvider).invites(),
);
final memberOverviewProvider = FutureProvider.autoDispose.family<MemberOverview, String>(
  (ref, memberId) => ref.watch(trainerRepositoryProvider).overview(memberId),
);
final memberSessionsProvider = FutureProvider.autoDispose.family<List<MemberSessionRow>, String>(
  (ref, memberId) => ref.watch(trainerRepositoryProvider).memberSessions(memberId),
);
/// 트레이너가 보는 회원 세션 상세(기존 세션 모양).
final memberSessionProvider = FutureProvider.autoDispose.family<Session, ({String memberId, String sessionId})>(
  (ref, k) => ref.watch(trainerRepositoryProvider).memberSession(k.memberId, k.sessionId),
);
final memberProgramsProvider = FutureProvider.autoDispose.family<List<MemberProgramRow>, String>(
  (ref, memberId) => ref.watch(trainerRepositoryProvider).memberPrograms(memberId),
);
final memberInstancesProvider = FutureProvider.autoDispose.family<List<MemberInstanceRow>, String>(
  (ref, memberId) => ref.watch(trainerRepositoryProvider).memberInstances(memberId),
);

/// 회원 경로로 바뀐 API 클라이언트(기존 프로그램·분석 저장소를 그대로 재사용하는 데 쓴다).
final memberApiProvider = Provider.family<ApiClient, String>((ref, memberId) => ref.watch(apiClientProvider).forMember(memberId));

/// 회원 [memberId] 의 인스턴스를 보고 고치는 프로그램 저장소(기존 RemoteProgramRepository 를 회원 경로로).
final memberProgramRepositoryProvider = Provider.family<ProgramRepository, String>(
  (ref, memberId) => MemberAssigningProgramRepository(ref.watch(apiClientProvider), memberId),
);
