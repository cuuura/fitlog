// LOG-6 세션 칼로리 추정(서버 계산). 세션 요약 화면에 "약 320kcal (추정)"로 보인다.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_client.dart' show ApiException;
import '../../core/theme.dart';
import '../../data/providers.dart';
import '../../l10n/gen/app_localizations.dart';

/// 서버가 아직 세션을 받지 못했으면(404) 몇 초 뒤 다시 묻는다(동기화 지연). 그 밖의 실패는 칼로리 없음으로 본다.
final sessionCaloriesProvider = FutureProvider.autoDispose.family<int?, String>((ref, sessionId) async {
  final repo = ref.watch(statsRepositoryProvider);
  for (var i = 0;; i++) {
    try {
      return await repo.sessionCalories(sessionId);
    } on ApiException catch (e) {
      if (e.statusCode == 404 && i < 3) {
        await Future<void>.delayed(const Duration(seconds: 3));
        if (!ref.mounted) return null;
        continue;
      }
      return null;
    } catch (_) {
      return null;
    }
  }
}, retry: (_, _) => null);

/// 값이 있을 때만 한 줄을 그린다.
class SessionCaloriesLine extends ConsumerWidget {
  const SessionCaloriesLine({super.key, required this.sessionId});
  final String sessionId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final kcal = ref.watch(sessionCaloriesProvider(sessionId)).value;
    if (kcal == null) return const SizedBox.shrink();
    final l = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Row(
        children: [
          Icon(Icons.local_fire_department_outlined, size: 18, color: AppColors.of(context).fg2),
          const SizedBox(width: 6),
          Text(l.statsKcalEstimate(kcal), key: const Key('summary-calories')),
        ],
      ),
    );
  }
}
