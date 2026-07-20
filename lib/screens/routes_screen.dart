import 'package:flutter/material.dart';
import '../theme/app_colors.dart';

/// Placeholder for the Routes tab.
/// TODO(route-options): build the full Route Options / Route Safety Comparison
/// screen here (fastest vs. safer vs. accessible, each with an explainable
/// score) per the approved mockup. Single-route preview lives on the Map tab
/// for now; do NOT add multiple alternative routes in this step.
class RoutesScreen extends StatelessWidget {
  const RoutesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Routes')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: const [
              Icon(Icons.alt_route, size: 56, color: AppColors.burgundy),
              SizedBox(height: 16),
              Text(
                'Route comparison',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: AppColors.burgundy,
                ),
              ),
              SizedBox(height: 8),
              Text(
                'Fastest, safer, and accessible routes with explainable safety '
                'scores arrive in Phase 2.',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.textSecondary),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
