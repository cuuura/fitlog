// v2.0 트레이너 모드(앱): DTO 파싱(모르는 필드·enum 포함), 설정 토글, 초대 수락, 회원 목록, 피드백 스레드.
import 'package:fitlog/core/api/api_client.dart';
import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/core/api/program_dto.dart';
import 'package:fitlog/core/api/trainer_dto.dart';
import 'package:fitlog/core/auth/auth_controller.dart';
import 'package:fitlog/core/settings/settings_controller.dart';
import 'package:fitlog/features/settings/settings_page.dart';
import 'package:fitlog/features/trainer/member_side_widgets.dart';
import 'package:fitlog/features/trainer/members_page.dart';
import 'package:fitlog/features/web/web_mode.dart';
import 'package:fitlog/features/trainer/my_trainers_page.dart';
import 'package:fitlog/features/trainer/trainer_providers.dart';
import 'package:fitlog/l10n/gen/app_localizations.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../b1/helpers.dart';
import '../support/app_env.dart';
import '../support/fixed_providers.dart';
import 'fake_trainer_repository.dart';

class _Mode extends TrainerModeNotifier {
  _Mode({this.enabled = false, this.selfEnable = true});
  final bool enabled;
  final bool selfEnable;
  @override
  TrainerModeState build() => TrainerModeState(enabled: enabled, selfEnable: selfEnable);
}

TrainerFeedback _fb(String id, String body, {bool trainer = true, bool read = true, String? parent, String targetId = 's1', TrainerFeedbackTarget type = TrainerFeedbackTarget.SESSION}) =>
    TrainerFeedback(
      id: id,
      memberId: 'm1',
      author: TrainerFeedbackAuthor(id: trainer ? 't1' : 'm1', displayName: trainer ? '박트레' : '회원', isTrainer: trainer),
      targetType: type,
      targetId: targetId,
      sessionId: 's1',
      parentId: parent,
      body: body,
      createdAt: DateTime.utc(2026, 12, 1, 9),
      read: read,
    );

MemberSummary _member(String id, String name, {int unread = 0, int n7 = 0, DateTime? last, List<ActiveProgramRef> programs = const []}) =>
    MemberSummary(
      linkId: 'link-$id',
      member: MemberRef(id: id, displayName: name, email: '$name@x.com'),
      sessionsLast7d: n7,
      lastSessionAt: last,
      activePrograms: programs,
      unreadFeedback: unread,
    );

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('DTO', () {
    test('Me: 새 필드를 읽고, 없으면(구버전 서버) 꺼짐', () {
      final m = Me.fromJson({'id': 'u', 'email': 'a@b', 'role': 'MEMBER', 'consentsRequired': [], 'trainerEnabled': true, 'trainerSelfEnable': true, 'future': 1});
      expect(m.trainerEnabled, isTrue);
      expect(m.trainerSelfEnable, isTrue);
      final old = Me.fromJson({'id': 'u', 'email': 'a@b', 'role': 'MEMBER', 'consentsRequired': []});
      expect(old.trainerEnabled, isFalse);
      expect(old.trainerSelfEnable, isFalse);
      expect(m.withTrainerEnabled(false).trainerEnabled, isFalse);
      expect(m.withTrainerEnabled(false).trainerSelfEnable, isTrue);
    });

    test('Invite·MyTrainer: 모르는 필드·모르는 state 에도 죽지 않는다', () {
      final i = Invite.fromJson({
        'id': 'i', 'code': 'ABCD2345', 'maxUses': 3, 'usedCount': 1, 'expiresAt': '2026-12-09T00:00:00Z',
        'createdAt': '2026-12-02T00:00:00Z', 'state': 'SUSPENDED', 'extra': {'a': 1},
      });
      expect(i.state, InviteState.UNKNOWN);
      expect(i.revocable, isFalse);
      expect(Invite.fromJson({'id': 'i', 'code': 'C', 'state': 'ACTIVE'}).revocable, isTrue);
      final t = MyTrainer.fromJson({'linkId': 'l', 'trainer': {'id': 't', 'displayName': '박', 'photo': 'x'}, 'shareBody': false, 'since': '2026-12-01T00:00:00Z', 'zzz': 1});
      expect(t.trainer.displayName, '박');
      expect(t.shareBody, isFalse);
      expect(MyTrainer.listFrom({'items': [t.linkId == 'l' ? {'linkId': 'l', 'trainer': {'id': 't', 'displayName': '박'}} : {}]}).single.shareBody, isTrue);
    });

    test('MemberSummary·Overview 파싱, 별칭이 있으면 별칭을 제목으로', () {
      final m = MemberSummary.fromJson({
        'linkId': 'l', 'member': {'id': 'm', 'displayName': '김회원', 'email': 'k@x.com', 'avatar': 'x'}, 'label': '  지수 ', 'shareBody': true,
        'since': '2026-12-01T00:00:00Z', 'lastSessionAt': '2026-12-01T10:00:00Z', 'sessionsLast7d': 3,
        'activePrograms': [{'instanceId': 'i1', 'name': '5x5', 'assignedByMe': true, 'newField': 1}], 'unreadFeedback': 2, 'zzz': 9,
      });
      expect(m.title, '지수');
      expect(m.sessionsLast7d, 3);
      expect(m.activePrograms.single.assignedByMe, isTrue);
      expect(m.unreadFeedback, 2);
      expect(_member('a', '이름').title, '이름');

      final o = MemberOverview.fromJson({
        'member': {'id': 'm', 'displayName': 'A', 'email': 'a@x'}, 'shareBody': false,
        'big3': {'lifts': [{'key': 'squat', 'exerciseId': 'e', 'oneRmKg': 140.0, 'source': 'MEASURED', 'x': 1}], 'totalKg': null, 'totalIncludesEstimate': true},
        'latestBody': null, 'activePrograms': [], 'recentSessions': [
          {'id': 's', 'startedAt': '2026-12-01T00:00:00Z', 'tz': 'Asia/Seoul', 'exerciseCount': 2, 'setCount': 6, 'totalVolumeKg': 1000, 'feedbackCount': 1},
        ],
      });
      expect(o.big3!.lifts.single.oneRmKg, 140.0);
      expect(o.latestBody, isNull);
      expect(o.recentSessions.single.setCount, 6);
      final row = MemberSessionRow.fromJson({'id': 's', 'startedAt': '2026-12-01T00:00:00Z', 'tz': 'Asia/Seoul', 'exerciseCount': 1, 'setCount': 1, 'totalVolumeKg': 10, 'feedbackCount': 4});
      expect(row.feedbackCount, 4);
    });

    test('TrainerFeedback: 모르는 targetType 은 UNKNOWN, 알 수 없는 필드 무시', () {
      final f = TrainerFeedback.fromJson({
        'id': 'f', 'memberId': 'm', 'author': {'id': 't', 'displayName': '박', 'isTrainer': true, 'role': 'X'},
        'targetType': 'VIDEO', 'targetId': 'v', 'body': 'hi', 'createdAt': '2026-12-01T00:00:00Z', 'updatedAt': '2026-12-01T00:00:00Z', 'read': false, 'extra': 1,
      });
      expect(f.targetType, TrainerFeedbackTarget.UNKNOWN);
      expect(f.read, isFalse);
      expect(f.author.isTrainer, isTrue);
      expect(TrainerFeedback.listFrom({'items': [{'id': 'a', 'author': {}, 'targetType': 'SET', 'targetId': 'x', 'body': 'b'}]}).single.targetType, TrainerFeedbackTarget.SET);
    });

    test('프로그램·인스턴스 assignedBy 는 선택(없거나 이상하면 null)', () {
      final p = ProgramSummary.fromJson({'id': 'p', 'name': 'n', 'builtIn': false, 'dayCount': 3, 'assignedBy': {'id': 't', 'displayName': '박'}});
      expect(p.assignedBy!.displayName, '박');
      expect(ProgramSummary.fromJson({'id': 'p', 'name': 'n', 'builtIn': false, 'dayCount': 3}).assignedBy, isNull);
      expect(ProgramSummary.fromJson({'id': 'p', 'name': 'n', 'builtIn': false, 'dayCount': 3, 'assignedBy': 'x'}).assignedBy, isNull);
      final i = Instance.fromJson({
        'id': 'i', 'programId': 'p', 'name': 'n', 'status': 'ACTIVE', 'skipPolicy': 'SHIFT', 'startDate': '2026-12-01', 'state': {},
        'assignedBy': {'id': 't', 'displayName': '박'},
      });
      expect(i.assignedBy!.id, 't');
    });

    test('회원 경로 규칙: 회원 데이터 경로만 /v1/trainer/members/{m} 접두사', () {
      String s(String p) => ApiClient.memberScopedPath(p, 'M');
      expect(s('/v1/programs/abc'), '/v1/trainer/members/M/programs/abc');
      expect(s('/v1/programs'), '/v1/trainer/members/M/programs');
      expect(s('/v1/program-instances/i/plan'), '/v1/trainer/members/M/program-instances/i/plan');
      expect(s('/v1/sessions/s'), '/v1/trainer/members/M/sessions/s');
      expect(s('/v1/stats/progress'), '/v1/trainer/members/M/stats/progress');
      expect(s('/v1/me'), '/v1/me');
      expect(s('/v1/programsX'), '/v1/programsX');
    });
  });

  group('초대 코드', () {
    test('대소문자·공백·하이픈을 무시한다', () {
      expect(normalizeInviteCode(' abcd-ef gh '), 'ABCDEFGH');
      expect(normalizeInviteCode('AB-CD-23-45'), 'ABCD2345');
    });

    testWidgets('오류 코드를 한국어 문구로', (tester) async {
      late AppLocalizationsHolder h;
      await tester.pumpWidget(app(Builder(builder: (c) {
        h = AppLocalizationsHolder(c);
        return const SizedBox();
      })));
      ApiException e(String code, [int status = 409]) => ApiException(statusCode: status, code: code, message: 'm');
      expect(h.err(e('INVITE_INVALID', 404)), contains('만료'));
      expect(h.err(e('INVITE_SELF')), contains('내가 만든'));
      expect(h.err(e('ALREADY_LINKED')), contains('이미'));
      expect(h.err(const ApiException(code: 'NETWORK', message: '')), contains('인터넷'));
      expect(h.err(Exception('x')), '문제가 생겼어요');
    });
  });

  group('설정', () {
    List<Override> overrides(FakeTrainerRepository repo, {bool enabled = false, bool selfEnable = true}) => [
      settingsProvider.overrideWith(() => FixedSettings()),
      authControllerProvider.overrideWith(() => FixedAuthStatus(AuthStatus.signedIn)),
      trainerRepositoryProvider.overrideWithValue(repo),
      trainerModeProvider.overrideWith(() => _Mode(enabled: enabled, selfEnable: selfEnable)),
    ];

    Future<void> openSettings(WidgetTester tester, List<Override> o) async {
      await tester.pumpWidget(app(const SettingsPage(), overrides: o));
      await tester.pump();
      await tester.scrollUntilVisible(find.byKey(const Key('myTrainersTile')), 300, scrollable: find.byType(Scrollable).first);
      await tester.pump();
    }

    testWidgets('trainerSelfEnable=false 이고 꺼져 있으면 토글을 숨긴다', (tester) async {
      await openSettings(tester, overrides(FakeTrainerRepository(), selfEnable: false));
      expect(find.byKey(const Key('trainerMode')), findsNothing);
      expect(find.byKey(const Key('myTrainersTile')), findsOneWidget);
    });

    testWidgets('켜면 서버에 보내고 스위치가 켜진다', (tester) async {
      final repo = FakeTrainerRepository();
      await openSettings(tester, overrides(repo));
      expect(tester.widget<SwitchListTile>(find.byKey(const Key('trainerMode'))).value, isFalse);
      await tester.tap(find.byKey(const Key('trainerMode')));
      await tester.pump();
      await tester.pump();
      expect(repo.calls, contains('mode:true'));
      expect(tester.widget<SwitchListTile>(find.byKey(const Key('trainerMode'))).value, isTrue);
    });

    testWidgets('활성 회원이 있어 끄기가 409 면 서버 문구를 보이고 스위치는 그대로', (tester) async {
      final repo = FakeTrainerRepository()
        ..modeError = const ApiException(statusCode: 409, code: 'HAS_ACTIVE_MEMBERS', message: '연결된 회원 2명을 먼저 끊어 주세요');
      await openSettings(tester, overrides(repo, enabled: true));
      await tester.tap(find.byKey(const Key('trainerMode')));
      await tester.pump();
      await tester.pump();
      expect(find.text('연결된 회원 2명을 먼저 끊어 주세요'), findsOneWidget);
      expect(tester.widget<SwitchListTile>(find.byKey(const Key('trainerMode'))).value, isTrue);
    });
  });

  group('내 트레이너·초대 코드 수락', () {
    List<Override> overrides(FakeTrainerRepository repo) => [trainerRepositoryProvider.overrideWithValue(repo)];

    Future<void> enter(WidgetTester tester, String text) async {
      await tester.tap(find.byKey(const Key('invite-code-enter')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('invite-code-input')), text);
      await tester.tap(find.byKey(const Key('invite-check')));
      await tester.pumpAndSettle();
    }

    testWidgets('코드 입력 → 미리보기 → 연결, 코드는 대소문자·하이픈 무시', (tester) async {
      final repo = FakeTrainerRepository();
      await tester.pumpWidget(app(const MyTrainersPage(), overrides: overrides(repo)));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('my-trainers-empty')), findsOneWidget);

      await enter(tester, 'abcd-2345');
      expect(repo.calls, contains('preview:ABCD2345'));
      expect(find.byKey(const Key('invite-preview')), findsOneWidget);
      expect(find.textContaining('박트레 트레이너와 연결합니다'), findsOneWidget);

      await tester.tap(find.byKey(const Key('invite-accept')));
      await tester.pumpAndSettle();
      expect(repo.calls, contains('accept:ABCD2345:true'));
      expect(find.byKey(const Key('my-trainer-l1')), findsOneWidget);
      expect(find.text('박트레'), findsOneWidget);
    });

    testWidgets('INVITE_INVALID·INVITE_SELF·ALREADY_LINKED 는 한국어 문구로', (tester) async {
      final repo = FakeTrainerRepository();
      await tester.pumpWidget(app(const MyTrainersPage(), overrides: overrides(repo)));
      await tester.pumpAndSettle();
      for (final (code, status, text) in [
        ('INVITE_INVALID', 404, '없거나 만료된 초대 코드'),
        ('INVITE_SELF', 409, '내가 만든 초대 코드'),
        ('ALREADY_LINKED', 409, '이미 이 트레이너와 연결'),
      ]) {
        repo.inviteError = ApiException(statusCode: status, code: code, message: 'raw');
        await enter(tester, 'ZZZZ9999');
        expect(find.textContaining(text), findsOneWidget, reason: code);
        expect(find.byKey(const Key('sheet-error')), findsOneWidget, reason: code);
        await tester.tapAt(const Offset(5, 5)); // 시트 닫기
        await tester.pumpAndSettle();
      }
      expect(repo.trainers, isEmpty);
    });

    testWidgets('신체 수치 공유 스위치와 연결 끊기(확인창)', (tester) async {
      final repo = FakeTrainerRepository(trainers: const [MyTrainer(linkId: 'l9', trainer: UserRef(id: 't', displayName: '최코치'))]);
      await tester.pumpWidget(app(const MyTrainersPage(), overrides: overrides(repo)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('trainer-share-l9')));
      await tester.pumpAndSettle();
      expect(repo.calls, contains('share:l9:false'));

      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('trainer-end-l9')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('trainer-end-confirm')));
      await tester.pumpAndSettle();
      expect(repo.calls, contains('endTrainer:l9'));
      expect(find.byKey(const Key('my-trainer-l9')), findsNothing);
    });
  });

  group('회원 목록·초대', () {
    List<Override> overrides(FakeTrainerRepository repo) => [
      trainerRepositoryProvider.overrideWithValue(repo),
      trainerModeProvider.overrideWith(() => _Mode(enabled: true)),
      authControllerProvider.overrideWith(() => FixedAuthStatus(AuthStatus.signedIn)),
    ];

    testWidgets('마지막 운동·7일 횟수·진행 프로그램·안 읽은 배지를 보인다', (tester) async {
      final repo = FakeTrainerRepository(members_: [
        _member('m1', '김회원', unread: 3, n7: 2, last: DateTime.now().toUtc().subtract(const Duration(days: 2)), programs: const [ActiveProgramRef(instanceId: 'i', name: '5x5 스트렝스')]),
        _member('m2', '이회원'),
      ]);
      await tester.pumpWidget(app(const MembersPage(), overrides: overrides(repo)));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('member-m1')), findsOneWidget);
      expect(find.text('김회원'), findsOneWidget);
      expect(find.textContaining('최근 7일 2회'), findsOneWidget);
      expect(find.textContaining('마지막 운동 2일 전'), findsOneWidget);
      expect(find.text('5x5 스트렝스'), findsOneWidget);
      expect(find.descendant(of: find.byKey(const Key('member-unread-m1')), matching: find.text('3')), findsOneWidget);
      expect(find.byKey(const Key('member-unread-m2')), findsNothing);
      expect(find.textContaining('마지막 운동 기록 없음'), findsOneWidget);
    });

    testWidgets('초대 FAB → 만들기 시트 → 큰 코드 표시, 잘못된 값은 시트에 남는다', (tester) async {
      final repo = FakeTrainerRepository();
      await tester.pumpWidget(app(const MembersPage(), overrides: overrides(repo)));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('members-empty')), findsOneWidget);
      await tester.tap(find.byKey(const Key('members-invite-fab')));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const Key('invite-max-uses')), '0');
      await tester.tap(find.byKey(const Key('invite-create-submit')));
      await tester.pumpAndSettle();
      expect(find.text('1에서 100 사이로 입력해 주세요.'), findsOneWidget);
      expect(repo.calls.where((c) => c.startsWith('createInvite')), isEmpty);

      await tester.enterText(find.byKey(const Key('invite-note')), '김OO');
      await tester.enterText(find.byKey(const Key('invite-max-uses')), '2');
      await tester.enterText(find.byKey(const Key('invite-days')), '14');
      await tester.tap(find.byKey(const Key('invite-create-submit')));
      await tester.pumpAndSettle();
      expect(repo.calls, contains('createInvite:김OO:2:14'));
      expect(find.byKey(const Key('invite-code-big')), findsOneWidget);
      expect(find.text('ABCD-2345'), findsOneWidget);
      expect(find.byKey(const Key('invite-copy')), findsOneWidget);
    });
  });

  group('피드백', () {
    final sess = Session(
      id: 's1',
      startedAt: DateTime.utc(2026, 12, 1, 9),
      endedAt: DateTime.utc(2026, 12, 1, 10),
      tz: 'Asia/Seoul',
      exercises: const [
        SessionExercise(id: 'se1', exerciseId: 'ex-squat', position: 0, sets: [WorkoutSet(id: 'w1', position: 0, weightKg: 100, reps: 5)]),
      ],
    );

    testWidgets('회원: 트레이너 말풍선을 보고 답글을 보낸다. 안 읽은 것은 읽음 처리', (tester) async {
      final env = AppEnv();
      final s = await finishedSession(env, DateTime.utc(2026, 12, 1, 9), lifts: [('ex-squat', [(100, 5)])]);
      final repo = FakeTrainerRepository(feedback: [
        _fb('f1', '무릎 각도 좋아요', read: false, targetId: s.id).copyWithSession(s.id),
      ]);
      await env.pump(tester, initial: '/sessions/${s.id}', extraOverrides: [trainerRepositoryProvider.overrideWithValue(repo)]);
      expect(find.byKey(const Key('feedback-body-f1')), findsOneWidget);
      expect(find.text('무릎 각도 좋아요'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 200));
      expect(repo.read, ['f1']);

      await tester.enterText(find.byKey(Key('feedback-input-SESSION-${s.id}')), '감사합니다');
      await tester.tap(find.byKey(Key('feedback-send-SESSION-${s.id}')));
      await settle(tester);
      expect(repo.calls, contains('reply:f1:감사합니다'));
      expect(find.text('감사합니다'), findsOneWidget);
    });

    testWidgets('회원: 피드백이 없으면 입력칸도 버튼도 없다', (tester) async {
      final env = AppEnv();
      final s = await finishedSession(env, DateTime.utc(2026, 12, 1, 9), lifts: [('ex-squat', [(100, 5)])]);
      await env.pump(tester, initial: '/sessions/${s.id}', extraOverrides: [trainerRepositoryProvider.overrideWithValue(FakeTrainerRepository())]);
      expect(find.byType(TextField), findsNothing);
      expect(find.byIcon(Icons.chat_bubble_outline), findsNothing);
    });

    testWidgets('트레이너: 읽기 전용 세션에서 세션·종목·세트에 피드백을 단다', (tester) async {
      final repo = FakeTrainerRepository(
        members_: [_member('m1', '김회원')],
        sessions: {'s1': sess},
      );
      final env = AppEnv();
      await env.pump(tester, initial: '/members/m1/sessions/s1', extraOverrides: [
        trainerRepositoryProvider.overrideWithValue(repo),
        trainerModeProvider.overrideWith(() => _Mode(enabled: true)),
      ]);
      // 읽기 전용: 편집·삭제 메뉴와 비교 버튼이 없다.
      expect(find.byKey(const Key('detail-compare')), findsNothing);
      expect(find.byType(PopupMenuButton<String>), findsNothing);

      await tester.enterText(find.byKey(const Key('feedback-input-SESSION-s1')), '전체적으로 좋아요');
      await tester.tap(find.byKey(const Key('feedback-send-SESSION-s1')));
      await settle(tester);
      expect(repo.calls, contains('post:SESSION:s1:전체적으로 좋아요'));
      expect(find.byKey(const Key('feedback-body-n0')), findsOneWidget);

      await tester.tap(find.byKey(const Key('feedback-toggle-SET-w1')));
      await settle(tester);
      await tester.enterText(find.byKey(const Key('feedback-input-SET-w1')), '3세트부터 속도 떨어짐');
      await tester.tap(find.byKey(const Key('feedback-send-SET-w1')));
      await settle(tester);
      expect(repo.calls, contains('post:SET:w1:3세트부터 속도 떨어짐'));

      await tester.tap(find.byKey(const Key('feedback-toggle-SESSION_EXERCISE-se1')));
      await settle(tester);
      expect(find.byKey(const Key('feedback-input-SESSION_EXERCISE-se1')), findsOneWidget);
    });
  });

  group('내비·홈 표시', () {
    testWidgets('트레이너 모드가 켜지면 하단 탭 끝에 회원 탭이 생기고 목록으로 간다', (tester) async {
      final repo = FakeTrainerRepository(members_: [_member('m1', '김회원')]);
      final env = AppEnv();
      await env.pump(tester, extraOverrides: [
        trainerRepositoryProvider.overrideWithValue(repo),
        trainerModeProvider.overrideWith(() => _Mode(enabled: true)),
      ]);
      expect(find.byKey(const Key('nav-members')), findsOneWidget);
      await tester.tap(find.byKey(const Key('nav-members')));
      await settle(tester);
      expect(find.byKey(const Key('member-m1')), findsOneWidget);
    });

    testWidgets('꺼져 있으면 회원 탭이 없다', (tester) async {
      final env = AppEnv();
      await env.pump(tester, extraOverrides: [
        trainerRepositoryProvider.overrideWithValue(FakeTrainerRepository()),
        trainerModeProvider.overrideWith(() => _Mode()),
      ]);
      expect(find.byKey(const Key('nav-members')), findsNothing);
    });

    testWidgets('웹 좁은 화면 하단 내비에도 회원이 붙는다', (tester) async {
      final env = AppEnv();
      await env.pump(tester, size: const Size(700, 900), extraOverrides: [
        isWebProvider.overrideWithValue(true),
        trainerRepositoryProvider.overrideWithValue(FakeTrainerRepository()),
        trainerModeProvider.overrideWith(() => _Mode(enabled: true)),
      ]);
      expect(find.byKey(const Key('web-nav-members')), findsOneWidget);
    });

    testWidgets('홈에 새 피드백 칩(안 읽은 수), 0이면 없음', (tester) async {
      final env = AppEnv();
      await env.pump(tester, extraOverrides: [trainerRepositoryProvider.overrideWithValue(FakeTrainerRepository(unread: 2))]);
      expect(find.byKey(const Key('home-feedback-chip')), findsOneWidget);
      expect(find.text('새 피드백 2'), findsOneWidget);
      final env2 = AppEnv();
      await env2.pump(tester, extraOverrides: [trainerRepositoryProvider.overrideWithValue(FakeTrainerRepository())]);
      expect(find.byKey(const Key('home-feedback-chip')), findsNothing);
    });

    testWidgets('프로그램 카드의 트레이너 배정 라벨', (tester) async {
      await tester.pumpWidget(app(const AssignedBadge(assignedBy: UserRef(id: 't', displayName: '박트레'))));
      expect(find.text('트레이너 배정'), findsOneWidget);
    });
  });
}

class AppLocalizationsHolder {
  AppLocalizationsHolder(this.context);
  final BuildContext context;
  String err(Object e) => inviteErrorMessage(AppLocalizations.of(context), e);
}

extension on TrainerFeedback {
  /// 테스트용: 세션 id 를 바꾼 사본.
  TrainerFeedback copyWithSession(String sessionId) => TrainerFeedback(
    id: id,
    memberId: memberId,
    author: author,
    targetType: targetType,
    targetId: targetId,
    sessionId: sessionId,
    parentId: parentId,
    body: body,
    createdAt: createdAt,
    updatedAt: updatedAt,
    read: read,
  );
}
