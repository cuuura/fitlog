// 트레이너가 회원의 분석 화면을 열 때 쓰는 범위. 기존 분석 화면(features/analysis)을 복제하지 않고,
// 저장소 Provider 만 회원 경로(/v1/trainer/members/{m}/…)로 덮어쓴다.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/providers.dart';
import '../../data/remote/remote_repositories.dart';
import '../analysis/analysis_repository.dart';
import 'trainer_providers.dart';

class MemberAnalysisScope extends StatelessWidget {
  const MemberAnalysisScope({
    super.key,
    required this.memberId,
    required this.child,
  });
  final String memberId;
  final Widget child;

  @override
  Widget build(BuildContext context) => ProviderScope(
    key: ValueKey('member-analysis-$memberId'),
    overrides: [
      analysisMemberIdProvider.overrideWithValue(memberId),
      analysisRepositoryProvider.overrideWith(
        (ref) =>
            RemoteAnalysisRepository(ref.watch(memberApiProvider(memberId))),
      ),
      statsRepositoryProvider.overrideWith(
        (ref) => RemoteStatsRepository(ref.watch(memberApiProvider(memberId))),
      ),
      // 진행 중 인스턴스 id(적용 버튼 대상)는 회원 것으로 — 그 버튼은 내 화면으로 가므로 회원 모드에서는 쓰지 않는다.
      programRepositoryProvider.overrideWith(
        (ref) => ref.watch(memberProgramRepositoryProvider(memberId)),
      ),
    ],
    child: child,
  );
}
