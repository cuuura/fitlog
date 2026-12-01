// '시트에서 붙여넣기': 붙여넣은 글을 읽어(형식 자동 인식) → 열 뜻을 맞추고 → 종목 이름을 맞추고 → 프로그램 정의로 만든다.
// 위젯 없는 순수 Dart.
import '../program_definition.dart';
import 'rx.dart';
import 'table_text.dart';

// ---------------------------------------------------------------- 열 뜻

/// 열 뜻. [kind]: day, order, lift, role, count, setIndex, rx, reps, load, rest, week, ignore. week 는 [week](1부터).
class PasteCol {
  const PasteCol(this.kind, [this.week]);
  final String kind;
  final int? week;

  String get id => week == null ? kind : '$kind:$week';
  static PasteCol fromId(String id) {
    final i = id.indexOf(':');
    return i < 0 ? PasteCol(id) : PasteCol(id.substring(0, i), int.parse(id.substring(i + 1)));
  }

  @override
  bool operator ==(Object other) => other is PasteCol && other.id == id;
  @override
  int get hashCode => id.hashCode;
}

const ignoreCol = PasteCol('ignore');

/// 머리글 글자로 열 뜻을 짐작. 모르면 null.
PasteCol? roleOfHeader(String raw) {
  final h = raw.trim().toLowerCase().replaceAll(RegExp(r'[\s_\-]+'), '');
  if (h.isEmpty) return null;
  final wk = RegExp(r'^(?:w|wk|week|주|주차)(\d+)(?:주|주차)?$').firstMatch(h) ?? RegExp(r'^(\d+)(?:w|wk|주|주차|week)$').firstMatch(h);
  if (wk != null) return PasteCol('week', int.parse(wk.group(1)!));
  switch (h) {
    case '날' || '일차' || '요일' || 'day' || 'days' || 'd' || '일' || '날짜':
      return const PasteCol('day');
    case '순서' || 'order' || '#' || 'no' || 'no.' || '번호' || '순번':
      return const PasteCol('order');
    case '종목' || '운동' || '운동명' || '종목명' || 'lift' || 'exercise' || 'name' || '이름' || 'movement':
      return const PasteCol('lift');
    case '구분' || '역할' || 'role' || 'type' || '종류':
      return const PasteCol('role');
    case '세트수' || 'sets' || 'setcount' || 'count' || '세트개수' || '세트갯수':
      return const PasteCol('count');
    case '세트' || 'set' || '세트번호' || 'setno' || 'set#':
      return const PasteCol('setIndex');
    case '처방' || 'prescription' || 'rx' || 'scheme':
      return const PasteCol('rx');
    case '횟수' || '회' || 'reps' || 'rep' || '반복':
      return const PasteCol('reps');
    case '무게' || '중량' || 'weight' || 'load' || '%' || 'kg' || '강도' || 'intensity':
      return const PasteCol('load');
    case '휴식' || 'rest' || '쉬는시간' || '휴식시간':
      return const PasteCol('rest');
  }
  return null;
}

// ---------------------------------------------------------------- 읽기

class PasteTable {
  PasteTable({required this.cells, required this.hasHeader, required this.roles, required this.delimiter});
  final List<List<String>> cells; // 머리글 포함 전체
  bool hasHeader;
  List<PasteCol> roles;
  final String delimiter; // '\t' | ',' | ';'

  List<String> get header => hasHeader ? cells.first : const [];
  List<List<String>> get body => hasHeader ? cells.sublist(1) : cells;
  int get cols => roles.length;

  int get weekCols => roles.where((r) => r.kind == 'week').length;

  /// 주차별 표(주 열이 둘 이상이거나 처방 열이 있고 횟수·무게 열이 없다) 인지, 세트 목록인지.
  bool get isWeekly => roles.any((r) => r.kind == 'week') || (roles.any((r) => r.kind == 'rx') && !roles.any((r) => r.kind == 'reps'));

  int get weeks {
    var w = 0;
    for (final r in roles) {
      if (r.kind == 'week' && r.week! > w) w = r.week!;
    }
    return w;
  }
}

String detectDelimiter(String text) {
  final lines = text.split(RegExp(r'\r?\n')).where((l) => l.trim().isNotEmpty).toList();
  if (lines.isEmpty) return '\t';
  if (lines.any((l) => l.contains('\t'))) return '\t';
  int score(String d) {
    final counts = lines.map((l) => l.split(d).length - 1).toList();
    final first = counts.first;
    if (first == 0) return 0;
    return counts.every((c) => c == first) ? first * 2 + 1 : counts.where((c) => c == first).length;
  }

  final sc = {',': score(','), ';': score(';')};
  if (sc[',']! == 0 && sc[';']! == 0) return '\t';
  return sc[',']! >= sc[';']! ? ',' : ';';
}

bool _looksRx(String s) {
  final t = s.trim();
  if (t.isEmpty) return false;
  try {
    final r = parseRx(t);
    if (r.skip) return t == '쉼';
    return r.kind != null || r.count != null || t.contains(RegExp('[x×]'));
  } on RxFormatException {
    return false;
  }
}

bool _isInt(String s) => RegExp(r'^\d{1,3}$').hasMatch(s.trim());

/// 붙여넣은 글을 표로 읽고 머리글 유무·열 뜻을 짐작한다. 읽을 줄이 없으면 null.
PasteTable? readPaste(String raw) {
  var text = raw;
  if (text.startsWith('﻿')) text = text.substring(1);
  if (text.trim().isEmpty) return null;
  final delim = detectDelimiter(text);
  var cells = parseDelimited(text, delim);
  cells = [
    for (final r in cells)
      if (r.any((c) => c.trim().isNotEmpty)) [for (final c in r) c.trim()],
  ];
  if (cells.isEmpty) return null;
  final n = cells.fold<int>(0, (m, r) => r.length > m ? r.length : m);
  for (final r in cells) {
    while (r.length < n) {
      r.add('');
    }
  }
  final first = cells.first;
  final heads = [for (final c in first) roleOfHeader(c)];
  final known = heads.where((h) => h != null).length;
  final hasRxLike = first.any(_looksRx);
  final header = known >= 2 || (known >= 1 && !hasRxLike && cells.length > 1 && !first.any(_isInt));
  final roles = header ? _rolesFromHeader(first, heads, cells.sublist(1)) : _rolesFromContent(cells);
  return PasteTable(cells: cells, hasHeader: header, roles: roles, delimiter: delim);
}

List<PasteCol> _rolesFromHeader(List<String> first, List<PasteCol?> heads, List<List<String>> body) {
  final out = <PasteCol>[];
  final seen = <String>{};
  for (var i = 0; i < first.length; i++) {
    var r = heads[i] ?? ignoreCol;
    final colVals = [for (final row in body) row[i]];
    if (r.kind == 'setIndex' || r.kind == 'count') {
      // '세트' 머리글인데 칸이 '65% × 5' 같은 처방이면 처방 열.
      if (colVals.where((v) => v.isNotEmpty).isNotEmpty && colVals.where((v) => v.isNotEmpty).every(_looksRx) && r.kind == 'setIndex') {
        r = const PasteCol('rx');
      }
    }
    if (r.kind == 'ignore' && colVals.where((v) => v.isNotEmpty).isNotEmpty && colVals.where((v) => v.isNotEmpty).every(_looksRx)) {
      // 머리글은 모르지만 칸이 처방이면: 아직 주 번호가 안 쓰인 가장 작은 주로.
      var w = 1;
      while (seen.contains('week:$w')) {
        w++;
      }
      r = PasteCol('week', w);
    }
    if (r.kind != 'ignore' && r.kind != 'week' && seen.contains(r.kind)) r = ignoreCol;
    if (r.kind == 'week' && seen.contains(r.id)) r = ignoreCol;
    seen.add(r.id);
    out.add(r);
  }
  return out;
}

List<PasteCol> _rolesFromContent(List<List<String>> rows) {
  final n = rows.first.length;
  final roles = List<PasteCol>.filled(n, ignoreCol);
  final cols = [
    for (var c = 0; c < n; c++) [for (final r in rows) r[c]],
  ];
  bool allRx(int c) => cols[c].where((v) => v.isNotEmpty).isNotEmpty && cols[c].where((v) => v.isNotEmpty).every(_looksRx);
  bool allInt(int c) => cols[c].where((v) => v.isNotEmpty).isNotEmpty && cols[c].where((v) => v.isNotEmpty).every(_isInt);
  bool textual(int c) => cols[c].where((v) => v.isNotEmpty).isNotEmpty && cols[c].every((v) => v.isEmpty || (!_isInt(v) && !_looksRx(v)));
  // 종목 = 글자 칸 중 가장 가변적인 것(없으면 첫 글자 칸).
  int? liftCol;
  var bestVar = -1;
  for (var c = 0; c < n; c++) {
    if (!textual(c)) continue;
    final v = cols[c].toSet().length;
    if (v > bestVar) {
      bestVar = v;
      liftCol = c;
    }
  }
  if (liftCol == null) {
    // 글자 칸이 없으면 첫 칸을 종목으로.
    roles[0] = const PasteCol('lift');
    liftCol = 0;
  } else {
    roles[liftCol] = const PasteCol('lift');
  }
  var week = 1;
  var intsAfter = 0;
  for (var c = 0; c < n; c++) {
    if (c == liftCol) continue;
    if (c < liftCol) {
      roles[c] = c == 0 && (allInt(c) || textual(c)) ? const PasteCol('day') : ignoreCol;
    } else if (allRx(c)) {
      roles[c] = PasteCol('week', week++);
    } else if (allInt(c)) {
      roles[c] = intsAfter++ == 0 ? const PasteCol('setIndex') : const PasteCol('reps');
    } else if (cols[c].where((v) => v.isNotEmpty).every((v) => RegExp(r'^[\d.]+\s*(%|kg)?$').hasMatch(v))) {
      roles[c] = const PasteCol('load');
    } else if (cols[c].where((v) => v.isNotEmpty).every((v) => RegExp(r'(분|초|:)').hasMatch(v))) {
      roles[c] = const PasteCol('rest');
    }
  }
  // 정수 칸 둘 + 무게 칸: 세트 번호, 횟수. 하나뿐이고 주 열이 있으면 세트 수.
  if (week == 2) {
    // 주 열이 하나뿐이면 단일 처방 열.
    final i = roles.indexWhere((r) => r.kind == 'week');
    roles[i] = const PasteCol('rx');
  }
  return roles;
}

// ---------------------------------------------------------------- 종목 이름 맞추기

class ExerciseOption {
  const ExerciseOption({required this.id, required this.nameKo, this.nameEn});
  final String id;
  final String nameKo;
  final String? nameEn;
}

String normName(String s) => s.toLowerCase().replaceAll(RegExp(r'[\s\-_./()·,]+'), '');

/// 흔한 줄임말·별칭 → 같은 뜻 이름들(정규화된 글).
const _aliases = <String, List<String>>{
  'ohp': ['overheadpress', '오버헤드프레스', '밀리터리프레스', 'militarypress', 'shoulderpress'],
  'op': ['overheadpress', '오버헤드프레스'],
  'dl': ['deadlift', '데드리프트'],
  'sq': ['squat', '스쿼트', 'backsquat', '백스쿼트'],
  'bp': ['benchpress', '벤치프레스'],
  'bench': ['benchpress', '벤치프레스'],
  'bbrow': ['barbellrow', '바벨로우'],
  'pendlayrow': ['barbellrow', '바벨로우'],
  'rdl': ['romaniandeadlift', '루마니안데드리프트'],
  'chinup': ['chinup', '친업', '턱걸이'],
  'pullup': ['pullup', '풀업', '턱걸이'],
  '턱걸이': ['pullup', '풀업', 'chinup', '친업'],
  'cgbp': ['closegripbenchpress', '클로즈그립벤치프레스'],
  'frontsquat': ['frontsquat', '프론트스쿼트'],
  '데드': ['deadlift', '데드리프트'],
  '벤치': ['benchpress', '벤치프레스'],
  '프레스': ['overheadpress', '오버헤드프레스'],
  '오버헤드프레스': ['overheadpress'],
};

/// 한 번 맞춘 이름은 다음에도 같은 것으로(세션 동안).
final Map<String, String> rememberedNames = {};

int _lev(String a, String b) {
  if (a == b) return 0;
  if (a.isEmpty) return b.length;
  if (b.isEmpty) return a.length;
  var prev = List<int>.generate(b.length + 1, (i) => i);
  for (var i = 1; i <= a.length; i++) {
    final cur = List<int>.filled(b.length + 1, 0);
    cur[0] = i;
    for (var j = 1; j <= b.length; j++) {
      final cost = a[i - 1] == b[j - 1] ? 0 : 1;
      cur[j] = [cur[j - 1] + 1, prev[j] + 1, prev[j - 1] + cost].reduce((x, y) => x < y ? x : y);
    }
    prev = cur;
  }
  return prev[b.length];
}

class NameMatcher {
  NameMatcher(this.options);
  final List<ExerciseOption> options;

  Set<String> _names(ExerciseOption o) => {normName(o.nameKo), if (o.nameEn != null) normName(o.nameEn!)};

  /// 대소문자·공백·기호를 무시한 같은 이름, 기억한 이름, 별칭으로 정확히 맞춘 종목. 없으면 null.
  ExerciseOption? exact(String raw) {
    final n = normName(raw);
    if (n.isEmpty) return null;
    final mem = rememberedNames[n];
    if (mem != null) {
      final o = options.where((o) => o.id == mem).firstOrNull;
      if (o != null) return o;
    }
    for (final o in options) {
      if (_names(o).contains(n)) return o;
    }
    final al = _aliases[n];
    if (al != null) {
      for (final a in al) {
        for (final o in options) {
          if (_names(o).contains(a)) return o;
        }
      }
    }
    return null;
  }

  /// 'OHP BBB' 처럼 첫 낱말이 별칭인 이름: 그 낱말로 맞춘 종목(자동으로 받아들이지만 안내 표시).
  ExerciseOption? byFirstWord(String raw) {
    final words = raw.trim().split(RegExp(r'\s+'));
    if (words.length < 2) return null;
    return exact(words.first) ?? exact(words.sublist(0, words.length - 1).join(' '));
  }

  double _score(String n, ExerciseOption o) {
    var best = 0.0;
    for (final name in _names(o)) {
      if (name.isEmpty) continue;
      if (name == n) return 1;
      if (name.contains(n) || n.contains(name)) {
        final r = (n.length < name.length ? n.length / name.length : name.length / n.length);
        best = best < 0.5 + r * 0.4 ? 0.5 + r * 0.4 : best;
      }
      final d = _lev(n, name);
      final sim = 1 - d / (n.length > name.length ? n.length : name.length);
      if (sim > best) best = sim;
    }
    return best;
  }

  /// 못 찾은 이름의 추천 종목(비슷한 순).
  List<ExerciseOption> suggest(String raw, {int limit = 8}) {
    final n = normName(raw);
    final al = _aliases[n] ?? const [];
    final scored = [
      for (final o in options) (o, al.any(_names(o).contains) ? 0.95 : _score(n, o)),
    ]..sort((a, b) => b.$2.compareTo(a.$2));
    return [for (final s in scored.take(limit)) s.$1];
  }
}

// ---------------------------------------------------------------- 초안 만들기

class DraftSet {
  DraftSet({required this.count, required this.rx, this.restSec});
  int count;
  final List<Rx> rx; // 주차별(주차 열이 없으면 하나)
  int? restSec;
}

class DraftExercise {
  DraftExercise({required this.rawLift, this.accessory = false});
  final String rawLift;
  bool accessory;
  final List<DraftSet> sets = [];

  /// 맞춘 종목 id. null 이면 아직 못 맞춘 것.
  String? exerciseId;
  String? matchNote;
}

class DraftDay {
  DraftDay(this.name);
  final String name;
  final List<DraftExercise> exercises = [];
}

class PasteDraft {
  PasteDraft({required this.days, required this.weeks, required this.warnings, required this.rowCount});
  final List<DraftDay> days;
  final int weeks;
  final List<String> warnings;
  final int rowCount;

  Iterable<DraftExercise> get allExercises => days.expand((d) => d.exercises);

  /// 같은 원래 이름끼리 묶은 종목 이름 목록(등장 순).
  List<String> get rawNames => {for (final e in allExercises) e.rawLift}.toList();

  List<String> get unresolved => [
    for (final n in rawNames)
      if (allExercises.where((e) => e.rawLift == n).any((e) => e.exerciseId == null)) n,
  ];

  void assign(String rawLift, String exerciseId) {
    for (final e in allExercises) {
      if (e.rawLift == rawLift) e.exerciseId = exerciseId;
    }
  }
}

String _dayName(String raw) {
  final t = raw.trim();
  final num = RegExp(r'^(?:day|d|일)?\s*(\d+)$', caseSensitive: false).firstMatch(t);
  final s = num != null ? '${num.group(1)}일차' : t;
  return s.length > 40 ? s.substring(0, 40) : s;
}

Rx _setRx(String repsText, String loadText) {
  Rx? load;
  final lt = loadText.trim();
  if (lt.isNotEmpty) {
    final bare = RegExp(r'^[\d.]+$').hasMatch(lt) ? '${lt}kg' : lt;
    load = parseRx(bare);
  }
  Rx? reps;
  final rt = repsText.trim();
  if (rt.isNotEmpty) {
    reps = parseRx(rt);
  }
  if (load != null && load.kind == null && load.reps != null) {
    // 무게 칸에 횟수만 있는 경우는 횟수로 본다.
    reps ??= load;
    load = null;
  }
  return Rx(
    kind: load?.kind ?? reps?.kind,
    value: load?.value ?? reps?.value,
    rpeIsRir: load?.rpeIsRir ?? false,
    reps: reps?.reps ?? load?.reps,
    repsMax: reps?.repsMax,
    amrap: reps?.amrap ?? false,
    count: reps?.count ?? load?.count,
    addKg: 0,
  );
}

/// 열 뜻대로 읽어 날·종목·세트 초안을 만든다. 칸 하나가 이상하면 경고에 담고 그 칸은 비운다(쉼).
PasteDraft buildDraft(PasteTable t) {
  final warnings = <String>[];
  final roles = t.roles;
  int? col(String kind) {
    final i = roles.indexWhere((r) => r.kind == kind);
    return i < 0 ? null : i;
  }

  final dayC = col('day'), orderC = col('order'), liftC = col('lift'), roleC = col('role');
  final countC = col('count'), setIdxC = col('setIndex'), rxC = col('rx'), repsC = col('reps'), loadC = col('load'), restC = col('rest');
  final weekCols = <int, int>{}; // 주 번호 → 열
  for (var i = 0; i < roles.length; i++) {
    if (roles[i].kind == 'week') weekCols[roles[i].week!] = i;
  }
  final weeklyMode = weekCols.isNotEmpty;
  final weeks = weeklyMode ? weekCols.keys.reduce((a, b) => a > b ? a : b) : 1;
  final body = t.body;
  final rowsOffset = t.hasHeader ? 2 : 1;

  String cell(List<String> r, int? c) => c == null ? '' : r[c].trim();

  // 날별로 모은다(등장 순).
  final byDay = <String, List<(List<String>, int)>>{};
  for (var i = 0; i < body.length; i++) {
    final r = body[i];
    if (cell(r, liftC).isEmpty) continue;
    byDay.putIfAbsent(dayC == null ? '' : cell(r, dayC), () => []).add((r, i));
  }
  final days = <DraftDay>[];
  var dayNo = 0;
  for (final entry in byDay.entries) {
    dayNo++;
    final day = DraftDay(entry.key.isEmpty ? '$dayNo일차' : _dayName(entry.key));
    DraftExercise? cur;
    String? curOrder;
    String? curRaw;
    for (final (r, idx) in entry.value) {
      final raw = cell(r, liftC);
      final order = cell(r, orderC);
      final newEx = cur == null || (orderC != null && order.isNotEmpty ? order != curOrder : raw != curRaw);
      if (newEx) {
        cur = DraftExercise(rawLift: raw, accessory: RegExp(r'보조|acc', caseSensitive: false).hasMatch(cell(r, roleC)));
        day.exercises.add(cur);
        curOrder = order;
        curRaw = raw;
      }
      final line = idx + rowsOffset;
      int? count;
      if (setIdxC != null && countC == null && cell(r, setIdxC).isNotEmpty) {
        // 세트 번호 열: 이 종목 안 순서(1,2,3…)와 같으면 번호일 뿐, 다르면 세트 수('5').
        final v = int.tryParse(cell(r, setIdxC));
        if (v != null && v != cur.sets.length + 1 && v >= 1 && v <= 20) count = v;
      }
      if (countC != null && cell(r, countC).isNotEmpty) {
        count = int.tryParse(cell(r, countC));
        if (count == null || count < 1 || count > 20) {
          warnings.add('$line줄: 세트 수 "${cell(r, countC)}"를 알아듣지 못했어요(1로 넣어요).');
          count = 1;
        }
      }
      final rxs = <Rx>[];
      int? rowCount;
      if (weeklyMode) {
        for (var w = 1; w <= weeks; w++) {
          final text = weekCols[w] == null ? '' : cell(r, weekCols[w]);
          try {
            final rx = parseRx(text);
            rowCount ??= rx.count;
            rxs.add(rx);
          } on RxFormatException {
            warnings.add('$line줄 $w주: "$text"를 알아듣지 못해 쉼으로 넣어요.');
            rxs.add(Rx.skipped);
          }
        }
      } else {
        try {
          final Rx rx;
          if (rxC != null) {
            rx = parseRx(cell(r, rxC));
          } else {
            rx = _setRx(cell(r, repsC), cell(r, loadC));
          }
          rowCount = rx.count;
          rxs.add(rx);
        } on RxFormatException {
          warnings.add('$line줄: 처방을 알아듣지 못해 건너뛰었어요.');
          continue;
        }
      }
      int? rest;
      if (restC != null) {
        try {
          rest = parseRestSec(cell(r, restC));
        } on RxFormatException {
          warnings.add('$line줄: 휴식 "${cell(r, restC)}"를 알아듣지 못해 비웠어요.');
        }
      }
      cur.sets.add(DraftSet(count: count ?? rowCount ?? 1, rx: rxs, restSec: rest));
    }
    // 세트 목록 형식은 이어진 같은 처방 줄을 합쳐 세트 수로.
    if (!weeklyMode && countC == null) {
      for (final ex in day.exercises) {
        final merged = <DraftSet>[];
        for (final s in ex.sets) {
          final last = merged.isEmpty ? null : merged.last;
          if (last != null && last.restSec == s.restSec && formatRx(last.rx.first) == formatRx(s.rx.first) && last.count < 20) {
            last.count += s.count;
          } else {
            merged.add(s);
          }
        }
        ex.sets
          ..clear()
          ..addAll(merged);
      }
    }
    if (day.exercises.isNotEmpty) days.add(day);
  }
  return PasteDraft(days: days, weeks: weeks, warnings: warnings, rowCount: body.length);
}

/// 종목 이름을 맞춘다. 정확히 맞는 것은 바로, 첫 낱말로 맞는 것은 안내와 함께, 나머지는 못 맞춘 채로 둔다.
/// 맞춘 이름 → 종목 설명 목록을 돌려준다(화면의 '이름 3개를 맞췄어요').
Map<String, ExerciseOption> matchNames(PasteDraft d, NameMatcher m) {
  final matched = <String, ExerciseOption>{};
  for (final raw in d.rawNames) {
    var o = m.exact(raw);
    String? note;
    if (o == null) {
      o = m.byFirstWord(raw);
      if (o != null) note = '"$raw" → ${o.nameKo}';
    }
    if (o != null) {
      matched[raw] = o;
      for (final e in d.allExercises) {
        if (e.rawLift == raw) {
          e.exerciseId = o.id;
          e.matchNote = note;
        }
      }
    }
  }
  return matched;
}

// ---------------------------------------------------------------- 정의로 만들기

enum PasteMode { newProgram, addDays, replace }

Json _buildSet(DraftSet s, List<String> warnings, String liftLabel) {
  final firstIdx = s.rx.indexWhere((r) => !r.skip);
  final baseRx = firstIdx < 0 ? const Rx(kind: RxKind.working, reps: 5) : s.rx[firstIdx];
  final kind = baseRx.kind ?? RxKind.working;
  final set = <String, dynamic>{
    if (s.count > 1) 'count': s.count,
    'reps': baseRx.reps ?? 5,
    'load': loadFromRx(Rx(kind: kind, value: baseRx.value ?? (kind == RxKind.working ? 1.0 : null), rpeIsRir: baseRx.rpeIsRir), null),
  };
  if (baseRx.amrap) {
    set['amrap'] = true;
  } else if (baseRx.repsMax != null) {
    set['repsMax'] = baseRx.repsMax;
  }
  if (s.restSec != null) set['restSec'] = s.restSec;
  if (s.rx.length > 1 || s.rx.first.skip) {
    for (var w = 1; w <= s.rx.length; w++) {
      try {
        writeRx(set, w, s.rx[w - 1]);
      } on RxNotWritable {
        warnings.add('$liftLabel $w주: 무게 종류가 첫 주와 달라 첫 주 방식으로 넣지 못했어요(쉬는 주로 둬요).');
        writeRx(set, w, Rx.skipped);
      }
    }
  }
  return set;
}

/// [draft] 를 [def] 에 넣는다. 반환: 경고들. 종목이 다 맞춰져 있어야 한다.
/// - newProgram: [def] 는 비어 있는 새 정의여야 한다(ProgramDef.blank()). 첫 빈 날은 지워진다.
/// - replace: 지금 날을 모두 바꾼다(종목 키·증량 규칙은 같은 종목이면 그대로).
/// - addDays: 날을 뒤에 더한다(최대 14일).
List<String> applyDraft(ProgramDef def, PasteDraft draft, PasteMode mode, {String? name}) {
  final warnings = [...draft.warnings];
  if (mode != PasteMode.addDays) {
    def.days.clear();
  }
  if (mode == PasteMode.newProgram && name != null) def.json['name'] = name;
  var added = 0;
  for (final d in draft.days) {
    if (def.days.length >= 14) {
      warnings.add('날은 14개까지라 "${d.name}" 부터는 넣지 못했어요.');
      break;
    }
    def.addDay(d.name);
    final di = def.days.length - 1;
    for (final ex in d.exercises) {
      final id = ex.exerciseId;
      if (id == null) continue;
      def.addExercise(di, exerciseId: id, nameForKey: ex.rawLift);
      final e = def.exercises(di).last as Json;
      e['sets'] = [for (final s in ex.sets) _buildSet(s, warnings, ex.rawLift)];
      if (ex.accessory) e['accessory'] = true;
    }
    added++;
  }
  if (added == 0) warnings.add('넣을 날이 없어요.');
  if (draft.weeks > 1 && def.json['cycleWeeks'] == null && def.json['phases'] == null && mode != PasteMode.addDays) {
    def.json['cycleWeeks'] = draft.weeks;
  }
  return warnings;
}
