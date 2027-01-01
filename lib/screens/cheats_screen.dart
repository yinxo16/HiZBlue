import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/app_strings.dart';
import '../models/cheat_codes.dart';
import '../providers/blueretro_provider.dart';
import '../services/firmware_download_service.dart';
import 'scanner_sheet.dart';

/// Pantalla de Trucos, Macros y Partidas 100% con disclaimer de limitación de
/// hardware y 3 pestañas:
/// 1. Códigos de botones (catálogo + códigos propios + reproductor guiado).
/// 2. Turbo / Combos en vivo sobre la configuración del ESP32 (`in_cfg`).
/// 3. Partidas 100% / Save Cheats (respaldar, importar e inyectar 128 KB N64/PS1).
class CheatsScreen extends StatefulWidget {
  const CheatsScreen({super.key});

  @override
  State<CheatsScreen> createState() => _CheatsScreenState();
}

class _CheatsScreenState extends State<CheatsScreen>
    with SingleTickerProviderStateMixin {
  static const String _customCodesKey = 'hizblue_custom_cheat_codes_v1';

  late final TabController _tabController;
  final TextEditingController _searchController = TextEditingController();

  // Tab 1: Códigos de botones
  List<ButtonCheatCode> _customCodes = const [];
  String _searchQuery = '';
  String? _playingCodeId;
  int _playingStepIndex = -1;
  Timer? _playTimer;

  // Tab 2: Turbo / Combos
  int _comboPortIndex = 0;
  bool _applyingCombo = false;

  // Tab 3: Partidas 100% / Save Cheats
  List<File> _saveFiles = const [];
  bool _mcBusy = false;
  bool _mcCancel = false;
  double _mcProgress = 0.0;
  String? _mcStatus;
  String? _mcError;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    _loadCustomCodes();
    _loadSaveFiles();
  }

  @override
  void dispose() {
    _playTimer?.cancel();
    _searchController.dispose();
    _tabController.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // Tab 1 helpers: Códigos de botones
  // ---------------------------------------------------------------------------
  Future<void> _loadCustomCodes() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_customCodesKey);
      if (raw == null || raw.isEmpty) return;
      final list = jsonDecode(raw) as List<dynamic>;
      if (mounted) {
        setState(() {
          _customCodes = list
              .whereType<Map<String, dynamic>>()
              .map(ButtonCheatCode.fromJson)
              .toList();
        });
      }
    } catch (_) {}
  }

  Future<void> _saveCustomCodes(List<ButtonCheatCode> next) async {
    setState(() => _customCodes = next);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _customCodesKey,
        jsonEncode(next.map((c) => c.toJson()).toList()),
      );
    } catch (_) {}
  }

  void _togglePlaySequence(ButtonCheatCode code) {
    if (_playingCodeId == code.id) {
      _stopSequence();
      return;
    }
    _stopSequence();
    if (code.steps.isEmpty) return;

    setState(() {
      _playingCodeId = code.id;
      _playingStepIndex = 0;
    });

    _playTimer = Timer.periodic(const Duration(milliseconds: 650), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_playingStepIndex + 1 >= code.steps.length) {
        _stopSequence();
      } else {
        setState(() => _playingStepIndex++);
      }
    });
  }

  void _stopSequence() {
    _playTimer?.cancel();
    _playTimer = null;
    if (mounted) {
      setState(() {
        _playingCodeId = null;
        _playingStepIndex = -1;
      });
    }
  }

  Future<void> _showAddCustomCodeDialog() async {
    final s = AppStrings.of(context);
    final gameCtrl = TextEditingController();
    final nameCtrl = TextEditingController();
    final stepsCtrl = TextEditingController();

    final created = await showDialog<ButtonCheatCode>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.cheatsCustomDialogTitle),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: gameCtrl,
                decoration: InputDecoration(
                  hintText: s.cheatsCustomGameHint,
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: nameCtrl,
                decoration: InputDecoration(
                  hintText: s.cheatsCustomNameHint,
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: stepsCtrl,
                maxLines: 2,
                decoration: InputDecoration(
                  hintText: s.cheatsCustomStepsHint,
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(s.cancel),
          ),
          FilledButton(
            onPressed: () {
              final steps = stepsCtrl.text
                  .split(RegExp(r'[,\s]+'))
                  .map((e) => e.trim())
                  .where((e) => e.isNotEmpty)
                  .toList();
              final name = nameCtrl.text.trim();
              if (name.isEmpty || steps.isEmpty) return;
              final game =
                  gameCtrl.text.trim().isEmpty ? 'Custom' : gameCtrl.text.trim();
              Navigator.of(ctx).pop(
                ButtonCheatCode(
                  id: 'custom_${DateTime.now().millisecondsSinceEpoch}',
                  game: game,
                  console: 'Custom',
                  titleEs: name,
                  titleEn: name,
                  effectEs: steps.join(' → '),
                  effectEn: steps.join(' → '),
                  steps: steps,
                  isCustom: true,
                ),
              );
            },
            child: Text(s.add),
          ),
        ],
      ),
    );

    gameCtrl.dispose();
    nameCtrl.dispose();
    stepsCtrl.dispose();

    if (created != null) {
      await _saveCustomCodes([created, ..._customCodes]);
    }
  }

  // ---------------------------------------------------------------------------
  // Tab 2 helpers: Turbo / Combos en vivo al ESP32
  // ---------------------------------------------------------------------------
  Future<void> _applyComboPreset(
    BlueRetroProvider provider,
    ComboTurboPreset preset,
  ) async {
    if (_applyingCombo || !provider.supportsControllerEditor) return;
    final s = AppStrings.of(context);
    setState(() => _applyingCombo = true);
    try {
      final loaded = await provider.loadPortEditorConfig(_comboPortIndex);
      final updatedInput = preset.applyTo(loaded.input, _comboPortIndex);
      await provider.savePortEditorConfig(
        portIndex: _comboPortIndex,
        global: loaded.global,
        output: loaded.output,
        input: updatedInput,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(s.cheatsTurboAppliedSnack(preset.name(s.isEnglish))),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(s.editorSaveError(e))),
      );
    } finally {
      if (mounted) setState(() => _applyingCombo = false);
    }
  }

  Future<void> _clearAllTurbo(BlueRetroProvider provider) async {
    if (_applyingCombo || !provider.supportsControllerEditor) return;
    final s = AppStrings.of(context);
    setState(() => _applyingCombo = true);
    try {
      final loaded = await provider.loadPortEditorConfig(_comboPortIndex);
      final cleared = loaded.input.mappings
          .map((m) => m.copyWith(turbo: 0))
          .toList();
      await provider.savePortEditorConfig(
        portIndex: _comboPortIndex,
        global: loaded.global,
        output: loaded.output,
        input: loaded.input.copyWith(mappings: cleared),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(s.cheatsTurboClearedSnack)),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(s.editorSaveError(e))),
      );
    } finally {
      if (mounted) setState(() => _applyingCombo = false);
    }
  }

  // ---------------------------------------------------------------------------
  // Tab 3 helpers: Partidas 100% / Save Cheats (128 KB N64 / PS1)
  // ---------------------------------------------------------------------------
  Future<Directory> _getSavesDir() async {
    final fwService = context.read<FirmwareDownloadService>();
    final fwDir = await fwService.getFirmwareDirectory();
    final dir = Directory('${fwDir.parent.parent.path}/memory_cards');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<void> _loadSaveFiles() async {
    try {
      final dir = await _getSavesDir();
      final files = <File>[];
      await for (final entity in dir.list()) {
        if (entity is File &&
            (entity.path.endsWith('.bin') ||
                entity.path.endsWith('.mpk') ||
                entity.path.endsWith('.mcr'))) {
          files.add(entity);
        }
      }
      files.sort((a, b) => b.path.compareTo(a.path));
      if (mounted) setState(() => _saveFiles = files);
    } catch (_) {}
  }

  Future<void> _backupFromEsp32(BlueRetroProvider provider) async {
    if (_mcBusy || !provider.supportsMemoryCard) return;
    final s = AppStrings.of(context);
    setState(() {
      _mcBusy = true;
      _mcCancel = false;
      _mcProgress = 0.0;
      _mcError = null;
      _mcStatus = '0 / 128 KB';
    });

    try {
      final bytes = await provider.readMemoryCard(
        onProgress: (p, msg) {
          if (!mounted) return;
          setState(() {
            _mcProgress = p.clamp(0.0, 1.0);
            _mcStatus = msg;
          });
        },
        isCancelled: () => _mcCancel,
      );

      final dir = await _getSavesDir();
      final now = DateTime.now();
      final stamp =
          '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}_'
          '${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}${now.second.toString().padLeft(2, '0')}';
      final fileName = 'save_backup_$stamp.bin';
      await File('${dir.path}/$fileName').writeAsBytes(bytes, flush: true);
      await _loadSaveFiles();
      if (!mounted) return;
      setState(() => _mcProgress = 1.0);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(s.mcBackupSuccess(fileName))),
      );
    } catch (e) {
      if (mounted) setState(() => _mcError = '$e');
    } finally {
      if (mounted) setState(() => _mcBusy = false);
    }
  }

  Future<void> _importFromDownloads() async {
    final s = AppStrings.of(context);
    final candidates = <File>[];
    final dlDir = Directory('/sdcard/Download');
    try {
      if (await dlDir.exists()) {
        await for (final entity in dlDir.list()) {
          if (entity is File) {
            final lower = entity.path.toLowerCase();
            if (lower.endsWith('.mpk') ||
                lower.endsWith('.mcr') ||
                lower.endsWith('.bin')) {
              final len = await entity.length();
              if (len > 0 && len <= 256 * 1024) {
                candidates.add(entity);
              }
            }
          }
        }
      }
    } catch (_) {}

    if (!mounted) return;
    if (candidates.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(s.cheatsNoDownloadsFound)),
      );
      return;
    }

    final picked = await showDialog<File>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.cheatsImportSaveFile),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: candidates.length,
            itemBuilder: (_, idx) {
              final f = candidates[idx];
              final name = f.uri.pathSegments.last;
              return ListTile(
                dense: true,
                leading: const Icon(Icons.insert_drive_file_outlined),
                title: Text(name, overflow: TextOverflow.ellipsis),
                onTap: () => Navigator.of(ctx).pop(f),
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(s.cancel),
          ),
        ],
      ),
    );

    if (picked == null || !mounted) return;
    final dir = await _getSavesDir();
    final name = picked.uri.pathSegments.last;
    await picked.copy('${dir.path}/$name');
    await _loadSaveFiles();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(s.cheatsImportedSaveSnack(name))),
      );
    }
  }

  Future<void> _restoreSave(BlueRetroProvider provider, File file) async {
    if (_mcBusy || !provider.supportsMemoryCard) return;
    final s = AppStrings.of(context);
    final fileName = file.uri.pathSegments.last;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.mcRestoreConfirmTitle),
        content: Text(s.mcRestoreConfirmBody(fileName)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(s.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(s.mcRestore),
          ),
        ],
      ),
    );

    if (ok != true || !mounted) return;

    setState(() {
      _mcBusy = true;
      _mcCancel = false;
      _mcProgress = 0.0;
      _mcError = null;
      _mcStatus = '0 / 128 KB';
    });

    try {
      final bytes = await file.readAsBytes();
      await provider.writeMemoryCard(
        bytes: bytes,
        onProgress: (p, msg) {
          if (!mounted) return;
          setState(() {
            _mcProgress = p.clamp(0.0, 1.0);
            _mcStatus = msg;
          });
        },
        isCancelled: () => _mcCancel,
      );
      if (!mounted) return;
      setState(() => _mcProgress = 1.0);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(s.mcRestoreSuccess)),
      );
    } catch (e) {
      if (mounted) setState(() => _mcError = '$e');
    } finally {
      if (mounted) setState(() => _mcBusy = false);
    }
  }

  void _openScanner() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF141A26),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => const ScannerSheet(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            const Icon(Icons.auto_awesome_rounded, color: Colors.amber),
            const SizedBox(width: 10),
            Text(
              s.cheatsTitle,
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          ],
        ),
        bottom: TabBar(
          controller: _tabController,
          tabs: [
            Tab(icon: const Icon(Icons.dialpad_rounded), text: s.cheatsTabCodes),
            Tab(icon: const Icon(Icons.bolt_rounded), text: s.cheatsTabCombos),
            Tab(icon: const Icon(Icons.sd_storage_rounded), text: s.cheatsTabSaves),
          ],
        ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            // Disclaimer obligatorio sobre limitación de hardware
            Container(
              margin: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.amber.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: Colors.amber.withValues(alpha: 0.45),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.info_outline_rounded,
                    color: Colors.amber,
                    size: 20,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          s.cheatsDisclaimerTitle,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: Colors.amber,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          s.cheatsDisclaimerBody,
                          style: TextStyle(
                            fontSize: 11.8,
                            color: Colors.white.withValues(alpha: 0.82),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: TabBarView(
                controller: _tabController,
                children: [
                  _buildCodesTab(s),
                  _buildCombosTab(s),
                  _buildSavesTab(s),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCodesTab(AppStrings s) {
    final allCodes = [..._customCodes, ...ButtonCheatCode.builtIn];
    final q = _searchQuery.trim().toLowerCase();
    final filtered = q.isEmpty
        ? allCodes
        : allCodes.where((c) {
            return c.game.toLowerCase().contains(q) ||
                c.console.toLowerCase().contains(q) ||
                c.title(s.isEnglish).toLowerCase().contains(q);
          }).toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchController,
                  decoration: InputDecoration(
                    hintText: s.cheatsSearchHint,
                    prefixIcon: const Icon(Icons.search_rounded, size: 20),
                    isDense: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onChanged: (v) => setState(() => _searchQuery = v),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.tonalIcon(
                onPressed: _showAddCustomCodeDialog,
                icon: const Icon(Icons.add_rounded, size: 18),
                label: Text(s.add),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
            itemCount: filtered.length,
            itemBuilder: (context, index) {
              final code = filtered[index];
              final isPlaying = _playingCodeId == code.id;

              return Card(
                margin: const EdgeInsets.only(bottom: 10),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFF448AFF)
                                  .withValues(alpha: 0.18),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              code.console,
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF82B1FF),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              code.game,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: Colors.white.withValues(alpha: 0.72),
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (code.isCustom)
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              icon: const Icon(
                                Icons.delete_outline_rounded,
                                size: 18,
                                color: Colors.redAccent,
                              ),
                              onPressed: () {
                                _saveCustomCodes(
                                  _customCodes
                                      .where((c) => c.id != code.id)
                                      .toList(),
                                );
                              },
                            ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        code.title(s.isEnglish),
                        style: const TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        code.effect(s.isEnglish),
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.white.withValues(alpha: 0.65),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: List.generate(code.steps.length, (stepIdx) {
                          final active =
                              isPlaying && stepIdx == _playingStepIndex;
                          return Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: active
                                  ? Colors.amber
                                  : Colors.white.withValues(alpha: 0.08),
                              borderRadius: BorderRadius.circular(8),
                              border: active
                                  ? Border.all(color: Colors.white, width: 1.5)
                                  : null,
                            ),
                            child: Text(
                              code.steps[stepIdx],
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: active ? Colors.black : Colors.white,
                              ),
                            ),
                          );
                        }),
                      ),
                      if (isPlaying &&
                          _playingStepIndex >= 0 &&
                          _playingStepIndex < code.steps.length) ...[
                        const SizedBox(height: 8),
                        Text(
                          s.cheatsStepProgress(
                            _playingStepIndex + 1,
                            code.steps.length,
                            code.steps[_playingStepIndex],
                          ),
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: Colors.amber,
                          ),
                        ),
                      ],
                      const SizedBox(height: 10),
                      Align(
                        alignment: Alignment.centerRight,
                        child: FilledButton.tonalIcon(
                          onPressed: () => _togglePlaySequence(code),
                          icon: Icon(
                            isPlaying
                                ? Icons.stop_rounded
                                : Icons.play_arrow_rounded,
                            size: 18,
                          ),
                          label: Text(
                            isPlaying ? s.cheatsStopGuide : s.cheatsPlayGuide,
                          ),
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

  Widget _buildCombosTab(AppStrings s) {
    return Consumer<BlueRetroProvider>(
      builder: (context, provider, _) {
        final canEdit = provider.supportsControllerEditor;
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      s.cheatsCombosTitle,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      s.cheatsCombosBody,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: Colors.white.withValues(alpha: 0.72),
                      ),
                    ),
                    const SizedBox(height: 12),
                    SegmentedButton<int>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(value: 0, label: Text('P1')),
                        ButtonSegment(value: 1, label: Text('P2')),
                        ButtonSegment(value: 2, label: Text('P3')),
                        ButtonSegment(value: 3, label: Text('P4')),
                      ],
                      selected: {_comboPortIndex},
                      onSelectionChanged: (sel) =>
                          setState(() => _comboPortIndex = sel.first),
                    ),
                    if (!canEdit) ...[
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        onPressed: _openScanner,
                        icon: const Icon(Icons.bluetooth_searching_rounded),
                        label: Text(s.editorFindAndConnect),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            for (final preset in ComboTurboPreset.presets)
              Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  leading: const CircleAvatar(
                    backgroundColor: Color(0x28448AFF),
                    child: Icon(Icons.bolt_rounded, color: Color(0xFF82B1FF)),
                  ),
                  title: Text(
                    preset.name(s.isEnglish),
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  subtitle: Text(
                    preset.desc(s.isEnglish),
                    style: const TextStyle(fontSize: 12),
                  ),
                  trailing: FilledButton.tonal(
                    onPressed: (canEdit && !_applyingCombo)
                        ? () => _applyComboPreset(provider, preset)
                        : null,
                    child: Text(s.apply),
                  ),
                ),
              ),
            const SizedBox(height: 6),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.redAccent,
              ),
              onPressed: (canEdit && !_applyingCombo)
                  ? () => _clearAllTurbo(provider)
                  : null,
              icon: const Icon(Icons.clear_all_rounded),
              label: Text(s.cheatsClearAllTurbo),
            ),
          ],
        );
      },
    );
  }

  Widget _buildSavesTab(AppStrings s) {
    return Consumer<BlueRetroProvider>(
      builder: (context, provider, _) {
        final canMc = provider.supportsMemoryCard;
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      s.cheatsSavesIntro,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: Colors.white.withValues(alpha: 0.78),
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (_mcStatus != null) ...[
                      Text(
                        _mcStatus!,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 6),
                      LinearProgressIndicator(
                        value: _mcBusy || _mcProgress > 0 ? _mcProgress : 0,
                        minHeight: 7,
                      ),
                      const SizedBox(height: 10),
                    ],
                    if (_mcError != null) ...[
                      Text(
                        _mcError!,
                        style: const TextStyle(
                          fontSize: 12,
                          color: Colors.redAccent,
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                    if (!canMc)
                      OutlinedButton.icon(
                        onPressed: _openScanner,
                        icon: const Icon(Icons.bluetooth_searching_rounded),
                        label: Text(s.editorFindAndConnect),
                      )
                    else
                      Row(
                        children: [
                          Expanded(
                            child: FilledButton.icon(
                              onPressed: _mcBusy
                                  ? null
                                  : () => _backupFromEsp32(provider),
                              icon: const Icon(Icons.download_rounded),
                              label: Text(s.mcBackupNow),
                            ),
                          ),
                          if (_mcBusy) ...[
                            const SizedBox(width: 8),
                            OutlinedButton(
                              onPressed: () => setState(() => _mcCancel = true),
                              child: Text(s.cancel),
                            ),
                          ],
                        ],
                      ),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: _mcBusy ? null : _importFromDownloads,
                      icon: const Icon(Icons.folder_open_rounded),
                      label: Text(s.cheatsImportSaveFile),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            if (_saveFiles.isEmpty)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Text(
                    s.mcNoBackups,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.65),
                    ),
                  ),
                ),
              )
            else
              for (final file in _saveFiles)
                Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    leading: const Icon(
                      Icons.save_rounded,
                      color: Color(0xFF82B1FF),
                    ),
                    title: Text(
                      file.uri.pathSegments.last,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    subtitle: const Text('128 KB', style: TextStyle(fontSize: 12)),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: s.mcDelete,
                          icon: const Icon(
                            Icons.delete_outline_rounded,
                            color: Colors.redAccent,
                          ),
                          onPressed: _mcBusy
                              ? null
                              : () async {
                                  if (await file.exists()) await file.delete();
                                  await _loadSaveFiles();
                                },
                        ),
                        FilledButton.tonal(
                          onPressed: (canMc && !_mcBusy)
                              ? () => _restoreSave(provider, file)
                              : null,
                          child: Text(s.mcRestore),
                        ),
                      ],
                    ),
                  ),
                ),
          ],
        );
      },
    );
  }
}
