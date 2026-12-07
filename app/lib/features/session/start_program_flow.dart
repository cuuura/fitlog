import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/dto.dart' show Session;
import '../../core/api/program_dto.dart' show PlannedWorkout;
import '../../core/routes.dart';
import '../../core/settings/settings_controller.dart';
import '../../core/ui/confirm.dart';
import '../../data/providers.dart';
import '../programs/slot_ui.dart';
import '../../l10n/gen/app_localizations.dart';
import 'fatigue_banner.dart';
import 'start_preview_sheet.dart';
import 'session_controller.dart';

/// 아무것도 기록하지 않은 자유 세션(버리고 새로 시작할지 물을 수 있는 세션).
bool isEmptyFreeSession(Session s) => s.programInstanceId == null && s.scheduledWorkoutId == null && s.exercises.every((e) => e.sets.isEmpty);

/// 새 세션을 시작해도 되는지 확인한다(프로그램 회차·예정 운동 시작이 같이 쓴다).
/// 진행 중 세션이 비어 있는 자유 세션이면 버리고 시작할지 묻고, 그 밖의 진행 중 세션이 있으면
/// 안내만 하고 false를 돌려준다. (startSession이 기존 활성 세션을 그대로 돌려주는 것을 막는다.)
/// 시작해도 되면 true(필요하면 비어 있는 자유 세션을 지운 뒤).
Future<bool> prepareToStartSession(BuildContext context, WidgetRef ref) async {
  final l = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final controller = ref.read(sessionControllerProvider);
  final active = await ref.read(sessionRepositoryProvider).watchActiveSession().first;
  if (active == null) return true;
  final emptyFree = isEmptyFreeSession(active);
  if (!emptyFree) {
    messenger.showSnackBar(SnackBar(content: Text(l.homeStartFinishFirst)));
    return false;
  }
  if (!context.mounted) return false;
  final ok = await confirmAction(
    context,
    title: l.homeStartDiscardTitle,
    body: l.homeStartDiscardBody,
    action: l.homeStartDiscardAction,
    destructive: true,
    dialogKey: const Key('discard-free-dialog'),
    cancelKey: const Key('discard-free-cancel'),
    confirmKey: const Key('discard-free-confirm'),
  );
  if (!ok) return false;
  await controller.deleteSession(active.id);
  return true;
}

/// 프로그램 회차를 시작하는 공통 진입점(홈·프로그램 상세).
Future<void> startProgramFlow(
  BuildContext context,
  WidgetRef ref, {
  required String instanceId,
  required String programName,
}) async {
  final l = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final router = GoRouter.of(context);
  final controller = ref.read(sessionControllerProvider);
  try {
    if (!await prepareToStartSession(context, ref)) return;
    // v1.2 3차: 아직 안 고른 슬롯이 있으면 시작 전에 고르게 한다(진행 중 세션이 생기면 swap이 409라서).
    // '건너뛰고 시작'이면 그 종목은 이번 운동에서 빠지고, 시트를 그냥 닫으면 시작을 취소한다.
    if (!context.mounted) return;
    if (!await _chooseUnchosenSlots(context, ref, instanceId)) return;
    // 시작 전 미리보기(부위별 세트·예상 시간). v1.1 FTG-2: 켜 두었으면 컨디션 입력이 같은 시트 아래에 붙는다
    // (선택, 비워도 시작). 그냥 닫으면 시작 취소, [수정]은 회차 관리 화면으로.
    final askReadiness = ref.read(settingsProvider).readinessCheckEnabled;
    if (!context.mounted) return;
    final data = await _previewData(context, ref, instanceId, programName);
    if (!context.mounted) return;
    final r = await showStartPreview(
      context,
      data: data,
      askReadiness: askReadiness,
      reload: () async => context.mounted ? _previewData(context, ref, instanceId, programName) : null,
    );
    if (r == null) return;
    if (r.edit) {
      router.push(Routes.instanceDetail(instanceId));
      return;
    }
    final readiness = r.readiness;
    final s = await controller.startProgram(instanceId, programName: programName, readiness: readiness);
    if (s.programInstanceId != instanceId) {
      // 다른 세션이 그대로 돌아온 경우: 계획이 없는 화면으로 보내지 않는다.
      messenger.showSnackBar(SnackBar(content: Text(l.homeStartFinishFirst)));
      return;
    }
    router.push(Routes.session);
    // 온라인이면 피로도를 물어 배너를 띄운다(기다리지 않는다, 실패하면 배너 없음).
    if (askReadiness) unawaited(checkFatigue(ref, s, readiness));
  } catch (_) {
    messenger.showSnackBar(SnackBar(content: Text(l.homePlanStartError)));
  }
}

/// 미리보기 내용. 계획을 못 읽으면(오프라인 등) null: 요약 없이 시트만 보여 주고 시작은 그대로 된다.
Future<StartPreviewData?> _previewData(
  BuildContext context,
  WidgetRef ref,
  String instanceId,
  String programName,
) async {
  try {
    final plan = await ref.read(planCacheProvider).nextPlan(instanceId);
    if (plan == null) return null;
    final exercises = await ref.read(exerciseRepositoryProvider).watchAll().first;
    if (!context.mounted) return null;
    return previewFromPlan(context, plan, {for (final e in exercises) e.id: e}, programName: programName);
  } catch (_) {
    return null;
  }
}

/// 다음 회차의 안 고른 슬롯을 차례로 고르게 한다. 계속해도 되면 true, 취소면 false.
/// 계획을 못 읽으면(오프라인 등) 묻지 않고 true(고르지 않은 종목은 세션에서 빠진다).
Future<bool> _chooseUnchosenSlots(BuildContext context, WidgetRef ref, String instanceId) async {
  PlannedWorkout? plan;
  try {
    plan = await ref.read(planCacheProvider).nextPlan(instanceId);
  } catch (_) {
    return true;
  }
  if (plan == null) return true;
  for (final e in plan.exercises) {
    if (e.exerciseId != null || e.slot == null) continue;
    if (!context.mounted) return false;
    final r = await chooseSlot(
      context,
      ref,
      instanceId: instanceId,
      liftKey: e.key,
      label: e.slot!.label,
      allowSkip: true,
    );
    if (r == SlotResult.cancelled) return false;
  }
  return true;
}
