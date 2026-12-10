import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:autopharma/app/shell/navigation.dart';
import 'package:autopharma/core/theme/design_tokens.dart';

/// Reusable left sidebar navigation (desktop). On mobile the shell swaps
/// in a bottom navigation bar, so this widget is only used on wide screens.
class AppSidebar extends StatelessWidget {
  final String location;

  const AppSidebar({super.key, required this.location});

  static bool _isActive(String location, AppNavItem item) {
    if (location == item.path) return true;
    if (item.path == '/') return false;
    return location.startsWith('${item.path}/');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: 240,
      color: DesignTokens.surface,
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
              child: Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primary,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.local_pharmacy,
                      size: 20,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Pharmaxy',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: DesignTokens.primaryText,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView.separated(
                padding: const EdgeInsets.symmetric(vertical: 8),
                itemCount: appNavItems.length,
                separatorBuilder: (context, index) => const SizedBox(height: 4),
                itemBuilder: (context, index) {
                  final item = appNavItems[index];
                  final isActive = _isActive(location, item);
                  final selectedColor = isActive
                      ? DesignTokens.primary
                      : DesignTokens.secondaryText;
                  final labelStyle = theme.textTheme.bodyLarge?.copyWith(
                    fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
                    color: selectedColor,
                  );
                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: InkWell(
                      onTap: () => context.go(item.path),
                      customBorder: const CircleBorder(),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          vertical: 10,
                          horizontal: 12,
                        ),
                        decoration: BoxDecoration(
                          color: isActive
                              ? theme.colorScheme.primary.withValues(
                                  alpha: 0.12,
                                )
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          children: [
                            Icon(item.icon, size: 20, color: selectedColor),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                item.label,
                                style: labelStyle,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            const Divider(height: 1, thickness: 1),
          ],
        ),
      ),
    );
  }
}
