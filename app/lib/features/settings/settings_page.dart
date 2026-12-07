import 'full_diagnostics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/dto.dart';
import '../../core/auth/auth_controller.dart';
import '../../core/config.dart';
import '../../core/crash/crash_reporting.dart';
import '../../core/reminders/reminder_scheduler.dart';
import '../../core/reminders/reminder_settings.dart';
import '../../core/routes.dart';
import '../../core/settings/plate_display.dart';
import '../../core/ui/confirm.dart';
import '../../core/settings/settings_controller.dart';
import '../../data/providers.dart';
import '../../l10n/gen/app_localizations.dart';
import '../../core/ui/form_sheet.dart';
import '../../core/units.dart';
import '../health/health_settings_tile.dart';
import '../programs/programs_providers.dart' show instanceListProvider, instanceViewProvider;
import '../rest_timer/rest_sound.dart';
import '../rest_timer/rest_timer_notifier.dart';
import '../sync_status/sync_status_indicator.dart';
import '../trainer/trainer_settings.dart';
import 'privacy_link.dart';

/// ACC-3 설정 + 계정(ACC-5, ACC-6 철회).
class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  static const restOptions = [30, 45, 60, 90, 120, 150, 180, 240, 300];

  static String _e1rmName(AppLocalizations l, E1rmFormula f) => switch (f) {
    E1rmFormula.EPLEY => l.settingsE1rmEpley,
    E1rmFormula.BRZYCKI => l.settingsE1rmBrzycki,
    E1rmFormula.LOMBARDI => l.settingsE1rmLombardi,
  };

  static String _e1rmDesc(AppLocalizations l, E1rmFormula f) => switch (f) {
    E1rmFormula.EPLEY => l.settingsE1rmEpleyDesc,
    E1rmFormula.BRZYCKI => l.settingsE1rmBrzyckiDesc,
    E1rmFormula.LOMBARDI => l.settingsE1rmLombardiDesc,
  };

  Future<void> _update(BuildContext context, WidgetRef ref, Settings next) async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(settingsProvider.notifier).update(next);
    } catch (_) {
      messenger.showSnackBar(SnackBar(content: Text(l.settingsSaveFailed)));
    }
  }

  static String _stepText(double v) => Units.formatProgram(v, WeightUnit.KG, withUnit: false);
  static String _stepLbText(double v) => Units.formatProgram(v, WeightUnit.LB, withUnit: false);

  /// 가장 작은 원판 단위 고르기. 저장하면 계획 무게가 바뀌므로 진행 중 프로그램 캐시를 새로 읽게 한다.
  Future<void> _pickMinPlate(BuildContext context, WidgetRef ref) async {
    final picked = await showFormSheet<double>(
      context,
      builder: (_) => _MinPlateSheet(
        current: ref.read(settingsProvider).minStepKg,
        onSave: (v) async {
          final cur = ref.read(settingsProvider);
          await ref.read(settingsProvider.notifier).update(cur.copyWith(minPlateStepKg: () => v));
        },
      ),
    );
    if (picked == null) return;
    ref.invalidate(instanceListProvider);
    ref.invalidate(instanceViewProvider);
  }

  Future<void> _guard(BuildContext context, Future<void> Function() f) async {
    final messenger = ScaffoldMessenger.of(context);
    final msg = AppLocalizations.of(context).settingsActionFailed;
    try {
      await f();
    } catch (_) {
      messenger.showSnackBar(SnackBar(content: Text(msg)));
    }
  }

  Future<void> _guardWith(BuildContext context, String failMsg, Future<void> Function() f) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await f();
    } catch (_) {
      messenger.showSnackBar(SnackBar(content: Text(failMsg)));
    }
  }

  Future<void> _signOut(BuildContext context, WidgetRef ref) async {
    final l = AppLocalizations.of(context);
    var pending = 0;
    try {
      final st = await ref.read(syncServiceProvider).watchStatus().first.timeout(const Duration(seconds: 2));
      pending = st.pending;
    } catch (_) {}
    if (!context.mounted) return;
    final ok = pending > 0
        ? await confirmAction(
            context,
            title: l.settingsSignOutPendingTitle,
            body: l.settingsSignOutPendingBody(pending),
            action: l.settingsSignOutAnyway,
            confirmKey: const Key('dialogConfirm'),
            destructive: true,
          )
        : await confirmAction(
            context,
            title: l.settingsSignOutConfirmTitle,
            body: l.settingsSignOutConfirmBody,
            action: l.settingsSignOut,
            confirmKey: const Key('dialogConfirm'),
          );
    if (!ok || !context.mounted) return;
    await _guard(context, () => ref.read(authControllerProvider.notifier).signOut());
  }

  Future<void> _deleteAccount(BuildContext context, WidgetRef ref) async {
    final l = AppLocalizations.of(context);
    final ok = await confirmAction(
      context,
      title: l.settingsDeleteConfirmTitle,
      body: l.settingsDeleteConfirmBody,
      action: l.settingsDeleteConfirmAction,
      confirmKey: const Key('dialogConfirm'),
      destructive: true,
    );
    if (!ok || !context.mounted) return;
    await _guard(context, () => ref.read(authControllerProvider.notifier).deleteAccount());
  }

  Future<void> _withdrawHealth(BuildContext context, WidgetRef ref) async {
    final l = AppLocalizations.of(context);
    final ok = await confirmAction(
      context,
      title: l.settingsWithdrawHealth,
      body: l.settingsWithdrawHealthBody,
      action: l.settingsWithdrawAction,
      confirmKey: const Key('dialogConfirm'),
      destructive: true,
    );
    if (!ok || !context.mounted) return;
    await _guard(context, () async {
      final auth = ref.read(authControllerProvider.notifier);
      await auth.recordConsent(ConsentKind.HEALTH_DATA, version: AppConfig.consentVersion, granted: false);
      await auth.refreshMe(); // 필수 동의가 비면 라우터가 동의 화면으로 보낸다.
    });
  }

  /// v1.2 운동 알림(LOG-12). 설정은 기기에만 저장한다.
  List<Widget> _reminderSection(BuildContext context, WidgetRef ref, AppLocalizations l, Widget Function(String) header) {
    final r = ref.watch(reminderSettingsProvider);
    Future<void> set(ReminderSettings next) => _guardWith(
      context,
      l.settingsSaveFailed,
      () => ref.read(reminderSettingsProvider.notifier).update(next),
    );
    return [
      header(l.settingsSectionReminder),
      SwitchListTile(
        key: const Key('reminderEnabled'),
        title: Text(l.reminderEnable),
        subtitle: Text(l.reminderEnableDesc),
        value: r.enabled,
        onChanged: (v) async {
          if (v) await ref.read(reminderSchedulerProvider).requestPermission();
          if (!context.mounted) return;
          await set(r.copyWith(enabled: v));
        },
      ),
      if (r.enabled) ...[
        ListTile(
          key: const Key('reminderTime'),
          title: Text(l.reminderTime),
          subtitle: Text(MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay(hour: r.hour, minute: r.minute), alwaysUse24HourFormat: true)),
          enabled: r.when == ReminderWhen.sameDay,
          onTap: () async {
            final t = await showTimePicker(context: context, initialTime: TimeOfDay(hour: r.hour, minute: r.minute));
            if (t == null || !context.mounted) return;
            await set(r.copyWith(hour: t.hour, minute: t.minute));
          },
        ),
        ListTile(
          title: Text(l.reminderWhen),
          subtitle: Padding(
            padding: const EdgeInsets.only(top: 8),
            child: SegmentedButton<ReminderWhen>(
              key: const Key('reminderWhen'),
              showSelectedIcon: false,
              segments: [
                ButtonSegment(value: ReminderWhen.sameDay, label: Text(l.reminderWhenSameDay)),
                ButtonSegment(value: ReminderWhen.eveBefore, label: Text(l.reminderWhenEve)),
              ],
              selected: {r.when},
              onSelectionChanged: (v) => set(r.copyWith(when: v.first)),
            ),
          ),
        ),
      ],
    ];
  }

  static String _restSoundName(AppLocalizations l, RestSound s) => switch (s) {
    RestSound.device => l.revARestSoundDevice,
    RestSound.beep => l.revARestSoundBeep,
    RestSound.bell => l.revARestSoundBell,
    RestSound.chime => l.revARestSoundChime,
    RestSound.silent => l.revARestSoundSilent,
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final s = ref.watch(settingsProvider);
    ref.watch(authControllerProvider);
    final me = ref.read(authControllerProvider.notifier).me;
    final options = {...restOptions, s.defaultRestSec}.toList()..sort();
    final theme = Theme.of(context);

    Widget header(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
      child: Text(text, style: theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.primary)),
    );

    return Scaffold(
      appBar: AppBar(title: Text(l.settingsTitle)),
      body: ListView(
        children: [
          header(l.settingsSectionTraining),
          ListTile(
            title: Text(l.settingsRestTime),
            subtitle: DropdownButton<int>(
              key: const Key('restDropdown'),
              isExpanded: true,
              value: s.defaultRestSec,
              items: [for (final o in options) DropdownMenuItem(value: o, child: Text(l.settingsRestSeconds(o)))],
              onChanged: (v) => v == null ? null : _update(context, ref, s.copyWith(defaultRestSec: v)),
            ),
          ),
          ListTile(
            title: Text(l.revARestSoundTitle),
            subtitle: Row(
              children: [
                Expanded(
                  child: DropdownButton<RestSound>(
                    key: const Key('restSoundDropdown'),
                    isExpanded: true,
                    value: ref.watch(restSoundProvider).sound,
                    items: [for (final o in RestSound.values) DropdownMenuItem(value: o, child: Text(_restSoundName(l, o)))],
                    onChanged: (v) => v == null ? null : ref.read(restSoundProvider.notifier).setSound(v),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  key: const Key('restSoundPreview'),
                  onPressed: () => ref.read(restSoundProvider.notifier).preview(),
                  child: Text(l.revARestPreview),
                ),
              ],
            ),
          ),
          SwitchListTile(
            key: const Key('restSoundAlarm'),
            title: Text(l.revARestAlarmStream),
            subtitle: Text(l.revARestAlarmStreamDesc),
            value: ref.watch(restSoundProvider).alarmStream,
            onChanged: (v) => ref.read(restSoundProvider.notifier).setAlarmStream(v),
          ),
          SwitchListTile(
            key: const Key('keepScreenOn'),
            title: Text(l.settingsKeepScreenOn),
            subtitle: Text(l.settingsKeepScreenOnDesc),
            value: s.keepScreenOn,
            onChanged: (v) => _update(context, ref, s.copyWith(keepScreenOn: v)),
          ),
          SwitchListTile(
            key: const Key('rpeInput'),
            title: Text(l.settingsRpe),
            subtitle: Text(l.settingsRpeDesc),
            value: s.rpeInputEnabled,
            onChanged: (v) => _update(context, ref, s.copyWith(rpeInputEnabled: v)),
          ),
          SwitchListTile(
            key: const Key('readinessCheck'),
            title: Text(l.settingsReadiness),
            subtitle: Text(l.settingsReadinessDesc),
            value: s.readinessCheckEnabled,
            onChanged: (v) => _update(context, ref, s.copyWith(readinessCheckEnabled: v)),
          ),
          SwitchListTile(
            key: const Key('plateDisplay'),
            title: Text(l.settingsPlateDisplay),
            subtitle: Text(l.settingsPlateDisplayDesc),
            value: ref.watch(plateDisplayProvider),
            onChanged: (v) => ref.read(plateDisplayProvider.notifier).set(v),
          ),
          ListTile(
            title: Text(l.settingsE1rm),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DropdownButton<E1rmFormula>(
                  key: const Key('e1rmDropdown'),
                  isExpanded: true,
                  value: s.e1rmFormula,
                  items: [for (final f in E1rmFormula.values) DropdownMenuItem(value: f, child: Text(_e1rmName(l, f)))],
                  onChanged: (v) => v == null ? null : _update(context, ref, s.copyWith(e1rmFormula: v)),
                ),
                Text('${_e1rmDesc(l, s.e1rmFormula)}\n${l.settingsE1rmNote}', key: const Key('e1rmDesc')),
              ],
            ),
          ),
          ListTile(
            key: const Key('minPlateStep'),
            title: Text(l.settingsMinPlate),
            subtitle: Text(l.settingsMinPlateValue(_stepText(s.minStepKg), _stepLbText(s.minStepKg))),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _pickMinPlate(context, ref),
          ),
          if (ref.watch(restTimerNotifierProvider).supportsExactAlarm)
            ListTile(
              key: const Key('exactAlarm'),
              title: Text(l.settingsExactAlarm),
              subtitle: Text(l.settingsExactAlarmDesc),
              onTap: () => _guard(context, () async {
                await ref.read(restTimerNotifierProvider).requestExactAlarmPermission();
              }),
            ),
          ..._reminderSection(context, ref, l, header),
          header(l.settingsSectionData),
          ListTile(
            key: const Key('csvImportTile'),
            title: Text(l.settingsCsvImport),
            subtitle: Text(l.settingsCsvImportDesc),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push(Routes.csvImport),
          ),
          ListTile(
            key: const Key('mergedExercisesTile'),
            title: Text(l.mergedListTitle),
            subtitle: Text(l.mergedListDesc),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push(Routes.mergedExercises),
          ),
          const HealthSettingsTile(), // v2.0 Health Connect(안드로이드 전용, 웹에서는 숨김)
          header(l.settingsSectionAccount),
          if (me != null)
            ListTile(
              key: const Key('accountTile'),
              title: Text(me.username ?? me.email),
              subtitle: me.isPasswordAccount
                  ? Text(
                      me.displayName == null
                          ? l.authPasswordAccountLabel
                          : '${l.authPasswordAccountLabel} · ${me.displayName}',
                    )
                  : (me.displayName == null ? null : Text(me.displayName!)),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.push(Routes.account),
            ),
          if (me != null && me.isAdmin)
            ListTile(
              key: const Key('settingsAdminTile'),
              title: Text(l.accountAdmin),
              subtitle: Text(l.accountAdminDesc),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.push(Routes.admin),
            ),
          ListTile(
            key: const Key('syncTile'),
            title: Text(l.syncSheetTitle),
            onTap: () => showSyncStatusSheet(context),
          ),
          const DiagnosticsExportTile(),
          ...trainerSettingsSection(context, ref), // v2.0 트레이너 모드·내 트레이너
          if (ref.watch(crashReportingAvailableProvider))
            SwitchListTile(
              key: const Key('crashReport'),
              title: Text(l.qaCrashReportTitle),
              subtitle: Text(l.qaCrashReportDesc),
              value: ref.watch(crashReportingEnabledProvider),
              onChanged: (v) => _guardWith(
                context,
                l.qaCrashReportSaveFailed,
                () => ref.read(crashReportingEnabledProvider.notifier).set(v),
              ),
            ),
          const PrivacyPolicyTile(),
          ListTile(
            key: const Key('withdrawHealth'),
            title: Text(l.settingsWithdrawHealth),
            onTap: () => _withdrawHealth(context, ref),
          ),
          ListTile(key: const Key('signOut'), title: Text(l.settingsSignOut), onTap: () => _signOut(context, ref)),
          ListTile(
            key: const Key('deleteAccount'),
            title: Text(l.settingsDeleteAccount, style: TextStyle(color: theme.colorScheme.error)),
            onTap: () => _deleteAccount(context, ref),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}

class _MinPlateSheet extends StatefulWidget {
  const _MinPlateSheet({required this.current, required this.onSave});
  final double current;
  final Future<void> Function(double) onSave;

  @override
  State<_MinPlateSheet> createState() => _MinPlateSheetState();
}

class _MinPlateSheetState extends State<_MinPlateSheet> {
  late double _picked = widget.current;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return FormSheet<double>(
      title: l.settingsMinPlateSheetTitle,
      submitLabel: l.commonSave,
      submitKey: const Key('minPlate-submit'),
      onSubmit: () async {
        await widget.onSave(_picked);
        return _picked;
      },
      children: [
        Text(l.settingsMinPlateHint, style: theme.textTheme.bodySmall),
        for (final v in Settings.minPlateStepOptions)
          ListTile(
            key: Key('minPlate-$v'),
            contentPadding: EdgeInsets.zero,
            title: Text(l.settingsMinPlateOption(SettingsPage._stepText(v), SettingsPage._stepLbText(v))),
            trailing: (_picked - v).abs() < 1e-9 ? Icon(Icons.check, color: theme.colorScheme.primary) : null,
            selected: (_picked - v).abs() < 1e-9,
            onTap: () => setState(() => _picked = v),
          ),
      ],
    );
  }
}
