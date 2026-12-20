import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/schema/firestore_paths.dart';

const String _sampleChromaJson = '''{
  "id": "rmt_demo_prism_heart",
  "title": "Prism Heart",
  "category": "Mandala",
  "palette": [
    { "number": 1, "color": "#0F172A" },
    { "number": 2, "color": "#EC4899" },
    { "number": 3, "color": "#F472B6" },
    { "number": 4, "color": "#FDE047" }
  ],
  "regions": [
    {
      "id": "bg",
      "colorNumber": 1,
      "pathData": "M0 0 L400 0 L400 400 L0 400 Z",
      "bounds": { "l": 0, "t": 0, "r": 400, "b": 400 },
      "label": [40, 40],
      "radius": 32
    },
    {
      "id": "diamond",
      "colorNumber": 2,
      "pathData": "M200 70 L320 200 L200 330 L80 200 Z",
      "bounds": { "l": 80, "t": 70, "r": 320, "b": 330 },
      "label": [200, 200],
      "radius": 65
    },
    {
      "id": "core",
      "colorNumber": 4,
      "pathData": "M200 130 L260 200 L200 270 L140 200 Z",
      "bounds": { "l": 140, "t": 130, "r": 260, "b": 270 },
      "label": [200, 200],
      "radius": 36
    }
  ]
}''';

/// Replaces the pixel-grid Creator Studio for the `chroma_number` flavor.
/// Lets admins upload or paste Chroma Number vector artwork JSON directly
/// to `pixel_art/chroma_number/artworks/{id}`.
class ChromaVectorUploadScreen extends StatefulWidget {
  const ChromaVectorUploadScreen({super.key});

  @override
  State<ChromaVectorUploadScreen> createState() =>
      _ChromaVectorUploadScreenState();
}

class _ChromaVectorUploadScreenState extends State<ChromaVectorUploadScreen> {
  final TextEditingController _jsonController = TextEditingController();
  bool _visible = true;
  bool _isPremium = false;
  bool _publishing = false;
  String? _error;
  Map<String, dynamic>? _parsedPreview;

  @override
  void dispose() {
    _jsonController.dispose();
    super.dispose();
  }

  void _validateJson() {
    final raw = _jsonController.text.trim();
    if (raw.isEmpty) {
      setState(() {
        _error = 'Paste a vector artwork JSON or pick a .json file first.';
        _parsedPreview = null;
      });
      return;
    }

    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('Root JSON value must be an object {...}.');
      }
      final id = (decoded['id'] as String?)?.trim() ?? '';
      final title = (decoded['title'] as String?)?.trim() ?? '';
      final category = (decoded['category'] as String?)?.trim() ?? '';
      final palette = decoded['palette'];
      final regions = decoded['regions'];

      if (id.isEmpty) {
        throw const FormatException('Missing required non-empty "id" string.');
      }
      if (title.isEmpty) {
        throw const FormatException(
          'Missing required non-empty "title" string.',
        );
      }
      if (!['Mandala', 'Animals', 'Nature', 'Places'].contains(category)) {
        throw const FormatException(
          '"category" must be one of: Mandala, Animals, Nature, Places.',
        );
      }
      if (palette is! List || palette.isEmpty) {
        throw const FormatException('"palette" must be a non-empty array.');
      }
      if (regions is! List || regions.isEmpty) {
        throw const FormatException('"regions" must be a non-empty array.');
      }

      final paletteNums = <int>{};
      for (final p in palette) {
        if (p is! Map<String, dynamic>) {
          throw const FormatException('Each palette item must be an object.');
        }
        final numVal = (p['number'] as num?)?.toInt();
        final colorHex = p['color'] as String?;
        if (numVal == null || colorHex == null || colorHex.isEmpty) {
          throw const FormatException(
            'Each palette item needs integer "number" and hex "color".',
          );
        }
        paletteNums.add(numVal);
      }

      for (final r in regions) {
        if (r is! Map<String, dynamic>) {
          throw const FormatException('Each region item must be an object.');
        }
        final rid = r['id'] as String?;
        final cn = (r['colorNumber'] as num?)?.toInt();
        final pathData = r['pathData'] as String?;
        final bounds = r['bounds'];
        final label = r['label'];
        final radius = (r['radius'] as num?)?.toDouble();

        if (rid == null || rid.isEmpty) {
          throw const FormatException('Each region needs a non-empty "id".');
        }
        if (cn == null || !paletteNums.contains(cn)) {
          throw FormatException(
            'Region "$rid" references colorNumber $cn which is not in palette.',
          );
        }
        if (pathData == null || pathData.isEmpty) {
          throw FormatException('Region "$rid" is missing "pathData".');
        }
        if (bounds is! Map<String, dynamic>) {
          throw FormatException('Region "$rid" is missing "bounds" object.');
        }
        if (label is! List || label.length != 2) {
          throw FormatException('Region "$rid" needs "label": [x, y].');
        }
        if (radius == null || radius <= 0) {
          throw FormatException('Region "$rid" needs positive "radius".');
        }
      }

      setState(() {
        _error = null;
        _parsedPreview = decoded;
      });
    } catch (e) {
      setState(() {
        _error = e is FormatException ? e.message : 'Invalid JSON: $e';
        _parsedPreview = null;
      });
    }
  }

  Future<void> _pickJsonFile() async {
    try {
      final result = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['json'],
        withData: true,
      );
      if (result == null || result.files.isEmpty) return;
      final bytes = result.files.first.bytes;
      if (bytes == null) return;
      _jsonController.text = utf8.decode(bytes);
      _validateJson();
    } catch (e) {
      setState(() => _error = 'Failed to read JSON file: $e');
    }
  }

  Future<void> _publish() async {
    _validateJson();
    final preview = _parsedPreview;
    if (preview == null) return;

    setState(() => _publishing = true);
    try {
      final db = FirebaseFirestore.instance;
      final rawId = (preview['id'] as String).trim();
      final docId = rawId.startsWith(FirestorePaths.remoteArtIdPrefix)
          ? rawId
          : '${FirestorePaths.remoteArtIdPrefix}$rawId';

      final payload = <String, dynamic>{
        ...preview,
        'id': docId,
        'format': 'chroma_vector_v1',
        'visible': _visible,
        'isPremium': _isPremium,
        'updatedAt': FieldValue.serverTimestamp(),
      };

      final batch = db.batch();
      batch.set(
        db.collection(FirestorePaths.artworksCol('chroma_number')).doc(docId),
        payload,
      );
      batch.set(
        db.doc(FirestorePaths.flavorDoc('chroma_number')),
        {
          FlavorDocFields.catalogVersion: FieldValue.increment(1),
          FlavorDocFields.artworksVersion: FieldValue.increment(1),
          FlavorDocFields.updatedAt: FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );
      await batch.commit();

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Published "${preview['title']}" ($docId) to Chroma Number!'),
          backgroundColor: Colors.green,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Publish failed: $e'),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      if (mounted) setState(() => _publishing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final preview = _parsedPreview;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 920),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Upload Chroma Vector Artwork JSON',
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Pixel-grid Creator Studio is disabled for Chroma Number. '
                'Upload or paste a vector ColoringArtwork JSON to publish it '
                'live to pixel_art/chroma_number/artworks.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.outline,
                ),
              ),
              const SizedBox(height: 20),

              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  FilledButton.icon(
                    onPressed: _pickJsonFile,
                    icon: const Icon(Icons.upload_file_rounded, size: 18),
                    label: const Text('Pick .json File'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () {
                      _jsonController.text = _sampleChromaJson;
                      _validateJson();
                    },
                    icon: const Icon(Icons.code_rounded, size: 18),
                    label: const Text('Load Sample JSON'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () async {
                      await Clipboard.setData(
                        const ClipboardData(text: _sampleChromaJson),
                      );
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Sample JSON copied')),
                      );
                    },
                    icon: const Icon(Icons.copy_rounded, size: 18),
                    label: const Text('Copy Schema'),
                  ),
                  TextButton(
                    onPressed: () => setState(() {
                      _jsonController.clear();
                      _parsedPreview = null;
                      _error = null;
                    }),
                    child: const Text('Clear'),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              TextField(
                controller: _jsonController,
                maxLines: 14,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 12.5),
                decoration: InputDecoration(
                  hintText: 'Paste Chroma Number vector artwork JSON here...',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  filled: true,
                ),
                onChanged: (_) {
                  if (_error != null || _parsedPreview != null) {
                    setState(() {
                      _error = null;
                      _parsedPreview = null;
                    });
                  }
                },
              ),
              const SizedBox(height: 14),

              if (_error != null)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(
                    color: Colors.red.withValues(alpha: 0.12),
                    border: Border.all(color: Colors.red.withValues(alpha: 0.4)),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    _error!,
                    style: const TextStyle(color: Colors.red),
                  ),
                ),

              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      SwitchListTile(
                        title: const Text('Visible in App'),
                        subtitle: const Text(
                          'Show this artwork in Chroma Number gallery immediately.',
                        ),
                        value: _visible,
                        onChanged: (v) => setState(() => _visible = v),
                      ),
                      const Divider(height: 1),
                      SwitchListTile(
                        title: const Text('Lock Artwork (Require Ad)'),
                        subtitle: const Text(
                          'Users watch a rewarded ad to unlock (free when ads are disabled).',
                        ),
                        value: _isPremium,
                        onChanged: (v) => setState(() => _isPremium = v),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),

              if (preview != null) ...[
                Card(
                  color: Colors.green.withValues(alpha: 0.08),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(
                              Icons.check_circle_rounded,
                              color: Colors.green,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Valid: ${preview['title']} (${preview['category']})',
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '${(preview['regions'] as List).length} vector regions · '
                          '${(preview['palette'] as List).length} colors',
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final p in preview['palette'] as List)
                              Container(
                                width: 24,
                                height: 24,
                                decoration: BoxDecoration(
                                  color: _parseHex(p['color'] as String),
                                  shape: BoxShape.circle,
                                  border: Border.all(color: Colors.white54),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
              ],

              Row(
                children: [
                  OutlinedButton.icon(
                    onPressed: _validateJson,
                    icon: const Icon(Icons.verified_outlined, size: 18),
                    label: const Text('Validate JSON'),
                  ),
                  const SizedBox(width: 12),
                  FilledButton.icon(
                    onPressed: _publishing ? null : _publish,
                    icon: _publishing
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.cloud_upload_rounded, size: 18),
                    label: Text(_publishing ? 'Publishing...' : 'Publish Artwork'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Color _parseHex(String hex) {
    var clean = hex.replaceFirst('#', '').trim();
    if (clean.length == 3) {
      clean = clean.split('').map((c) => '$c$c').join();
    }
    if (clean.length == 6) clean = 'FF$clean';
    return Color(int.tryParse(clean, radix: 16) ?? 0xFF94A3B8);
  }
}
