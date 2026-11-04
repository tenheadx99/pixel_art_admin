import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../core/schema/category_item.dart';
import '../services/category_service.dart';
import '../state/admin_state.dart';

/// Standardized category input field that displays canonical categories from
/// [CategoryService] in a dropdown/menu, while supporting custom entry,
/// dynamic emoji preview, and on-the-fly category creation.
class CategoryDropdownField extends StatefulWidget {
  final TextEditingController controller;
  final ValueChanged<String>? onChanged;
  final String labelText;
  final String? helperText;
  final String? hintText;
  final bool enabled;
  final bool autofocus;
  final String? flavorId;

  const CategoryDropdownField({
    super.key,
    required this.controller,
    this.onChanged,
    this.labelText = 'Category',
    this.helperText,
    this.hintText = 'Select or type a category...',
    this.enabled = true,
    this.autofocus = false,
    this.flavorId,
  });

  @override
  State<CategoryDropdownField> createState() => _CategoryDropdownFieldState();
}

class _CategoryDropdownFieldState extends State<CategoryDropdownField> {
  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onControllerChanged);
  }

  @override
  void didUpdateWidget(covariant CategoryDropdownField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onControllerChanged);
      widget.controller.addListener(_onControllerChanged);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    super.dispose();
  }

  void _onControllerChanged() {
    if (mounted) setState(() {});
  }

  String _resolveEmoji(List<CategoryItem> categories, String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return '🎨';
    for (final c in categories) {
      if (c.name.toLowerCase() == trimmed.toLowerCase()) {
        return c.iconEmoji;
      }
    }
    return CategoryItem.suggestEmoji(trimmed);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final flavorId = widget.flavorId ??
        (() {
          try {
            return context.read<AdminState>().flavor.id;
          } catch (_) {
            return 'original';
          }
        })();

    CategoryService? catService;
    try {
      catService = context.read<CategoryService>();
    } catch (_) {
      catService = null;
    }

    final stream = catService?.watchCategories(flavorId) ??
        Stream.value(const <CategoryItem>[]);

    return StreamBuilder<List<CategoryItem>>(
      stream: stream,
      builder: (context, snapshot) {
        final categories = snapshot.data ?? [];
        final currentText = widget.controller.text;
        final currentEmoji = _resolveEmoji(categories, currentText);

        return TextField(
          controller: widget.controller,
          enabled: widget.enabled,
          autofocus: widget.autofocus,
          onChanged: (val) {
            setState(() {});
            widget.onChanged?.call(val);
          },
          decoration: InputDecoration(
            labelText: widget.labelText,
            helperText: widget.helperText,
            hintText: widget.hintText,
            border: const OutlineInputBorder(),
            isDense: true,
            prefixIcon: Container(
              width: 38,
              alignment: Alignment.center,
              child: Text(
                currentEmoji,
                style: const TextStyle(fontSize: 18),
              ),
            ),
            suffixIcon: widget.enabled
                ? PopupMenuButton<String>(
                    constraints: const BoxConstraints(minWidth: 180, maxWidth: 320),
                    icon: const Icon(Icons.arrow_drop_down_rounded, size: 26),
                    tooltip: 'Choose category',
                    onSelected: (selected) {
                      if (selected == '__ADD_NEW__') {
                        _showQuickAddDialog(context, catService, flavorId);
                      } else {
                        HapticFeedback.selectionClick();
                        widget.controller.text = selected;
                        setState(() {});
                        widget.onChanged?.call(selected);
                      }
                    },
                    itemBuilder: (context) {
                      final items = <PopupMenuEntry<String>>[];

                      if (categories.isEmpty) {
                        items.add(
                          const PopupMenuItem<String>(
                            enabled: false,
                            child: Text(
                              'No registered categories',
                              style: TextStyle(fontStyle: FontStyle.italic),
                            ),
                          ),
                        );
                      } else {
                        for (final cat in categories) {
                          final isSelected = cat.name.toLowerCase() ==
                              currentText.trim().toLowerCase();
                          items.add(
                            PopupMenuItem<String>(
                              value: cat.name,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(cat.iconEmoji,
                                      style: const TextStyle(fontSize: 16)),
                                  const SizedBox(width: 10),
                                  Flexible(
                                    child: Text(
                                      cat.name,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontWeight: isSelected
                                            ? FontWeight.bold
                                            : FontWeight.normal,
                                        color: isSelected
                                            ? theme.colorScheme.primary
                                            : null,
                                      ),
                                    ),
                                  ),
                                  if (isSelected) ...[
                                    const SizedBox(width: 8),
                                    Icon(
                                      Icons.check_rounded,
                                      size: 16,
                                      color: theme.colorScheme.primary,
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          );
                        }
                      }

                      if (catService != null) {
                        items.add(const PopupMenuDivider());
                        items.add(
                          PopupMenuItem<String>(
                            value: '__ADD_NEW__',
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.add_circle_outline_rounded,
                                  size: 18,
                                  color: theme.colorScheme.primary,
                                ),
                                const SizedBox(width: 8),
                                Flexible(
                                  child: Text(
                                    'Add New Category...',
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontWeight: FontWeight.w600,
                                      color: theme.colorScheme.primary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      }

                      return items;
                    },
                  )
                : null,
          ),
        );
      },
    );
  }

  Future<void> _showQuickAddDialog(
    BuildContext context,
    CategoryService? service,
    String flavorId,
  ) async {
    if (service == null) return;
    final nameCtrl = TextEditingController();
    String emoji = '🎨';

    final result = await showDialog<String>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDlgState) {
            return AlertDialog(
              title: const Text('Add New Category'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: nameCtrl,
                    autofocus: true,
                    decoration: const InputDecoration(
                      labelText: 'Category Name',
                      hintText: 'e.g. Fantasy, Vehicles...',
                    ),
                    onChanged: (v) {
                      setDlgState(() {
                        emoji = CategoryItem.suggestEmoji(v);
                      });
                    },
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      const Text('Suggested Emoji: '),
                      Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: Theme.of(ctx).colorScheme.primaryContainer,
                          shape: BoxShape.circle,
                        ),
                        child: Text(emoji, style: const TextStyle(fontSize: 20)),
                      ),
                    ],
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: () {
                    final name = nameCtrl.text.trim();
                    if (name.isNotEmpty) {
                      Navigator.pop(ctx, name);
                    }
                  },
                  child: const Text('Add & Select'),
                ),
              ],
            );
          },
        );
      },
    );

    if (result == null || result.isEmpty) return;

    final newCat = CategoryItem(
      id: CategoryItem.slugify(result),
      name: result,
      iconEmoji: emoji,
      sortOrder: 999,
      isActive: true,
    );

    await service.saveCategory(flavorId, newCat);
    widget.controller.text = result;
    if (mounted) {
      setState(() {});
      widget.onChanged?.call(result);
    }
  }
}
