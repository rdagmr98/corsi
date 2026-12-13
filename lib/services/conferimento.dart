import '../models/user_models.dart';

/// Dati del modulo MTOE-IS-03 (conferimento dell'abilitazione all'insegnamento)
/// per un istruttore. La stampa è `PdfExportService.conferimentoSpec`.
class ConferimentoData {
  final String nome;
  final String cognome;
  final String? mamlNumber;
  final List<String>? qualifications;
  final List<String> theoryCodes;
  final List<String> practiceCodes;

  const ConferimentoData({
    required this.nome,
    required this.cognome,
    this.mamlNumber,
    this.qualifications,
    required this.theoryCodes,
    required this.practiceCodes,
  });

  /// [theoryCodes]/[practiceCodes] = materie ASSEGNATE dall'AM, sottoinsieme
  /// di quelle insegnabili ([teachable] sulle griglie AMC).
  factory ConferimentoData.fromUser(
    AppUser user, {
    required List<String> theoryCodes,
    required List<String> practiceCodes,
  }) =>
      ConferimentoData(
        nome: user.nome,
        cognome: user.cognome,
        mamlNumber: user.mamlNumber,
        qualifications: user.qualifications,
        theoryCodes: theoryCodes,
        practiceCodes: practiceCodes,
      );

  /// Codici della griglia AMC che [uid] può insegnare, ordinati.
  static List<String> teachable(Map<String, List<String>> grid, String uid) =>
      [
        for (final e in grid.entries)
          if (e.value.contains(uid)) e.key,
      ]..sort(Conferimento.compareCode);
}

class Conferimento {
  static const defaultTm = 'IL TRAINING MANAGER';
  static const defaultAm = "L'ACCOUNTABLE MANAGER";

  static const Map<String, String> moduleNames = {
    '1': 'Mathematics',
    '2': 'Physics',
    '3': 'Electrical Fundamentals',
    '4': 'Electronic Fundamentals',
    '5': 'Digital Technique/Electronic Instrument System',
    '6': 'Materials And Hardware',
    '7': 'Maintenance Practices',
    '8': 'Basic Aerodynamics',
    '9': 'Human Factor',
    '10': 'Aviation Legislation',
    '11A': 'Turbine Aeroplane Aerodynamics, Structures and Systems',
    '11B': 'Piston Aeroplane Aerodynamics, Structures and Systems',
    '12': 'Helicopter Aerodynamics, Structure and Systems',
    '13': 'Aircraft Aerodynamics, Structures and Systems',
    '14': 'Propulsion',
    '15': 'Gas Turbine Engine',
    '16': 'Piston Engine',
    '17': 'Propeller',
    '50': 'Principles of Armament',
    '51': 'Weapons Systems',
    '53': 'Surveillance and Electronic Warfare',
    '54': 'Crew Safety',
    '55': 'Military Communication Systems',
  };

  /// Ordinamento numerico corretto: 1.1 < 1.2 < ... < 5.4 < 5.12 < 11A.1 < 11B.1 < 12.1.
  static int compareCode(String a, String b) {
    final pa = _parseCode(a);
    final pb = _parseCode(b);
    if (pa.$1 != pb.$1) return pa.$1.compareTo(pb.$1);
    if (pa.$2 != pb.$2) return pa.$2.compareTo(pb.$2);
    if (pa.$3 != pb.$3) return pa.$3.compareTo(pb.$3);
    return a.compareTo(b);
  }

  static (int, String, int) _parseCode(String code) {
    final parts = code.split('.');
    final m = RegExp(r'^(\d+)([A-Za-z]?)$').firstMatch(parts[0].trim());
    return (
      m != null ? (int.tryParse(m.group(1)!) ?? 0) : 0,
      m?.group(2)?.toUpperCase() ?? '',
      parts.length > 1 ? (int.tryParse(parts[1].trim()) ?? 0) : 0,
    );
  }

  /// «Nome COGNOME». Niente grado nell'app.
  static String formatName(ConferimentoData d) => [
        if (d.nome.trim().isNotEmpty) d.nome.trim(),
        if (d.cognome.trim().isNotEmpty) d.cognome.trim().toUpperCase(),
      ].join(' ');

  static String formatQualifica(List<String>? qualifications) {
    final q = {
      for (final s in qualifications ?? const <String>[])
        if (s.trim().isNotEmpty) s.trim().toLowerCase(),
    }..remove('solo_teoria');
    if (q.length == 1 && q.contains('sv')) return 'Istruttore SV';
    const base = 'Tecnico Istruttore militare di materie tecnico aeronautiche (TI)';
    return q.contains('nam') ? '$base e Istruttore NAM' : base;
  }

  /// Codici raggruppati per modulo («5.12» → «5»), ordinati.
  static Map<String, List<String>> byModule(List<String> codes) {
    final byMod = <String, List<String>>{};
    for (final raw in codes) {
      final c = raw.trim();
      if (c.isEmpty) continue;
      byMod.putIfAbsent(c.split('.').first.toUpperCase(), () => []).add(c);
    }
    for (final l in byMod.values) {
      l.sort(compareCode);
    }
    return byMod;
  }
}
