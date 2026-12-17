// 설정 → '진단 정보 내보내기'. 진행 중·멈춘 프로그램 전부의 진단 정보와 앱·서버·동기화 상태를 한 번에 모은다.
// 문제 신고용이라 개인 정보(계정·이름·이메일·토큰·몸 기록·운동 기록 내용)는 담지 않는다. id·요일·날짜·개수만.
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_providers.dart';
import '../../core/api/dto.dart';
import '../../core/api/history_dto.dart';
import '../../core/api/program_dto.dart';
import '../../core/clock.dart';
import '../../core/config.dart';
import '../../data/providers.dart';
import '../../domain/repositories.dart';
import '../../l10n/gen/app_localizations.dart';
import '../export/export_saver.dart';
import '../health/health_import.dart';
import '../programs/instance_diagnostics.dart';
import '../rest_timer/rest_sound.dart';
import '../session/session_controller.dart';
import '../sync_status/sync_status_provider.dart';

/// 프로그램 하나 분량(읽지 못한 것은 [error]에 이유만).
class InstanceDiagInput {
  const InstanceDiagInput({required this.instance, this.plan = const [], this.history = const [], this.error});
  final Instance instance;
  final List<PlannedWorkout> plan;
  final List<InstanceChange> history;
  final String? error;
}

String _short(Object? e) {
  final s = '$e'.replaceAll(RegExp(r'\s+'), ' ');
  return s.length > 200 ? '${s.substring(0, 200)}…' : s;
}

/// 전체 진단 정보(순수 함수). 값은 호출자가 모아서 넘긴다.
Map<String, Object?> buildFullDiagnostics({
  required DateTime now,
  required String apiBaseUrl,
  required String platform,
  required String locale,
  String? serverVersion,
  SyncStatus? sync,
  Session? activeSession,
  List<InstanceDiagInput> instances = const [],
  String? instancesError,
  HealthPrefs? health,
  RestSoundSettings? restSound,
  Session? lastSession,
}) {
  final local = now.toLocal();
  return {
    'kind': 'fitlog-diagnostics',
    'version': 1,
    'exportedAt': local.toIso8601String(),
    'utcOffsetMinutes': local.timeZoneOffset.inMinutes,
    'app': {
      'platform': platform,
      'locale': locale,
      'apiBaseUrl': apiBaseUrl,
      'releaseBuild': kReleaseMode,
      'buildNumber': AppConfig.buildNumber,
      'buildSha': AppConfig.buildSha,
    },
    'server': {'version': serverVersion},
    if (sync != null)
      'sync': {
        'phase': sync.phase.name,
        'pending': sync.pending,
        'lastSyncedAt': sync.lastSyncedAt?.toUtc().toIso8601String(),
        'lastError': sync.lastError == null ? null : _short(sync.lastError),
      },
    'activeSession': activeSession == null
        ? null
        : {
            'id': activeSession.id,
            'startedAt': activeSession.startedAt.toUtc().toIso8601String(),
            'programInstanceId': activeSession.programInstanceId,
            'planSeq': activeSession.planSeq,
            'planDayKey': activeSession.planDayKey,
            'exercises': activeSession.exercises.length,
            'sets': activeSession.exercises.fold<int>(0, (n, e) => n + e.sets.length),
            'completedSets': activeSession.exercises.fold<int>(0, (n, e) => n + e.sets.where((s) => s.isCompleted).length),
          },
    // 가장 최근에 끝낸 세션의 세트 목표(횟수 범위가 어떻게 저장됐는지 확인용). 메모·이름은 담지 않는다.
    if (lastSession != null)
      'lastSession': {
        'id': lastSession.id,
        'startedAt': lastSession.startedAt.toUtc().toIso8601String(),
        'planSeq': lastSession.planSeq,
        'planDayKey': lastSession.planDayKey,
        'exercises': [
          for (final e in lastSession.exercises)
            {
              'exerciseId': e.exerciseId,
              'liftKey': e.liftKey,
              'sets': [
                for (final w in e.sets)
                  {
                    'warmup': w.isWarmup,
                    'done': w.isCompleted,
                    'kg': w.weightKg,
                    'reps': w.reps,
                    'targetKg': w.targetWeightKg,
                    'targetReps': w.targetReps,
                    'targetRepsMax': w.targetRepsMax,
                    'amrap': w.isAmrap,
                  },
              ],
            },
        ],
      },
    'instanceCount': instances.length,
    'instancesError': ?instancesError,
    'instances': [
      for (final i in instances)
        {
          ...buildInstanceDiagnostics(
            instance: i.instance,
            plan: i.plan,
            history: i.history,
            now: now,
            apiBaseUrl: apiBaseUrl,
          )..remove('apiBaseUrl')..remove('copiedAt'),
          if (i.error != null) 'error': i.error,
          // 다음 회차의 세트 목표(서버가 준 계획 그대로).
          if (i.plan.isNotEmpty)
            'nextPlanSets': [
              for (final e in i.plan.first.exercises)
                {
                  'key': e.key,
                  'exerciseId': e.exerciseId,
                  'sets': [
                    for (final ps in e.sets)
                      {
                        'warmup': ps.isWarmup,
                        'targetKg': ps.targetWeightKg,
                        'targetReps': ps.targetReps,
                        'targetRepsMax': ps.targetRepsMax,
                        'amrap': ps.isAmrap,
                      },
                  ],
                },
            ],
        },
    ],
    if (health != null)
      'healthImport': {
        'enabled': health.enabled,
        'lastRunAt': health.lastRunAt?.toIso8601String(),
        'watermark': health.watermark?.toIso8601String(),
        'lastCount': health.lastCount,
        'lastImportedAt': health.lastImportedAt?.toIso8601String(),
      },
    if (restSound != null) 'restSound': {'sound': restSound.sound.name, 'alarmStream': restSound.alarmStream},
  };
}

String fullDiagnosticsJson(Map<String, Object?> m) => const JsonEncoder.withIndent('  ').convert(m);

/// 서버 버전(빌드 커밋). 못 읽으면 null.
typedef ServerVersionReader = Future<String?> Function();

final serverVersionReaderProvider = Provider<ServerVersionReader>((ref) {
  return () async {
    try {
      final r = await ref
          .read(dioProvider)
          .getUri<Object?>(
            Uri.parse(AppConfig.apiBaseUrl).resolve('/health/version'),
            options: Options(responseType: ResponseType.plain, receiveTimeout: const Duration(seconds: 8)),
          );
      final t = '${r.data ?? ''}'.trim();
      return t.isEmpty ? null : (t.length > 80 ? t.substring(0, 80) : t);
    } catch (_) {
      return null;
    }
  };
});

/// 진행 중·멈춘 프로그램 전부와 앱 상태를 읽어 진단 정보를 만든다. 일부를 못 읽어도 나머지는 담는다.
Future<Map<String, Object?>> collectFullDiagnostics(WidgetRef ref, {required String locale}) async {
  final repo = ref.read(programRepositoryProvider);
  final inputs = <InstanceDiagInput>[];
  String? listError;
  try {
    final all = await repo.listInstances();
    final open = all.where((i) => i.status == InstanceStatus.ACTIVE || i.status == InstanceStatus.PAUSED);
    for (final brief in open.take(20)) {
      var inst = brief;
      var plan = const <PlannedWorkout>[];
      var history = const <InstanceChange>[];
      final errors = <String>[];
      try {
        inst = await repo.getInstance(brief.id); // 목록 응답에는 정의(날별 요일)가 없다
      } catch (e) {
        errors.add('instance: ${_short(e)}');
      }
      try {
        plan = await repo.plan(brief.id, count: 8);
      } catch (e) {
        errors.add('plan: ${_short(e)}');
      }
      try {
        history = await repo.listInstanceChanges(brief.id);
      } catch (e) {
        errors.add('history: ${_short(e)}');
      }
      inputs.add(
        InstanceDiagInput(instance: inst, plan: plan, history: history, error: errors.isEmpty ? null : errors.join(' / ')),
      );
    }
  } catch (e) {
    listError = _short(e);
  }
  Session? active;
  try {
    active = ref.read(activeSessionProvider).value;
  } catch (_) {}
  HealthPrefs? health;
  RestSoundSettings? sound;
  try {
    health = await HealthPrefs.load();
    sound = await loadRestSoundSettings();
  } catch (_) {}
  Session? last;
  try {
    final done = await ref.read(sessionRepositoryProvider).watchFinishedSessions().first;
    if (done.isNotEmpty) last = done.reduce((a, b) => a.startedAt.isAfter(b.startedAt) ? a : b);
  } catch (_) {}
  return buildFullDiagnostics(
    now: ref.read(clockProvider)(),
    apiBaseUrl: AppConfig.apiBaseUrl,
    platform: kIsWeb ? 'web' : defaultTargetPlatform.name,
    locale: locale,
    serverVersion: await ref.read(serverVersionReaderProvider)(),
    sync: ref.read(syncStatusProvider).value,
    activeSession: active,
    instances: inputs,
    instancesError: listError,
    health: health,
    restSound: sound,
    lastSession: last,
  );
}

/// 설정 목록의 '진단 정보 내보내기' 줄.
class DiagnosticsExportTile extends ConsumerWidget {
  const DiagnosticsExportTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    return ListTile(
      key: const Key('diagExportTile'),
      title: Text(l.diagExportTitle),
      subtitle: Text('${l.diagExportDesc}\n${l.diagAppBuild(AppConfig.buildLabel)}', key: const Key('diagAppBuild')),
      isThreeLine: true,
      trailing: const Icon(Icons.chevron_right),
      onTap: () => showDialog<void>(context: context, builder: (_) => const _DiagnosticsDialog()),
    );
  }
}

class _DiagnosticsDialog extends ConsumerStatefulWidget {
  const _DiagnosticsDialog();

  @override
  ConsumerState<_DiagnosticsDialog> createState() => _DiagnosticsDialogState();
}

class _DiagnosticsDialogState extends ConsumerState<_DiagnosticsDialog> {
  String? _json;
  int _count = 0;
  bool _failed = false;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final locale = Localizations.localeOf(context).toLanguageTag();
    collectFullDiagnostics(ref, locale: locale).then(
      (m) {
        if (!mounted) return;
        setState(() {
          _count = (m['instanceCount'] as int?) ?? 0;
          _json = fullDiagnosticsJson(m);
        });
      },
      onError: (_) {
        if (mounted) setState(() => _failed = true);
      },
    );
  }

  Future<void> _copy() async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final nav = Navigator.of(context);
    await Clipboard.setData(ClipboardData(text: _json!));
    nav.pop();
    messenger.showSnackBar(SnackBar(content: Text(l.diagCopied)));
  }

  Future<void> _share() async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final nav = Navigator.of(context);
    final t = ref.read(clockProvider)().toLocal();
    String p(int n) => n.toString().padLeft(2, '0');
    final name = 'fitlog-diagnostics-${t.year}${p(t.month)}${p(t.day)}-${p(t.hour)}${p(t.minute)}.json';
    try {
      await ref.read(exportSaverProvider).save(fileName: name, content: _json!, mimeType: 'application/json');
      nav.pop();
    } catch (_) {
      messenger.showSnackBar(SnackBar(content: Text(l.diagExportFailed)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final json = _json;
    final Widget body;
    if (_failed) {
      body = Text(l.diagExportFailed, key: const Key('diagExportError'));
    } else if (json == null) {
      body = Row(
        key: const Key('diagExportLoading'),
        children: [
          const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
          const SizedBox(width: 16),
          Expanded(child: Text(l.diagExportLoading)),
        ],
      );
    } else {
      body = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l.diagExportReady(_count, (utf8.encode(json).length / 1024).ceil()), key: const Key('diagExportReady')),
          const SizedBox(height: 8),
          Text(l.diagExportPrivacy, style: Theme.of(context).textTheme.bodySmall),
        ],
      );
    }
    return AlertDialog(
      title: Text(l.diagExportTitle),
      content: body,
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(l.commonCancel)),
        if (json != null) ...[
          TextButton(key: const Key('diagExportCopy'), onPressed: _copy, child: Text(l.diagExportCopy)),
          FilledButton(key: const Key('diagExportShare'), onPressed: _share, child: Text(l.diagExportShare)),
        ],
      ],
    );
  }
}
