// 웹 기록 '표' 보기의 순수 로직: 세션 → 세트 행, PR·e1RM 계산, 기간·종목·프로그램 거르기, 정렬, CSV.
import '../../../core/api/dto.dart';
import '../../../core/pr_calc.dart' show prE1rm;
import '../../../core/units.dart';
import '../../session/session_controller.dart' show SetLimits;
import '../../export/csv_build.dart';

/// 표의 한 줄 = 세트 하나.
class TableSetRow {
  const TableSetRow({
    required this.setId,
    required this.sessionExerciseId,
    required this.sessionId,
    required this.startedAt,
    required this.programInstanceId,
    required this.planDayKey,
    required this.exerciseId,
    required this.exerciseName,
    required this.type,
    required this.setNo,
    required this.isWarmup,
    required this.weightKg,
    required this.reps,
    required this.durationSec,
    required this.rpe,
    required this.rir,
    required this.e1rmKg,
    required this.isPr,
    required this.note,
    this.locationId,
    this.locationText = '',
    this.machineName = '',
  });

  /// 이 줄이 가리키는 세트 id(편집·삭제·포커스 추적용)와 그 세트가 든 세션 종목 id.
  final String setId;
  final String sessionExerciseId;
  final String sessionId;

  /// 세션의 장소 id(없으면 null)와 표에 보일 장소 이름(삭제된 장소는 "이름(삭제됨)", 없으면 빈 글자).
  final String? locationId;
  final String locationText;

  /// 그 종목에 붙인 기구 이름(없으면 빈 글자).
  final String machineName;

  /// 로컬 시각.
  final DateTime startedAt;
  final String? programInstanceId;
  final String? planDayKey;
  final String exerciseId;
  final String exerciseName;
  final ExerciseType type;

  /// 1부터. 워밍업은 0(화면에서 W).
  final int setNo;
  final bool isWarmup;

  /// 표에 보일 무게(kg). 맨몸운동은 추가 무게, 없으면 null.
  final double? weightKg;
  final int? reps;
  final int? durationSec;
  final double? rpe;
  final int? rir;
  final double? e1rmKg;
  final bool isPr;
  final String? note;
}

/// 끝난 세션들을 세트 행으로 펼친다(입력 순서는 상관없음).
/// PR 은 전체 기록 기준(앱의 PR 표시와 같은 규칙, pr_calc.dart): 종목별로 세션 순서대로 보며, 그 세션의 가장 무거운 세트가
/// 이전 최고 무게를 넘으면 그 세트, 가장 높은 e1RM 세트가 이전 최고 e1RM 을 넘으면 그 세트에 PR 을 단다.
List<TableSetRow> buildTableRows(
  List<Session> sessions, {
  required E1rmFormula formula,
  required String Function(String exerciseId) exerciseName,
  required ExerciseType Function(String exerciseId) exerciseType,
  String Function(Session session)? locationText,
}) {
  final ordered = [...sessions]
    ..sort((a, b) {
      final c = a.startedAt.compareTo(b.startedAt);
      return c != 0 ? c : a.id.compareTo(b.id);
    });
  final maxW = <String, double>{};
  final maxE = <String, double>{};
  final rows = <TableSetRow>[];
  for (final s in ordered) {
    final local = s.startedAt.toLocal();
    final locText = locationText?.call(s) ?? '';
    for (final se in s.exercises) {
      final type = exerciseType(se.exerciseId);
      final name = exerciseName(se.exerciseId);
      int? topIdx;
      int? bestEIdx;
      double top = double.negativeInfinity;
      double? bestE;
      for (var i = 0; i < se.sets.length; i++) {
        final w = se.sets[i];
        if (w.isWarmup || w.completedAt == null || w.weightKg == null || w.weightKg! <= 0 || w.reps == null || w.reps! < 1) continue;
        if (w.weightKg! > top) {
          top = w.weightKg!;
          topIdx = i;
        }
        final e = prE1rm(formula, w.weightKg!, w.reps!);
        if (e != null && (bestE == null || e > bestE)) {
          bestE = e;
          bestEIdx = i;
        }
      }
      // 같은 종목이라도 기구가 다르면 따로 비교한다(gym-machine-stage3.md 1-4).
      final groupKey = '${se.exerciseId}|${se.machineId ?? ''}';
      final prevW = maxW[groupKey] ?? double.negativeInfinity;
      final prevE = maxE[groupKey] ?? double.negativeInfinity;
      final prIdx = <int>{};
      if (topIdx != null && top > prevW) {
        prIdx.add(topIdx);
        maxW[groupKey] = top;
      }
      if (bestEIdx != null && bestE! > prevE) {
        prIdx.add(bestEIdx);
        maxE[groupKey] = bestE;
      }

      var n = 0;
      for (var i = 0; i < se.sets.length; i++) {
        final w = se.sets[i];
        if (w.weightKg == null && w.addedWeightKg == null && w.reps == null && w.durationSec == null) continue;
        if (!w.isWarmup) n++;
        final shown = type == ExerciseType.BODYWEIGHT ? w.addedWeightKg : w.weightKg;
        double? e1;
        if (!w.isWarmup && w.weightKg != null && w.weightKg! > 0 && w.reps != null) {
          e1 = prE1rm(formula, w.weightKg!, w.reps!);
        }
        rows.add(
          TableSetRow(
            setId: w.id,
            sessionExerciseId: se.id,
            sessionId: s.id,
            startedAt: local,
            programInstanceId: s.programInstanceId,
            planDayKey: s.planDayKey,
            exerciseId: se.exerciseId,
            exerciseName: name,
            type: type,
            setNo: w.isWarmup ? 0 : n,
            isWarmup: w.isWarmup,
            weightKg: shown,
            reps: w.reps,
            durationSec: w.durationSec,
            rpe: w.rpe,
            rir: w.rir,
            e1rmKg: e1,
            isPr: prIdx.contains(i),
            note: w.note,
            locationId: s.locationId,
            locationText: locText,
            machineName: se.machineName ?? '',
          ),
        );
      }
    }
  }
  return rows;
}

/// 기간 선택. months 가 null 이면 전체.
enum TablePeriod {
  m1(1),
  m3(3),
  m6(6),
  y1(12),
  all(null);

  const TablePeriod(this.months);
  final int? months;

  /// 이 날짜(로컬 0시) 이후만 보인다. 전체면 null.
  DateTime? cutoff(DateTime today) {
    final m = months;
    return m == null ? null : DateTime(today.year, today.month - m, today.day);
  }
}

/// 프로그램 필터에서 "프로그램 없는 자유 운동".
const freeProgramKey = '__free__';

/// 장소 필터에서 "장소 없음".
const noLocationKey = '__none__';

const _keep = Object();

/// 걸러 낼 조건. exerciseId·programKey 가 null 이면 전체. programKey 는 인스턴스 id 이거나 [freeProgramKey].
class TableFilter {
  const TableFilter({this.period = TablePeriod.m3, this.exerciseId, this.programKey, this.locationKey});
  final TablePeriod period;
  final String? exerciseId;
  final String? programKey;

  /// 장소 id 이거나 [noLocationKey]. null이면 전체.
  final String? locationKey;

  TableFilter copyWith({TablePeriod? period, Object? exerciseId = _keep, Object? programKey = _keep, Object? locationKey = _keep}) => TableFilter(
    period: period ?? this.period,
    exerciseId: identical(exerciseId, _keep) ? this.exerciseId : exerciseId as String?,
    programKey: identical(programKey, _keep) ? this.programKey : programKey as String?,
    locationKey: identical(locationKey, _keep) ? this.locationKey : locationKey as String?,
  );
}

List<TableSetRow> filterRows(List<TableSetRow> rows, TableFilter f, DateTime today) {
  final cut = f.period.cutoff(today);
  return [
    for (final r in rows)
      if ((cut == null || !r.startedAt.isBefore(cut)) &&
          (f.exerciseId == null || r.exerciseId == f.exerciseId) &&
          (f.programKey == null || (f.programKey == freeProgramKey ? r.programInstanceId == null : r.programInstanceId == f.programKey)) &&
          (f.locationKey == null || (f.locationKey == noLocationKey ? r.locationId == null : r.locationId == f.locationKey)))
        r,
  ];
}

enum TableColumn { date, session, location, exercise, machine, setNo, weight, reps, effort, e1rm, pr, note }

bool _missing(TableSetRow r, TableColumn col) => switch (col) {
  TableColumn.weight => r.weightKg == null,
  TableColumn.e1rm => r.e1rmKg == null,
  TableColumn.location => r.locationText.isEmpty,
  TableColumn.machine => r.machineName.isEmpty,
  TableColumn.reps => r.reps == null && r.durationSec == null,
  TableColumn.effort => r.rpe == null && r.rir == null,
  _ => false,
};

/// 정렬. 같으면 원래 순서(날짜·세션·세트)를 유지한다. 값 없는 칸은 방향과 상관없이 맨 뒤.
List<TableSetRow> sortRows(List<TableSetRow> rows, TableColumn col, {required bool ascending, required String Function(TableSetRow) sessionLabel}) {
  int base(TableSetRow a, TableSetRow b) => switch (col) {
    TableColumn.date => a.startedAt.compareTo(b.startedAt),
    TableColumn.session => sessionLabel(a).compareTo(sessionLabel(b)),
    TableColumn.location => a.locationText.compareTo(b.locationText),
    TableColumn.exercise => a.exerciseName.compareTo(b.exerciseName),
    TableColumn.machine => a.machineName.compareTo(b.machineName),
    TableColumn.setNo => a.setNo.compareTo(b.setNo),
    TableColumn.weight => (a.weightKg ?? 0).compareTo(b.weightKg ?? 0),
    TableColumn.reps => (a.reps ?? a.durationSec ?? 0).compareTo(b.reps ?? b.durationSec ?? 0),
    TableColumn.effort => (a.rpe ?? a.rir ?? 0).compareTo(b.rpe ?? b.rir ?? 0),
    TableColumn.e1rm => (a.e1rmKg ?? 0).compareTo(b.e1rmKg ?? 0),
    TableColumn.pr => (a.isPr ? 1 : 0).compareTo(b.isPr ? 1 : 0),
    TableColumn.note => (a.note ?? '').compareTo(b.note ?? ''),
  };
  final idx = <TableSetRow, int>{for (var i = 0; i < rows.length; i++) rows[i]: i};
  final out = [...rows];
  out.sort((a, b) {
    final am = _missing(a, col), bm = _missing(b, col);
    if (am != bm) return am ? 1 : -1;
    final c = ascending ? base(a, b) : -base(a, b);
    return c != 0 ? c : idx[a]!.compareTo(idx[b]!);
  });
  return out;
}

String _num(double v, WeightUnit unit) => Units.format(v, unit, withUnit: false);

String _trim(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

/// 표·CSV 공용 칸 글자. 무게·e1RM 은 그 종목의 단위로.
String weightText(TableSetRow r, WeightUnit unit) {
  final w = r.weightKg;
  if (w == null) return '';
  final s = _num(w, unit);
  return r.type == ExerciseType.BODYWEIGHT && w > 0 ? '+$s' : s;
}

String e1rmText(TableSetRow r, WeightUnit unit) => r.e1rmKg == null ? '' : _num(r.e1rmKg!, unit);

String repsText(TableSetRow r) {
  if (r.reps != null) return '${r.reps}';
  final d = r.durationSec;
  if (d == null) return '';
  return '${d ~/ 60}:${(d % 60).toString().padLeft(2, '0')}';
}

String effortText(TableSetRow r, {required String rpeLabel, required String rirLabel}) =>
    [if (r.rpe != null) '$rpeLabel ${_trim(r.rpe!)}', if (r.rir != null) '$rirLabel ${r.rir}'].join(' · ');

String dateText(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// 걸러지고 정렬된 행 그대로 CSV(UTF-8 BOM). 무게·e1RM 의 단위는 별도 칸.
String buildTableCsv(
  List<TableSetRow> rows, {
  required List<String> headers,
  required String Function(TableSetRow) sessionLabel,
  required WeightUnit Function(String exerciseId) unitOf,
  required String prLabel,
  required String warmupLabel,
}) {
  return buildCsv([
    headers,
    for (final r in rows)
      [
        dateText(r.startedAt),
        sessionLabel(r),
        r.locationText,
        r.exerciseName,
        r.machineName,
        r.isWarmup ? warmupLabel : '${r.setNo}',
        weightText(r, unitOf(r.exerciseId)),
        Units.unitName(unitOf(r.exerciseId)),
        repsText(r),
        r.rpe == null ? '' : _trim(r.rpe!),
        r.rir == null ? '' : '${r.rir}',
        e1rmText(r, unitOf(r.exerciseId)),
        r.isPr ? prLabel : '',
        r.note,
      ],
  ]);
}

/// 표에서 직접 고칠 수 있는 칸.
const editableColumns = [TableColumn.weight, TableColumn.reps, TableColumn.effort, TableColumn.note];

/// 칸 입력이 잘못된 이유.
enum TableEditError { weight, reps, rpe, rir }

/// 이 줄의 이 칸을 고칠 수 있는지(시간 세트의 횟수 칸은 못 고친다).
bool isCellEditable(TableSetRow r, TableColumn col) => switch (col) {
  TableColumn.weight || TableColumn.effort || TableColumn.note => true,
  TableColumn.reps => !(r.reps == null && r.durationSec != null),
  _ => false,
};

/// 이 칸을 고칠 때 처음 보일 글자(무게는 그 종목 단위, 숫자만).
String editInitialText(TableSetRow r, TableColumn col, WeightUnit unit) => switch (col) {
  TableColumn.weight => r.weightKg == null ? '' : _num(r.weightKg!, unit),
  TableColumn.reps => r.reps == null ? '' : '${r.reps}',
  TableColumn.effort => r.rpe != null ? _trim(r.rpe!) : (r.rir == null ? '' : '${r.rir}'),
  TableColumn.note => r.note ?? '',
  _ => '',
};

/// 입력 [text] 를 세트 [w] 에 적용한다(세션 편집 화면 `_commit` 과 같은 검사). 잘못되면 error, 바뀐 게 없으면 changed=null.
/// 노력도는 RPE 가 있거나 RIR 도 없으면 RPE(1~10, 0.5 단위), RIR 만 있는 세트는 RIR(0~10 정수).
({WorkoutSet? changed, TableEditError? error}) applyCellEdit(
  WorkoutSet w,
  TableColumn col,
  String text, {
  required WeightUnit unit,
  required bool bodyweight,
}) {
  final t = text.trim();
  WorkoutSet? next;
  switch (col) {
    case TableColumn.weight:
      double? kg;
      if (t.isNotEmpty) {
        final v = double.tryParse(t.replaceAll(',', '.'));
        kg = v == null ? null : Units.fromDisplay(v, unit);
        if (kg == null || (!bodyweight && !SetLimits.validWeight(kg))) return (changed: null, error: TableEditError.weight);
      }
      final old = bodyweight ? w.addedWeightKg : w.weightKg;
      if (old == kg) return (changed: null, error: null);
      next = w.copyWith(weightKg: bodyweight ? null : () => kg, addedWeightKg: bodyweight ? () => kg : null);
    case TableColumn.reps:
      int? reps;
      if (t.isNotEmpty) {
        reps = int.tryParse(t);
        if (reps == null || !SetLimits.validReps(reps)) return (changed: null, error: TableEditError.reps);
      }
      if (w.reps == reps) return (changed: null, error: null);
      next = w.copyWith(reps: () => reps);
    case TableColumn.effort:
      if (w.rpe == null && w.rir != null) {
        int? rir;
        if (t.isNotEmpty) {
          rir = int.tryParse(t);
          if (rir == null || !SetLimits.validRir(rir)) return (changed: null, error: TableEditError.rir);
        }
        if (w.rir == rir) return (changed: null, error: null);
        next = w.copyWith(rir: () => rir);
      } else {
        double? rpe;
        if (t.isNotEmpty) {
          rpe = double.tryParse(t.replaceAll(',', '.'));
          if (rpe == null || !SetLimits.validRpe(rpe)) return (changed: null, error: TableEditError.rpe);
        }
        if (w.rpe == rpe) return (changed: null, error: null);
        next = w.copyWith(rpe: () => rpe);
      }
    case TableColumn.note:
      final n = t.isEmpty ? null : t;
      if (w.note == n) return (changed: null, error: null);
      next = w.copyWith(note: () => n);
    default:
      return (changed: null, error: null);
  }
  return (changed: next, error: null);
}
