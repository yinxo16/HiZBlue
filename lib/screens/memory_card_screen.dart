import 'dart:io';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/app_strings.dart';
import '../providers/blueretro_provider.dart';
import '../services/firmware_download_service.dart';
import 'scanner_sheet.dart';

/// Pantalla para respaldar y restaurar la memoria virtual de 128 KB del ESP32
/// (N64 Controller Pak — 4 bancos de 32 KB — o PS1 Memory Card) vía BLE.
class MemoryCardScreen extends StatefulWidget {
  const MemoryCardScreen({super.key});

  @override
  State<MemoryCardScreen> createState() => _MemoryCardScreenState();
}

class _MemoryCardScreenState extends State<MemoryCardScreen> {
  List<File> _backups = const [];
  bool _busy = false;
  bool _cancelRequested = false;
  double _progress = 0.0;
  String? _status;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadBackups();
  }

  Future<Directory> _getBackupDir() async {
    final fwService = context.read<FirmwareDownloadService>();
    final fwDir = await fwService.getFirmwareDirectory();
    final mcDir = Directory('${fwDir.parent.parent.path}/memory_cards');
    if (!await mcDir.exists()) {
      await mcDir.create(recursive: true);
    }
    return mcDir;
  }

  Future<void> _loadBackups() async {
    try {
      final dir = await _getBackupDir();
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
      if (mounted) {
        setState(() => _backups = files);
      }
    } catch (_) {}
  }

  Future<void> _backupFromEsp32(BlueRetroProvider provider) async {
    if (_busy || !provider.supportsMemoryCard) return;
    final s = AppStrings.of(context);

    setState(() {
      _busy = true;
      _cancelRequested = false;
      _progress = 0.0;
      _error = null;
      _status = '0 / 128 KB';
    });

    try {
      final bytes = await provider.readMemoryCard(
        onProgress: (p, msg) {
          if (!mounted) return;
          setState(() {
            _progress = p.clamp(0.0, 1.0);
            _status = msg;
          });
        },
        isCancelled: () => _cancelRequested,
      );

      final dir = await _getBackupDir();
      final now = DateTime.now();
      final stamp =
          '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}_'
          '${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}${now.second.toString().padLeft(2, '0')}';
      final fileName = 'mc_backup_$stamp.bin';
      final outFile = File('${dir.path}/$fileName');
      await outFile.writeAsBytes(bytes, flush: true);

      await _loadBackups();
      if (!mounted) return;
      setState(() => _progress = 1.0);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(s.mcBackupSuccess(fileName))),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirmAndRestore(
    BlueRetroProvider provider,
    File file,
  ) async {
    if (_busy || !provider.supportsMemoryCard) return;
    final s = AppStrings.of(context);
    final fileName = file.uri.pathSegments.last;

    final confirmed = await showDialog<bool>(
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

    if (confirmed != true || !mounted) return;

    setState(() {
      _busy = true;
      _cancelRequested = false;
      _progress = 0.0;
      _error = null;
      _status = '0 / 128 KB';
    });

    try {
      final bytes = await file.readAsBytes();
      await provider.writeMemoryCard(
        bytes: bytes,
        onProgress: (p, msg) {
          if (!mounted) return;
          setState(() {
            _progress = p.clamp(0.0, 1.0);
            _status = msg;
          });
        },
        isCancelled: () => _cancelRequested,
      );

      if (!mounted) return;
      setState(() => _progress = 1.0);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(s.mcRestoreSuccess)),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _deleteBackup(File file) async {
    try {
      if (await file.exists()) {
        await file.delete();
      }
      await _loadBackups();
    } catch (_) {}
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
    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(
          title: Row(
            children: [
              const Icon(Icons.sd_storage_rounded, color: Color(0xFF448AFF)),
              const SizedBox(width: 10),
              Text(
                s.mcTitle,
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ],
          ),
        ),
        body: SafeArea(
          child: Consumer<BlueRetroProvider>(
            builder: (context, provider, _) {
              final canMc = provider.supportsMemoryCard;
              return ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: const Color(0xFF448AFF).withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: const Color(0xFF448AFF).withValues(alpha: 0.35),
                      ),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(
                          Icons.sd_storage_rounded,
                          color: Color(0xFF82B1FF),
                          size: 22,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                s.mcBannerTitle,
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF82B1FF),
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                s.mcBannerBody,
                                style: TextStyle(
                                  fontSize: 12.2,
                                  color: Colors.white.withValues(alpha: 0.8),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (!canMc) ...[
                            Text(
                              s.mcNotSupported,
                              style: TextStyle(
                                fontSize: 13,
                                color: Colors.white.withValues(alpha: 0.72),
                              ),
                            ),
                            const SizedBox(height: 12),
                            OutlinedButton.icon(
                              onPressed: _openScanner,
                              icon: const Icon(Icons.bluetooth_searching_rounded),
                              label: Text(s.editorFindAndConnect),
                            ),
                          ] else ...[
                            if (_status != null) ...[
                              Text(
                                _status!,
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 8),
                            ],
                            ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: LinearProgressIndicator(
                                value: _busy || _progress > 0 ? _progress : 0,
                                minHeight: 8,
                                backgroundColor:
                                    Colors.white.withValues(alpha: 0.08),
                              ),
                            ),
                            if (_error != null) ...[
                              const SizedBox(height: 10),
                              Text(
                                _error!,
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: Colors.redAccent,
                                ),
                              ),
                            ],
                            const SizedBox(height: 14),
                            Row(
                              children: [
                                Expanded(
                                  child: FilledButton.icon(
                                    onPressed: _busy
                                        ? null
                                        : () => _backupFromEsp32(provider),
                                    icon: const Icon(Icons.download_rounded),
                                    label: Text(s.mcBackupNow),
                                  ),
                                ),
                                if (_busy) ...[
                                  const SizedBox(width: 8),
                                  OutlinedButton(
                                    onPressed: () =>
                                        setState(() => _cancelRequested = true),
                                    child: Text(s.cancel),
                                  ),
                                ],
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (_backups.isEmpty)
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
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
                    for (final file in _backups)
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
                          subtitle: const Text(
                            '128 KB',
                            style: TextStyle(fontSize: 12),
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                tooltip: s.mcDelete,
                                icon: const Icon(
                                  Icons.delete_outline_rounded,
                                  color: Colors.redAccent,
                                ),
                                onPressed:
                                    _busy ? null : () => _deleteBackup(file),
                              ),
                              FilledButton.tonal(
                                onPressed: (canMc && !_busy)
                                    ? () => _confirmAndRestore(provider, file)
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
          ),
        ),
      ),
    );
  }
}
