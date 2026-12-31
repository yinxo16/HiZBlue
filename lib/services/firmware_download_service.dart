import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'esp32_usb_flasher.dart';
import 'sha256_digest.dart';

/// Estrategia de descarga de firmwares HW1 en la carpeta `data`.
enum FirmwareDownloadMode {
  /// Descarga los 22 firmwares + 3 archivos base (~13 MB) al iniciar la app.
  all,

  /// Descarga solo los 3 archivos base + el firmware de la consola elegida (~640 KB).
  selectedOnly,
}

/// Metadatos de un archivo de firmware dentro de `manifest.json`.
class FirmwareFileMeta {
  const FirmwareFileMeta({
    required this.size,
    required this.sha256,
  });

  final int size;
  final String sha256;

  factory FirmwareFileMeta.fromJson(Map<String, dynamic> json) {
    return FirmwareFileMeta(
      size: (json['size'] as num?)?.toInt() ?? 0,
      sha256: (json['sha256'] as String?) ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
        'size': size,
        'sha256': sha256,
      };
}

/// Manifiesto remoto/local de firmwares BlueRetro HW1 (`firmwares/hw1/manifest.json`).
class FirmwareManifest {
  const FirmwareManifest({
    required this.version,
    required this.files,
  });

  final String version;
  final Map<String, FirmwareFileMeta> files;

  factory FirmwareManifest.fromJson(Map<String, dynamic> json) {
    final rawFiles = json['files'] as Map<String, dynamic>? ?? const {};
    final parsed = <String, FirmwareFileMeta>{};
    for (final entry in rawFiles.entries) {
      if (entry.value is Map<String, dynamic>) {
        parsed[entry.key] =
            FirmwareFileMeta.fromJson(entry.value as Map<String, dynamic>);
      }
    }
    return FirmwareManifest(
      version: (json['version'] as String?) ?? '0.0.0',
      files: parsed,
    );
  }

  Map<String, dynamic> toJson() => {
        'version': version,
        'files': files.map((k, v) => MapEntry(k, v.toJson())),
      };

  /// Indica si [remote] contiene una versión más nueva o hashes distintos.
  bool needsFullRefreshFrom(FirmwareManifest remote) {
    if (version != remote.version) return true;
    if (files.length != remote.files.length) return true;
    for (final entry in remote.files.entries) {
      final local = files[entry.key];
      if (local == null ||
          local.sha256 != entry.value.sha256 ||
          local.size != entry.value.size) {
        return true;
      }
    }
    return false;
  }
}

/// Servicio encargado de descargar, validar (SHA-256) y mantener actualizados
/// los 22 firmwares HW1 (+ bootloader, tabla de particiones y OTA data) dentro
/// de la carpeta `data` de la app (`/data/user/0/<package>/files/firmwares/hw1/`).
class FirmwareDownloadService extends ChangeNotifier {
  FirmwareDownloadService({
    this.repoOwner = 'yinxo16',
    this.repoName = 'HiZBlue',
    this.branch = 'main',
    Future<Directory> Function()? directoryResolver,
  }) : _directoryResolver = directoryResolver {
    _loadModePreference();
  }

  static const MethodChannel _storageChannel = MethodChannel('hizblue/storage');
  static const String _modePrefKey = 'hizblue_fw_download_mode_v1';

  final String repoOwner;
  final String repoName;
  final String branch;
  final Future<Directory> Function()? _directoryResolver;

  Directory? _firmwareDir;
  FirmwareManifest? _cachedManifest;
  FirmwareDownloadMode _downloadMode = FirmwareDownloadMode.all;
  bool _isSyncing = false;
  bool _isUpdatingFirmwares = false;
  int _downloadedCount = 0;
  int _totalCount = BlueRetroFirmwareBundle.allFileNames.length;
  String? _currentFileName;
  String? _localVersion;
  String? _errorMessage;
  bool _hasCompletedInitialCheck = false;

  FirmwareDownloadMode get downloadMode => _downloadMode;
  bool get isSyncing => _isSyncing;
  bool get isUpdatingFirmwares => _isUpdatingFirmwares;
  int get downloadedCount => _downloadedCount;
  int get totalCount => _totalCount;
  String? get currentFileName => _currentFileName;
  String? get localVersion => _localVersion;
  String? get errorMessage => _errorMessage;
  bool get isReady => _downloadedCount >= _totalCount && _totalCount > 0;
  double get progress =>
      _totalCount > 0 ? (_downloadedCount / _totalCount).clamp(0.0, 1.0) : 0.0;

  Uri get manifestUri => Uri.https(
        'raw.githubusercontent.com',
        '/$repoOwner/$repoName/$branch/firmwares/hw1/manifest.json',
      );

  Uri fileUri(String fileName) => Uri.https(
        'raw.githubusercontent.com',
        '/$repoOwner/$repoName/$branch/firmwares/hw1/$fileName',
      );

  Future<void> _loadModePreference() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_modePrefKey);
      if (raw == FirmwareDownloadMode.selectedOnly.name) {
        _downloadMode = FirmwareDownloadMode.selectedOnly;
        notifyListeners();
      }
    } catch (_) {}
  }

  Future<void> setDownloadMode(FirmwareDownloadMode mode) async {
    if (_downloadMode == mode) return;
    _downloadMode = mode;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_modePrefKey, mode.name);
    } catch (_) {}
    if (mode == FirmwareDownloadMode.all) {
      await syncFirmwares(force: true);
    }
  }

  /// Devuelve el directorio persistente `data` de la app para guardar firmwares.
  Future<Directory> getFirmwareDirectory() async {
    if (_firmwareDir != null) return _firmwareDir!;

    Directory baseDir;
    final resolver = _directoryResolver;
    if (resolver != null) {
      baseDir = await resolver();
    } else if (Platform.isAndroid) {
      try {
        final path = await _storageChannel.invokeMethod<String>('getFilesDir');
        if (path != null && path.isNotEmpty) {
          baseDir = Directory(path);
        } else {
          baseDir = Directory.systemTemp;
        }
      } catch (_) {
        baseDir = Directory.systemTemp;
      }
    } else {
      baseDir = Directory.systemTemp;
    }

    final dir = Directory('${baseDir.path}/firmwares/hw1');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    _firmwareDir = dir;
    return dir;
  }

  /// Sincroniza los firmwares al iniciar la app (o cuando el usuario lo solicita).
  ///
  /// - Valida cada binario con SHA-256 contra `manifest.json`.
  /// - Si hay una nueva versión en GitHub, borra los firmwares viejos y baja
  ///   los nuevos.
  /// - En modo `selectedOnly`, solo actualiza el manifiesto y los archivos
  ///   base/consola que se soliciten.
  Future<void> syncFirmwares({
    bool force = false,
    BlueRetroFirmwareTarget? onlyTarget,
  }) async {
    if (_isSyncing) return;
    if (_hasCompletedInitialCheck && !force && onlyTarget == null && isReady) {
      return;
    }

    _isSyncing = true;
    _isUpdatingFirmwares = false;
    _errorMessage = null;
    notifyListeners();

    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 12);

    try {
      await _loadModePreference();
      final dir = await getFirmwareDirectory();
      final localManifest = await _readLocalManifest(dir);
      _cachedManifest = localManifest;
      _localVersion = localManifest?.version;

      FirmwareManifest? remoteManifest;
      try {
        remoteManifest = await _fetchRemoteManifest(client);
      } catch (e) {
        final cached = await _countLocalBinaries(dir, localManifest);
        _downloadedCount = cached;
        _totalCount = BlueRetroFirmwareBundle.allFileNames.length;
        if (!isReady) {
          _errorMessage = '$e';
        }
        return;
      }

      final allExpected = remoteManifest.files.isNotEmpty
          ? remoteManifest.files
          : <String, FirmwareFileMeta>{
              for (final name in BlueRetroFirmwareBundle.allFileNames)
                name: const FirmwareFileMeta(size: 0, sha256: ''),
            };

      final hasUpdate = localManifest != null &&
          localManifest.needsFullRefreshFrom(remoteManifest);

      if (hasUpdate) {
        _isUpdatingFirmwares = true;
        _downloadedCount = 0;
        notifyListeners();
        await _wipeLocalFirmwares(dir);
      }

      _cachedManifest = remoteManifest;

      // Elegir qué archivos descargar según modo o target explícito.
      final Map<String, FirmwareFileMeta> scopeFiles;
      if (onlyTarget != null) {
        final names = BlueRetroFirmwareBundle.fullFlashSegmentsFor(onlyTarget)
            .map((s) => s.fileName)
            .toSet();
        scopeFiles = {
          for (final n in names)
            n: allExpected[n] ?? const FirmwareFileMeta(size: 0, sha256: ''),
        };
      } else if (_downloadMode == FirmwareDownloadMode.selectedOnly) {
        // Solo guardar manifest.json y los 3 archivos base; cada consola se baja al elegirla.
        final commonNames = BlueRetroFirmwareBundle.commonSegments
            .map((s) => s.fileName)
            .toSet();
        scopeFiles = {
          for (final n in commonNames)
            n: allExpected[n] ?? const FirmwareFileMeta(size: 0, sha256: ''),
        };
      } else {
        scopeFiles = allExpected;
      }

      _totalCount = scopeFiles.length;

      final missing = <String>[];
      var alreadyPresent = 0;
      for (final entry in scopeFiles.entries) {
        final file = File('${dir.path}/${entry.key}');
        if (await _isFileValid(file, entry.value)) {
          alreadyPresent++;
        } else {
          missing.add(entry.key);
        }
      }

      _downloadedCount = alreadyPresent;
      notifyListeners();

      if (missing.isEmpty) {
        await _writeLocalManifest(dir, remoteManifest);
        _localVersion = remoteManifest.version;
        _hasCompletedInitialCheck = true;
        return;
      }

      for (final fileName in missing) {
        _currentFileName = fileName;
        notifyListeners();
        await _downloadSingleFile(
          client,
          dir,
          fileName,
          expectedMeta: scopeFiles[fileName],
        );
        _downloadedCount++;
        notifyListeners();
      }

      await _writeLocalManifest(dir, remoteManifest);
      _localVersion = remoteManifest.version;
      _currentFileName = null;
      _hasCompletedInitialCheck = true;
    } catch (e) {
      _errorMessage = '$e';
    } finally {
      client.close(force: true);
      _isSyncing = false;
      _isUpdatingFirmwares = false;
      _currentFileName = null;
      notifyListeners();
    }
  }

  /// Carga un binario desde la carpeta `data` local verificando su SHA-256;
  /// si falta o está corrupto, lo descarga automáticamente y lo verifica.
  Future<Uint8List> loadFirmwareBytes(String fileName) async {
    final dir = await getFirmwareDirectory();
    _cachedManifest ??= await _readLocalManifest(dir);
    final expectedMeta = _cachedManifest?.files[fileName];
    final file = File('${dir.path}/$fileName');

    if (await _isFileValid(file, expectedMeta)) {
      return await file.readAsBytes();
    }

    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 12);
    try {
      await _downloadSingleFile(
        client,
        dir,
        fileName,
        expectedMeta: expectedMeta,
      );
      return await file.readAsBytes();
    } finally {
      client.close(force: true);
    }
  }

  /// Devuelve el tamaño en bytes del archivo descargado en `data`, o `null`.
  Future<int?> getLocalFileSize(String fileName) async {
    final dir = await getFirmwareDirectory();
    final file = File('${dir.path}/$fileName');
    if (await file.exists()) {
      final len = await file.length();
      return len > 0 ? len : null;
    }
    return null;
  }

  Future<bool> _isFileValid(File file, FirmwareFileMeta? meta) async {
    if (!await file.exists()) return false;
    final len = await file.length();
    if (len <= 0) return false;
    if (meta != null && meta.size > 0 && len != meta.size) {
      return false;
    }
    if (meta != null && meta.sha256.isNotEmpty) {
      final bytes = await file.readAsBytes();
      final actualHash = Sha256Digest.hex(bytes);
      return actualHash == meta.sha256.toLowerCase();
    }
    return true;
  }

  Future<FirmwareManifest?> _readLocalManifest(Directory dir) async {
    final file = File('${dir.path}/manifest.json');
    if (!await file.exists()) return null;
    try {
      final raw = await file.readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return FirmwareManifest.fromJson(decoded);
      }
    } catch (_) {}
    return null;
  }

  Future<void> _writeLocalManifest(
    Directory dir,
    FirmwareManifest manifest,
  ) async {
    final file = File('${dir.path}/manifest.json');
    await file.writeAsString(jsonEncode(manifest.toJson()));
  }

  Future<void> _wipeLocalFirmwares(Directory dir) async {
    if (!await dir.exists()) return;
    await for (final entity in dir.list()) {
      if (entity is File) {
        try {
          await entity.delete();
        } catch (_) {}
      }
    }
  }

  Future<int> _countLocalBinaries(
    Directory dir,
    FirmwareManifest? manifest,
  ) async {
    var count = 0;
    final names = manifest != null && manifest.files.isNotEmpty
        ? manifest.files.keys
        : BlueRetroFirmwareBundle.allFileNames;
    for (final name in names) {
      final file = File('${dir.path}/$name');
      if (await file.exists() && await file.length() > 0) {
        count++;
      }
    }
    return count;
  }

  Future<FirmwareManifest> _fetchRemoteManifest(HttpClient client) async {
    final req = await client.getUrl(manifestUri);
    req.headers.set(HttpHeaders.userAgentHeader, 'HiZBlue-App');
    req.headers.set(HttpHeaders.cacheControlHeader, 'no-cache');
    final res = await req.close().timeout(const Duration(seconds: 15));
    if (res.statusCode != HttpStatus.ok) {
      throw HttpException(
        'HTTP ${res.statusCode} al descargar manifest.json',
        uri: manifestUri,
      );
    }
    final body = await res.transform(utf8.decoder).join();
    final json = jsonDecode(body);
    if (json is! Map<String, dynamic>) {
      throw const FormatException('manifest.json inválido');
    }
    return FirmwareManifest.fromJson(json);
  }

  Future<void> _downloadSingleFile(
    HttpClient client,
    Directory dir,
    String fileName, {
    FirmwareFileMeta? expectedMeta,
  }) async {
    final uri = fileUri(fileName);
    final req = await client.getUrl(uri);
    req.headers.set(HttpHeaders.userAgentHeader, 'HiZBlue-App');
    final res = await req.close().timeout(const Duration(seconds: 45));
    if (res.statusCode != HttpStatus.ok) {
      throw HttpException(
        'HTTP ${res.statusCode} al descargar $fileName',
        uri: uri,
      );
    }

    final builder = BytesBuilder(copy: false);
    await for (final chunk in res) {
      builder.add(chunk);
    }
    final bytes = builder.takeBytes();

    if (expectedMeta != null &&
        expectedMeta.size > 0 &&
        bytes.length != expectedMeta.size) {
      throw FormatException(
        'Tamaño inválido para $fileName (${bytes.length} != ${expectedMeta.size})',
      );
    }

    if (expectedMeta != null && expectedMeta.sha256.isNotEmpty) {
      final actualHash = Sha256Digest.hex(bytes);
      if (actualHash != expectedMeta.sha256.toLowerCase()) {
        throw FormatException(
          'SHA-256 inválido para $fileName (descarga corrupta; intenta de nuevo)',
        );
      }
    }

    final tmpFile = File('${dir.path}/$fileName.part');
    final finalFile = File('${dir.path}/$fileName');
    await tmpFile.writeAsBytes(bytes, flush: true);
    if (await finalFile.exists()) {
      await finalFile.delete();
    }
    await tmpFile.rename(finalFile.path);
  }
}
