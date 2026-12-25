import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' as material;
import 'package:shadcn_flutter/shadcn_flutter.dart' as shad;

/// Provides the restrained shadcn theme inside an existing Material page.
///
/// This keeps the app's current navigation, Material widgets and GetX setup
/// intact while allowing page sections to adopt shadcn components gradually.
class PremiumShadcnScope extends StatelessWidget {
  const PremiumShadcnScope({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final brightness = material.Theme.of(context).brightness;
    final theme = brightness == material.Brightness.dark
        ? const shad.ThemeData.dark(
            colorScheme: shad.ColorSchemes.darkZinc,
            radius: 0.5,
          )
        : const shad.ThemeData(
            colorScheme: shad.ColorSchemes.lightZinc,
            radius: 0.5,
          );

    return shad.Theme(data: theme, child: child);
  }
}
