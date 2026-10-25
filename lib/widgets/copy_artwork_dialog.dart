import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/flavors.dart';
import '../services/catalog_service.dart';
import 'flavor_icon.dart';

/// Modal dialog allowing the admin to copy one or more artworks
/// to other app flavors.
class CopyArtworkDialog extends StatefulWidget {
  final String currentFlavorId;
  final List<CatalogEntry> entries;

  const CopyArtworkDialog({
    super.key,
    required this.currentFlavorId,
    required this.entries,
  });

  /// Helper to display the dialog
  static Future<Map<String, int>?> show(
    BuildContext context, {
    required String currentFlavorId,
    required List<CatalogEntry> entries,
  }) {
    return showDialog<Map<String, int>>(
      context: context,
      barrierDismissible: false,
      builder: (context) => CopyArtworkDialog(
        currentFlavorId: currentFlavorId,
        entries: entries,
      ),
    );
  }

  @override
  State<CopyArtworkDialog> createState() => _CopyArtworkDialogState();
}

class _CopyArtworkDialogState extends State<CopyArtworkDialog> {
  final Set<String> _selectedFlavorIds = {};
  bool _keepOriginalCategory = true;
  late final TextEditingController _categoryController;
  bool _copying = false;
  String? _error;

  List<Flavor> get _availableTargetFlavors =>
      kFlavors.where((f) => f.id != widget.currentFlavorId).toList();

  @override
  void initState() {
    super.initState();
    final initialCategory =
        widget.entries.length == 1 ? widget.entries.first.category : 'General';
    _categoryController = TextEditingController(text: initialCategory);
  }

  @override
  void dispose() {
    _categoryController.dispose();
    super.dispose();
  }

  void _toggleSelectAll() {
    setState(() {
      if (_selectedFlavorIds.length == _availableTargetFlavors.length) {
        _selectedFlavorIds.clear();
      } else {
        _selectedFlavorIds.addAll(_availableTargetFlavors.map((f) => f.id));
      }
    });
  }

  Future<void> _performCopy() async {
    if (_selectedFlavorIds.isEmpty) return;

    setState(() {
      _copying = true;
      _error = null;
    });

    try {
      final catalog = context.read<CatalogService>();
      final results = await catalog.copyArtworksToFlavors(
        entries: widget.entries,
        targetFlavorIds: _selectedFlavorIds.toList(),
        keepOriginalCategory: _keepOriginalCategory,
        categoryOverride: _categoryController.text.trim(),
      );

      if (mounted) {
        Navigator.of(context).pop(results);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _copying = false;
          _error = 'Failed to copy: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isSingle = widget.entries.length == 1;
    final currentFlavor = flavorById(widget.currentFlavorId);
    final allSelected =
        _selectedFlavorIds.length == _availableTargetFlavors.length;

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 540, maxHeight: 720),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primaryContainer,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      Icons.copy_all_rounded,
                      color: theme.colorScheme.primary,
                      size: 24,
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isSingle
                              ? 'Copy "${widget.entries.first.art.name}"'
                              : 'Copy ${widget.entries.length} Artworks to Other Apps',
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Text(
                              'Source App: ',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                            FlavorIcon(flavor: currentFlavor, size: 16),
                            const SizedBox(width: 6),
                            Text(
                              currentFlavor.displayName,
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontWeight: FontWeight.w600,
                                color: currentFlavor.brandColor,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  if (!_copying)
                    IconButton(
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              const Divider(height: 1),
              const SizedBox(height: 16),

              // Target Flavors selection
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Destination Apps (${_selectedFlavorIds.length}/${_availableTargetFlavors.length})',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    icon: Icon(
                      allSelected
                          ? Icons.deselect_rounded
                          : Icons.select_all_rounded,
                      size: 16,
                    ),
                    label: Text(allSelected ? 'Deselect All' : 'Select All'),
                    onPressed: _copying ? null : _toggleSelectAll,
                  ),
                ],
              ),
              const SizedBox(height: 8),

              // Flavor options list
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: _availableTargetFlavors.length,
                  itemBuilder: (context, index) {
                    final flavor = _availableTargetFlavors[index];
                    final isChecked = _selectedFlavorIds.contains(flavor.id);

                    return Container(
                      margin: const EdgeInsets.only(bottom: 6),
                      decoration: BoxDecoration(
                        color: isChecked
                            ? flavor.brandColor.withValues(alpha: 0.08)
                            : theme.colorScheme.surfaceContainerHighest
                                .withValues(alpha: 0.3),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: isChecked
                              ? flavor.brandColor.withValues(alpha: 0.6)
                              : theme.colorScheme.outlineVariant
                                  .withValues(alpha: 0.4),
                          width: isChecked ? 1.5 : 1.0,
                        ),
                      ),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: _copying
                            ? null
                            : () {
                                setState(() {
                                  if (isChecked) {
                                    _selectedFlavorIds.remove(flavor.id);
                                  } else {
                                    _selectedFlavorIds.add(flavor.id);
                                  }
                                });
                              },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 8),
                          child: Row(
                            children: [
                              Checkbox(
                                value: isChecked,
                                activeColor: flavor.brandColor,
                                onChanged: _copying
                                    ? null
                                    : (val) {
                                        setState(() {
                                          if (val == true) {
                                            _selectedFlavorIds.add(flavor.id);
                                          } else {
                                            _selectedFlavorIds
                                                .remove(flavor.id);
                                          }
                                        });
                                      },
                              ),
                              FlavorIcon(flavor: flavor, size: 28),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      flavor.displayName,
                                      style: TextStyle(
                                        fontWeight: isChecked
                                            ? FontWeight.bold
                                            : FontWeight.w500,
                                        fontSize: 14,
                                      ),
                                    ),
                                    Text(
                                      flavor.androidAppId,
                                      style: theme.textTheme.bodySmall?.copyWith(
                                        color:
                                            theme.colorScheme.onSurfaceVariant,
                                        fontSize: 11,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (flavor.gemStyle)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: Colors.cyan.withValues(alpha: 0.15),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: const Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(Icons.diamond_rounded,
                                          size: 12, color: Colors.cyan),
                                      SizedBox(width: 4),
                                      Text(
                                        'Gem Style',
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.bold,
                                          color: Colors.cyan,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),

              const SizedBox(height: 12),

              // Category options
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest
                      .withValues(alpha: 0.25),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: theme.colorScheme.outlineVariant
                        .withValues(alpha: 0.4),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Checkbox(
                          value: _keepOriginalCategory,
                          onChanged: _copying
                              ? null
                              : (val) {
                                  setState(() {
                                    _keepOriginalCategory = val ?? true;
                                  });
                                },
                        ),
                        Expanded(
                          child: GestureDetector(
                            onTap: _copying
                                ? null
                                : () => setState(() =>
                                    _keepOriginalCategory =
                                        !_keepOriginalCategory),
                            child: Text(
                              isSingle
                                  ? 'Keep original category ("${widget.entries.first.category}")'
                                  : 'Keep original categories per artwork',
                              style: const TextStyle(fontSize: 13),
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (!_keepOriginalCategory) ...[
                      const SizedBox(height: 8),
                      TextField(
                        controller: _categoryController,
                        enabled: !_copying,
                        decoration: const InputDecoration(
                          labelText: 'Custom Target Category',
                          hintText: 'e.g. Animals, Mandala, Featured...',
                          isDense: true,
                          border: OutlineInputBorder(),
                          prefixIcon:
                              Icon(Icons.category_rounded, size: 18),
                        ),
                      ),
                    ],
                  ],
                ),
              ),

              if (_error != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.errorContainer,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.error_outline_rounded,
                          size: 18, color: theme.colorScheme.error),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _error!,
                          style: TextStyle(
                            fontSize: 12,
                            color: theme.colorScheme.onErrorContainer,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              const SizedBox(height: 20),

              // Actions
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed:
                        _copying ? null : () => Navigator.of(context).pop(),
                    child: const Text('Cancel'),
                  ),
                  const SizedBox(width: 12),
                  FilledButton.icon(
                    onPressed: _selectedFlavorIds.isEmpty || _copying
                        ? null
                        : _performCopy,
                    icon: _copying
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.copy_all_rounded, size: 18),
                    label: Text(
                      _copying
                          ? 'Copying...'
                          : 'Copy to ${_selectedFlavorIds.length} App${_selectedFlavorIds.length == 1 ? '' : 's'}',
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
