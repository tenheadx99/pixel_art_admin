import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../core/flavors.dart';
import '../core/models/push_campaign.dart';
import '../services/admin_auth_service.dart';
import '../services/push_notification_service.dart';
import '../state/admin_state.dart';

class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;

  // Form Controllers
  final _titleController = TextEditingController();
  final _bodyController = TextEditingController();
  final _imageUrlController = TextEditingController();
  final _customTargetController = TextEditingController();
  final _actionDataController = TextEditingController();
  final _saJsonController = TextEditingController();

  // Custom data map
  final Map<String, String> _customData = {};
  final _customKeyController = TextEditingController();
  final _customValController = TextEditingController();

  // State
  PushTargetType _targetType = PushTargetType.flavorTopic;
  String _actionType = 'open_daily_art';
  bool _sending = false;
  bool _testingConnection = false;
  bool _hasCredentials = false;
  String? _configuredProjectId;
  String? _configuredClientEmail;
  bool _isLoadingConfig = true;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
    _loadCredentialsStatus();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _titleController.dispose();
    _bodyController.dispose();
    _imageUrlController.dispose();
    _customTargetController.dispose();
    _actionDataController.dispose();
    _saJsonController.dispose();
    _customKeyController.dispose();
    _customValController.dispose();
    super.dispose();
  }

  Future<void> _loadCredentialsStatus() async {
    final pushService = context.read<PushNotificationService>();
    final info = await pushService.getCredentialsInfo();
    if (!mounted) return;
    setState(() {
      _hasCredentials = info['hasCredentials'] as bool? ?? false;
      _configuredProjectId = info['projectId'] as String?;
      _configuredClientEmail = info['clientEmail'] as String?;
      _isLoadingConfig = false;
    });
  }

  // ---------------------------------------------------------------------------
  // Quick Presets
  // ---------------------------------------------------------------------------

  void _applyPreset({
    required String title,
    required String body,
    required String action,
    String? actionData,
    String? imageUrl,
  }) {
    setState(() {
      _titleController.text = title;
      _bodyController.bodyText = body;
      _actionType = action;
      if (actionData != null) _actionDataController.text = actionData;
      if (imageUrl != null) _imageUrlController.text = imageUrl;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Applied preset: "$title"'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Send Action
  // ---------------------------------------------------------------------------

  Future<void> _handleSend() async {
    final title = _titleController.text.trim();
    final body = _bodyController.text.trim();

    if (title.isEmpty) {
      _showErrorDialog('Missing Title', 'Please enter a notification title.');
      return;
    }
    if (body.isEmpty) {
      _showErrorDialog('Missing Body', 'Please enter a notification message body.');
      return;
    }

    if (!_hasCredentials) {
      _showServiceAccountRequiredDialog();
      return;
    }

    final flavor = context.read<AdminState>().flavor;
    final targetStr = _resolveTargetString(flavor);

    if (_targetType == PushTargetType.deviceToken && targetStr.isEmpty) {
      _showErrorDialog('Missing Token', 'Please enter a target device FCM registration token.');
      return;
    }
    if (_targetType == PushTargetType.customTopic && targetStr.isEmpty) {
      _showErrorDialog('Missing Topic', 'Please enter a target topic name.');
      return;
    }

    // Confirmation Dialog
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.send_rounded, color: Colors.blueAccent),
            SizedBox(width: 8),
            Text('Confirm Push Dispatch'),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Are you sure you want to send this push alert to active users?',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 12),
            _infoRow('Target:', targetStr),
            _infoRow('Flavor:', flavor.displayName),
            _infoRow('Title:', title),
            _infoRow('Action:', _actionType),
            if (_imageUrlController.text.trim().isNotEmpty)
              _infoRow('Image:', 'Included'),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.of(ctx).pop(true),
            icon: const Icon(Icons.send_rounded, size: 18),
            label: const Text('Send Alert Now'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;
    if (!mounted) return;

    setState(() => _sending = true);
    final pushService = context.read<PushNotificationService>();
    final adminAuth = context.read<AdminAuthService>();

    try {
      final allFlavorIds = kFlavors.map((f) => f.id).toList();

      final campaign = await pushService.sendNotification(
        flavorId: flavor.id,
        title: title,
        body: body,
        imageUrl: _imageUrlController.text.trim().isEmpty
            ? null
            : _imageUrlController.text.trim(),
        targetType: _targetType,
        target: targetStr,
        action: _actionType,
        actionData: _actionDataController.text.trim().isEmpty
            ? null
            : _actionDataController.text.trim(),
        customData: _customData,
        senderEmail: adminAuth.user?.email,
        allFlavorIds: allFlavorIds,
      );

      if (!mounted) return;

      if (campaign.status == 'sent') {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: Colors.green.shade800,
            content: Row(
              children: [
                const Icon(Icons.check_circle_rounded, color: Colors.white),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Push alert successfully dispatched! Message ID: ${campaign.messageId ?? "OK"}',
                  ),
                ),
              ],
            ),
          ),
        );
        // Switch to history tab to view result
        _tabController.animateTo(1);
      } else {
        _showErrorDialog(
          'Dispatch Notice',
          'Campaign recorded, but FCM returned an error:\n\n${campaign.error ?? "Unknown error"}',
        );
      }
    } catch (e) {
      if (mounted) {
        _showErrorDialog('Dispatch Failed', e.toString());
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  String _resolveTargetString(Flavor flavor) {
    switch (_targetType) {
      case PushTargetType.flavorTopic:
        return 'pixelart_${flavor.id}';
      case PushTargetType.allFlavors:
        return 'All Flavors (${kFlavors.map((f) => "pixelart_${f.id}").join(", ")})';
      case PushTargetType.customTopic:
        return _customTargetController.text.trim();
      case PushTargetType.deviceToken:
        return _customTargetController.text.trim();
    }
  }

  Widget _infoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 70,
            child: Text(
              label,
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(fontSize: 13),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  void _showErrorDialog(String title, String message) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: SelectableText(message),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  void _showServiceAccountRequiredDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.key_rounded, color: Colors.orangeAccent),
            SizedBox(width: 8),
            Text('FCM Setup Required'),
          ],
        ),
        content: const Text(
          'To send live push notifications directly from this admin panel via Google FCM HTTP v1, '
          'please configure your Firebase Service Account JSON key.\n\n'
          'You can generate this key in the Firebase Console under:\n'
          'Project settings → Service accounts → Generate new private key.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Dismiss'),
          ),
          FilledButton.icon(
            onPressed: () {
              Navigator.of(ctx).pop();
              _tabController.animateTo(2); // Jump to Settings tab
            },
            icon: const Icon(Icons.settings_suggest_rounded, size: 18),
            label: const Text('Configure FCM Now'),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final flavor = context.watch<AdminState>().flavor;
    final isMobile = MediaQuery.of(context).size.width < 768;

    return Scaffold(
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(106),
        child: AppBar(
          title: Row(
            children: [
              Text(
                '${flavor.displayName} — Push Alerts',
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
              ),
              const SizedBox(width: 12),
              _buildCredentialsStatusBadge(),
            ],
          ),
          bottom: TabBar(
            controller: _tabController,
            isScrollable: isMobile,
            tabAlignment: isMobile ? TabAlignment.start : TabAlignment.center,
            tabs: const [
              Tab(icon: Icon(Icons.send_rounded, size: 18), text: 'Compose & Send'),
              Tab(icon: Icon(Icons.history_rounded, size: 18), text: 'Campaign History'),
              Tab(icon: Icon(Icons.settings_suggest_rounded, size: 18), text: 'FCM Configuration'),
              Tab(icon: Icon(Icons.menu_book_rounded, size: 18), text: 'Guide & Topics'),
            ],
          ),
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          _buildComposerTab(flavor),
          _buildHistoryTab(flavor),
          _buildConfigTab(),
          _buildGuideTab(flavor),
        ],
      ),
    );
  }

  Widget _buildCredentialsStatusBadge() {
    if (_isLoadingConfig) {
      return const SizedBox(
        width: 14,
        height: 14,
        child: CircularProgressIndicator(strokeWidth: 2),
      );
    }
    if (_hasCredentials) {
      return Tooltip(
        message: 'FCM Connected to $_configuredProjectId',
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => _tabController.animateTo(2),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: Colors.green.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.green.withValues(alpha: 0.5)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: const BoxDecoration(
                    color: Colors.green,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
                const Text(
                  'FCM Ready',
                  style: TextStyle(
                    color: Colors.green,
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Tooltip(
      message: 'Click to configure Firebase Service Account credentials',
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => _tabController.animateTo(2),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: Colors.orange.withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.orange.withValues(alpha: 0.5)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: const BoxDecoration(
                  color: Colors.orange,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
              const Text(
                'FCM Key Needed',
                style: TextStyle(
                  color: Colors.orange,
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Tab 1: Composer & Phone Preview
  // ---------------------------------------------------------------------------

  Widget _buildComposerTab(Flavor flavor) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 980;

        if (isWide) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 6,
                child: ListView(
                  padding: const EdgeInsets.all(24),
                  children: _buildComposerFormChildren(flavor),
                ),
              ),
              const VerticalDivider(width: 1),
              Expanded(
                flex: 4,
                child: Container(
                  color: Theme.of(context).colorScheme.surfaceContainerLowest,
                  padding: const EdgeInsets.all(24),
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Live Notification Preview',
                          style: Theme.of(context).textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.bold,
                              ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'How your push alert appears on user lock screens and notification shades.',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        const SizedBox(height: 24),
                        Center(child: _buildPhonePreview(flavor)),
                        const SizedBox(height: 24),
                        _buildQuickTipsCard(),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          );
        }

        // Mobile / narrow view
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            ..._buildComposerFormChildren(flavor),
            const SizedBox(height: 24),
            Text(
              'Live Preview',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
            ),
            const SizedBox(height: 12),
            _buildPhonePreview(flavor),
            const SizedBox(height: 24),
            _buildQuickTipsCard(),
          ],
        );
      },
    );
  }

  List<Widget> _buildComposerFormChildren(Flavor flavor) {
    return [
      // Preset bar
      _buildPresetsSection(flavor),
      const SizedBox(height: 20),

      // Target selection card
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.radar_rounded, size: 20, color: Colors.blueAccent),
                  const SizedBox(width: 8),
                  Text(
                    'Target Audience',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ChoiceChip(
                    label: Text('${flavor.displayName} (Topic)'),
                    selected: _targetType == PushTargetType.flavorTopic,
                    onSelected: (v) {
                      if (v) setState(() => _targetType = PushTargetType.flavorTopic);
                    },
                  ),
                  ChoiceChip(
                    label: const Text('All App Flavors'),
                    selected: _targetType == PushTargetType.allFlavors,
                    onSelected: (v) {
                      if (v) setState(() => _targetType = PushTargetType.allFlavors);
                    },
                  ),
                  ChoiceChip(
                    label: const Text('Test Device (FCM Token)'),
                    selected: _targetType == PushTargetType.deviceToken,
                    onSelected: (v) {
                      if (v) setState(() => _targetType = PushTargetType.deviceToken);
                    },
                  ),
                  ChoiceChip(
                    label: const Text('Custom Topic'),
                    selected: _targetType == PushTargetType.customTopic,
                    onSelected: (v) {
                      if (v) setState(() => _targetType = PushTargetType.customTopic);
                    },
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (_targetType == PushTargetType.flavorTopic)
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.tag_rounded, size: 18),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Sends to topic: pixelart_${flavor.id} (Reaches all installed users of ${flavor.displayName})',
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
                        ),
                      ),
                    ],
                  ),
                ),
              if (_targetType == PushTargetType.allFlavors)
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.purple.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.purple.withValues(alpha: 0.3)),
                  ),
                  child: const Row(
                    children: [
                      Icon(Icons.cell_tower_rounded, size: 18, color: Colors.purple),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Broadcast: Dispatches sequentially to all flavor topics (Pixely, Divine, Anime, PixelCalm, Gem Art, Bible, Cross Stitch).',
                          style: TextStyle(fontSize: 12, color: Colors.purple, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                ),
              if (_targetType == PushTargetType.deviceToken) ...[
                const SizedBox(height: 8),
                TextField(
                  controller: _customTargetController,
                  decoration: const InputDecoration(
                    labelText: 'Target FCM Registration Token',
                    hintText: 'Paste device token from client app log...',
                    prefixIcon: Icon(Icons.phone_android_rounded),
                  ),
                ),
              ],
              if (_targetType == PushTargetType.customTopic) ...[
                const SizedBox(height: 8),
                TextField(
                  controller: _customTargetController,
                  decoration: const InputDecoration(
                    labelText: 'Custom Topic Name',
                    hintText: 'e.g. beta_testers, news_updates',
                    prefixIcon: Icon(Icons.tag_rounded),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      const SizedBox(height: 16),

      // Notification Content card
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.edit_note_rounded, size: 20, color: Colors.indigoAccent),
                  const SizedBox(width: 8),
                  Text(
                    'Alert Content',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _titleController,
                onChanged: (_) => setState(() {}),
                maxLength: 65,
                decoration: InputDecoration(
                  labelText: 'Notification Title *',
                  hintText: 'e.g. Your Daily Pixel is ready 🎨',
                  counterText: '${_titleController.text.length} / 65',
                  prefixIcon: const Icon(Icons.title_rounded),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _bodyController,
                onChanged: (_) => setState(() {}),
                maxLines: 3,
                maxLength: 240,
                decoration: InputDecoration(
                  labelText: 'Notification Message Body *',
                  hintText: 'e.g. Take a mindful break and color today’s relaxing artwork.',
                  counterText: '${_bodyController.text.length} / 240',
                  alignLabelWithHint: true,
                  prefixIcon: const Padding(
                    padding: EdgeInsets.only(bottom: 40),
                    child: Icon(Icons.message_rounded),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _imageUrlController,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: 'Rich Image URL (Optional)',
                  hintText: 'https://example.com/art_promo.png',
                  prefixIcon: const Icon(Icons.image_outlined),
                  suffixIcon: _imageUrlController.text.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear),
                          onPressed: () => setState(() => _imageUrlController.clear()),
                        )
                      : null,
                ),
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 16),

      // Action / Deep link card
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.navigation_rounded, size: 20, color: Colors.teal),
                  const SizedBox(width: 8),
                  Text(
                    'Tap Action & Deep Link',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              DropdownButtonFormField<String>(
                initialValue: _actionType,
                decoration: const InputDecoration(
                  labelText: 'When user taps the notification',
                  prefixIcon: Icon(Icons.touch_app_rounded),
                ),
                items: const [
                  DropdownMenuItem(
                    value: 'open_daily_art',
                    child: Text('Open Daily Art Canvas (open_daily_art)'),
                  ),
                  DropdownMenuItem(
                    value: 'open_gallery',
                    child: Text('Open Gallery / Home (open_gallery)'),
                  ),
                  DropdownMenuItem(
                    value: 'open_announcement',
                    child: Text('Open In-App Announcement (open_announcement)'),
                  ),
                  DropdownMenuItem(
                    value: 'open_url',
                    child: Text('Open Web / Store Link (open_url)'),
                  ),
                  DropdownMenuItem(
                    value: 'open_art',
                    child: Text('Open Specific Artwork ID (open_art)'),
                  ),
                ],
                onChanged: (val) {
                  if (val != null) setState(() => _actionType = val);
                },
              ),
              if (_actionType == 'open_url' || _actionType == 'open_art') ...[
                const SizedBox(height: 12),
                TextField(
                  controller: _actionDataController,
                  decoration: InputDecoration(
                    labelText: _actionType == 'open_url' ? 'Target URL' : 'Artwork ID',
                    hintText: _actionType == 'open_url'
                        ? 'https://play.google.com/store/apps/details?id=...'
                        : 'e.g. rmt_123 or bundled art id',
                    prefixIcon: Icon(_actionType == 'open_url'
                        ? Icons.link_rounded
                        : Icons.palette_outlined),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              // Custom Data Expander
              ExpansionTile(
                title: Text(
                  'Custom Key-Value Data Payload (${_customData.length})',
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                ),
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _customKeyController,
                                decoration: const InputDecoration(labelText: 'Key'),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: TextField(
                                controller: _customValController,
                                decoration: const InputDecoration(labelText: 'Value'),
                              ),
                            ),
                            const SizedBox(width: 8),
                            IconButton.filled(
                              icon: const Icon(Icons.add),
                              onPressed: () {
                                final k = _customKeyController.text.trim();
                                final v = _customValController.text.trim();
                                if (k.isNotEmpty && v.isNotEmpty) {
                                  setState(() {
                                    _customData[k] = v;
                                    _customKeyController.clear();
                                    _customValController.clear();
                                  });
                                }
                              },
                            ),
                          ],
                        ),
                        if (_customData.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            children: _customData.entries.map((entry) {
                              return Chip(
                                label: Text('${entry.key}: ${entry.value}'),
                                onDeleted: () {
                                  setState(() => _customData.remove(entry.key));
                                },
                              );
                            }).toList(),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 24),

      // Dispatch Button
      Align(
        alignment: Alignment.centerLeft,
        child: FilledButton.icon(
          onPressed: _sending ? null : _handleSend,
          style: FilledButton.styleFrom(
            backgroundColor: flavor.brandColor,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 16),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
          icon: _sending
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                )
              : const Icon(Icons.send_rounded),
          label: Text(
            _sending ? 'Dispatching Push Alert…' : 'Dispatch Push Alert Now',
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
          ),
        ),
      ),
      const SizedBox(height: 32),
    ];
  }

  // ---------------------------------------------------------------------------
  // Presets Section
  // ---------------------------------------------------------------------------

  Widget _buildPresetsSection(Flavor flavor) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.auto_awesome_rounded, size: 18, color: Colors.amber),
            const SizedBox(width: 8),
            Text(
              'Campaign Presets',
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _presetChip(
                icon: '🌅',
                label: 'Daily Art Drop',
                onTap: () => _applyPreset(
                  title: 'Your Daily Pixel is ready 🎨',
                  body: 'Start your morning with a relaxing cup of coffee and today\'s fresh canvas.',
                  action: 'open_daily_art',
                ),
              ),
              const SizedBox(width: 8),
              _presetChip(
                icon: '🌙',
                label: 'Evening Wind-down',
                onTap: () => _applyPreset(
                  title: 'Time to relax tonight 🌙',
                  body: 'Unwind after a busy day. Satisfying pixel sounds and a calm canvas are waiting for you.',
                  action: 'open_daily_art',
                ),
              ),
              const SizedBox(width: 8),
              _presetChip(
                icon: '🔥',
                label: 'Streak at Risk',
                onTap: () => _applyPreset(
                  title: '🔥 Don\'t break your daily streak!',
                  body: 'Your streak flame needs you! Color just one artwork to keep your progress alive.',
                  action: 'open_daily_art',
                ),
              ),
              const SizedBox(width: 8),
              _presetChip(
                icon: '✨',
                label: 'New Content Drop',
                onTap: () => _applyPreset(
                  title: 'New Artworks Just Landed! ✨',
                  body: 'Fresh artwork packs have arrived in the gallery. Tap to explore and color now.',
                  action: 'open_gallery',
                ),
              ),
              const SizedBox(width: 8),
              _presetChip(
                icon: '💎',
                label: 'Diamond Bonus',
                onTap: () => _applyPreset(
                  title: 'Weekend Diamond Treat 💎',
                  body: 'Grab your free daily bonus and unlock gorgeous premium pixel patterns today!',
                  action: 'open_gallery',
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _presetChip({
    required String icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return ActionChip(
      avatar: Text(icon, style: const TextStyle(fontSize: 14)),
      label: Text(label),
      onPressed: onTap,
    );
  }

  // ---------------------------------------------------------------------------
  // Phone Mockup Preview
  // ---------------------------------------------------------------------------

  Widget _buildPhonePreview(Flavor flavor) {
    final title = _titleController.text.trim().isEmpty
        ? 'Your Daily Pixel is ready 🎨'
        : _titleController.text.trim();
    final body = _bodyController.text.trim().isEmpty
        ? 'Start your day with a calm canvas and relaxing pixel colors.'
        : _bodyController.text.trim();
    final imageUrl = _imageUrlController.text.trim();

    return Container(
      width: 320,
      decoration: BoxDecoration(
        color: const Color(0xFF1E222D),
        borderRadius: BorderRadius.circular(36),
        border: Border.all(color: Colors.white.withValues(alpha: 0.15), width: 3),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.45),
            blurRadius: 28,
            offset: const Offset(0, 14),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Top Speaker / Camera Notch
          Container(
            margin: const EdgeInsets.only(top: 10, bottom: 14),
            width: 70,
            height: 5,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.2),
              borderRadius: BorderRadius.circular(3),
            ),
          ),

          // Lockscreen Clock Mock
          const Text(
            '09:41',
            style: TextStyle(
              color: Colors.white,
              fontSize: 34,
              fontWeight: FontWeight.w200,
              letterSpacing: 1.2,
            ),
          ),
          Text(
            'Wednesday, October 2',
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.7),
              fontSize: 12,
              fontWeight: FontWeight.w400,
            ),
          ),
          const SizedBox(height: 20),

          // Notification Banner
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 16),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.2),
                width: 1,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                // Header (App Icon, Name, Time)
                Row(
                  children: [
                    Container(
                      width: 20,
                      height: 20,
                      decoration: BoxDecoration(
                        color: flavor.brandColor,
                        borderRadius: BorderRadius.circular(5),
                      ),
                      child: const Center(
                        child: Icon(Icons.palette_rounded, size: 12, color: Colors.white),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        flavor.displayName.toUpperCase(),
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.8),
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.8,
                        ),
                      ),
                    ),
                    Text(
                      'now',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.5),
                        fontSize: 10,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),

                // Title
                Text(
                  title,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 4),

                // Body
                Text(
                  body,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.85),
                    fontSize: 12,
                    height: 1.3,
                  ),
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                ),

                // Rich Image Preview
                if (imageUrl.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Image.network(
                      imageUrl,
                      height: 120,
                      width: double.infinity,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => Container(
                        height: 60,
                        color: Colors.black26,
                        child: const Center(
                          child: Text(
                            '⚠️ Image failed to load',
                            style: TextStyle(color: Colors.white54, fontSize: 11),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],

                const SizedBox(height: 8),
                // Tap Action Badge
                Row(
                  children: [
                    Icon(Icons.touch_app_rounded,
                        size: 12, color: Colors.white.withValues(alpha: 0.6)),
                    const SizedBox(width: 4),
                    Text(
                      'Tap: ${_actionLabel(_actionType)}',
                      style: TextStyle(
                        fontSize: 10,
                        color: Colors.white.withValues(alpha: 0.6),
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 36),

          // Bottom Home Bar
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            width: 90,
            height: 4,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.35),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ],
      ),
    );
  }

  String _actionLabel(String action) {
    switch (action) {
      case 'open_daily_art':
        return 'Daily Art Canvas';
      case 'open_gallery':
        return 'Gallery Home';
      case 'open_announcement':
        return 'Announcement Sheet';
      case 'open_url':
        return 'Web Link';
      case 'open_art':
        return 'Specific Artwork';
      default:
        return action;
    }
  }

  Widget _buildQuickTipsCard() {
    return Card(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.lightbulb_outline_rounded, size: 18, color: Colors.amber),
                SizedBox(width: 8),
                Text(
                  'Push Alert Best Practices',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                ),
              ],
            ),
            SizedBox(height: 8),
            Text(
              '• 9 AM & 8 PM local time are highest engagement windows.\n'
              '• Keep titles punchy and body under 120 characters.\n'
              '• Use emojis sparingly for visual pop (🎨, ✨, ☕, 🌙).\n'
              '• Deep linking directly to Daily Art increases D1 retention by ~35%.',
              style: TextStyle(fontSize: 12, height: 1.4),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Tab 2: Campaign History
  // ---------------------------------------------------------------------------

  Widget _buildHistoryTab(Flavor flavor) {
    final pushService = context.watch<PushNotificationService>();

    return StreamBuilder<List<PushCampaign>>(
      stream: pushService.watchCampaigns(flavor.id),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }

        final campaigns = snapshot.data ?? [];
        if (campaigns.isEmpty) {
          return Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.history_toggle_off_rounded,
                    size: 56, color: Colors.grey.withValues(alpha: 0.5)),
                const SizedBox(height: 16),
                Text(
                  'No push alerts dispatched yet for ${flavor.displayName}',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                const Text(
                  'Send your first campaign using the "Compose & Send" tab.',
                  style: TextStyle(color: Colors.grey),
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: () => _tabController.animateTo(0),
                  icon: const Icon(Icons.send_rounded),
                  label: const Text('Compose Push Alert'),
                ),
              ],
            ),
          );
        }

        return ListView.builder(
          padding: const EdgeInsets.all(20),
          itemCount: campaigns.length,
          itemBuilder: (context, index) {
            final c = campaigns[index];
            final isSent = c.status == 'sent';

            return Card(
              margin: const EdgeInsets.only(bottom: 12),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: isSent
                                ? Colors.green.withValues(alpha: 0.15)
                                : Colors.red.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                isSent
                                    ? Icons.check_circle_rounded
                                    : Icons.error_outline_rounded,
                                size: 14,
                                color: isSent ? Colors.green : Colors.red,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                isSent ? 'Delivered' : 'Failed',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  color: isSent ? Colors.green : Colors.red,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        Chip(
                          visualDensity: VisualDensity.compact,
                          label: Text(
                            c.target,
                            style: const TextStyle(fontSize: 11, fontFamily: 'monospace'),
                          ),
                        ),
                        const Spacer(),
                        Text(
                          _formatDateTime(c.sentAt),
                          style: TextStyle(
                            fontSize: 12,
                            color: Theme.of(context).colorScheme.outline,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      c.title,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      c.body,
                      style: const TextStyle(fontSize: 13),
                    ),
                    if (c.error != null && c.error!.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: Colors.red.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          'Error: ${c.error}',
                          style: const TextStyle(
                            color: Colors.redAccent,
                            fontSize: 11,
                            fontFamily: 'monospace',
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        if (c.sentBy != null) ...[
                          Icon(Icons.person_outline_rounded,
                              size: 14, color: Colors.grey.shade600),
                          const SizedBox(width: 4),
                          Text(
                            c.sentBy!,
                            style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
                          ),
                          const SizedBox(width: 16),
                        ],
                        if (c.action != null) ...[
                          Icon(Icons.touch_app_rounded,
                              size: 14, color: Colors.grey.shade600),
                          const SizedBox(width: 4),
                          Text(
                            _actionLabel(c.action!),
                            style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
                          ),
                        ],
                        const Spacer(),
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                          ),
                          icon: const Icon(Icons.refresh_rounded, size: 14),
                          label: const Text('Reuse in Composer'),
                          onPressed: () {
                            setState(() {
                              _titleController.text = c.title;
                              _bodyController.text = c.body;
                              if (c.imageUrl != null) {
                                _imageUrlController.text = c.imageUrl!;
                              }
                              if (c.action != null) {
                                _actionType = c.action!;
                              }
                              if (c.actionData != null) {
                                _actionDataController.text = c.actionData!;
                              }
                            });
                            _tabController.animateTo(0);
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Copied campaign fields to composer'),
                              ),
                            );
                          },
                        ),
                        const SizedBox(width: 8),
                        IconButton(
                          icon: const Icon(Icons.delete_outline_rounded, size: 18),
                          tooltip: 'Delete record',
                          onPressed: () => _confirmDeleteCampaign(flavor.id, c.id),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _confirmDeleteCampaign(String flavorId, String campaignId) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Campaign Record'),
        content: const Text('Are you sure you want to remove this record from history?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () async {
              Navigator.of(ctx).pop();
              await context.read<PushNotificationService>().deleteCampaign(flavorId, campaignId);
            },
            child: const Text('Delete'),
          ),
        ],
      ),
    );
  }

  String _formatDateTime(DateTime dt) {
    final now = DateTime.now();
    final diff = now.difference(dt);
    if (diff.inMinutes < 1) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    return '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')} ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
  }

  // ---------------------------------------------------------------------------
  // Tab 3: FCM Configuration
  // ---------------------------------------------------------------------------

  Widget _buildConfigTab() {
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        // Status Card
        Card(
          color: _hasCredentials
              ? Colors.green.withValues(alpha: 0.08)
              : Colors.orange.withValues(alpha: 0.08),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  _hasCredentials
                      ? Icons.verified_user_rounded
                      : Icons.warning_amber_rounded,
                  size: 32,
                  color: _hasCredentials ? Colors.green : Colors.orange,
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _hasCredentials
                            ? 'FCM HTTP v1 Connected'
                            : 'Service Account Key Required',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: _hasCredentials ? Colors.green : Colors.orange,
                        ),
                      ),
                      const SizedBox(height: 6),
                      if (_hasCredentials) ...[
                        Text('Project ID: ${_configuredProjectId ?? "Unknown"}'),
                        Text('Service Email: ${_configuredClientEmail ?? "Unknown"}'),
                        const SizedBox(height: 6),
                        const Text(
                          'Credentials stored securely in local browser storage (never exposed to clients).',
                          style: TextStyle(fontSize: 12, color: Colors.grey),
                        ),
                      ] else ...[
                        const Text(
                          'To enable direct push alert sending via FCM HTTP v1, provide your Firebase Service Account JSON key. '
                          'This enables the admin panel to dispatch messages directly to iOS and Android devices without requiring extra backend servers.',
                          style: TextStyle(fontSize: 13),
                        ),
                      ],
                    ],
                  ),
                ),
                if (_hasCredentials)
                  FilledButton.tonalIcon(
                    onPressed: _testingConnection ? null : _handleTestConnection,
                    icon: _testingConnection
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.cable_rounded, size: 18),
                    label: const Text('Test Connection'),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 24),

        // Import Key Card
        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.key_rounded, color: Colors.blueAccent),
                    const SizedBox(width: 8),
                    Text(
                      'Import Firebase Service Account JSON',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                const Text(
                  'Upload your service account JSON file or paste the JSON text below.',
                  style: TextStyle(fontSize: 13),
                ),
                const SizedBox(height: 16),

                Row(
                  children: [
                    OutlinedButton.icon(
                      onPressed: _pickServiceAccountFile,
                      icon: const Icon(Icons.upload_file_rounded),
                      label: const Text('Upload .json File'),
                    ),
                    const SizedBox(width: 12),
                    if (_hasCredentials)
                      TextButton.icon(
                        style: TextButton.styleFrom(foregroundColor: Colors.redAccent),
                        onPressed: _clearCredentials,
                        icon: const Icon(Icons.delete_outline_rounded, size: 18),
                        label: const Text('Remove Stored Key'),
                      ),
                  ],
                ),
                const SizedBox(height: 16),

                TextField(
                  controller: _saJsonController,
                  maxLines: 6,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
                  decoration: const InputDecoration(
                    labelText: 'Or Paste Service Account JSON',
                    hintText: '{\n  "type": "service_account",\n  "project_id": "om108-5c015",\n  "private_key": "...",\n  "client_email": "..."\n}',
                    alignLabelWithHint: true,
                  ),
                ),
                const SizedBox(height: 16),

                FilledButton.icon(
                  onPressed: _savePastedJson,
                  icon: const Icon(Icons.save_rounded),
                  label: const Text('Save Credentials'),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 24),

        // How to obtain Service Account Guide
        Card(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.help_outline_rounded, color: Colors.amber),
                    const SizedBox(width: 8),
                    Text(
                      'How to get your Service Account Key in 3 steps',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                const _StepItem(
                  number: '1',
                  title: 'Open Firebase Console',
                  description:
                      'Go to the Firebase console for project om108-5c015 and open Project settings (gear icon at top left).',
                ),
                const _StepItem(
                  number: '2',
                  title: 'Navigate to Service Accounts',
                  description:
                      'Select the "Service accounts" tab and click "Generate new private key".',
                ),
                const _StepItem(
                  number: '3',
                  title: 'Upload or Paste the Key',
                  description:
                      'A .json file will download to your computer. Click "Upload .json File" above or paste its contents.',
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _pickServiceAccountFile() async {
    try {
      final result = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['json'],
        withData: true,
      );

      if (result == null || result.files.isEmpty) return;

      final bytes = result.files.first.bytes;
      if (bytes == null) {
        _showErrorDialog('Read Error', 'Could not read file data.');
        return;
      }

      final jsonStr = utf8.decode(bytes);
      if (!mounted) return;
      final pushService = context.read<PushNotificationService>();
      await pushService.saveServiceAccountJson(jsonStr);
      await _loadCredentialsStatus();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            backgroundColor: Colors.green,
            content: Text('Firebase Service Account loaded successfully!'),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        _showErrorDialog('Invalid Key', 'Failed to parse service account JSON:\n$e');
      }
    }
  }

  Future<void> _savePastedJson() async {
    final text = _saJsonController.text.trim();
    if (text.isEmpty) {
      _showErrorDialog('Empty JSON', 'Please paste your service account JSON contents.');
      return;
    }
    try {
      final pushService = context.read<PushNotificationService>();
      await pushService.saveServiceAccountJson(text);
      _saJsonController.clear();
      await _loadCredentialsStatus();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            backgroundColor: Colors.green,
            content: Text('Firebase Service Account saved successfully!'),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        _showErrorDialog('Invalid Key', 'Failed to parse service account JSON:\n$e');
      }
    }
  }

  Future<void> _handleTestConnection() async {
    setState(() => _testingConnection = true);
    final pushService = context.read<PushNotificationService>();
    try {
      final res = await pushService.testConnection();
      if (mounted) {
        showDialog(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Row(
              children: [
                Icon(Icons.check_circle_rounded, color: Colors.green),
                SizedBox(width: 8),
                Text('Connection Verified!'),
              ],
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('OAuth2 authentication with Google Cloud succeeded:'),
                const SizedBox(height: 10),
                Text('• Project: ${res['projectId']}'),
                Text('• Client Email: ${res['clientEmail']}'),
                const Text('• Scope: https://www.googleapis.com/auth/firebase.messaging'),
                const SizedBox(height: 10),
                const Text(
                  'You are ready to dispatch live push notifications to users!',
                  style: TextStyle(fontWeight: FontWeight.bold, color: Colors.green),
                ),
              ],
            ),
            actions: [
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Awesome'),
              ),
            ],
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        _showErrorDialog('Connection Test Failed', e.toString());
      }
    } finally {
      if (mounted) setState(() => _testingConnection = false);
    }
  }

  Future<void> _clearCredentials() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove Credentials?'),
        content: const Text(
          'This will clear the stored Firebase Service Account key from your browser storage.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    if (!mounted) return;

    final pushService = context.read<PushNotificationService>();
    await pushService.clearServiceAccount();
    await _loadCredentialsStatus();

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Service account credentials removed')),
      );
    }
  }

  // ---------------------------------------------------------------------------
  // Tab 4: Guide & Topics
  // ---------------------------------------------------------------------------

  Widget _buildGuideTab(Flavor flavor) {
    final topic = 'pixelart_${flavor.id}';
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Text(
          'Push Notifications Architecture',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 8),
        Text(
          'How push notifications route to each flavor install and deep link inside the app.',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        const SizedBox(height: 20),

        Card(
          child: ListTile(
            leading: const Icon(Icons.tag_rounded, color: Colors.blueAccent),
            title: SelectableText(
              topic,
              style: const TextStyle(
                fontFamily: 'monospace',
                fontWeight: FontWeight.bold,
              ),
            ),
            subtitle: Text('FCM topic for ${flavor.displayName}'),
            trailing: IconButton(
              tooltip: 'Copy topic',
              icon: const Icon(Icons.copy_rounded),
              onPressed: () {
                Clipboard.setData(ClipboardData(text: topic));
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Topic name copied')),
                );
              },
            ),
          ),
        ),
        const SizedBox(height: 16),

        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Payload Routing Protocol',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const SizedBox(height: 12),
                const Text(
                  'When an alert is received, the app reads the `data` payload to route the user:',
                  style: TextStyle(fontSize: 13),
                ),
                const SizedBox(height: 12),
                _payloadDoc(
                  action: 'open_daily_art',
                  desc: 'Opens the daily coloring canvas. Used by daily reminder notifications.',
                ),
                _payloadDoc(
                  action: 'open_gallery',
                  desc: 'Opens the main category gallery.',
                ),
                _payloadDoc(
                  action: 'open_announcement',
                  desc: 'Pops up the in-app announcement sheet.',
                ),
                _payloadDoc(
                  action: 'open_url',
                  desc: 'Opens action_data in the system web browser or Google Play store.',
                ),
                _payloadDoc(
                  action: 'open_art',
                  desc: 'Directly opens the artwork specified in action_data on the coloring screen.',
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _payloadDoc({required String action, required String desc}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: Colors.blueAccent.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              action,
              style: const TextStyle(
                fontFamily: 'monospace',
                fontWeight: FontWeight.bold,
                fontSize: 12,
                color: Colors.blueAccent,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(desc, style: const TextStyle(fontSize: 12)),
          ),
        ],
      ),
    );
  }
}

class _StepItem extends StatelessWidget {
  final String number;
  final String title;
  final String description;

  const _StepItem({
    required this.number,
    required this.title,
    required this.description,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 12,
            backgroundColor: Theme.of(context).colorScheme.primary,
            foregroundColor: Colors.white,
            child: Text(number, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                ),
                const SizedBox(height: 2),
                Text(
                  description,
                  style: const TextStyle(fontSize: 12, color: Colors.black87),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

extension on TextEditingController {
  set bodyText(String value) {
    text = value;
  }
}
