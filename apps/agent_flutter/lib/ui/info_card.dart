import 'package:flutter/material.dart';

import 'theme.dart';

class InfoCard extends StatelessWidget {
  const InfoCard({super.key, required this.title, required this.child});
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth.isFinite
            ? constraints.maxWidth.clamp(220.0, 280.0).toDouble()
            : 280.0;
        return Container(
          width: width,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: context.simpulSurfaceRaised,
            borderRadius: BorderRadius.circular(SimpulTheme.radiusLarge),
            border: Border.all(color: context.simpulBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                child: Text(title, style: SimpulTheme.sectionTitle),
              ),
              const SizedBox(height: 8),
              child,
            ],
          ),
        );
      },
    );
  }
}
