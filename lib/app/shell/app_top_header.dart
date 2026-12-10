import 'package:flutter/material.dart';

import 'package:autopharma/core/theme/design_tokens.dart';

/// Reusable top header with the current page title.
class AppTopHeader extends StatelessWidget {
  final String title;

  const AppTopHeader({super.key, required this.title});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 12),
      decoration: BoxDecoration(
        color: DesignTokens.surface,
        border: Border(bottom: BorderSide(color: DesignTokens.border)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
                color: DesignTokens.primaryText,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
