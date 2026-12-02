// B1 소유. contracts/v0.3/prompt.md 문구 원문. 계약이 바뀌면 같이 고친다.

const importPromptTemplate = r'''너는 내 운동 기록 앱(fitlog)에 넣을 데이터를 만든다.
- 결과는 JSON 하나만 출력한다. 설명 문장, 코드 블록 표시(```)는 넣지 않는다.
- 형식: {SCHEMA_URL} 의 JSON Schema(schemaVersion 1). 프로그램 정의는 {PROGRAM_SCHEMA_URL}.
- 무게는 kg(내 표시 단위는 {UNIT}이지만 저장은 kg), 덤벨은 한쪽(한 개) 무게, 어시스트 기구는 보조 무게(숫자를 줄이는 것이 강도를 올리는 것). 시각은 시간대 포함 ISO-8601, 내 시간대는 {TZ}, 오늘은 {TODAY}.
- 종목은 {"name": "벤치프레스"}처럼 한국어나 영어 이름으로 적어도 된다. 없는 종목이면 exercises 배열에 nameKo·type·primaryMuscle을 함께 넣는다.
- 내가 lb로 쓴다고 한 종목(기구 등)은 무게를 kg로 바꿔(1lb = 0.45359237kg) 넣고, 그 종목을 exercises 배열에 nameKo·type·primaryMuscle·"unit": "LB"로 넣는다(이미 있는 종목도 이름이 같으면 그 종목의 단위만 바뀐다).
- id는 넣지 않는다.
- 프로그램의 증량 규칙은 LINEAR, AMRAP_TABLE, CYCLE, STAGES, NONE 중에서 고른다.

내 요청:
''';

/// 프롬프트 문구에 값을 채운다. [today]는 YYYY-MM-DD.
String buildImportPrompt({
  required String schemaUrl,
  required String programSchemaUrl,
  required String today,
  required String tz,
  required String unit,
}) => importPromptTemplate
    .replaceAll('{SCHEMA_URL}', schemaUrl)
    .replaceAll('{PROGRAM_SCHEMA_URL}', programSchemaUrl)
    .replaceAll('{TODAY}', today)
    .replaceAll('{TZ}', tz)
    .replaceAll('{UNIT}', unit);
