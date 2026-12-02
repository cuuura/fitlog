import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/auth_controller.dart';
import '../../core/clock.dart';
import '../../core/platform/capabilities.dart';
import '../../data/providers.dart';
import 'health_connect_source.dart';
import 'health_import.dart';
import 'health_source.dart';

/// 건강 앱 읽기. 테스트는 가짜 [HealthSource]로 override 한다.
final healthSourceProvider = Provider<HealthSource>((ref) => HealthConnectSource());

final healthImportServiceProvider = Provider<HealthImportService>(
  (ref) => HealthImportService(
    source: ref.watch(healthSourceProvider),
    body: ref.watch(bodyRepositoryProvider),
    userId: () => ref.read(authControllerProvider.notifier).me?.id ?? '',
    now: ref.read(clockProvider),
  ),
);

/// 앱이 앞으로 올 때, 켜 둔 사용자는 마지막 가져오기 후 1시간이 지났으면 조용히 가져온다(백그라운드 작업은 v2.0 범위 밖).
class HealthImportLifecycle extends ConsumerStatefulWidget {
  const HealthImportLifecycle({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<HealthImportLifecycle> createState() => _HealthImportLifecycleState();
}

class _HealthImportLifecycleState extends ConsumerState<HealthImportLifecycle> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _onResume);
  }

  void _onResume() {
    if (!supportsHealthConnect) return;
    if (ref.read(authControllerProvider) != AuthStatus.signedIn) return;
    unawaited(ref.read(healthImportServiceProvider).importNow());
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
