import 'package:flutter/material.dart';

/// Reusable page container: content is centered and capped at a max width
/// so long lists/tables never force horizontal overflow.
class AppPageContainer extends StatelessWidget {
  final Widget child;

  const AppPageContainer({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1200),
        child: Padding(padding: const EdgeInsets.all(24), child: child),
      ),
    );
  }
}
