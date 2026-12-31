import 'dart:convert';

import 'package:blueretro_controller/models/blueretro_config.dart';
import 'package:blueretro_controller/models/game_presets.dart';
import 'package:blueretro_controller/services/firmware_download_service.dart';
import 'package:blueretro_controller/services/sha256_digest.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Sha256Digest', () {
    test('matches official NIST SHA-256 vectors', () {
      expect(
        Sha256Digest.hex(utf8.encode('')),
        'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
      );
      expect(
        Sha256Digest.hex(utf8.encode('abc')),
        'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
      );
      expect(
        Sha256Digest.hex(
          utf8.encode(
            'abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq',
          ),
        ),
        '248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1',
      );
    });
  });

  group('FirmwareManifest', () {
    test('detects version or sha256 changes for auto-refresh', () {
      const m1 = FirmwareManifest(
        version: '1.5.1',
        files: {
          'bootloader.bin': FirmwareFileMeta(size: 100, sha256: 'aaa'),
        },
      );
      const mSame = FirmwareManifest(
        version: '1.5.1',
        files: {
          'bootloader.bin': FirmwareFileMeta(size: 100, sha256: 'aaa'),
        },
      );
      const mNewVer = FirmwareManifest(
        version: '1.7.0',
        files: {
          'bootloader.bin': FirmwareFileMeta(size: 100, sha256: 'aaa'),
        },
      );
      const mNewHash = FirmwareManifest(
        version: '1.5.1',
        files: {
          'bootloader.bin': FirmwareFileMeta(size: 100, sha256: 'bbb'),
        },
      );

      expect(m1.needsFullRefreshFrom(mSame), isFalse);
      expect(m1.needsFullRefreshFrom(mNewVer), isTrue);
      expect(m1.needsFullRefreshFrom(mNewHash), isTrue);
    });
  });

  group('GameControllerPreset', () {
    test('applies Super Mario Sunshine 2-stage GC triggers cleanly', () {
      final sunshine = GameControllerPreset.presets
          .firstWhere((p) => p.id == 'mario_sunshine');
      final res = sunshine.applyTo(
        portIndex: 0,
        currentOutput: const BlueRetroOutputConfig(),
        currentInput: BlueRetroInputConfig.defaultForPort(0),
      );
      expect(res.output.accMode, BrAccessoryMode.rumble);
      final rightTrig = res.input.getGcTriggerSettings(isRight: true);
      expect(rightTrig.mode, GcTriggerMode.dualStageOnTrigger);
      expect(rightTrig.clickThresholdPct, 90);
    });
  });
}
