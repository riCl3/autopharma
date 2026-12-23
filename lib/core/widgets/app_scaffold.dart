import 'package:material_ui/material_ui.dart';

/// Base page scaffold with a consistent app bar and optional floating action.
///
/// Keeps shell chrome (app bar, body padding, safe areas) in one place so
/// feature screens only declare their content.
class AppScaffold extends StatelessWidget {
  final String? title;
  final List<Widget>? actions;
  final Widget body;
  final Widget? floatingActionButton;
  final bool centerTitle;
  final bool showBackButton;
  final Widget? bottomNavigationBar;

  const AppScaffold({
    super.key,
    this.title,
    this.actions,
    required this.body,
    this.floatingActionButton,
    this.centerTitle = false,
    this.showBackButton = true,
    this.bottomNavigationBar,
  });

  @override
  Widget build(BuildContext context) {
    final hasBack = showBackButton && Navigator.of(context).canPop();
    return Scaffold(
      appBar: title != null || actions != null || hasBack
          ? AppBar(
              title: title != null ? Text(title!) : null,
              centerTitle: centerTitle,
              automaticallyImplyLeading: hasBack,
              actions: actions,
            )
          : null,
      body: SafeArea(
        child: body,
      ),
      floatingActionButton: floatingActionButton,
      bottomNavigationBar: bottomNavigationBar,
    );
  }
}
