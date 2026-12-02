// 빠른 검색(Ctrl+K) 매칭: 대소문자 무시 부분 문자열 + 한글 초성. 순수 함수만 둔다.

final _wordRe = RegExp(r'[^\s/·\-_()]+');

/// 점수가 클수록 위. 맞지 않으면 null.
/// 앞부분 일치 400 > 단어 시작 300 > 부분 문자열 200 > 초성 100 (같은 등급에서는 짧은 글자가 조금 위).
int? paletteScore(String query, String text) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return 0;
  final t = text.toLowerCase();
  if (t.isEmpty) return null;
  final bonus = (50 - t.length).clamp(0, 50);
  if (t.startsWith(q)) return 400 + bonus;
  for (final m in _wordRe.allMatches(t)) {
    if (t.startsWith(q, m.start)) return 300 + bonus;
  }
  if (t.contains(q)) return 200 + bonus;
  if (_isAllChosung(q)) {
    final init = chosungOf(t).replaceAll(' ', '');
    final qq = q.replaceAll(' ', '');
    if (init.startsWith(qq)) return 120 + bonus;
    if (init.contains(qq)) return 100 + bonus;
  }
  return null;
}

/// 여러 글자(이름·영문명·키워드) 중 가장 좋은 점수.
int? paletteBestScore(String query, Iterable<String> texts) {
  int? best;
  for (final t in texts) {
    final s = paletteScore(query, t);
    if (s != null && (best == null || s > best)) best = s;
  }
  return best;
}

const _chosung = ['ㄱ', 'ㄲ', 'ㄴ', 'ㄷ', 'ㄸ', 'ㄹ', 'ㅁ', 'ㅂ', 'ㅃ', 'ㅅ', 'ㅆ', 'ㅇ', 'ㅈ', 'ㅉ', 'ㅊ', 'ㅋ', 'ㅌ', 'ㅍ', 'ㅎ'];

/// 완성형 한글은 초성으로, 나머지 글자는 그대로 돌려준다. "벤치 프레스" -> "ㅂㅊ ㅍㄹㅅ".
String chosungOf(String s) {
  final b = StringBuffer();
  for (final r in s.runes) {
    if (r >= 0xAC00 && r <= 0xD7A3) {
      b.write(_chosung[(r - 0xAC00) ~/ 588]);
    } else {
      b.writeCharCode(r);
    }
  }
  return b.toString();
}

bool _isAllChosung(String q) {
  var any = false;
  for (final r in q.runes) {
    if (r == 0x20) continue;
    if (r < 0x3131 || r > 0x314E) return false; // 호환 자모 ㄱ..ㅎ
    any = true;
  }
  return any;
}
