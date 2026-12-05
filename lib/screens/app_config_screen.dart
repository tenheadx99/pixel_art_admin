import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../core/schema/app_version_config.dart';
import '../services/config_service.dart';
import '../state/admin_state.dart';

/// Force-update controls: minimum required version and the store URL shown
/// on the blocking update screen.
class AppConfigScreen extends StatefulWidget {
  const AppConfigScreen({super.key});

  @override
  State<AppConfigScreen> createState() => _AppConfigScreenState();
}

class _AppConfigScreenState extends State<AppConfigScreen> {
  bool _loading = true;
  bool _saving = false;
  bool _isEditMode = false;
  AppVersionConfig? _originalConfig;

  bool _maintenance = false;
  final _minVersion = TextEditingController();
  final _updateUrl = TextEditingController();
  final _maintenanceMessage = TextEditingController();

  String get _flavorId => context.read<AdminState>().flavor.id;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _minVersion.dispose();
    _updateUrl.dispose();
    _maintenanceMessage.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final config = await context.read<ConfigService>().loadApp(_flavorId);
    if (!mounted) return;
    setState(() {
      _originalConfig = config;
      _isEditMode = false;
      _minVersion.text = config.minVersion ?? '';
      _updateUrl.text = config.forceUpdateUrl ?? '';
      _maintenance = config.maintenance;
      _maintenanceMessage.text = config.maintenanceMessage ?? '';
      _loading = false;
    });
  }

  void _copyField(String label, String value) {
    if (value.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content:
              Text('$label is empty. Tap "Unlock to Edit" to configure it.'),
          duration: const Duration(seconds: 2),
        ),
      );
      return;
    }
    Clipboard.setData(ClipboardData(text: value.trim()));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            const Icon(Icons.copy_rounded, color: Colors.white, size: 16),
            const SizedBox(width: 8),
            Expanded(child: Text('Copied $label: ${value.trim()}')),
          ],
        ),
        duration: const Duration(seconds: 2),
      ),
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
            Text('Confirm App Config Changes'),
          ],
        ),
        content: SizedBox(
          width: 500,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Please review the ${diffs.length} change(s) before saving to Firestore:',
                style:
                    const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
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
    final config = AppVersionConfig(
      minVersion:
          _minVersion.text.trim().isEmpty ? null : _minVersion.text.trim(),
      forceUpdateUrl:
          _updateUrl.text.trim().isEmpty ? null : _updateUrl.text.trim(),
      maintenance: _maintenance,
      maintenanceMessage: _maintenanceMessage.text.trim().isEmpty
          ? null
          : _maintenanceMessage.text.trim(),
    );

    final diffs = <({String name, String oldValue, String newValue})>[];
    if (_originalConfig != null) {
      void check(String name, dynamic oldVal, dynamic newVal) {
        final o = (oldVal?.toString() ?? '').trim();
        final n = (newVal?.toString() ?? '').trim();
        if (o != n) {
          diffs.add((name: name, oldValue: o, newValue: n));
        }
      }

      check('Minimum Required Version', _originalConfig!.minVersion,
          config.minVersion);
      check('Force-Update URL', _originalConfig!.forceUpdateUrl,
          config.forceUpdateUrl);
      check('Maintenance Mode', _originalConfig!.maintenance,
          config.maintenance);
      check('Maintenance Message', _originalConfig!.maintenanceMessage,
          config.maintenanceMessage);
    }

    if (diffs.isNotEmpty) {
      final confirmed = await _showSaveDiffDialog(context, diffs);
      if (!confirmed) return;
    }

    setState(() => _saving = true);
    try {
      await context.read<ConfigService>().saveApp(_flavorId, config);
      if (mounted) {
        setState(() {
          _originalConfig = config;
          _isEditMode = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('App config saved successfully')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Save failed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    final flavor = context.watch<AdminState>().flavor;
    final isMobile = MediaQuery.of(context).size.width < 768;

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: () => FocusScope.of(context).unfocus(),
      child: ListView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: EdgeInsets.all(isMobile ? 16 : 24),
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Text(
                  '${flavor.displayName} — app',
                  style: isMobile
                      ? Theme.of(context).textTheme.titleLarge
                      : Theme.of(context).textTheme.headlineSmall,
                ),
              ),
              FilledButton.tonalIcon(
                style: FilledButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  backgroundColor: _isEditMode
                      ? Colors.amber.shade700
                      : Colors.teal.withValues(alpha: 0.15),
                  foregroundColor:
                      _isEditMode ? Colors.white : Colors.teal.shade800,
                ),
                onPressed: () {
                  setState(() {
                    _isEditMode = !_isEditMode;
                    if (!_isEditMode) FocusScope.of(context).unfocus();
                  });
                },
                icon: Icon(
                  _isEditMode
                      ? Icons.lock_open_rounded
                      : Icons.lock_rounded,
                  size: 16,
                ),
                label: Text(
                  _isEditMode ? 'Edit Mode ON' : 'Unlock to Edit',
                  style: const TextStyle(
                      fontSize: 12, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Installs older than the minimum version see a blocking update '
            'screen pointing at the URL below. Leave empty for no forced update.',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: 24),
          TextField(
            controller: _minVersion,
            readOnly: !_isEditMode,
            onTap: !_isEditMode
                ? () => _copyField('Minimum required version', _minVersion.text)
                : null,
            decoration: InputDecoration(
              labelText: 'Minimum required version',
              hintText: '1.0.0',
              border: const OutlineInputBorder(),
              suffixIcon: !_isEditMode && _minVersion.text.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.copy_rounded, size: 16),
                      tooltip: 'Copy version',
                      onPressed: () => _copyField(
                          'Minimum required version', _minVersion.text),
                    )
                  : null,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _updateUrl,
            readOnly: !_isEditMode,
            onTap: !_isEditMode
                ? () => _copyField('Force-update URL', _updateUrl.text)
                : null,
            decoration: InputDecoration(
              labelText: 'Force-update URL',
              hintText:
                  'https://play.google.com/store/apps/details?id=${flavor.androidAppId}',
              border: const OutlineInputBorder(),
              suffixIcon: !_isEditMode && _updateUrl.text.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.copy_rounded, size: 16),
                      tooltip: 'Copy URL',
                      onPressed: () =>
                          _copyField('Force-update URL', _updateUrl.text),
                    )
                  : null,
            ),
          ),
          const SizedBox(height: 24),
          Text('Maintenance mode',
              style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(
            'Kill-switch: while enabled, the app shows a blocking "be right '
            'back" screen on launch. Use sparingly.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          SwitchListTile(
            title: Text(_maintenance
                ? 'MAINTENANCE MODE IS ON — users are blocked'
                : 'Maintenance mode off'),
            value: _maintenance,
            activeTrackColor: Theme.of(context).colorScheme.error,
            onChanged: _isEditMode
                ? (v) => setState(() => _maintenance = v)
                : null,
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _maintenanceMessage,
            readOnly: !_isEditMode,
            onTap: !_isEditMode
                ? () => _copyField(
                    'Maintenance message', _maintenanceMessage.text)
                : null,
            decoration: InputDecoration(
              labelText: 'Maintenance message (optional)',
              hintText: 'We are doing some quick maintenance…',
              border: const OutlineInputBorder(),
              suffixIcon: !_isEditMode && _maintenanceMessage.text.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.copy_rounded, size: 16),
                      tooltip: 'Copy message',
                      onPressed: () => _copyField(
                          'Maintenance message', _maintenanceMessage.text),
                    )
                  : null,
            ),
          ),
          const SizedBox(height: 24),
          Card(
            elevation: 0,
            color: Colors.blue.withAlpha(20),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: Colors.blue.withAlpha(50)),
            ),
            child: ListTile(
              leading: const Icon(Icons.share_rounded, color: Colors.blueAccent),
              title: const Text('Community & Social Links', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
              subtitle: const Text('Manage Instagram, Facebook, and custom web links for the Settings page', style: TextStyle(fontSize: 12)),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () {
                // Inform user to select Social Links in the sidebar
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Open "Social & Web Links" from the COMMUNICATION menu in the sidebar'),
                    duration: Duration(seconds: 3),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 24),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.icon(
              onPressed: _saving ? null : _save,
              icon: const Icon(Icons.save_rounded),
              label: Text(_saving ? 'Saving…' : 'Save app config'),
            ),
          ),
        ],
      ),
    );
  }
}
