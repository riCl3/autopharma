import 'package:material_ui/material_ui.dart';

/// Shared timing for chart animations so bars and lines move in step.
const chartAnimationDuration = Duration(milliseconds: 650);
const chartAnimationCurve = Curves.easeInOut;

/// Grows a chart in from zero on first mount, then lets the chart library's
/// implicit animation handle data updates.
///
/// The [builder] receives a progress factor that is `0` on the first frame
/// and `1` afterwards. Scale plotted values by this factor while keeping axis
/// limits fixed, and pass [chartAnimationDuration] / [chartAnimationCurve] to
/// the chart widget so the transition eases in and out.
class ChartEntrance extends StatefulWidget {
  const ChartEntrance({super.key, required this.builder});

  final Widget Function(double progress) builder;

  @override
  State<ChartEntrance> createState() => _ChartEntranceState();
}

class _ChartEntranceState extends State<ChartEntrance> {
  double _progress = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _progress = 1);
    });
  }

  @override
  Widget build(BuildContext context) => widget.builder(_progress);
}
