// 종목 이름처럼 바뀌는 말 뒤에 붙는 조사(이/가, 을/를, 은/는)를 고른다.

/// 마지막 글자에 받침이 있는가. 괄호 설명은 건너뛰고, 숫자는 읽는 소리, 그 밖의 글자는 받침 없음으로 본다.
bool hasBatchim(String word) {
  var w = word.trim();
  w = w.replaceFirst(RegExp(r'\s*[(\[][^()\[\]]*[)\]]$'), '');
  if (w.isEmpty) return false;
  final r = w.runes.last;
  if (r >= 0xAC00 && r <= 0xD7A3) return (r - 0xAC00) % 28 != 0;
  // 영 일 삼 육 칠 팔 은 받침이 있다.
  return '013678'.contains(String.fromCharCode(r));
}

String josaSubject(String word) => hasBatchim(word) ? '이' : '가';
String josaTopic(String word) => hasBatchim(word) ? '은' : '는';
