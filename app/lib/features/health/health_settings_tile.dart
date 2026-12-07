// 설정 → "건강 앱 연동 (Health Connect)": 켜기 스위치, 권한 상태, 마지막 가져온 시각·개수, 지금 가져오기, 미설치 안내.
// 웹·안드로이드가 아닌 플랫폼에서는 아무것도 그리지 않는다.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/platform/capabilities.dart';
import '../../l10n/gen/app_localizations.dart';
import 'health_import.dart';
import 'health_providers.dart';
import 'health_report_dialog.dart';
import 'health_source.dart';

class HealthSettingsTile extends ConsumerStatefulWidget {
  const HealthSettingsTile({super.key});

  @override
  ConsumerState<HealthSettingsTile> createState() => _HealthSettingsTileState();
}

class _HealthSettingsTileState extends ConsumerState<HealthSettingsTile> {
  HealthPrefs _prefs = const HealthPrefs();
  HealthAvailability? _availability;
  bool _permitted = false;
  bool _busy = false;
  bool _loaded = false;
  HealthImportReport? _report;

  @override
  void initState() {
    super.initState();
    if (supportsHealthConnect) _refresh();
  }

  Future<void> _refresh() async {
    final src = ref.read(healthSourceProvider);
    final prefs = await HealthPrefs.load();
    var avail = HealthAvailability.unavailable;
    var permitted = false;
    try {
      avail = await src.availability();
      if (avail == HealthAvailability.available) permitted = await src.hasPermissions();
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _prefs = prefs;
      _availability = avail;
      _permitted = permitted;
      _loaded = true;
    });
  }

  void _toast(String msg) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));

  Future<void> _toggle(bool on) async {
    final l = AppLocalizations.of(context);
    if (!on) {
      final next = _prefs.copyWith(enabled: false);
      await next.save();
      setState(() => _prefs = next);
      return;
    }
    setState(() => _busy = true);
    try {
      final src = ref.read(healthSourceProvider);
      final ok = _permitted || await src.requestPermissions();
      if (!ok) {
        if (mounted) _toast(l.healthPermissionDeniedToast);
        await _refresh();
        return;
      }
      final next = _prefs.copyWith(enabled: true);
      await next.save();
      if (mounted) setState(() => _prefs = next);
      await _import(force: true);
    } catch (_) {
      if (mounted) _toast(l.healthImportFailed);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _import({bool force = true}) async {
    final l = AppLocalizations.of(context);
    setState(() => _busy = true);
    try {
      final r = await ref.read(healthImportServiceProvider).importNow(force: force);
      if (!mounted) return;
      _toast(switch (r.status) {
        HealthImportStatus.done => l.healthImported(r.count),
        HealthImportStatus.noPermission => l.healthPermissionDeniedToast,
        HealthImportStatus.unavailable => l.healthUnavailable,
        _ => l.healthImportFailed,
      });
      await _refresh();
      // 직접 가져온 결과는 무엇을 얼마나 읽었는지 설명과 함께 보여 준다(0건이어도 이유를 알 수 있게).
      if (r.report != null) {
        if (mounted) setState(() => _report = r.report);
        if (mounted && force) await showHealthReport(context, r.report!);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!supportsHealthConnect || !_loaded) return const SizedBox.shrink();
    final l = AppLocalizations.of(context);
    final avail = _availability ?? HealthAvailability.unavailable;
    final fmt = DateFormat.yMd(Localizations.localeOf(context).toString()).add_Hm();

    if (avail == HealthAvailability.unavailable) {
      return ListTile(
        key: const Key('health-unavailable'),
        leading: const Icon(Icons.favorite_border),
        title: Text(l.healthTitle),
        subtitle: Text(l.healthUnavailable),
        enabled: false,
      );
    }
    if (avail == HealthAvailability.needsInstall) {
      return ListTile(
        key: const Key('health-install'),
        leading: const Icon(Icons.favorite_border),
        title: Text(l.healthTitle),
        subtitle: Text(l.healthInstallPrompt),
        trailing: const Icon(Icons.open_in_new),
        onTap: () => ref.read(healthSourceProvider).openInstall(),
      );
    }

    final last = _prefs.lastImportedAt;
    return Column(
      children: [
        SwitchListTile(
          key: const Key('health-switch'),
          secondary: const Icon(Icons.favorite_border),
          title: Text(l.healthTitle),
          subtitle: Text(l.healthSubtitle),
          value: _prefs.enabled,
          onChanged: _busy ? null : _toggle,
        ),
        if (_prefs.enabled) ...[
          ListTile(
            key: const Key('health-permission'),
            dense: true,
            title: Text(l.healthPermissionLabel),
            trailing: Text(_permitted ? l.healthPermissionGranted : l.healthPermissionDenied),
            onTap: _permitted ? null : () => _toggle(true),
          ),
          ListTile(
            key: const Key('health-last'),
            dense: true,
            title: Text(l.healthLastImport),
            subtitle: Text(
              last == null ? l.healthNeverImported : l.healthLastImportValue(fmt.format(last.toLocal()), _prefs.lastCount),
            ),
          ),
          ListTile(
            key: const Key('health-import-now'),
            leading: _busy
                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.sync),
            title: Text(l.healthImportNow),
            enabled: !_busy,
            onTap: _busy ? null : _import,
          ),
          if (_report != null)
            ListTile(
              key: const Key('health-report-open'),
              dense: true,
              leading: const Icon(Icons.fact_check_outlined),
              title: Text(l.revCHealthDetails),
              onTap: () => showHealthReport(context, _report!),
            ),
        ],
      ],
    );
  }
}
