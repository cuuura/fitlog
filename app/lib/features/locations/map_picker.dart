// 카카오 지도에서 헬스장 고르기(contracts/v1.2/gym-map.md §4): 설정 읽기, 지도 화면, 호출 진입점.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/place_dto.dart';
import '../../core/config.dart';
import '../../data/providers.dart';
import '../../l10n/gen/app_localizations.dart';
import 'map_picker_logic.dart';
import 'map_picker_view.dart';

/// 서버 지도 설정. 못 읽으면 둘 다 false(지도 버튼이 숨는다). 저장소가 앱 실행 동안 성공한 값을 기억한다.
final placesConfigProvider = FutureProvider<PlacesConfig>((ref) async {
  try {
    return await ref.watch(locationRepositoryProvider).getPlacesConfig();
  } catch (_) {
    return PlacesConfig.off;
  }
});

/// 지도 화면을 열어 고른 장소를 돌려준다(뒤로 가면 null). 테스트는 가짜로 바꾼다.
typedef MapPickerLauncher = Future<PlaceResult?> Function(BuildContext context, {double? lat, double? lng});

final mapPickerLauncherProvider = Provider<MapPickerLauncher>((ref) => openMapPicker);

Future<PlaceResult?> openMapPicker(BuildContext context, {double? lat, double? lng}) =>
    Navigator.of(context).push<PlaceResult>(
      MaterialPageRoute(builder: (_) => MapPickerPage(url: mapPickerUri(AppConfig.apiBaseUrl, lat: lat, lng: lng))),
    );

/// 전체 화면 지도. 장소를 고르면 그 장소를 담아 닫힌다.
class MapPickerPage extends StatefulWidget {
  const MapPickerPage({super.key, required this.url});
  final Uri url;

  @override
  State<MapPickerPage> createState() => _MapPickerPageState();
}

class _MapPickerPageState extends State<MapPickerPage> {
  bool _done = false;

  void _picked(PlaceResult place) {
    if (_done) return; // 메시지가 겹쳐 와도 한 번만 닫는다
    _done = true;
    Navigator.of(context).pop(place);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l.mapPickerTitle)),
      body: SafeArea(child: MapPickerView(url: widget.url, onPicked: _picked)),
    );
  }
}
