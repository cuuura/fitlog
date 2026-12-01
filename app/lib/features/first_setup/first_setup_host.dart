// 셸이 뜬 뒤 '로그인 직후' 표시가 서 있으면 첫 설정 화면을 한 번 연다(조건은 core/auth/first_setup.dart).
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/program_dto.dart' show OneRmSource;
import '../../core/auth/auth_controller.dart';
import '../../core/auth/first_setup.dart';
import '../../core/big3.dart';
import '../../core/routes.dart';
import '../../core/settings/settings_controller.dart';
import '../../data/providers.dart';
import 'first_setup_page.dart' show firstSetupUserId;

class FirstSetupHost extends ConsumerStatefulWidget {
  const FirstSetupHost({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<FirstSetupHost> createState() => _FirstSetupHostState();
}

class _FirstSetupHostState extends ConsumerState<FirstSetupHost> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
  }

  /// 값이 이미 있으면(키·체중·3대 1RM 중 하나) 보여 주지 않고 본 것으로 친다.
  /// 새 기기(웹 첫 로그인 등)는 로컬 DB·설정 캐시가 비어 있으므로, 서버 설정과 동기화 내려받기를 먼저 끝내고 본다.
  /// 1RM은 로컬에 아직 없어도 서버 집계(records)에 있으면 있는 것으로 친다.
  Future<bool> _hasValues() async {
    await ref.read(settingsProvider.notifier).refreshFromServer();
    if (!mounted) return true;
    if (ref.read(settingsProvider).heightCm != null) return true;
    try {
      await ref.read(syncServiceProvider).syncNow().timeout(const Duration(seconds: 20));
    } catch (_) {}
    if (!mounted) return true;
    final body = await ref.read(bodyRepositoryProvider).watchMeasurements().first;
    if (body.isNotEmpty) return true;
    for (final id in big3Ids) {
      final repo = ref.read(recordsRepositoryProvider);
      if ((await repo.oneRms(id)).isNotEmpty) return true;
      final rec = await repo.records(id);
      if (rec.latestMeasured != null || rec.oneRmSource == OneRmSource.MEASURED) return true;
    }
    return false;
  }

  Future<void> _check() async {
    if (!mounted || !ref.read(firstSetupPendingProvider)) return;
    if (ref.read(authControllerProvider) != AuthStatus.signedIn) return;
    ref.read(firstSetupPendingProvider.notifier).set(false);
    final id = firstSetupUserId(ref);
    try {
      if (await firstSetupSeen(id)) return;
      if (await _hasValues()) {
        await markFirstSetupSeen(id);
        return;
      }
    } catch (_) {
      return;
    }
    if (mounted) context.push(Routes.firstSetup);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<bool>(firstSetupPendingProvider, (_, next) {
      if (next) _check();
    });
    return widget.child;
  }
}
