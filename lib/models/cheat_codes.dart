import 'blueretro_config.dart';

/// Entrada de truco por secuencia de botones (Button-Code Cheat / Macro).
class ButtonCheatCode {
  const ButtonCheatCode({
    required this.id,
    required this.game,
    required this.console,
    required this.titleEs,
    required this.titleEn,
    required this.effectEs,
    required this.effectEn,
    required this.steps,
    this.isCustom = false,
  });

  final String id;
  final String game;
  final String console; // 'N64', 'GC', 'PS1/PS2', 'SNES/NES', 'Universal'
  final String titleEs;
  final String titleEn;
  final String effectEs;
  final String effectEn;
  final List<String> steps; // Secuencia visual de botones (ej. ['↑','↑','↓','↓',...])
  final bool isCustom;

  String title(bool isEnglish) => isEnglish ? titleEn : titleEs;
  String effect(bool isEnglish) => isEnglish ? effectEn : effectEs;

  Map<String, dynamic> toJson() => {
        'id': id,
        'game': game,
        'console': console,
        'titleEs': titleEs,
        'titleEn': titleEn,
        'effectEs': effectEs,
        'effectEn': effectEn,
        'steps': steps,
        'isCustom': isCustom,
      };

  factory ButtonCheatCode.fromJson(Map<String, dynamic> json) {
    return ButtonCheatCode(
      id: (json['id'] as String?) ?? '',
      game: (json['game'] as String?) ?? 'Custom',
      console: (json['console'] as String?) ?? 'Universal',
      titleEs: (json['titleEs'] as String?) ?? '',
      titleEn: (json['titleEn'] as String?) ?? '',
      effectEs: (json['effectEs'] as String?) ?? '',
      effectEn: (json['effectEn'] as String?) ?? '',
      steps: ((json['steps'] as List<dynamic>?) ?? const [])
          .map((e) => '$e')
          .toList(),
      isCustom: (json['isCustom'] as bool?) ?? true,
    );
  }

  static const List<ButtonCheatCode> builtIn = <ButtonCheatCode>[
    ButtonCheatCode(
      id: 'konami_code',
      game: 'Contra / Gradius / Konami',
      console: 'Universal',
      titleEs: 'Código Konami clásico',
      titleEn: 'Classic Konami Code',
      effectEs: '30 vidas / power-ups en juegos clásicos de Konami',
      effectEn: '30 lives / power-ups in classic Konami games',
      steps: ['↑', '↑', '↓', '↓', '←', '→', '←', '→', 'B', 'A', 'Start'],
    ),
    ButtonCheatCode(
      id: 'gta_sa_health',
      game: 'GTA: San Andreas',
      console: 'PS1/PS2',
      titleEs: 'Salud, Blindaje y \$250,000',
      titleEn: 'Full Health, Armor & \$250,000',
      effectEs: 'Restaura vida, chaleco, repara el coche y suma dinero',
      effectEn: 'Restores health, armor, repairs vehicle, and adds cash',
      steps: ['R1', 'R2', 'L1', '✕', '←', '↓', '→', '↑', '←', '↓', '→', '↑'],
    ),
    ButtonCheatCode(
      id: 'gta_sa_weapons1',
      game: 'GTA: San Andreas',
      console: 'PS1/PS2',
      titleEs: 'Pack de armas #1',
      titleEn: 'Weapon Set #1',
      effectEs: 'Desbloquea set completo de armas clásicas',
      effectEn: 'Unlocks full classic weapon set',
      steps: ['R1', 'R2', 'L1', 'R2', '←', '↓', '→', '↑', '←', '↓', '→', '↑'],
    ),
    ButtonCheatCode(
      id: 'gta_sa_wanted_clear',
      game: 'GTA: San Andreas',
      console: 'PS1/PS2',
      titleEs: 'Quitar nivel de búsqueda',
      titleEn: 'Clear Wanted Level',
      effectEs: 'Elimina las estrellas de la policía al instante',
      effectEn: 'Clears police wanted stars immediately',
      steps: ['R1', 'R1', '○', 'R2', '↑', '↓', '↑', '↓', '↑', '↓'],
    ),
    ButtonCheatCode(
      id: 'mk_blood',
      game: 'Mortal Kombat (Genesis / SNES)',
      console: 'SNES/NES',
      titleEs: 'Modo Sangre / Menú de Trucos',
      titleEn: 'Blood Mode / Cheat Menu',
      effectEs: 'Activa sangre o menú oculto en pantalla de título',
      effectEn: 'Enables blood mode or hidden menu on title screen',
      steps: ['A', 'B', 'A', 'C', 'A', 'B', 'B'],
    ),
    ButtonCheatCode(
      id: 'goldeneye_all_guns',
      game: 'GoldenEye 007',
      console: 'N64',
      titleEs: 'Todas las armas (en pausa/misión)',
      titleEn: 'All Guns (in-mission)',
      effectEs: 'Otorga todas las armas disponibles en la misión actual',
      effectEn: 'Grants all weapons in the current mission',
      steps: [
        'L+R+↓',
        'L+C-→',
        'L+C-←',
        'L+R+C-↓',
        'L+↓',
        'R+C-↑',
        'L+R+C-→',
        'R+←',
        'L+↓',
        'L+C-↓',
      ],
    ),
    ButtonCheatCode(
      id: 'thps_special',
      game: 'Tony Hawk\'s Pro Skater 2',
      console: 'PS1/PS2',
      titleEs: 'Modo Especial siempre lleno (Pausa + L1)',
      titleEn: 'Always Full Special Meter (Pause + L1)',
      effectEs: 'Mantén L1 en pausa y presiona la secuencia',
      effectEn: 'Hold L1 on pause menu and enter sequence',
      steps: ['✕', '△', '○', '↓', '↑', '→'],
    ),
    ButtonCheatCode(
      id: 're2_ammo',
      game: 'Resident Evil 2',
      console: 'PS1/PS2',
      titleEs: 'Munición infinita (Menú Key Config)',
      titleEn: 'Infinite Ammo (Key Config Menu)',
      effectEs: 'En Key Config: ↑×4, →×4, L1, R1, L1, R1, R2',
      effectEn: 'In Key Config: ↑×4, →×4, L1, R1, L1, R1, R2',
      steps: ['↑', '↑', '↑', '↑', '→', '→', '→', '→', 'L1', 'R1', 'L1', 'R1', 'R2'],
    ),
    ButtonCheatCode(
      id: 'sonic_level_select',
      game: 'Sonic the Hedgehog',
      console: 'SNES/NES',
      titleEs: 'Selector de niveles',
      titleEn: 'Level Select',
      effectEs: 'En la pantalla de título antes de presionar Start',
      effectEn: 'Enter on the title screen before pressing Start',
      steps: ['↑', '↓', '←', '→', 'A+Start'],
    ),
  ];
}

/// Plantilla de Turbo rápido o Auto-Hold que se aplica directamente al
/// `in_cfg` del ESP32 vía BLE (funciona en cualquier firmware BlueRetro HW1).
class ComboTurboPreset {
  const ComboTurboPreset({
    required this.id,
    required this.nameEs,
    required this.nameEn,
    required this.descEs,
    required this.descEn,
    required this.srcBtn,
    required this.dstBtn,
    required this.turboLevel,
  });

  final String id;
  final String nameEs;
  final String nameEn;
  final String descEs;
  final String descEn;
  final int srcBtn;
  final int dstBtn;
  final int turboLevel; // 1..15

  String name(bool isEnglish) => isEnglish ? nameEn : nameEs;
  String desc(bool isEnglish) => isEnglish ? descEn : descEs;

  /// Aplica el turbo sobre la regla correspondiente en [input].
  BlueRetroInputConfig applyTo(BlueRetroInputConfig input, int portIndex) {
    final list = List<BlueRetroMapEntry>.from(input.mappings);
    var updated = false;
    for (var i = 0; i < list.length; i++) {
      if (list[i].srcBtn == srcBtn && list[i].dstBtn == dstBtn) {
        list[i] = list[i].copyWith(turbo: turboLevel);
        updated = true;
      }
    }
    if (!updated) {
      list.add(
        BlueRetroMapEntry(
          srcBtn: srcBtn,
          dstBtn: dstBtn,
          dstId: portIndex,
          percMax: 100,
          percThreshold: 50,
          percDeadzone: 135,
          turbo: turboLevel,
        ),
      );
    }
    return input.copyWith(mappings: list);
  }

  static const List<ComboTurboPreset> presets = <ComboTurboPreset>[
    ComboTurboPreset(
      id: 'turbo_a_fast',
      nameEs: 'Turbo Rápido en Botón A / ✕',
      nameEn: 'Fast Turbo on A / Cross Button',
      descEs: 'Disparo automático rápido (Nivel 8) al mantener A / Cruz',
      descEn: 'Fast auto-fire (Level 8) while holding A / Cross',
      srcBtn: BrPadBtn.rbDown,
      dstBtn: BrPadBtn.rbDown,
      turboLevel: 8,
    ),
    ComboTurboPreset(
      id: 'turbo_b_fast',
      nameEs: 'Turbo Rápido en Botón B / ○',
      nameEn: 'Fast Turbo on B / Circle Button',
      descEs: 'Disparo automático rápido (Nivel 8) al mantener B / Círculo',
      descEn: 'Fast auto-fire (Level 8) while holding B / Circle',
      srcBtn: BrPadBtn.rbRight,
      dstBtn: BrPadBtn.rbRight,
      turboLevel: 8,
    ),
    ComboTurboPreset(
      id: 'turbo_z_n64',
      nameEs: 'Disparo Rápido en Gatillo Z / L2',
      nameEn: 'Rapid Fire on Z / L2 Trigger',
      descEs: 'Ideal para shooters en N64 / PS1 (Turbo Nivel 10 en L2/LT)',
      descEn: 'Great for N64 / PS1 shooters (Turbo Level 10 on L2/LT)',
      srcBtn: BrPadBtn.lm,
      dstBtn: BrPadBtn.lm,
      turboLevel: 10,
    ),
    ComboTurboPreset(
      id: 'turbo_x_smash',
      nameEs: 'Mashing Ultra Rápido (X / □)',
      nameEn: 'Ultra-Fast Mashing (X / Square)',
      descEs: 'Turbo Nivel 12 para minijuegos de Mario Party o juegos de pelea',
      descEn: 'Turbo Level 12 for Mario Party minigames or fighting games',
      srcBtn: BrPadBtn.rbLeft,
      dstBtn: BrPadBtn.rbLeft,
      turboLevel: 12,
    ),
  ];
}
