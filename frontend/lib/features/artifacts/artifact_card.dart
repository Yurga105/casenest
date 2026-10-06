import 'package:flutter/material.dart';

import '../../shared/widgets.dart';
import 'models.dart';

/// Карточка артефакта в списке.
class ArtifactCard extends StatelessWidget {
  const ArtifactCard({super.key, required this.artifact, required this.tags});

  final Artifact artifact;
  final Map<String, Tag> tags;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: ListTile(
        leading: Icon(
          artifact.type == ArtifactType.testCase
              ? Icons.fact_check_outlined
              : Icons.checklist_outlined,
        ),
        title: Text(artifact.title),
        subtitle: Wrap(
          spacing: 6,
          runSpacing: 4,
          children: [
            Chip(
              label: Text(
                artifact.priority.label,
                style: const TextStyle(fontSize: 11, color: Colors.white),
              ),
              backgroundColor: artifact.priority.color,
              visualDensity: VisualDensity.compact,
            ),
            Chip(
              label: Text(
                artifact.status.label,
                style: const TextStyle(fontSize: 11),
              ),
              visualDensity: VisualDensity.compact,
            ),
            for (final link in artifact.artifactTags)
              if (tags[link.tagId] != null)
                Chip(
                  label: Text(
                    tags[link.tagId]!.name,
                    style: TextStyle(
                        fontSize: 11,
                        color: _readableColor(tags[link.tagId]!.color)),
                  ),
                  backgroundColor:
                      _parseColor(tags[link.tagId]!.color).withValues(alpha: 0.2),
                  visualDensity: VisualDensity.compact,
                ),
          ],
        ),
        trailing: Text(
          fmtDate(artifact.updatedAt),
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ),
    );
  }

  Color _parseColor(String hex) {
    final value = int.tryParse(hex.replaceFirst('#', '0xFF')) ?? 0xFF64748B;
    return Color(value);
  }

  Color _readableColor(String hex) {
    final c = _parseColor(hex);
    return c.computeLuminance() > 0.5 ? Colors.black : Colors.white;
  }
}
