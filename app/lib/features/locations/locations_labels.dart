// 장소 equipment 코드의 화면 문구.
import '../../l10n/gen/app_localizations.dart';

String equipmentLabel(AppLocalizations l, String code) => switch (code) {
  'BARBELL' => l.equipBarbell,
  'RACK' => l.equipRack,
  'BENCH' => l.equipBench,
  'DUMBBELL' => l.equipDumbbell,
  'CABLE' => l.equipCable,
  'MACHINE' => l.equipMachine,
  'SMITH' => l.equipSmith,
  'PULLUP_BAR' => l.equipPullupBar,
  'DIP_BAR' => l.equipDipBar,
  'KETTLEBELL' => l.equipKettlebell,
  'BAND' => l.equipBand,
  'CARDIO' => l.equipCardio,
  _ => code,
};
