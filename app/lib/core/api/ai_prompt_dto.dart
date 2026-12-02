// AI 프로그램 요청 문구 도우미 DTO (계약 v1.2 ai-program-prompt.md 1절). 모르는 필드·값은 무시한다.

/// POST /v1/ai/program-prompt 요청.
class ProgramPromptRequest {
  const ProgramPromptRequest({
    required this.mode,
    required this.goal,
    required this.daysPerWeek,
    this.weeks = 0,
    this.minutesPerSession,
    this.level,
    this.avoid = const [],
    this.avoidNote = '',
    this.note = '',
    this.includeOneRm = true,
    this.includeGym = true,
    this.includePrograms = false,
    this.locationId,
  });

  final String mode; // MCP | JSON
  final String goal; // STRENGTH | HYPERTROPHY | BOTH | GENERAL
  final int daysPerWeek;
  final int weeks; // 0 = 끝 없이 반복
  final int? minutesPerSession;
  final String? level;
  final List<String> avoid;
  final String avoidNote;
  final String note;
  final bool includeOneRm;
  final bool includeGym;
  final bool includePrograms;
  final String? locationId;

  Map<String, Object?> toJson() => {
    'mode': mode,
    'goal': goal,
    'daysPerWeek': daysPerWeek,
    if (weeks > 0) 'weeks': weeks,
    'minutesPerSession': ?minutesPerSession,
    'level': ?level,
    if (avoid.isNotEmpty) 'avoid': avoid,
    if (avoidNote.trim().isNotEmpty) 'avoidNote': avoidNote.trim(),
    if (note.trim().isNotEmpty) 'note': note.trim(),
    'include': {'oneRm': includeOneRm, 'gym': includeGym, 'programs': includePrograms},
    'locationId': ?locationId,
  };

  @override
  bool operator ==(Object other) => other is ProgramPromptRequest && _same(other.toJson(), toJson());
  @override
  int get hashCode => toJson().toString().hashCode;

  static bool _same(Map<String, Object?> a, Map<String, Object?> b) => a.toString() == b.toString();
}

/// POST /v1/ai/program-prompt 응답.
class ProgramPromptResult {
  const ProgramPromptResult({
    required this.text,
    this.version = '',
    this.mode = '',
    int? chars,
    this.includedOneRm = false,
    this.includedGym = false,
    this.includedPrograms = false,
  }) : chars = chars ?? text.length;

  final String text;
  final String version;
  final String mode;
  final int chars;
  final bool includedOneRm;
  final bool includedGym;
  final bool includedPrograms;

  factory ProgramPromptResult.fromJson(Map<String, Object?> j) {
    final text = (j['text'] as String?) ?? '';
    final inc = j['included'];
    bool flag(String k) => inc is Map && inc[k] == true;
    return ProgramPromptResult(
      text: text,
      version: (j['version'] as String?) ?? '',
      mode: (j['mode'] as String?) ?? '',
      chars: (j['chars'] as num?)?.toInt() ?? text.length,
      includedOneRm: flag('oneRm'),
      includedGym: flag('gym'),
      includedPrograms: flag('programs'),
    );
  }
}

/// GET /v1/ai/import-prompt 응답.
class ImportPromptResult {
  const ImportPromptResult({required this.text, this.version = '', int? chars}) : chars = chars ?? text.length;
  final String text;
  final String version;
  final int chars;

  factory ImportPromptResult.fromJson(Map<String, Object?> j) {
    final text = (j['text'] as String?) ?? '';
    return ImportPromptResult(
      text: text,
      version: (j['version'] as String?) ?? '',
      chars: (j['chars'] as num?)?.toInt() ?? text.length,
    );
  }
}
