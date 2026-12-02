// 웹 셸: 넓으면 왼쪽 내비(232px), 좁으면 하단 내비 + 위쪽 "앱에서 기록해요" 띠.
// 목적지는 이번 주·계획·프로그램·기록·분석 5개. 운동 수행은 웹에 없다.
import 'package:flutter/foundation.dart' show defaultTargetPlatform, TargetPlatform;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/auth/auth_controller.dart';
import '../../core/routes.dart';
import '../../core/theme.dart';
import '../../l10n/gen/app_localizations.dart';
import '../sync_status/sync_status_indicator.dart';
import '../trainer/trainer_providers.dart' show trainerEnabledProvider;
import 'app_download_button.dart';
import 'palette/web_palette.dart';
import 'web_mode.dart';

/// 웹 목적지 개수. 라우터의 앞쪽 가지 5개가 여기에 대응한다(그 뒤 가지는 설정·MY 하위 화면).
const webNavCount = 5;

/// v2.0 트레이너 '회원' 가지의 인덱스(내비 목적지 5개 + MY 가지 뒤). 트레이너 모드일 때만 내비에 나온다.
const webMembersBranch = 6;

class _Dest {
  const _Dest(this.key, this.icon, this.selectedIcon);
  final String key;
  final IconData icon;
  final IconData selectedIcon;
}

const _dests = [
  _Dest('week', Icons.today_outlined, Icons.today),
  _Dest('plan', Icons.calendar_month_outlined, Icons.calendar_month),
  _Dest('programs', Icons.view_list_outlined, Icons.view_list),
  _Dest('history', Icons.history, Icons.history),
  _Dest('analysis', Icons.insights_outlined, Icons.insights),
];

List<String> _labels(AppLocalizations l) => [l.webNavWeek, l.webNavPlan, l.webNavPrograms, l.webNavHistory, l.webNavAnalysis];

class WebShell extends ConsumerWidget {
  const WebShell({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  void _go(int i) => navigationShell.goBranch(i, initialLocation: i == navigationShell.currentIndex);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final wide = MediaQuery.sizeOf(context).width >= webWideBreakpoint;
    final idx = navigationShell.currentIndex;
    final trainer = ref.watch(trainerEnabledProvider);
    final content = _WebContentFrame(child: navigationShell);
    if (wide) {
      return WebPaletteShortcuts(
        onOpen: () => showWebPalette(context),
        child: Scaffold(
          body: Row(
            children: [
              _SideNav(selected: idx < webNavCount ? idx : (idx == webMembersBranch ? webNavCount : -1), onSelect: _go),
              VerticalDivider(width: 1, thickness: 1, color: AppColors.of(context).line),
              Expanded(child: content),
            ],
          ),
        ),
      );
    }
    final l = AppLocalizations.of(context);
    final labels = _labels(l);
    return Scaffold(
      body: Column(
        children: [
          const _TopBanner(),
          Expanded(child: content),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        key: const Key('web-bottom-nav'),
        selectedIndex: (trainer && idx == webMembersBranch) ? webNavCount : idx.clamp(0, webNavCount - 1),
        onDestinationSelected: (i) => _go(i == webNavCount ? webMembersBranch : i),
        destinations: [
          for (var i = 0; i < webNavCount; i++)
            NavigationDestination(
              key: Key('web-nav-${_dests[i].key}'),
              icon: Icon(_dests[i].icon),
              selectedIcon: Icon(_dests[i].selectedIcon),
              label: labels[i],
            ),
          if (trainer)
            NavigationDestination(
              key: const Key('web-nav-members'),
              icon: const Icon(Icons.groups_outlined),
              selectedIcon: const Icon(Icons.groups),
              label: l.trainerNavMembers,
            ),
        ],
      ),
    );
  }
}

/// 본문 영역: 최대 폭 1240, 안쪽 여백 24/28. 넓은 화면에서는 가운데에 둔다.
class _WebContentFrame extends StatelessWidget {
  const _WebContentFrame({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= webWideBreakpoint;
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        key: const Key('web-content'),
        constraints: const BoxConstraints(maxWidth: 1240),
        child: Padding(
          padding: wide ? const EdgeInsets.symmetric(horizontal: 28, vertical: 24) : EdgeInsets.zero,
          child: child,
        ),
      ),
    );
  }
}

class _SideNav extends ConsumerWidget {
  const _SideNav({required this.selected, required this.onSelect});
  final int selected;
  final void Function(int) onSelect;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final labels = _labels(l);
    final me = ref.watch(authControllerProvider) == AuthStatus.signedIn ? ref.read(authControllerProvider.notifier).me : null;
    final name = me == null ? '' : (me.displayName ?? me.username ?? me.email);
    return SizedBox(
      width: 232,
      child: Container(
        key: const Key('web-side-nav'),
        color: Theme.of(context).colorScheme.surface,
        padding: const EdgeInsets.fromLTRB(12, 20, 12, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 20),
              child: Text(
                'FitLog',
                style: AppNum.style(context, 28, weight: FontWeight.w700, color: c.accentStrong),
              ),
            ),
            _SearchButton(onTap: () => showWebPalette(context)),
            const SizedBox(height: 8),
            for (var i = 0; i < webNavCount; i++)
              _SideItem(
                key: Key('web-nav-${_dests[i].key}'),
                icon: selected == i ? _dests[i].selectedIcon : _dests[i].icon,
                label: labels[i],
                selected: selected == i,
                onTap: () => onSelect(i),
              ),
            if (ref.watch(trainerEnabledProvider))
              _SideItem(
                key: const Key('web-nav-members'),
                icon: selected == webNavCount ? Icons.groups : Icons.groups_outlined,
                label: l.trainerNavMembers,
                selected: selected == webNavCount,
                onTap: () => onSelect(webMembersBranch),
              ),
            if (me != null && me.isAdmin)
              _SideItem(
                key: const Key('web-nav-admin'),
                icon: Icons.admin_panel_settings_outlined,
                label: l.accountAdmin,
                selected: false,
                onTap: () => context.go(Routes.admin),
              ),
            const Spacer(),
            const AppDownloadButton(key: Key('web-nav-download')),
            const SizedBox(height: 12),
            const Align(alignment: Alignment.centerLeft, child: SyncStatusIndicator()),
            const SizedBox(height: 4),
            Row(
              children: [
                Expanded(
                  child: InkWell(
                    key: const Key('web-nav-account'),
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                    onTap: () => context.go(Routes.me),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                      child: Row(
                        children: [
                          CircleAvatar(
                            radius: 14,
                            backgroundColor: c.accentSoft,
                            child: Text(
                              name.isEmpty ? '?' : name.characters.first.toUpperCase(),
                              style: TextStyle(color: c.accentStrong, fontWeight: FontWeight.w700, fontSize: 13),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              name.isEmpty ? l.webMy : name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                IconButton(
                  key: const Key('web-nav-settings'),
                  tooltip: l.webSettings,
                  icon: Icon(Icons.settings_outlined, size: 18, color: c.fg2),
                  onPressed: () => context.go(Routes.settings),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// 사이드바의 빠른 검색 진입: "검색  Ctrl K".
class _SearchButton extends StatelessWidget {
  const _SearchButton({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final mac = defaultTargetPlatform == TargetPlatform.macOS || defaultTargetPlatform == TargetPlatform.iOS;
    return InkWell(
      key: const Key('web-nav-search'),
      borderRadius: BorderRadius.circular(AppRadius.sm),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          border: Border.all(color: c.line),
          borderRadius: BorderRadius.circular(AppRadius.sm),
        ),
        child: Row(
          children: [
            Icon(Icons.search, size: 18, color: c.fg2),
            const SizedBox(width: 10),
            Expanded(
              child: Text(AppLocalizations.of(context).webPaletteSearch, style: TextStyle(fontSize: 14, color: c.fg2)),
            ),
            Text(mac ? '⌘ K' : 'Ctrl K', style: TextStyle(fontSize: 12, color: c.fg2)),
          ],
        ),
      ),
    );
  }
}

class _SideItem extends StatelessWidget {
  const _SideItem({super.key, required this.icon, required this.label, required this.selected, required this.onTap});
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Material(
        color: selected ? c.accentSoft : Colors.transparent,
        borderRadius: BorderRadius.circular(AppRadius.sm),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadius.sm),
          onTap: onTap,
          child: Semantics(
            selected: selected,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
              child: Row(
                children: [
                  Icon(icon, size: 20, color: selected ? c.accentStrong : c.fg2),
                  const SizedBox(width: 12),
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      color: selected ? c.accentStrong : c.fg,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 좁은 웹 위쪽 띠: "기록은 앱에서 해요 [앱 받기]" + 설정 진입.
class _TopBanner extends ConsumerWidget {
  const _TopBanner();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    return Material(
      color: c.accentSoft,
      child: SafeArea(
        bottom: false,
        child: SizedBox(
          key: const Key('web-top-banner'),
          height: 40,
          child: Padding(
            padding: const EdgeInsets.only(left: 16, right: 4),
            child: Row(
              children: [
                Icon(Icons.smartphone, size: 16, color: c.accentStrong),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    l.webBannerText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.accentStrong),
                  ),
                ),
                TextButton(
                  key: const Key('web-banner-download'),
                  style: TextButton.styleFrom(visualDensity: VisualDensity.compact, foregroundColor: c.accentStrong),
                  onPressed: () => openAppDownload(ref),
                  child: Text(l.webBannerAction),
                ),
                IconButton(
                  key: const Key('web-banner-me'),
                  tooltip: l.webMy,
                  visualDensity: VisualDensity.compact,
                  icon: Icon(Icons.person_outline, size: 18, color: c.accentStrong),
                  onPressed: () => context.go(Routes.me),
                ),
                IconButton(
                  key: const Key('web-banner-settings'),
                  tooltip: l.webSettings,
                  visualDensity: VisualDensity.compact,
                  icon: Icon(Icons.settings_outlined, size: 18, color: c.accentStrong),
                  onPressed: () => context.go(Routes.settings),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
