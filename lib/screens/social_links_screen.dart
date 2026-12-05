import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../core/flavors.dart';
import '../core/schema/social_links_config.dart';
import '../services/config_service.dart';
import '../state/admin_state.dart';
import '../widgets/flavor_icon.dart';

/// Screen for managing dynamic social links and web page links for each app flavor.
/// Changes are saved to Firestore at `pixel_art/{flavor}/config/social_links`
/// and dynamically update the app's Settings page in real time.
class SocialLinksScreen extends StatefulWidget {
  const SocialLinksScreen({super.key});

  @override
  State<SocialLinksScreen> createState() => _SocialLinksScreenState();
}

class _SocialLinksScreenState extends State<SocialLinksScreen> {
  bool _loading = true;
  bool _saving = false;
  bool _isEditMode = false;
  bool _previewDarkMode = false;

  SocialLinksConfig? _originalConfig;
  bool _isEnabled = true;
  final TextEditingController _sectionTitleController = TextEditingController();
  List<SocialLinkConfig> _links = [];

  String get _flavorId => context.read<AdminState>().flavor.id;
  Flavor get _currentFlavor => context.read<AdminState>().flavor;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _sectionTitleController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final config =
          await context.read<ConfigService>().loadSocialLinks(_flavorId);
      if (!mounted) return;
      setState(() {
        _originalConfig = config;
        _isEditMode = false;
        _isEnabled = config.isEnabled;
        _sectionTitleController.text = config.sectionTitle;
        _links = List.from(config.links)..sort((a, b) => a.order.compareTo(b.order));
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to load social links: $e')),
      );
    }
  }

  void _copyToClipboard(String label, String value) {
    if (value.trim().isEmpty) return;
    Clipboard.setData(ClipboardData(text: value.trim()));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Copied $label: ${value.trim()}'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  SocialLinksConfig _buildCurrentConfig() {
    final updatedLinks = <SocialLinkConfig>[];
    for (int i = 0; i < _links.length; i++) {
      updatedLinks.add(_links[i].copyWith(order: i));
    }
    return SocialLinksConfig(
      isEnabled: _isEnabled,
      sectionTitle: _sectionTitleController.text.trim().isEmpty
          ? 'COMMUNITY & SOCIAL'
          : _sectionTitleController.text.trim(),
      links: updatedLinks,
    );
  }

  Future<bool> _showSaveDiffDialog(
    BuildContext context,
    List<({String name, String oldValue, String newValue})> diffs,
  ) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.shield_outlined, color: Colors.amber),
            SizedBox(width: 8),
            Text('Confirm Social Links Changes'),
          ],
        ),
        content: SizedBox(
          width: 520,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Please review the ${diffs.length} change(s) before publishing to Firestore:',
                style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
              ),
              const SizedBox(height: 12),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 280),
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: diffs.length,
                  separatorBuilder: (_, __) => const Divider(height: 12),
                  itemBuilder: (_, i) {
                    final d = diffs[i];
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(d.name,
                            style: const TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 12)),
                        const SizedBox(height: 2),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Old: ${d.oldValue.isEmpty ? "(empty)" : d.oldValue}',
                                style: TextStyle(
                                    color: Colors.red.shade700,
                                    fontSize: 11,
                                    fontFamily: 'monospace'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const Padding(
                              padding: EdgeInsets.symmetric(horizontal: 6),
                              child: Icon(Icons.arrow_forward_rounded,
                                  size: 12, color: Colors.grey),
                            ),
                            Expanded(
                              child: Text(
                                'New: ${d.newValue.isEmpty ? "(empty)" : d.newValue}',
                                style: TextStyle(
                                    color: Colors.green.shade700,
                                    fontSize: 11,
                                    fontFamily: 'monospace'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel / Revert'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(ctx, true),
            icon: const Icon(Icons.check_rounded, size: 16),
            label: const Text('Confirm & Save'),
          ),
        ],
      ),
    );
    return result ?? false;
  }

  Future<void> _save() async {
    final config = _buildCurrentConfig();
    final diffs = <({String name, String oldValue, String newValue})>[];

    if (_originalConfig != null) {
      if (_originalConfig!.isEnabled != config.isEnabled) {
        diffs.add((
          name: 'Section Master Toggle',
          oldValue: _originalConfig!.isEnabled ? 'Enabled' : 'Disabled',
          newValue: config.isEnabled ? 'Enabled' : 'Disabled',
        ));
      }
      if (_originalConfig!.sectionTitle != config.sectionTitle) {
        diffs.add((
          name: 'Section Title',
          oldValue: _originalConfig!.sectionTitle,
          newValue: config.sectionTitle,
        ));
      }
      if (_originalConfig!.links.length != config.links.length) {
        diffs.add((
          name: 'Link Count',
          oldValue: '${_originalConfig!.links.length} links',
          newValue: '${config.links.length} links',
        ));
      } else {
        for (int i = 0; i < config.links.length; i++) {
          final oldL = _originalConfig!.links[i];
          final newL = config.links[i];
          if (oldL.title != newL.title ||
              oldL.url != newL.url ||
              oldL.isEnabled != newL.isEnabled ||
              oldL.platform != newL.platform) {
            diffs.add((
              name: 'Link #${i + 1} (${newL.title})',
              oldValue: '${oldL.title} (${oldL.url}) [${oldL.isEnabled ? "ON" : "OFF"}]',
              newValue: '${newL.title} (${newL.url}) [${newL.isEnabled ? "ON" : "OFF"}]',
            ));
          }
        }
      }
    }

    if (diffs.isNotEmpty) {
      final confirmed = await _showSaveDiffDialog(context, diffs);
      if (!confirmed) return;
    }

    setState(() => _saving = true);
    try {
      await context.read<ConfigService>().saveSocialLinks(_flavorId, config);
      if (mounted) {
        setState(() {
          _originalConfig = config;
          _isEditMode = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
                'Social links for ${_currentFlavor.displayName} saved successfully!'),
            backgroundColor: Colors.green.shade700,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Save failed: $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _copyToAllFlavors() async {
    final config = _buildCurrentConfig();
    final count = config.links.length;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.copy_all_rounded, color: Colors.blueAccent),
            SizedBox(width: 8),
            Text('Copy to All App Flavors?'),
          ],
        ),
        content: Text(
          'This will publish these $count social link(s) to ALL ${kFlavors.length} app flavors '
          '(Pixely, Gem Art, Anime Pixels, PixelCalm, etc.).\n\n'
          'Existing social configurations for other flavors will be updated with this setup.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(ctx, true),
            icon: const Icon(Icons.done_all_rounded, size: 16),
            label: const Text('Yes, Copy to All Flavors'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    setState(() => _saving = true);
    try {
      final updatedFlavors = await context
          .read<ConfigService>()
          .copySocialLinksToAllFlavors(_flavorId, config);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
                'Successfully published social links to $updatedFlavors flavors!'),
            backgroundColor: Colors.green.shade700,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Copy to all flavors failed: $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _showAddOrEditDialog([SocialLinkConfig? existing, int? index]) {
    final isEditing = existing != null;
    SocialPlatformPreset selectedPreset = isEditing
        ? existing.platformPreset
        : SocialPlatformPreset.instagram;

    final titleController = TextEditingController(
      text: isEditing ? existing.title : selectedPreset.defaultTitle,
    );
    final subtitleController = TextEditingController(
      text: isEditing ? (existing.subtitle ?? '') : selectedPreset.defaultSubtitle,
    );
    final urlController = TextEditingController(
      text: isEditing ? existing.url : '',
    );
    String selectedIconKey = isEditing
        ? (existing.iconKey ?? selectedPreset.defaultIcon)
        : selectedPreset.defaultIcon;
    Color selectedColor = isEditing ? existing.resolvedColor : selectedPreset.defaultColor;
    bool isEnabled = isEditing ? existing.isEnabled : true;

    showDialog(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (dialogCtx, setDialogState) {
            void selectPreset(SocialPlatformPreset preset) {
              setDialogState(() {
                selectedPreset = preset;
                if (!isEditing || titleController.text.isEmpty) {
                  titleController.text = preset.defaultTitle;
                }
                if (!isEditing || subtitleController.text.isEmpty) {
                  subtitleController.text = preset.defaultSubtitle;
                }
                selectedIconKey = preset.defaultIcon;
                selectedColor = preset.defaultColor;
              });
            }

            return AlertDialog(
              title: Row(
                children: [
                  Icon(
                    isEditing ? Icons.edit_rounded : Icons.add_link_rounded,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(width: 8),
                  Text(isEditing ? 'Edit Social Link' : 'Add Social or Web Link'),
                ],
              ),
              content: SizedBox(
                width: 560,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Preset Selector Chips
                      const Text(
                        'SELECT PLATFORM PRESET',
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, letterSpacing: 0.5),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: SocialPlatformPreset.values.map((p) {
                          final isSelected = p == selectedPreset;
                          return ChoiceChip(
                            avatar: Icon(
                              p.iconData,
                              size: 16,
                              color: isSelected ? Colors.white : p.defaultColor,
                            ),
                            label: Text(p.displayName),
                            selected: isSelected,
                            selectedColor: p.defaultColor,
                            labelStyle: TextStyle(
                              color: isSelected ? Colors.white : Colors.black87,
                              fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                              fontSize: 12,
                            ),
                            onSelected: (_) => selectPreset(p),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 18),
                      const Divider(),
                      const SizedBox(height: 12),

                      // Link Details Form
                      TextField(
                        controller: titleController,
                        decoration: const InputDecoration(
                          labelText: 'Title / Label *',
                          hintText: 'e.g. Follow us on Instagram',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: subtitleController,
                        decoration: const InputDecoration(
                          labelText: 'Subtitle / Description (optional)',
                          hintText: 'e.g. @pixelyart or Join 50k colorists',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: urlController,
                        decoration: InputDecoration(
                          labelText: 'Target URL *',
                          hintText: selectedPreset.defaultUrlHint,
                          border: const OutlineInputBorder(),
                          isDense: true,
                          prefixIcon: const Icon(Icons.link_rounded, size: 20),
                        ),
                      ),
                      const SizedBox(height: 16),

                      // Brand Color Preview & Picker Chips
                      Row(
                        children: [
                          const Text(
                            'Brand Color:',
                            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(width: 12),
                          Container(
                            width: 24,
                            height: 24,
                            decoration: BoxDecoration(
                              color: selectedColor,
                              shape: BoxShape.circle,
                              border: Border.all(color: Colors.white, width: 2),
                              boxShadow: const [
                                BoxShadow(color: Colors.black26, blurRadius: 4),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: Row(
                                children: [
                                  const Color(0xFFE1306C), // Instagram
                                  const Color(0xFF1877F2), // Facebook
                                  const Color(0xFFFF0000), // YouTube
                                  const Color(0xFF5865F2), // Discord
                                  const Color(0xFF1DA1F2), // X
                                  const Color(0xFFFE2C55), // TikTok
                                  const Color(0xFF229ED9), // Telegram
                                  const Color(0xFFFF4500), // Reddit
                                  const Color(0xFFE60023), // Pinterest
                                  const Color(0xFF00A8FF), // Web
                                  const Color(0xFF10AC84), // Emerald
                                  const Color(0xFF5F27CD), // Purple
                                ].map((c) {
                                  return GestureDetector(
                                    onTap: () => setDialogState(() => selectedColor = c),
                                    child: Container(
                                      margin: const EdgeInsets.only(right: 6),
                                      width: 22,
                                      height: 22,
                                      decoration: BoxDecoration(
                                        color: c,
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: selectedColor == c
                                              ? Colors.black87
                                              : Colors.transparent,
                                          width: 2,
                                        ),
                                      ),
                                    ),
                                  );
                                }).toList(),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),

                      // Active Switch
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Show Link in Settings', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                        subtitle: const Text('Toggle without deleting', style: TextStyle(fontSize: 12)),
                        value: isEnabled,
                        onChanged: (v) => setDialogState(() => isEnabled = v),
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Cancel'),
                ),
                FilledButton.icon(
                  onPressed: () {
                    final title = titleController.text.trim();
                    final url = urlController.text.trim();
                    if (title.isEmpty) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Please enter a Title')),
                      );
                      return;
                    }
                    if (url.isEmpty) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Please enter a Target URL')),
                      );
                      return;
                    }

                    final hexString =
                        '#${selectedColor.value.toRadixString(16).padLeft(8, '0').substring(2)}';

                    final updatedLink = SocialLinkConfig(
                      id: isEditing
                          ? existing.id
                          : '${selectedPreset.id}_${DateTime.now().millisecondsSinceEpoch}',
                      platform: selectedPreset.id,
                      title: title,
                      subtitle: subtitleController.text.trim().isEmpty
                          ? null
                          : subtitleController.text.trim(),
                      url: url,
                      iconKey: selectedIconKey,
                      colorHex: hexString,
                      isEnabled: isEnabled,
                      order: isEditing ? existing.order : _links.length,
                    );

                    setState(() {
                      if (isEditing && index != null) {
                        _links[index] = updatedLink;
                      } else {
                        _links.add(updatedLink);
                      }
                    });

                    Navigator.pop(ctx);
                  },
                  icon: const Icon(Icons.check_rounded, size: 16),
                  label: Text(isEditing ? 'Update Link' : 'Add Link'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _deleteLink(int index) {
    final link = _links[index];
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Social Link?'),
        content: Text('Are you sure you want to delete "${link.title}"?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () {
              setState(() => _links.removeAt(index));
              Navigator.pop(ctx);
            },
            child: const Text('Delete'),
          ),
        ],
      ),
    );
  }

  void _moveLink(int oldIndex, int newIndex) {
    if (newIndex < 0 || newIndex >= _links.length) return;
    setState(() {
      final item = _links.removeAt(oldIndex);
      _links.insert(newIndex, item);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    final flavor = _currentFlavor;
    final isMobile = MediaQuery.of(context).size.width < 900;

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: () => FocusScope.of(context).unfocus(),
      child: Scaffold(
        body: ListView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: EdgeInsets.all(isMobile ? 16 : 24),
          children: [
            // Header Bar
            _buildHeaderBar(flavor, isMobile),
            const SizedBox(height: 16),

            // Info Card
            _buildInfoCard(flavor),
            const SizedBox(height: 20),

            // Master Settings Section
            _buildMasterSettingsCard(),
            const SizedBox(height: 20),

            // Links Section & Preview
            if (isMobile) ...[
              _buildLinksManagerCard(),
              const SizedBox(height: 24),
              _buildPhonePreviewCard(),
            ] else ...[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 3, child: _buildLinksManagerCard()),
                  const SizedBox(width: 24),
                  Expanded(flex: 2, child: _buildPhonePreviewCard()),
                ],
              ),
            ],
            const SizedBox(height: 32),

            // Action Buttons Bar
            _buildBottomActionBar(),
            const SizedBox(height: 40),
          ],
        ),
      ),
    );
  }

  Widget _buildHeaderBar(Flavor flavor, bool isMobile) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        FlavorIcon(flavor: flavor, size: 36, borderRadius: 10),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${flavor.displayName} — Social & Web Links',
                style: isMobile
                    ? Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)
                    : Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 2),
              Text(
                'Firestore: pixel_art/${flavor.id}/config/social_links',
                style: const TextStyle(fontSize: 12, color: Colors.grey, fontFamily: 'monospace'),
              ),
            ],
          ),
        ),
        FilledButton.tonalIcon(
          style: FilledButton.styleFrom(
            visualDensity: VisualDensity.compact,
            backgroundColor: _isEditMode
                ? Colors.amber.shade700
                : Colors.teal.withValues(alpha: 0.15),
            foregroundColor: _isEditMode ? Colors.white : Colors.teal.shade800,
          ),
          onPressed: () {
            setState(() {
              _isEditMode = !_isEditMode;
              if (!_isEditMode) FocusScope.of(context).unfocus();
            });
          },
          icon: Icon(
            _isEditMode ? Icons.lock_open_rounded : Icons.lock_rounded,
            size: 16,
          ),
          label: Text(
            _isEditMode ? 'Edit Mode ON' : 'Unlock to Edit',
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
          ),
        ),
      ],
    );
  }

  Widget _buildInfoCard(Flavor flavor) {
    return Card(
      elevation: 0,
      color: Theme.of(context).colorScheme.primaryContainer.withAlpha(50),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: Theme.of(context).colorScheme.primary.withAlpha(60)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Icon(Icons.share_rounded, color: Theme.of(context).colorScheme.primary, size: 28),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                'Configure Instagram, Facebook, Discord, YouTube, or custom web links for ${flavor.displayName}. '
                'These links display dynamically inside the app\'s Settings page under a dedicated Community section.',
                style: const TextStyle(fontSize: 13, height: 1.4),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMasterSettingsCard() {
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: Colors.grey.withAlpha(50)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'SECTION CONTROLS',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, letterSpacing: 0.8),
            ),
            const SizedBox(height: 12),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Show Community & Social Links in Settings', style: TextStyle(fontWeight: FontWeight.w600)),
              subtitle: const Text('When disabled, the entire section is hidden in the app', style: TextStyle(fontSize: 12)),
              value: _isEnabled,
              onChanged: _isEditMode ? (v) => setState(() => _isEnabled = v) : null,
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _sectionTitleController,
              readOnly: !_isEditMode,
              decoration: InputDecoration(
                labelText: 'Section Header Title',
                hintText: 'COMMUNITY & SOCIAL',
                border: const OutlineInputBorder(),
                isDense: true,
                suffixIcon: !_isEditMode && _sectionTitleController.text.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.copy_rounded, size: 16),
                        onPressed: () => _copyToClipboard(
                            'Section Title', _sectionTitleController.text),
                      )
                    : null,
              ),
              onChanged: (_) => setState(() {}),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLinksManagerCard() {
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: Colors.grey.withAlpha(50)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'CONFIGURED LINKS',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, letterSpacing: 0.8),
                  ),
                ),
                FilledButton.icon(
                  onPressed: _isEditMode ? () => _showAddOrEditDialog() : null,
                  icon: const Icon(Icons.add_rounded, size: 16),
                  label: const Text('Add Link'),
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (_links.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 36),
                child: Center(
                  child: Column(
                    children: [
                      Icon(Icons.link_off_rounded, size: 48, color: Colors.grey.shade400),
                      const SizedBox(height: 12),
                      const Text(
                        'No social or web links added yet',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Unlock edit mode and tap "Add Link" to add Instagram, Facebook, or web links.',
                        style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),
              )
            else
              ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: _links.length,
                separatorBuilder: (_, __) => const Divider(height: 12),
                itemBuilder: (context, index) {
                  final link = _links[index];
                  return _buildLinkItem(link, index);
                },
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildLinkItem(SocialLinkConfig link, int index) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 10),
      decoration: BoxDecoration(
        color: link.isEnabled
            ? Colors.transparent
            : Theme.of(context).colorScheme.surfaceContainerHighest.withAlpha(60),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          // Order Controls (Up / Down)
          if (_isEditMode) ...[
            Column(
              children: [
                IconButton(
                  icon: const Icon(Icons.arrow_drop_up_rounded, size: 22),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                  onPressed: index > 0 ? () => _moveLink(index, index - 1) : null,
                ),
                Text('${index + 1}', style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold)),
                IconButton(
                  icon: const Icon(Icons.arrow_drop_down_rounded, size: 22),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                  onPressed: index < _links.length - 1
                      ? () => _moveLink(index, index + 1)
                      : null,
                ),
              ],
            ),
            const SizedBox(width: 8),
          ],

          // Platform Icon Badge
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: link.resolvedColor.withAlpha(30),
              border: Border.all(color: link.resolvedColor.withAlpha(80), width: 1.5),
            ),
            child: Icon(link.resolvedIcon, color: link.resolvedColor, size: 20),
          ),
          const SizedBox(width: 14),

          // Title & URL
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        link.title,
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                          decoration: link.isEnabled ? null : TextDecoration.lineThrough,
                          color: link.isEnabled ? null : Colors.grey,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: link.resolvedColor.withAlpha(20),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        link.platform.toUpperCase(),
                        style: TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.bold,
                          color: link.resolvedColor,
                        ),
                      ),
                    ),
                  ],
                ),
                if (link.subtitle != null && link.subtitle!.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    link.subtitle!,
                    style: const TextStyle(fontSize: 11, color: Colors.grey),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
                const SizedBox(height: 3),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        link.url,
                        style: TextStyle(
                          fontSize: 11,
                          color: Colors.blue.shade700,
                          fontFamily: 'monospace',
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.copy_rounded, size: 14),
                      tooltip: 'Copy URL',
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                      onPressed: () => _copyToClipboard('URL', link.url),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),

          // Direct Active Switch
          Switch(
            value: link.isEnabled,
            onChanged: _isEditMode
                ? (v) {
                    setState(() {
                      _links[index] = link.copyWith(isEnabled: v);
                    });
                  }
                : null,
          ),

          // Edit & Delete actions
          if (_isEditMode) ...[
            IconButton(
              icon: const Icon(Icons.edit_outlined, size: 18),
              tooltip: 'Edit Link',
              onPressed: () => _showAddOrEditDialog(link, index),
            ),
            IconButton(
              icon: const Icon(Icons.delete_outline_rounded, size: 18, color: Colors.red),
              tooltip: 'Delete Link',
              onPressed: () => _deleteLink(index),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildPhonePreviewCard() {
    final activeLinks = _links.where((l) => l.isEnabled && l.url.trim().isNotEmpty).toList();
    final headerTitle = _sectionTitleController.text.trim().isEmpty
        ? 'COMMUNITY & SOCIAL'
        : _sectionTitleController.text.trim();

    final previewBg = _previewDarkMode ? const Color(0xFF0F0F1A) : const Color(0xFFF7F8FD);
    final cardBg = _previewDarkMode ? const Color(0xFF1E1E2E) : Colors.white;
    final textColor = _previewDarkMode ? Colors.white : Colors.black87;

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: Colors.grey.withAlpha(60)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.phone_android_rounded, size: 18),
                const SizedBox(width: 6),
                const Expanded(
                  child: Text(
                    'LIVE SETTINGS PREVIEW',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, letterSpacing: 0.8),
                  ),
                ),
                SegmentedButton<bool>(
                  showSelectedIcon: false,
                  style: SegmentedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                  segments: const [
                    ButtonSegment(
                      value: false,
                      icon: Icon(Icons.light_mode_rounded, size: 14),
                      tooltip: 'Light Mode Preview',
                    ),
                    ButtonSegment(
                      value: true,
                      icon: Icon(Icons.dark_mode_rounded, size: 14),
                      tooltip: 'Dark Mode Preview',
                    ),
                  ],
                  selected: {_previewDarkMode},
                  onSelectionChanged: (s) {
                    setState(() => _previewDarkMode = s.first);
                  },
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              'Shows how the section appears to users inside SettingsScreen:',
              style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
            ),
            const SizedBox(height: 14),

            // Mock Phone Screen Container
            Container(
              decoration: BoxDecoration(
                color: previewBg,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: Colors.grey.withAlpha(70)),
                boxShadow: const [
                  BoxShadow(color: Colors.black12, blurRadius: 10, offset: Offset(0, 4)),
                ],
              ),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (!_isEnabled)
                    Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 20),
                        child: Text(
                          '[ Social section is disabled in master toggle ]',
                          style: TextStyle(fontSize: 11, color: Colors.grey.shade500, fontStyle: FontStyle.italic),
                        ),
                      ),
                    )
                  else if (activeLinks.isEmpty)
                    Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 20),
                        child: Text(
                          '[ No active links to display ]',
                          style: TextStyle(fontSize: 11, color: Colors.grey.shade500, fontStyle: FontStyle.italic),
                        ),
                      ),
                    )
                  else ...[
                    // Mock Section Header
                    Padding(
                      padding: const EdgeInsets.only(left: 4, bottom: 8),
                      child: Text(
                        headerTitle,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.8,
                          color: _currentFlavor.brandColor,
                        ),
                      ),
                    ),

                    // Mock Settings Card
                    Container(
                      decoration: BoxDecoration(
                        color: cardBg,
                        borderRadius: BorderRadius.circular(16),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withAlpha(_previewDarkMode ? 40 : 15),
                            blurRadius: 8,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(16),
                        child: Column(
                          children: List.generate(activeLinks.length, (i) {
                            final link = activeLinks[i];
                            return Column(
                              children: [
                                if (i > 0)
                                  Divider(
                                    height: 1,
                                    indent: 56,
                                    endIndent: 16,
                                    color: _previewDarkMode ? Colors.white10 : Colors.black.withAlpha(10),
                                  ),
                                ListTile(
                                  dense: true,
                                  leading: link.isInstagram
                                      ? Container(
                                          width: 32,
                                          height: 32,
                                          decoration: const BoxDecoration(
                                            shape: BoxShape.circle,
                                            gradient: LinearGradient(
                                              colors: [
                                                Color(0xFF833AB4),
                                                Color(0xFFFD1D1D),
                                                Color(0xFFFCB045),
                                              ],
                                              begin: Alignment.bottomLeft,
                                              end: Alignment.topRight,
                                            ),
                                          ),
                                          child: const Icon(
                                            Icons.camera_alt_rounded,
                                            color: Colors.white,
                                            size: 16,
                                          ),
                                        )
                                      : Container(
                                          width: 32,
                                          height: 32,
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            color: link.resolvedColor.withAlpha(_previewDarkMode ? 40 : 25),
                                          ),
                                          child: Icon(
                                            link.resolvedIcon,
                                            color: link.resolvedColor,
                                            size: 16,
                                          ),
                                        ),
                                  title: Text(
                                    link.title,
                                    style: TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 13,
                                      color: textColor,
                                    ),
                                  ),
                                  subtitle: link.subtitle != null && link.subtitle!.isNotEmpty
                                      ? Text(
                                          link.subtitle!,
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: _previewDarkMode ? Colors.white60 : Colors.black54,
                                          ),
                                        )
                                      : null,
                                  trailing: const Icon(
                                    Icons.open_in_new_rounded,
                                    size: 14,
                                    color: Colors.grey,
                                  ),
                                ),
                              ],
                            );
                          }),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBottomActionBar() {
    return Row(
      children: [
        FilledButton.icon(
          onPressed: _saving ? null : _save,
          icon: _saving
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                )
              : const Icon(Icons.save_rounded),
          label: Text(_saving ? 'Saving…' : 'Save Social Links'),
        ),
        const SizedBox(width: 14),
        OutlinedButton.icon(
          onPressed: _saving ? null : _copyToAllFlavors,
          icon: const Icon(Icons.copy_all_rounded),
          label: const Text('Copy to All Flavors'),
        ),
      ],
    );
  }
}

