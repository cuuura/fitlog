// 표 보기 테스트 공용: 주차별 5/3/1 풍 프로그램, 5x5 프로그램, 종목 목록.
import 'package:fitlog/features/program_editor/program_definition.dart';
import 'package:fitlog/features/program_editor/table_editor/paste_import.dart';

const ohpId = '00000000-0000-4000-8000-000000000009';
const dlId = '00000000-0000-4000-8000-000000000006';
const chinId = '00000000-0000-4000-8000-00000000000c';
const rowId = '00000000-0000-4000-8000-00000000000d';
const squatId = '00000000-0000-4000-8000-000000000001';

const exerciseOptions = [
  ExerciseOption(id: ohpId, nameKo: '오버헤드 프레스', nameEn: 'Overhead Press'),
  ExerciseOption(id: dlId, nameKo: '데드리프트', nameEn: 'Deadlift'),
  ExerciseOption(id: chinId, nameKo: '친업', nameEn: 'Chin-up'),
  ExerciseOption(id: rowId, nameKo: '바벨 로우', nameEn: 'Barbell Row'),
  ExerciseOption(id: squatId, nameKo: '스쿼트', nameEn: 'Squat'),
];

/// 4주 주차별 정의: 1일 프레스(메인 3줄 + BBB 5세트 + 친업), 2일 데드리프트.
Map<String, dynamic> weeklyDef() => {
  'schemaVersion': 1,
  'name': '5/3/1 풍',
  'cycleWeeks': 4,
  'roundingKg': 2.5,
  'lifts': {
    'ohp': {
      'exercise': {'id': ohpId},
    },
    'dl': {
      'exercise': {'id': dlId},
    },
    'chin': {
      'exercise': {'id': chinId},
    },
  },
  'progression': {
    'ohp': {'type': 'CYCLE', 'incrementKg': 2.5, 'deloadPercent': 0.1},
  },
  'days': [
    {
      'key': 'A',
      'name': '프레스',
      'exercises': [
        {
          'lift': 'ohp',
          'sets': [
            {
              'reps': 5,
              'load': {'type': 'PERCENT_TM', 'value': 0.65},
              'restSec': 180,
              'weekly': [
                {},
                {'value': 0.7, 'reps': 3},
                {'value': 0.75},
                {'value': 0.4},
              ],
            },
            {
              'reps': 5,
              'load': {'type': 'PERCENT_TM', 'value': 0.75},
              'restSec': 180,
              'weekly': [
                {},
                {'value': 0.8, 'reps': 3},
                {'value': 0.85, 'reps': 3},
                {'value': 0.5},
              ],
            },
            {
              'reps': 5,
              'amrap': true,
              'load': {'type': 'PERCENT_TM', 'value': 0.85},
              'restSec': 180,
              'weekly': [
                {},
                {'value': 0.9, 'reps': 3},
                {'value': 0.95, 'reps': 1},
                {'value': 0.6, 'amrap': false},
              ],
            },
          ],
        },
        {
          'lift': 'ohp',
          'accessory': true,
          'sets': [
            {
              'count': 5,
              'reps': 10,
              'load': {'type': 'PERCENT_TM', 'value': 0.5},
              'restSec': 90,
              'weekly': [
                {},
                {},
                {'value': 0.55},
                {'skip': true},
              ],
            },
          ],
        },
        {
          'lift': 'chin',
          'accessory': true,
          'sets': [
            {
              'count': 5,
              'reps': 10,
              'load': {'type': 'BODYWEIGHT'},
              'restSec': 90,
              'weekly': [
                {},
                {},
                {},
                {'reps': 5},
              ],
            },
          ],
        },
      ],
    },
    {
      'key': 'B',
      'name': '데드리프트',
      'exercises': [
        {
          'lift': 'dl',
          'sets': [
            {
              'reps': 5,
              'load': {'type': 'PERCENT_TM', 'value': 0.65},
              'weekly': [
                {},
                {'value': 0.7, 'reps': 3},
                {'value': 0.75},
                {'value': 0.4},
              ],
            },
          ],
        },
      ],
    },
  ],
};

/// 주차 변화가 없는 5x5.
Map<String, dynamic> fiveByFiveDef() => {
  'schemaVersion': 1,
  'name': '5x5',
  'lifts': {
    'squat': {
      'exercise': {'id': squatId},
    },
    'dl': {
      'exercise': {'id': dlId},
    },
  },
  'days': [
    {
      'key': 'A',
      'name': 'A',
      'exercises': [
        {
          'lift': 'squat',
          'sets': [
            {
              'count': 5,
              'reps': 5,
              'load': {'type': 'WORKING'},
              'restSec': 180,
            },
          ],
        },
        {
          'lift': 'dl',
          'sets': [
            {
              'reps': 5,
              'load': {'type': 'FIXED', 'kg': 100},
            },
          ],
        },
      ],
    },
  ],
};

ProgramDef weekly() => ProgramDef(weeklyDef());

String labelFor(ProgramDef def, String key) {
  final id = def.liftExerciseId(key);
  return exerciseOptions.where((o) => o.id == id).firstOrNull?.nameKo ?? key;
}
