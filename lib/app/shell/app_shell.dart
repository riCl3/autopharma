import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:autopharma/app/shell/app_page_container.dart';
import 'package:autopharma/app/shell/app_sidebar.dart';
import 'package:autopharma/app/shell/app_top_header.dart';
import 'package:autopharma/app/shell/navigation.dart';
import 'package:autopharma/core/theme/design_tokens.dart';

/// Shell layout for all routes: desktop shows a left sidebar + top header,
/// mobile shows a top header + bottom navigation. The active nav item is
/// derived from [location], so the shell carries no business logic.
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
    return LayoutBuilder(
      builder: (context, constraints) {
        final isDesktop = constraints.maxWidth >= 900;
        final title = _itemFor(location)?.label ?? 'Pharmaxy';
        if (isDesktop) {
          return Scaffold(
            backgroundColor: DesignTokens.background,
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
          backgroundColor: DesignTokens.background,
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

/// Bottom navigation for narrow screens. Tapping an item navigates to it.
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
    final theme = Theme.of(context);
    final index = _indexFor(location);
    return BottomNavigationBar(
      currentIndex: index,
      onTap: (i) => context.go(appNavItems[i].path),
      items: appNavItems
          .map(
            (item) => BottomNavigationBarItem(
              icon: Icon(item.icon),
              activeIcon: Icon(item.icon, color: theme.colorScheme.primary),
              label: item.label,
            ),
          )
          .toList(),
    );
  }
}
