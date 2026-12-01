// 표 편집기의 처방 칸 글('65% × 5', '90% × 3+', '100 kg × 5', '맨몸 × 10')과 정의 사이의 변환.
// 순수 Dart(위젯 없음)라 테스트하기 쉽다.
import '../program_definition.dart';

/// 처방의 무게 종류. 정의의 load.type 과 같은 뜻이다.
enum RxKind { pct, working, kg, bodyweight, none, rpe }

class RxFormatException implements Exception {
  const RxFormatException(this.code, [this.detail]);

  /// unknown, percent, reps, range
  final String code;
  final String? detail;
  @override
  String toString() => 'RxFormatException($code${detail == null ? '' : ': $detail'})';
}

/// 칸 하나의 처방. [kind] 가 null 이면 "무게는 그대로, 횟수만" 입력한 것.
class Rx {
  const Rx({
    this.kind,
    this.value,
    this.rpeIsRir = false,
    this.reps,
    this.repsMax,
    this.amrap = false,
    this.skip = false,
    this.addKg = 0,
    this.count,
  });

  final RxKind? kind;

  /// pct·working: 비율(0.65), kg: kg, rpe: rpe/rir 값.
  final double? value;
  final bool rpeIsRir;
  final int? reps;
  final int? repsMax;
  final bool amrap;

  /// 이 주는 쉬는 칸('쉼').
  final bool skip;
  final double addKg;

  /// '5x5@80%' 처럼 글에 세트 수가 같이 있을 때.
  final int? count;

  static const skipped = Rx(skip: true);

  bool get isPct => kind == RxKind.pct || kind == RxKind.working;

  Rx withReps({int? reps, int? repsMax, bool? amrap}) => Rx(
    kind: kind,
    value: value,
    rpeIsRir: rpeIsRir,
    reps: reps ?? this.reps,
    repsMax: repsMax,
    amrap: amrap ?? this.amrap,
    skip: skip,
    addKg: addKg,
    count: count,
  );

  Rx withValue(double v) => Rx(
    kind: kind,
    value: v,
    rpeIsRir: rpeIsRir,
    reps: reps,
    repsMax: repsMax,
    amrap: amrap,
    skip: skip,
    addKg: addKg,
    count: count,
  );
}

String fmtN(num v) {
  final d = double.parse(v.toDouble().toStringAsFixed(3));
  if (d == d.roundToDouble()) return d.toInt().toString();
  return d.toString();
}

/// 칸에 보이는 글.
String formatRx(Rx r) {
  if (r.skip) return '쉼';
  final String reps;
  if (r.reps == null) {
    reps = '';
  } else if (r.repsMax != null) {
    reps = '${r.reps}~${r.repsMax}';
  } else {
    reps = '${r.reps}${r.amrap ? '+' : ''}';
  }
  final load = switch (r.kind) {
    RxKind.pct => '${fmtN((r.value ?? 0) * 100)}%',
    RxKind.working => (r.value == null || r.value == 1) ? '작업' : '작업 ${fmtN(r.value! * 100)}%',
    RxKind.kg => '${fmtN(r.value ?? 0)} kg',
    RxKind.bodyweight => '맨몸',
    RxKind.rpe => '${r.rpeIsRir ? 'RIR' : 'RPE'} ${fmtN(r.value ?? 0)}',
    RxKind.none => '자유',
    null => '',
  };
  final add = r.addKg == 0 ? '' : ' ${r.addKg > 0 ? '+' : '-'}${fmtN(r.addKg.abs())}kg';
  if (r.kind == null) return '$reps$add'.trim();
  return '$load × $reps$add'.trimRight();
}

const _skipWords = {'', '쉼', '휴', '휴식', 'rest', 'off', 'skip', '-', '—', '–', '없음'};
const _bwWords = {'맨몸', 'bw', 'bodyweight', '체중'};
const _n = r'\d+(?:\.\d+)?';

typedef _Load = ({RxKind kind, double? value, bool rir});

_Load? _parseLoad(String t) {
  if (_bwWords.contains(t)) return (kind: RxKind.bodyweight, value: null, rir: false);
  if (t == '자유' || t == 'free') return (kind: RxKind.none, value: null, rir: false);
  var m = RegExp('^($_n)%\$').firstMatch(t);
  if (m != null) {
    final v = double.parse(m.group(1)!) / 100;
    if (v <= 0 || v > 1.5) throw const RxFormatException('percent');
    return (kind: RxKind.pct, value: v, rir: false);
  }
  m = RegExp('^(?:작업|working)(?:($_n)%)?\$').firstMatch(t);
  if (m != null) {
    final v = m.group(1) == null ? 1.0 : double.parse(m.group(1)!) / 100;
    if (v <= 0 || v > 1.5) throw const RxFormatException('percent');
    return (kind: RxKind.working, value: v, rir: false);
  }
  m = RegExp('^($_n)(?:kg|kgs)\$').firstMatch(t);
  if (m != null) return (kind: RxKind.kg, value: double.parse(m.group(1)!), rir: false);
  m = RegExp('^(rpe|rir)($_n)\$').firstMatch(t);
  if (m != null) return (kind: RxKind.rpe, value: double.parse(m.group(2)!), rir: m.group(1) == 'rir');
  return null;
}

({int reps, int? max, bool amrap})? _parseReps(String t) {
  final m = RegExp(r'^(\d+)(?:[~\-](\d+))?(\+)?$').firstMatch(t);
  if (m == null) return null;
  final r = int.parse(m.group(1)!);
  final mx = m.group(2) == null ? null : int.parse(m.group(2)!);
  if (r > 100 || (mx != null && (mx > 100 || mx < r || mx < 1))) throw const RxFormatException('reps');
  if (mx != null && m.group(3) != null) throw const RxFormatException('range');
  return (reps: r, max: mx, amrap: m.group(3) != null);
}

/// 입력 글을 처방으로 바꾼다. 알아듣지 못하면 [RxFormatException].
/// 지원: '70%x5', '70% × 5', '100kgx5', '100x5'(kg), '5x5@80%', '90%x3+', '맨몸x10', '8~12', '5+', '쉼'/빈 칸,
/// '65% × 5 +5kg'(그 주 +5kg). '5x5'(앞이 20 이하 정수)는 세트 수 × 횟수.
Rx parseRx(String input) {
  var s = input.trim().toLowerCase();
  s = s.replaceAll(RegExp(r'\s+'), '').replaceAll(RegExp('[×✕✖*]'), 'x');
  s = s.replaceAllMapped(RegExp(r'(\d),(\d{1,2})(?!\d)'), (m) => '${m[1]}.${m[2]}').replaceAll('−', '-').replaceAll('–', '-');
  if (_skipWords.contains(s)) return Rx.skipped;

  var addKg = 0.0;
  final am = RegExp('([+-]$_n)kg\$').firstMatch(s);
  if (am != null && s.length > am.group(0)!.length) {
    addKg = double.parse(am.group(1)!);
    s = s.substring(0, am.start);
  }
  RxKind? kind;
  double? value;
  var rir = false;
  int? reps, repsMax, count;
  var amrap = false;

  void setLoad(_Load l) {
    kind = l.kind;
    value = l.value;
    rir = l.rir;
  }

  void setReps(String t) {
    if (t == 'amrap' || t == '맥스') {
      amrap = true;
      return;
    }
    final r = _parseReps(t);
    if (r == null) throw RxFormatException('unknown', input);
    reps = r.reps;
    repsMax = r.max;
    amrap = r.amrap;
  }

  String? atLoad;
  final at = s.indexOf('@');
  if (at >= 0) {
    atLoad = s.substring(at + 1);
    s = s.substring(0, at);
  }
  final parts = s.isEmpty ? <String>[] : s.split('x');
  if (parts.length > 3 || (parts.isEmpty && atLoad == null)) throw RxFormatException('unknown', input);
  if (atLoad != null) {
    final l = _parseLoad(atLoad) ?? (RegExp('^$_n\$').hasMatch(atLoad) ? (kind: RxKind.kg, value: double.parse(atLoad), rir: false) : null);
    if (l == null) throw RxFormatException('unknown', input);
    setLoad(l);
    if (parts.length == 2) {
      count = int.tryParse(parts[0]);
      if (count == null || count < 1 || count > 20) throw const RxFormatException('reps');
      setReps(parts[1]);
    } else if (parts.length == 1) {
      setReps(parts[0]);
    } else {
      throw RxFormatException('unknown', input);
    }
  } else if (parts.length == 1) {
    final l = _parseLoad(parts[0]);
    if (l != null) {
      setLoad(l);
    } else {
      setReps(parts[0]);
    }
  } else if (parts.length == 2) {
    final a = parts[0], b = parts[1];
    final la = _parseLoad(a);
    final lb = la == null ? _parseLoad(b) : null;
    if (la != null) {
      setLoad(la);
      setReps(b);
    } else if (lb != null) {
      setLoad(lb); // '5x80%': 5회, 80%
      setReps(a);
    } else {
      final ai = int.tryParse(a);
      final bOk = RegExp(r'^\d+(?:[~\-]\d+)?\+?$').hasMatch(b);
      if (ai != null && ai >= 1 && ai <= 20 && bOk) {
        count = ai; // '5x5': 5세트 × 5회(무게는 그대로)
        setReps(b);
      } else if (RegExp('^$_n\$').hasMatch(a) && bOk) {
        setLoad((kind: RxKind.kg, value: double.parse(a), rir: false)); // '100x5': 100kg × 5회
        setReps(b);
      } else {
        throw RxFormatException('unknown', input);
      }
    }
  } else {
    count = int.tryParse(parts[0]);
    final l = _parseLoad(parts[1]);
    if (count == null || count < 1 || count > 20 || l == null) throw RxFormatException('unknown', input);
    setLoad(l);
    setReps(parts[2]);
  }
  if (kind == null && reps == null && !amrap && count == null) throw RxFormatException('unknown', input);
  return Rx(kind: kind, value: value, rpeIsRir: rir, reps: reps, repsMax: repsMax, amrap: amrap, addKg: addKg, count: count);
}

// ---------------------------------------------------------------- 휴식

/// '3분', '90초', '90', '1:30', '1분30초' → 초. 빈 글은 null(휴식 없음). 알아듣지 못하면 예외.
int? parseRestSec(String input) {
  final s = input.trim().toLowerCase().replaceAll(RegExp(r'\s+'), '');
  if (s.isEmpty || s == '-' || s == '—') return null;
  var m = RegExp(r'^(\d+):(\d{1,2})$').firstMatch(s);
  if (m != null) return _checkRest(int.parse(m.group(1)!) * 60 + int.parse(m.group(2)!));
  m = RegExp(r'^(?:(\d+(?:\.\d+)?)(?:분|m|min))?(?:(\d+)(?:초|s|sec)?)?$').firstMatch(s);
  if (m != null && (m.group(1) != null || m.group(2) != null)) {
    final min = m.group(1) == null ? 0.0 : double.parse(m.group(1)!);
    final sec = m.group(2) == null ? 0 : int.parse(m.group(2)!);
    return _checkRest((min * 60).round() + sec);
  }
  throw RxFormatException('unknown', input);
}

int _checkRest(int v) {
  if (v < 0 || v > 3600) throw const RxFormatException('range');
  return v;
}

String formatRest(int? sec) {
  if (sec == null) return '';
  if (sec % 60 == 0 && sec >= 60) return '${sec ~/ 60}분';
  if (sec > 60) return '${sec ~/ 60}분 ${sec % 60}초';
  return '$sec초';
}

// ---------------------------------------------------------------- 무게 계산

/// roundingKg 단위로 가장 가까운 값, 동률이면 내림(engine.md PRG-12).
double roundToStep(double kg, double step) {
  if (step <= 0) return kg;
  final q = kg / step;
  final f = q.floorToDouble();
  return ((q - f) > 0.5 + 1e-9 ? f + 1 : f) * step;
}

// ---------------------------------------------------------------- 정의 ↔ 처방

Rx rxFromLoad(Json set) {
  final load = set['load'];
  RxKind kind = RxKind.none;
  double? value;
  var rir = false;
  if (load is Map) {
    switch (load['type']) {
      case 'PERCENT_TM':
        kind = RxKind.pct;
        value = (load['value'] as num?)?.toDouble();
      case 'WORKING':
        kind = RxKind.working;
        value = (load['value'] as num?)?.toDouble() ?? 1.0;
      case 'FIXED':
        kind = RxKind.kg;
        value = (load['kg'] as num?)?.toDouble();
      case 'BODYWEIGHT':
        kind = RxKind.bodyweight;
      case 'RPE':
        kind = RxKind.rpe;
        rir = load['rir'] is num;
        value = ((load['rir'] ?? load['rpe']) as num?)?.toDouble();
      default:
        kind = RxKind.none;
    }
  }
  return Rx(
    kind: kind,
    value: value,
    rpeIsRir: rir,
    reps: (set['reps'] as num?)?.toInt(),
    repsMax: (set['repsMax'] as num?)?.toInt(),
    amrap: set['amrap'] == true,
  );
}

/// 세트의 [week](1부터, null 이면 기본값) 처방. 주차별 덮어쓰기를 반영한다.
Rx effectiveRx(Json set, int? week) {
  final base = rxFromLoad(set);
  if (week == null) return base;
  final w = set['weekly'];
  if (w is! List || week > w.length || w[week - 1] is! Map) return base;
  final e = (w[week - 1] as Map).cast<String, dynamic>();
  if (e['skip'] == true) return Rx.skipped;
  final add = (e['addKg'] as num?)?.toDouble() ?? 0;
  final kind = base.kind;
  var value = base.value;
  if (e['value'] is num && (kind == RxKind.pct || kind == RxKind.working)) value = (e['value'] as num).toDouble();
  final amrap = e['amrap'] is bool ? e['amrap'] as bool : base.amrap;
  final reps = e['reps'] is num ? (e['reps'] as num).toInt() : base.reps;
  var repsMax = base.repsMax;
  if (e['repsMax'] is num) repsMax = (e['repsMax'] as num).toInt();
  if (e['reps'] is num && e['repsMax'] == null && repsMax != null && repsMax < reps!) repsMax = null;
  if (kind == RxKind.kg) {
    return Rx(kind: kind, value: (value ?? 0) + add, reps: reps, repsMax: repsMax, amrap: amrap);
  }
  return Rx(kind: kind, value: value, rpeIsRir: base.rpeIsRir, reps: reps, repsMax: repsMax, amrap: amrap, addKg: add);
}

Json loadFromRx(Rx r, Json? old) {
  final of = (old?['of'] is String && (r.kind == RxKind.pct || r.kind == RxKind.working)) ? {'of': old!['of']} : <String, dynamic>{};
  switch (r.kind) {
    case RxKind.pct:
      return {'type': 'PERCENT_TM', 'value': r.value, ...of};
    case RxKind.working:
      return {'type': 'WORKING', if (r.value != null && r.value != 1) 'value': r.value, ...of};
    case RxKind.kg:
      return {'type': 'FIXED', 'kg': r.value ?? 0};
    case RxKind.bodyweight:
      return {'type': 'BODYWEIGHT'};
    case RxKind.rpe:
      return {'type': 'RPE', r.rpeIsRir ? 'rir' : 'rpe': r.value};
    default:
      return {'type': 'NONE'};
  }
}

/// 주차 칸에 기본값과 다른 종류(예: % 칸에 kg)를 넣으려 할 때, 또는 기본값 칸을 비우려 할 때.
class RxNotWritable implements Exception {
  const RxNotWritable();
}

/// 처방을 세트의 [week] 칸(null 이면 기본값)에 쓴다. [rx] 에 없는 값(kind null·reps null)은 그대로 둔다.
/// 주차 칸은 기본값과 다른 것만 weekly[week-1] 에 적는다. 쉼은 skip.
void writeRx(Json set, int? week, Rx rx) {
  if (week == null) {
    if (rx.skip) throw const RxNotWritable();
    if (rx.kind != null) {
      final old = set['load'] is Map ? (set['load'] as Map).cast<String, dynamic>() : null;
      set['load'] = loadFromRx(rx, old);
    }
    if (rx.reps != null || rx.amrap) {
      if (rx.reps != null) set['reps'] = rx.reps;
      if (rx.amrap) {
        set['amrap'] = true;
        set.remove('repsMax');
      } else if (rx.reps != null) {
        set.remove('amrap');
        if (rx.repsMax != null) {
          set['repsMax'] = rx.repsMax;
        } else {
          set.remove('repsMax');
        }
      }
    }
    if (rx.count != null) set['count'] = rx.count;
    return;
  }
  final base = rxFromLoad(set);
  var weekly = set['weekly'];
  final prev = (weekly is List && week <= weekly.length && weekly[week - 1] is Map)
      ? (weekly[week - 1] as Map).cast<String, dynamic>()
      : const <String, dynamic>{};
  // 쉬는 칸이었다면 처음부터, 아니면 이 칸에서 정하지 않은 값(글에 없는 것)은 이전 덮어쓰기를 이어 간다.
  final e = <String, dynamic>{if (prev['skip'] != true) ...prev};
  if (rx.skip) {
    e
      ..clear()
      ..['skip'] = true;
  } else {
    e.remove('skip');
    if (rx.kind != null && rx.kind != base.kind) throw const RxNotWritable();
    final kind = base.kind;
    if (rx.kind != null && rx.value != null) {
      var add = rx.addKg;
      if (kind == RxKind.pct || kind == RxKind.working) {
        if ((rx.value! - (base.value ?? 0)).abs() > 1e-9) {
          e['value'] = rx.value;
        } else {
          e.remove('value');
        }
      } else if (kind == RxKind.kg) {
        add = rx.value! - (base.value ?? 0) + rx.addKg;
      }
      if (add != 0) {
        e['addKg'] = double.parse(add.toStringAsFixed(3));
      } else {
        e.remove('addKg');
      }
    }
    if (rx.reps != null) {
      if (rx.reps != base.reps) {
        e['reps'] = rx.reps;
      } else {
        e.remove('reps');
      }
      if (rx.repsMax != null) {
        if (rx.repsMax != base.repsMax) {
          e['repsMax'] = rx.repsMax;
        } else {
          e.remove('repsMax');
        }
      } else if (base.repsMax != null) {
        e['repsMax'] = rx.reps;
      } else {
        e.remove('repsMax');
      }
      if (rx.amrap != base.amrap) {
        e['amrap'] = rx.amrap;
      } else {
        e.remove('amrap');
      }
    } else if (rx.amrap) {
      if (base.amrap) {
        e.remove('amrap');
      } else {
        e['amrap'] = true;
      }
    }
    if (rx.count != null) {
      if (rx.count != ((set['count'] as num?)?.toInt() ?? 1)) {
        e['count'] = rx.count;
      } else {
        e.remove('count');
      }
    }
  }
  if (weekly is! List) {
    weekly = <dynamic>[];
    set['weekly'] = weekly;
  }
  while (weekly.length < week) {
    weekly.add(<String, dynamic>{});
  }
  weekly[week - 1] = e;
  trimWeekly(set);
}

/// 끝쪽 빈 덮어쓰기를 지우고, 전부 비면 weekly 를 없앤다.
void trimWeekly(Json set) {
  final w = set['weekly'];
  if (w is! List) return;
  while (w.isNotEmpty && (w.last is! Map || (w.last as Map).isEmpty)) {
    w.removeLast();
  }
  if (w.isEmpty) set.remove('weekly');
}
