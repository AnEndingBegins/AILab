import 'package:flutter/material.dart';

class AppStatusCard extends StatelessWidget {
  const AppStatusCard({
    super.key,
    required this.message,
    this.icon = Icons.info_outline_rounded,
  });
  final String message;
  final IconData icon;
  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          Icon(icon, color: Theme.of(context).colorScheme.primary),
          const SizedBox(width: 12),
          Expanded(child: Text(message)),
        ],
      ),
    ),
  );
}
