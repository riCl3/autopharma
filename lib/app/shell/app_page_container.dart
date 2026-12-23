import 'package:material_ui/material_ui.dart';

/// Reusable page container: content is centered and capped at a max width
/// so long lists/tables never force horizontal overflow.
class AppPageContainer extends StatelessWidget {
  final Widget child;

  const AppPageContainer({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final horizontalPadding = constraints.maxWidth >= 900 ? 24.0 : 16.0;
        final verticalPadding = constraints.maxWidth >= 900 ? 24.0 : 16.0;
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1240),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: horizontalPadding,
                vertical: verticalPadding,
              ),
              child: child,
            ),
          ),
        );
      },
    );
  }
}
