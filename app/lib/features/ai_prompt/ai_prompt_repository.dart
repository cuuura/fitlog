// AI 프로그램 요청 문구 저장소: 원격(서버) + 메모리(테스트용 고정 문구).
import '../../core/api/ai_prompt_dto.dart';
import '../../core/api/api_client.dart';

abstract interface class AiPromptRepository {
  Future<ProgramPromptResult> programPrompt(ProgramPromptRequest req);
  Future<ImportPromptResult> importPrompt({String? tz, String? today});
}

class RemoteAiPromptRepository implements AiPromptRepository {
  RemoteAiPromptRepository(this.api);
  final ApiClient api;
  @override
  Future<ProgramPromptResult> programPrompt(ProgramPromptRequest req) => api.postProgramPrompt(req);
  @override
  Future<ImportPromptResult> importPrompt({String? tz, String? today}) => api.getImportPrompt(tz: tz, today: today);
}

class MemoryAiPromptRepository implements AiPromptRepository {
  /// 호출 기록(테스트가 요청 본문을 확인한다).
  final requests = <ProgramPromptRequest>[];
  @override
  Future<ProgramPromptResult> programPrompt(ProgramPromptRequest req) async {
    requests.add(req);
    final text = 'MEMORY PROMPT ${req.mode} ${req.goal} ${req.daysPerWeek}';
    return ProgramPromptResult(text: text, version: 'memory', mode: req.mode);
  }

  @override
  Future<ImportPromptResult> importPrompt({String? tz, String? today}) async =>
      const ImportPromptResult(text: 'MEMORY IMPORT PROMPT', version: 'memory');
}
