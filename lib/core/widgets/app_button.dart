import 'package:material_ui/material_ui.dart';

/// Primary action button with consistent styling across the app.
class AppButton extends StatelessWidget {
  final String text;
  final VoidCallback? onPressed;
  final bool outlined;
  final bool loading;
  final IconData? icon;

  const AppButton({
    super.key,
    required this.text,
    this.onPressed,
    this.outlined = false,
    this.loading = false,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final effectiveOnPressed = loading || onPressed == null ? null : onPressed;

    if (outlined) {
      return OutlinedButton.icon(
        onPressed: effectiveOnPressed,
        icon: icon != null ? Icon(icon, size: 18) : null,
        label: Text(text),
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 20),
        ),
      );
    }

    return ElevatedButton.icon(
      onPressed: effectiveOnPressed,
      icon: icon != null ? Icon(icon, size: 18) : null,
      label: loading
          ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
          : Text(text),
      style: ElevatedButton.styleFrom(
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 20),
      ),
    );
  }
}

/// Destructive action button (delete, cancel sale).
class AppDeleteButton extends StatelessWidget {
  final VoidCallback onPressed;
  final String text;

  const AppDeleteButton({super.key, required this.onPressed, this.text = 'Delete'});

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      onPressed: onPressed,
      icon: const Icon(Icons.delete_outline, size: 18),
      label: Text(text),
      style: OutlinedButton.styleFrom(
        foregroundColor: Theme.of(context).colorScheme.error,
        side: BorderSide(color: Theme.of(context).colorScheme.error),
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 16),
      ),
    );
  }
}
