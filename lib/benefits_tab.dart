import 'package:flutter/material.dart';

import 'theme.dart';
import 'widgets.dart';

class BenefitsTab extends StatelessWidget {
  final ValueChanged<String> onOpenPrompt;

  const BenefitsTab({super.key, required this.onOpenPrompt});

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
      children: [
        const Text('Benefits', style: kScreenTitleStyle),
        const SizedBox(height: 24),
        _BenefitsSection(
          title: 'Prompt',
          children: [
            MoreRow(
              icon: Icons.send_outlined,
              label: 'Ask "What benefits do I have?"',
              subtitle: 'OPEN_PROMPT',
              onTap: () => onOpenPrompt('what benefits do i have?'),
            ),
          ],
        ),
      ],
    );
  }
}

class _BenefitsSection extends StatelessWidget {
  final String title;
  final List<Widget> children;

  const _BenefitsSection({required this.title, required this.children});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title.toUpperCase(), style: kSectionLabelStyle),
        const SizedBox(height: 10),
        for (int i = 0; i < children.length; i++) ...[
          if (i > 0) const SizedBox(height: 10),
          children[i],
        ],
      ],
    );
  }
}
