import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import 'package:autopharma/app/shell/app_page_container.dart';
import 'package:autopharma/app/shell/app_sidebar.dart';
import 'package:autopharma/app/shell/app_top_header.dart';
import 'package:autopharma/app/shell/navigation.dart';
import 'package:autopharma/core/theme/app_tokens.dart';

/// Shell layout for all routes: desktop shows a left sidebar + top header,
/// mobile shows a top header + scrollable bottom navigation. The active nav
/// item is derived from [location], so the shell carries no business logic.
class AppShell extends StatelessWidget {
  final Widget child;
  final String location;

  const AppShell({super.key, required this.child, required this.location});

  static AppNavItem? _itemFor(String location) {
    for (final item in appNavItems) {
      if (location == item.path) return item;
      if (item.path != '/' && location.startsWith('${item.path}/')) return item;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return LayoutBuilder(
      builder: (context, constraints) {
        final isDesktop = constraints.maxWidth >= 900;
        final title = _itemFor(location)?.label ?? 'Pharmaxy';
        if (isDesktop) {
          return Scaffold(
            backgroundColor: tokens.background,
            body: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AppSidebar(location: location),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      AppTopHeader(title: title),
                      Expanded(child: AppPageContainer(child: child)),
                    ],
                  ),
                ),
              ],
            ),
          );
        }
        return Scaffold(
          backgroundColor: tokens.background,
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppTopHeader(title: title),
              Expanded(child: AppPageContainer(child: child)),
            ],
          ),
          bottomNavigationBar: AppBottomNav(location: location),
        );
      },
    );
  }
}

/// Scrollable pill navigation for narrow screens. All modules stay reachable
/// and the bar scrolls horizontally instead of overflowing.
class AppBottomNav extends StatelessWidget {
  final String location;

  const AppBottomNav({super.key, required this.location});

  int _indexFor(String location) {
    for (var i = 0; i < appNavItems.length; i++) {
      if (location == appNavItems[i].path) return i;
      if (appNavItems[i].path != '/' &&
          location.startsWith('${appNavItems[i].path}/')) {
        return i;
      }
    }
    return 0;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final index = _indexFor(location);
    return Container(
      decoration: BoxDecoration(
        color: tokens.surface,
        border: Border(top: BorderSide(color: tokens.border)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 62,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              children: List.generate(appNavItems.length, (i) {
                final item = appNavItems[i];
                final active = i == index;
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: Center(
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        onTap: () => context.go(item.path),
                        borderRadius: BorderRadius.circular(12),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 9,
                          ),
                          decoration: BoxDecoration(
                            color: active
                                ? tokens.primary.withValues(alpha: 0.12)
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                item.icon,
                                size: 18,
                                color: active
                                    ? tokens.primary
                                    : tokens.textSecondary,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                item.label,
                                style: TextStyle(
                                  fontFamily: 'Inter',
                                  fontSize: 12,
                                  fontWeight: active
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  color: active
                                      ? tokens.textPrimary
                                      : tokens.textSecondary,
                                  height: 1.3,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              }),
            ),
          ),
        ),
      ),
    );
  }
}
