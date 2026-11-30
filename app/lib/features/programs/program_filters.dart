// 프로그램 추가 시트의 기간·장소 기구 필터(PRG-22, contracts/v1.2/templates-filters.md 3절). 순수 로직.
import '../../core/api/analysis_dto.dart';
import '../../core/api/program_dto.dart';

/// 기간 칩 값. totalWeeks(단계 주 합계 또는 durationWeeks)로 가른다.
enum ProgramDuration {
  /// 끝이 정해지지 않은 프로그램(totalWeeks 없음).
  none,

  /// 1~8주.
  upTo8,

  /// 9~12주.
  from9To12,

  /// 13주 이상.
  over12,
}

bool programDurationMatches(ProgramSummary p, ProgramDuration? d) {
  if (d == null) return true;
  final w = p.totalWeeks;
  return switch (d) {
    ProgramDuration.none => w == null,
    ProgramDuration.upTo8 => w != null && w <= 8,
    ProgramDuration.from9To12 => w != null && w >= 9 && w <= 12,
    ProgramDuration.over12 => w != null && w > 12,
  };
}

/// 지금 장소의 기구로 할 수 있는 프로그램인가. 장소가 없거나 장소 기구가 비었거나 서버가 기구를 안 보냈으면 가능으로 본다
/// (종목의 `exerciseAvailableAt` 과 같은 규칙).
bool programAvailableAt(ProgramSummary p, GymLocation? location) {
  final need = p.equipment;
  if (location == null || location.equipment.isEmpty || need == null) {
    return true;
  }
  return need.every(location.equipment.contains);
}
