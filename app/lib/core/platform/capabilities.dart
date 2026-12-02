// 기기 기능 지원 여부(v2.0). 웹에는 Health Connect·기기 글자 인식이 없고, iOS(HealthKit)는 안드로이드 이후에 붙인다.
import 'package:flutter/foundation.dart';

/// Health Connect 가져오기·결과지 사진 인식을 보여 줄 수 있는 플랫폼인가(지금은 안드로이드만).
bool get supportsDeviceBodyFeatures => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

bool get supportsHealthConnect => supportsDeviceBodyFeatures;
bool get supportsDeviceOcr => supportsDeviceBodyFeatures;
