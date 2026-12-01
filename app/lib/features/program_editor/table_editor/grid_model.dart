// 표 보기의 정의 ↔ 칸 대응. 위젯 없이 ProgramDef 를 바로 읽고 고친다(테스트 쉬움).
//
// 대응: 표의 한 줄 = 날의 종목(days[d].exercises[e]) 안 세트 정의 하나(sets[s]).
//   '세트 수' 열 = sets[s].count, 처방 칸 = 그 세트의 reps/repsMax/amrap/load,
//   '주차' 열 w = sets[s].weekly[w-1] 덮어쓰기(reps·repsMax·amrap·value=% 값·addKg·skip), '휴식' = sets[s].restSec.
//   주차 열 수 = max(weekly 길이, cycleWeeks). 주차 변화가 없으면 처방 열은 하나('세트').
import 'dart:math' as math;

import '../program_definition.dart';
import 'rx.dart';

/// 열 구성. 0 = 세트 수, 1..rxCols = 처방(주차별이면 1주..), 마지막 = 휴식.
class GridLayout {
  const GridLayout({required this.weeks, required this.weekly});
  final int weeks;
  final bool weekly;
  int get rxCols => weekly ? weeks : 1;
  int get cols => rxCols + 2;
  int get restCol => cols - 1;
  bool isRx(int c) => c >= 1 && c <= rxCols;
  int? weekOf(int c) => weekly ? c : null;
}

/// 정의에서 열 구성을 읽는다. [extraWeeks]는 사용자가 '주 열 추가'로 늘린 주 수.
GridLayout layoutOf(ProgramDef def, {int extraWeeks = 0}) {
  var maxLen = 0;
  for (final d in def.days) {
    for (final e in ((d as Map)['exercises'] as List? ?? const [])) {
      for (final s in ((e as Map)['sets'] as List? ?? const [])) {
        final w = (s as Map)['weekly'];
        if (w is List) maxLen = math.max(maxLen, w.length);
      }
    }
  }
  if (maxLen == 0 && extraWeeks == 0) return const GridLayout(weeks: 1, weekly: false);
  final cycle = (def.json['cycleWeeks'] as num?)?.toInt() ?? 0;
  final weeks = math.min(52, math.max(math.max(maxLen, extraWeeks), math.max(cycle, 1)));
  return GridLayout(weeks: weeks, weekly: true);
}

class GridRow {
  const GridRow(this.d, this.e, this.s);
  final int d, e, s;
  @override
  bool operator ==(Object other) => other is GridRow && other.d == d && other.e == e && other.s == s;
  @override
  int get hashCode => Object.hash(d, e, s);
}

/// 보이는 줄(접힌 날은 뺀다).
List<GridRow> rowsOf(ProgramDef def, {Set<int> collapsed = const {}}) {
  final out = <GridRow>[];
  for (var d = 0; d < def.days.length; d++) {
    if (collapsed.contains(d)) continue;
    for (var e = 0; e < def.exercises(d).length; e++) {
      final n = def.sets(d, e).length;
      for (var s = 0; s < n; s++) {
        out.add(GridRow(d, e, s));
      }
    }
  }
  return out;
}

Json setOf(ProgramDef def, GridRow r) => def.sets(r.d, r.e)[r.s] as Json;

/// 칸에 보이는 글.
String cellText(ProgramDef def, GridRow r, int col, GridLayout lay) {
  final set = setOf(def, r);
  if (col == 0) return '${(set['count'] as num?)?.toInt() ?? 1}';
  if (lay.isRx(col)) return formatRx(effectiveRx(set, lay.weekOf(col)));
  final ex = def.exercise(r.d, r.e);
  return formatRest(((set['restSec'] ?? ex['restSec']) as num?)?.toInt());
}

/// 칸에 글을 쓴다. 알아듣지 못하면 [RxFormatException], 이 칸에 쓸 수 없으면 [RxNotWritable].
void writeCellText(ProgramDef def, GridRow r, int col, String text, GridLayout lay) {
  final set = setOf(def, r);
  if (col == 0) {
    final n = int.tryParse(text.trim());
    if (n == null || n < 1 || n > 20) throw const RxFormatException('reps');
    set['count'] = n;
  } else if (lay.isRx(col)) {
    final rx = parseRx(text);
    if (!rx.skip && rx.kind == null && rx.reps == null && !rx.amrap && rx.count == null) throw const RxFormatException('unknown');
    writeRx(set, lay.weekOf(col), rx);
  } else {
    final v = parseRestSec(text);
    if (v == null) {
      set.remove('restSec');
    } else {
      set['restSec'] = v;
    }
  }
}

/// 칸 비우기: 처방은 주차 칸이면 '쉼', 기본 칸이면 못 비운다. 세트 수는 1, 휴식은 지운다.
void clearCell(ProgramDef def, GridRow r, int col, GridLayout lay) {
  final set = setOf(def, r);
  if (col == 0) {
    set.remove('count');
  } else if (lay.isRx(col)) {
    writeRx(set, lay.weekOf(col), Rx.skipped);
  } else {
    set.remove('restSec');
  }
}

class OpResult {
  const OpResult(this.ok, this.failed);
  final int ok, failed;
  static const none = OpResult(0, 0);
  OpResult operator +(OpResult o) => OpResult(ok + o.ok, failed + o.failed);
}

/// 선택 범위(줄 [r0..r1] × 열 [c0..c1])의 칸 모음.
typedef CellPos = ({int row, int col});

Iterable<CellPos> cellsIn(int r0, int c0, int r1, int c1) sync* {
  for (var r = r0; r <= r1; r++) {
    for (var c = c0; c <= c1; c++) {
      yield (row: r, col: c);
    }
  }
}

OpResult _try(void Function() f) {
  try {
    f();
    return const OpResult(1, 0);
  } on RxFormatException {
    return const OpResult(0, 1);
  } on RxNotWritable {
    return const OpResult(0, 1);
  }
}

OpResult writeCells(ProgramDef def, List<GridRow> rows, Map<CellPos, String> texts, GridLayout lay) {
  var res = OpResult.none;
  texts.forEach((p, t) {
    if (p.row < 0 || p.row >= rows.length || p.col < 0 || p.col >= lay.cols) return;
    res += _try(() => writeCellText(def, rows[p.row], p.col, t, lay));
  });
  return res;
}

OpResult clearCells(ProgramDef def, List<GridRow> rows, Iterable<CellPos> cells, GridLayout lay) {
  var res = OpResult.none;
  for (final p in cells) {
    res += _try(() => clearCell(def, rows[p.row], p.col, lay));
  }
  return res;
}

/// % 칸 ±[delta](비율, 0.025 = 2.5%). % 가 아닌 칸은 건너뛴다(실패로 세지 않음).
OpResult adjustPct(ProgramDef def, List<GridRow> rows, Iterable<CellPos> cells, double delta, GridLayout lay) {
  var res = OpResult.none;
  for (final p in cells) {
    if (!lay.isRx(p.col)) continue;
    final set = setOf(def, rows[p.row]);
    final rx = effectiveRx(set, lay.weekOf(p.col));
    if (rx.skip || !rx.isPct || rx.value == null) continue;
    final v = (math.max(0.01, math.min(1.5, rx.value! + delta)) * 1000).round() / 1000;
    res += _try(() => writeRx(set, lay.weekOf(p.col), Rx(kind: rx.kind, value: v)));
  }
  return res;
}

/// kg 칸 ±[delta]kg.
OpResult adjustKg(ProgramDef def, List<GridRow> rows, Iterable<CellPos> cells, double delta, GridLayout lay) {
  var res = OpResult.none;
  for (final p in cells) {
    if (!lay.isRx(p.col)) continue;
    final set = setOf(def, rows[p.row]);
    final rx = effectiveRx(set, lay.weekOf(p.col));
    if (rx.skip || rx.kind != RxKind.kg || rx.value == null) continue;
    final v = math.max(0.0, (rx.value! + delta) * 100).round() / 100;
    res += _try(() => writeRx(set, lay.weekOf(p.col), Rx(kind: RxKind.kg, value: v)));
  }
  return res;
}

/// 횟수 바꾸기. 쉬는 칸은 건너뛴다.
OpResult setRepsOf(ProgramDef def, List<GridRow> rows, Iterable<CellPos> cells, int reps, GridLayout lay) {
  var res = OpResult.none;
  for (final p in cells) {
    if (!lay.isRx(p.col)) continue;
    final set = setOf(def, rows[p.row]);
    final rx = effectiveRx(set, lay.weekOf(p.col));
    if (rx.skip) continue;
    res += _try(() => writeRx(set, lay.weekOf(p.col), Rx(reps: reps, amrap: rx.amrap && rx.repsMax == null)));
  }
  return res;
}

/// 선택에 들어 있는 종목마다 그 종목의 마지막 세트 줄의 같은 주 칸에 AMRAP(+)을 켜거나 끈다.
/// 하나라도 꺼져 있으면 모두 켜고, 모두 켜져 있으면 모두 끈다. 켰는지(true)/껐는지(false)를 돌려준다.
({OpResult res, bool on}) toggleLastAmrap(ProgramDef def, List<GridRow> rows, Iterable<CellPos> cells, GridLayout lay) {
  final targets = <({int d, int e, int s, int col})>{};
  for (final p in cells) {
    if (!lay.isRx(p.col)) continue;
    final r = rows[p.row];
    targets.add((d: r.d, e: r.e, s: def.sets(r.d, r.e).length - 1, col: p.col));
  }
  var allOn = targets.isNotEmpty;
  for (final t in targets) {
    final set = def.sets(t.d, t.e)[t.s] as Json;
    final rx = effectiveRx(set, lay.weekOf(t.col));
    if (rx.skip || !rx.amrap) allOn = false;
  }
  final on = !allOn;
  var res = OpResult.none;
  for (final t in targets) {
    final set = def.sets(t.d, t.e)[t.s] as Json;
    final rx = effectiveRx(set, lay.weekOf(t.col));
    if (rx.skip || rx.reps == null) continue;
    res += _try(() => writeRx(set, lay.weekOf(t.col), Rx(reps: rx.reps, amrap: on)));
  }
  return (res: res, on: on);
}

/// 위 줄의 글을 아래로 채운다(Ctrl+D). 범위가 한 줄이면 바로 윗줄 칸을 복사한다.
OpResult fillDown(ProgramDef def, List<GridRow> rows, int r0, int c0, int r1, int c1, GridLayout lay) {
  var res = OpResult.none;
  for (var c = c0; c <= c1; c++) {
    if (r0 == r1) {
      if (r0 == 0) continue;
      final t = cellText(def, rows[r0 - 1], c, lay);
      res += _try(() => writeCellText(def, rows[r0], c, t, lay));
    } else {
      final t = cellText(def, rows[r0], c, lay);
      for (var r = r0 + 1; r <= r1; r++) {
        res += _try(() => writeCellText(def, rows[r], c, t, lay));
      }
    }
  }
  return res;
}

/// 왼쪽 칸의 글을 오른쪽으로 채운다(Ctrl+R). 범위가 한 열이면 바로 왼쪽 칸을 복사한다.
OpResult fillRight(ProgramDef def, List<GridRow> rows, int r0, int c0, int r1, int c1, GridLayout lay) {
  var res = OpResult.none;
  for (var r = r0; r <= r1; r++) {
    if (c0 == c1) {
      if (c0 == 0) continue;
      final t = cellText(def, rows[r], c0 - 1, lay);
      if (lay.isRx(c0) != lay.isRx(c0 - 1)) continue;
      res += _try(() => writeCellText(def, rows[r], c0, t, lay));
    } else {
      final t = cellText(def, rows[r], c0, lay);
      for (var c = c0 + 1; c <= c1; c++) {
        if (lay.isRx(c) != lay.isRx(c0)) continue;
        res += _try(() => writeCellText(def, rows[r], c, t, lay));
      }
    }
  }
  return res;
}

// ---------------------------------------------------------------- 무게 계산

/// 키의 TM 을 찾는다: [of]가 있으면 그 키, 없으면 이 종목 키. 다른 키의 TM 을 같이 쓰면(tmFrom) 그 키.
double? tmOf(ProgramDef def, String key, Map<String, double> tm, {String? of}) {
  var k = of ?? key;
  for (var i = 0; i < 5; i++) {
    if (tm[k] != null) return tm[k];
    final from = (def.lifts[k] as Map?)?['tmFrom'];
    if (from is! String) return null;
    k = from;
  }
  return null;
}

/// 처방의 계산 무게(kg). TM(또는 작업 무게)을 모르거나 kg 로 못 나타내면 null.
/// 반올림은 정의의 roundingKg(없으면 2.5), 동률 내림.
double? computeKg(ProgramDef def, String key, Rx rx, {Map<String, double> tm = const {}, Map<String, double> working = const {}, String? of}) {
  if (rx.skip) return null;
  final step = (def.json['roundingKg'] as num?)?.toDouble() ?? 2.5;
  switch (rx.kind) {
    case RxKind.pct:
      final base = tmOf(def, key, tm, of: of);
      if (base == null || rx.value == null) return null;
      return roundToStep(base * rx.value! + rx.addKg, step);
    case RxKind.working:
      final base = tmOf(def, key, working, of: of);
      if (base == null) return null;
      return roundToStep(base * (rx.value ?? 1) + rx.addKg, step);
    default:
      return null;
  }
}

/// 세트 줄 하나의 계산 무게(kg).
double? computeKgFor(ProgramDef def, GridRow r, int? week, {Map<String, double> tm = const {}, Map<String, double> working = const {}}) {
  final set = setOf(def, r);
  final key = def.exercise(r.d, r.e)['lift'] as String? ?? '';
  final of = (set['load'] is Map && (set['load'] as Map)['of'] is String) ? (set['load'] as Map)['of'] as String : null;
  return computeKg(def, key, effectiveRx(set, week), tm: tm, working: working, of: of);
}

// ---------------------------------------------------------------- 줄 고치기

/// 이 세트 줄을 복제해 아래에 넣는다.
void duplicateSetRow(ProgramDef def, GridRow r) {
  final sets = def.sets(r.d, r.e);
  sets.insert(r.s + 1, deepCopy(sets[r.s] as Json));
}

/// 줄 삭제. 종목의 마지막 세트면 종목째 지운다.
void removeSetRow(ProgramDef def, GridRow r) {
  final sets = def.sets(r.d, r.e);
  if (sets.length <= 1) {
    def.exercises(r.d).removeAt(r.e);
  } else {
    sets.removeAt(r.s);
  }
}

// ---------------------------------------------------------------- 바뀐 칸

/// 모든 칸 글(접힌 날 포함)을 위치 키로. 저장 전 바뀐 칸을 세는 기준으로 쓴다.
Map<String, String> allCellTexts(ProgramDef def, GridLayout lay) {
  final out = <String, String>{};
  for (final r in rowsOf(def)) {
    for (var c = 0; c < lay.cols; c++) {
      out['${r.d}:${r.e}:${r.s}:$c'] = cellText(def, r, c, lay);
    }
  }
  return out;
}

String cellKey(GridRow r, int c) => '${r.d}:${r.e}:${r.s}:$c';

/// 바뀐 칸 수: 기준(저장된) 글과 다른 칸. 줄이 새로 생겼으면 그 줄의 칸 모두.
/// 기준에만 있고 지금 없는 칸(지운 줄)은 세지 않는다.
int countChanged(ProgramDef def, GridLayout lay, Map<String, String> baseline) {
  var n = 0;
  for (final r in rowsOf(def)) {
    for (var c = 0; c < lay.cols; c++) {
      if (baseline[cellKey(r, c)] != cellText(def, r, c, lay)) n++;
    }
  }
  return n;
}
