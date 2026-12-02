// 빠른 검색 항목 모델과 정렬. 위젯과 분리해 테스트하기 쉽게 둔다.
import 'package:material_ui/material_ui.dart';

import 'palette_match.dart';

enum PaletteSection { screen, exercise, program, session, action }

class PaletteItem {
  const PaletteItem({
    required this.id,
    required this.section,
    required this.title,
    required this.path,
    required this.icon,
    this.subtitle,
    this.keywords = const [],
    this.go = false,
  });

  /// 같은 항목을 다시 찾기 위한 키(최근 선택용).
  final String id;
  final PaletteSection section;
  final String title;
  final String? subtitle;
  final List<String> keywords;
  final String path;
  final IconData icon;

  /// true 면 context.go(탭 이동), false 면 push.
  final bool go;
}

/// 이번 실행 동안만 기억하는 최근 선택(메모리).
final List<String> _recentIds = [];

List<String> get paletteRecentIds => List.unmodifiable(_recentIds);

void paletteRememberPick(String id) {
  _recentIds.remove(id);
  _recentIds.insert(0, id);
  if (_recentIds.length > 5) _recentIds.removeRange(5, _recentIds.length);
}

void paletteClearRecent() => _recentIds.clear();

/// 빈 검색어: 최근 선택(있는 것만) 다음에 화면 목록. 검색어가 있으면 점수순(같으면 원래 순서)으로 거르고
/// 구역은 가장 좋은 항목이 속한 구역부터 묶는다.
List<PaletteItem> paletteFilter(String query, List<PaletteItem> all, {List<String> recent = const []}) {
  final q = query.trim();
  if (q.isEmpty) {
    final byId = {for (final i in all) i.id: i};
    return [
      for (final id in recent) ?byId[id],
      for (final i in all)
        if (i.section == PaletteSection.screen && !recent.contains(i.id)) i,
    ];
  }
  final scored = <(PaletteItem, int, int)>[];
  for (var n = 0; n < all.length; n++) {
    final i = all[n];
    final s = paletteBestScore(q, [i.title, ...i.keywords]);
    if (s != null) scored.add((i, s, n));
  }
  scored.sort((a, b) => b.$2 != a.$2 ? b.$2.compareTo(a.$2) : a.$3.compareTo(b.$3));
  final order = <PaletteSection>[];
  for (final e in scored) {
    if (!order.contains(e.$1.section)) order.add(e.$1.section);
  }
  return [
    for (final sec in order)
      for (final e in scored)
        if (e.$1.section == sec) e.$1,
  ];
}
