import 'blueretro_config.dart';

/// Plantilla de 1 toque para configurar botones, zona muerta, accesorio y
/// gatillos de 2 etapas para juegos populares de N64, GameCube y PS1/PS2.
class GameControllerPreset {
  const GameControllerPreset({
    required this.id,
    required this.nameEs,
    required this.nameEn,
    required this.subtitleEs,
    required this.subtitleEn,
    required this.consoleType,
    required this.accMode,
    required this.devMode,
    required this.leftDeadzoneRaw,
    required this.leftMaxPct,
    required this.rightDeadzoneRaw,
    this.gcTriggerMode,
    this.gcSoftMaxPct = 100,
    this.gcClickThresholdPct = 90,
  });

  final String id;
  final String nameEs;
  final String nameEn;
  final String subtitleEs;
  final String subtitleEn;
  final EditorConsoleType consoleType;
  final BrAccessoryMode accMode;
  final BrDeviceMode devMode;
  final int leftDeadzoneRaw; // 0..255 (0.1% steps)
  final int leftMaxPct;
  final int rightDeadzoneRaw;
  final GcTriggerMode? gcTriggerMode;
  final int gcSoftMaxPct;
  final int gcClickThresholdPct;

  String name(bool isEnglish) => isEnglish ? nameEn : nameEs;
  String subtitle(bool isEnglish) => isEnglish ? subtitleEn : subtitleEs;

  /// Aplica esta plantilla sobre [input] y devuelve la configuración lista.
  ({BlueRetroOutputConfig output, BlueRetroInputConfig input}) applyTo({
    required int portIndex,
    required BlueRetroOutputConfig currentOutput,
    required BlueRetroInputConfig currentInput,
  }) {
    var nextInput = currentInput.applyStickSettings(
      portIndex: portIndex,
      isLeft: true,
      deadzoneRaw: leftDeadzoneRaw,
      maxPct: leftMaxPct,
      scalingMode: BrScalingMode.linear,
      invertX: false,
      invertY: false,
    );
    nextInput = nextInput.applyStickSettings(
      portIndex: portIndex,
      isLeft: false,
      deadzoneRaw: rightDeadzoneRaw,
      maxPct: 100,
      scalingMode: BrScalingMode.linear,
      invertX: false,
      invertY: false,
    );
    if (gcTriggerMode != null) {
      nextInput = nextInput.applyGcTriggerSettings(
        portIndex: portIndex,
        isRight: true,
        mode: gcTriggerMode!,
        softMaxPct: gcSoftMaxPct,
        clickThresholdPct: gcClickThresholdPct,
      );
      nextInput = nextInput.applyGcTriggerSettings(
        portIndex: portIndex,
        isRight: false,
        mode: gcTriggerMode!,
        softMaxPct: gcSoftMaxPct,
        clickThresholdPct: gcClickThresholdPct,
      );
    }

    return (
      output: currentOutput.copyWith(accMode: accMode, devMode: devMode),
      input: nextInput,
    );
  }

  static const List<GameControllerPreset> presets = <GameControllerPreset>[
    GameControllerPreset(
      id: 'mario_sunshine',
      nameEs: 'Super Mario Sunshine (GC)',
      nameEn: 'Super Mario Sunshine (GC)',
      subtitleEs: 'Gatillos R/L 2 etapas (90% Click), Rumble ON, anti-drift 15%',
      subtitleEn: '2-stage R/L triggers (90% Click), Rumble ON, 15% anti-drift',
      consoleType: EditorConsoleType.gamecube,
      accMode: BrAccessoryMode.rumble,
      devMode: BrDeviceMode.gamePad,
      leftDeadzoneRaw: 150,
      leftMaxPct: 100,
      rightDeadzoneRaw: 150,
      gcTriggerMode: GcTriggerMode.dualStageOnTrigger,
      gcSoftMaxPct: 100,
      gcClickThresholdPct: 90,
    ),
    GameControllerPreset(
      id: 'smash_melee',
      nameEs: 'Super Smash Bros. Melee (GC)',
      nameEn: 'Super Smash Bros. Melee (GC)',
      subtitleEs: 'Escudo suave + Click rápido (85%), stick ágil 110%, Rumble ON',
      subtitleEn: 'Light shield + fast Click (85%), snappy 110% stick, Rumble ON',
      consoleType: EditorConsoleType.gamecube,
      accMode: BrAccessoryMode.rumble,
      devMode: BrDeviceMode.gamePad,
      leftDeadzoneRaw: 120,
      leftMaxPct: 110,
      rightDeadzoneRaw: 135,
      gcTriggerMode: GcTriggerMode.dualStageOnTrigger,
      gcSoftMaxPct: 85,
      gcClickThresholdPct: 85,
    ),
    GameControllerPreset(
      id: 'zelda_n64',
      nameEs: 'Zelda Ocarina / Majora (N64)',
      nameEn: 'Zelda Ocarina / Majora (N64)',
      subtitleEs: 'Rumble Pak ON, anti-drift Xbox 15%, botones C en stick derecho',
      subtitleEn: 'Rumble Pak ON, 15% Xbox anti-drift, C-buttons on right stick',
      consoleType: EditorConsoleType.n64,
      accMode: BrAccessoryMode.rumble,
      devMode: BrDeviceMode.gamePad,
      leftDeadzoneRaw: 150,
      leftMaxPct: 100,
      rightDeadzoneRaw: 150,
    ),
    GameControllerPreset(
      id: 'goldeneye_n64',
      nameEs: 'GoldenEye 007 / Perfect Dark (N64)',
      nameEn: 'GoldenEye 007 / Perfect Dark (N64)',
      subtitleEs: 'Rumble Pak ON, precisión 105%, zona muerta 14%',
      subtitleEn: 'Rumble Pak ON, 105% precision range, 14% deadzone',
      consoleType: EditorConsoleType.n64,
      accMode: BrAccessoryMode.rumble,
      devMode: BrDeviceMode.gamePad,
      leftDeadzoneRaw: 140,
      leftMaxPct: 105,
      rightDeadzoneRaw: 140,
    ),
    GameControllerPreset(
      id: 'mariokart_64',
      nameEs: 'Mario Kart 64 (N64)',
      nameEn: 'Mario Kart 64 (N64)',
      subtitleEs: 'Controller Pak (Memoria para Ghosts), anti-drift 15%',
      subtitleEn: 'Controller Pak (Memory for Ghosts), 15% anti-drift',
      consoleType: EditorConsoleType.n64,
      accMode: BrAccessoryMode.memory,
      devMode: BrDeviceMode.gamePad,
      leftDeadzoneRaw: 150,
      leftMaxPct: 100,
      rightDeadzoneRaw: 150,
    ),
    GameControllerPreset(
      id: 'ps_dualshock',
      nameEs: 'PS1 / PS2 DualShock Estándar',
      nameEn: 'PS1 / PS2 DualShock Standard',
      subtitleEs: 'Vibración DualShock ON, sticks calibrados al 14% anti-drift',
      subtitleEn: 'DualShock Rumble ON, sticks calibrated with 14% anti-drift',
      consoleType: EditorConsoleType.playstation,
      accMode: BrAccessoryMode.rumble,
      devMode: BrDeviceMode.gamePad,
      leftDeadzoneRaw: 140,
      leftMaxPct: 100,
      rightDeadzoneRaw: 140,
    ),
  ];
}
