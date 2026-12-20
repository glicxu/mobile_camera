import 'package:dali_camera_core/dali_camera_core.dart';
import 'package:flutter/material.dart';
import 'guided_shot.dart';

/// Browsing examples is independent of enabling a live guide.
class ExamplePhotos extends StatefulWidget {
  const ExamplePhotos({
    super.key,
    required this.catalog,
    required this.initialKind,
    required this.onExample,
  });

  final SharedCatalog catalog;
  final String initialKind;
  final ValueChanged<CatalogEntry> onExample;

  @override
  State<ExamplePhotos> createState() => _ExamplePhotosState();
}

class _ExamplePhotosState extends State<ExamplePhotos> {
  late String kind = widget.initialKind;

  @override
  Widget build(BuildContext context) {
    final examples = widget.catalog.entries
        .where((entry) => entry.kind == kind)
        .toList();
    final entries = [
      ...examples.where(GuidedShotSession.supports),
      ...examples.where((entry) => !GuidedShotSession.supports(entry)),
    ];
    return Column(
      children: [
        ListTile(
          title: const Text('Example photos'),
          trailing: IconButton(
            tooltip: 'Close example photos',
            onPressed: () => Navigator.pop(context),
            icon: const Icon(Icons.close),
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            children: [
              for (final category in const {
                'pose': 'Portrait',
                'landscape': 'Landscape',
                'food': 'Food',
              }.entries)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    key: Key('exampleCategory_${category.key}'),
                    label: Text(category.value),
                    selected: kind == category.key,
                    onSelected: (_) => setState(() => kind = category.key),
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: GridView.builder(
            key: ValueKey('examplePhotosGrid_$kind'),
            padding: const EdgeInsets.all(12),
            gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 240,
              mainAxisExtent: 180 + MediaQuery.textScalerOf(context).scale(40),
              crossAxisSpacing: 12,
              mainAxisSpacing: 12,
            ),
            itemCount: entries.length,
            itemBuilder: (context, index) {
              final entry = entries[index];
              return Material(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(12),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  key: Key('examplePhoto_${entry.id}'),
                  onTap: () => widget.onExample(entry),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: Image.asset(
                          entry.asset,
                          cacheWidth: 512,
                          fit: BoxFit.cover,
                          semanticLabel: 'Photo example of ${entry.title}',
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.all(8),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              entry.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            if (GuidedShotSession.supports(entry))
                              Text(
                                'Guided shot',
                                style: Theme.of(context).textTheme.labelSmall,
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
