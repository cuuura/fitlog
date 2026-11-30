// 임시 자리표시(작업자 F가 실제 화면으로 덮어쓴다).
import 'package:material_ui/material_ui.dart';

class AnalysisDetailPage extends StatelessWidget {
  const AnalysisDetailPage({super.key, required this.tool});

  /// strength, plateau, balance, intensity, programs, goal, patterns, muscle-fatigue
  final String tool;

  @override
  Widget build(BuildContext context) => Scaffold(body: Center(child: Text('분석 $tool')));
}
