import 'package:fitlog/features/web/palette/palette_items.dart';
import 'package:fitlog/features/web/palette/palette_match.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

PaletteItem item(String id, String title, {PaletteSection s = PaletteSection.exercise, List<String> kw = const []}) =>
    PaletteItem(id: id, section: s, title: title, path: '/$id', icon: Icons.add, keywords: kw);

void main() {
  test('chosungOf', () {
    expect(chosungOf('벤치 프레스'), 'ㅂㅊ ㅍㄹㅅ');
    expect(chosungOf('Squat 스쿼트'), 'Squat ㅅㅋㅌ');
  });

  test('초성 매칭', () {
    expect(paletteScore('ㅂㅊ', '벤치 프레스'), isNotNull);
    expect(paletteScore('ㅍㄹㅅ', '벤치 프레스'), isNotNull); // 중간 초성
    expect(paletteScore('ㅂㅊㅍ', '벤치 프레스'), isNotNull);
    expect(paletteScore('ㅅㅋ', '벤치 프레스'), isNull);
    expect(paletteScore('ㅂㅊ', 'Bench Press'), isNull);
  });

  test('대소문자 무시 부분 문자열', () {
    expect(paletteScore('BENCH', 'bench press'), isNotNull);
    expect(paletteScore('ress', 'Bench Press'), isNotNull);
    expect(paletteScore('xyz', 'Bench Press'), isNull);
  });

  test('순위: 앞부분 > 단어 시작 > 부분 문자열 > 초성', () {
    final prefix = paletteScore('벤치', '벤치 프레스')!;
    final word = paletteScore('프레', '벤치 프레스')!;
    final sub = paletteScore('레스', '벤치 프레스')!;
    final cho = paletteScore('ㅍㄹ', '벤치 프레스')!;
    expect(prefix, greaterThan(word));
    expect(word, greaterThan(sub));
    expect(sub, greaterThan(cho));
  });

  test('paletteFilter: 점수순, 구역 묶기, 영문 키워드', () {
    final all = [
      item('a', '인클라인 벤치 프레스'),
      item('b', '벤치 프레스'),
      item('c', '벤치', s: PaletteSection.screen),
      item('d', '스쿼트'),
    ];
    // 가장 좋은 항목(c, 화면)의 구역이 먼저.
    expect(paletteFilter('벤치', all).map((e) => e.id), ['c', 'b', 'a']);
    expect(paletteFilter('ㅅㅋㅌ', all).single.id, 'd');
    expect(paletteFilter('zzz', all), isEmpty);
    expect(paletteFilter('bench', [item('e', '벤치', kw: ['Bench Press'])]).single.id, 'e');
  });

  test('빈 검색어: 최근 다음에 화면만', () {
    final all = [item('a', '벤치'), item('s1', '이번 주', s: PaletteSection.screen), item('s2', '계획', s: PaletteSection.screen)];
    expect(paletteFilter('', all).map((e) => e.id), ['s1', 's2']);
    expect(paletteFilter('  ', all, recent: ['a', 's2']).map((e) => e.id), ['a', 's2', 's1']);
  });

  test('최근 선택은 최대 5개, 최신이 앞', () {
    paletteClearRecent();
    for (final i in ['1', '2', '3', '4', '5', '6', '3']) {
      paletteRememberPick(i);
    }
    expect(paletteRecentIds, ['3', '6', '5', '4', '2']);
    paletteClearRecent();
  });
}
