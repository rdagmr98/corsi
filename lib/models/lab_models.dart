enum LabCategory {
  attrezzo('attrezzo', 'Attrezzo', 'Attrezzi', false),
  strumento('strumento', 'Strumento', 'Strumenti', false),
  componente('componente', 'Componente', 'Componenti', false),
  consumabile('consumabile', 'Consumabile', 'Consumabili', true);

  const LabCategory(this.value, this.label, this.pluralLabel, this.isConsumable);

  final String value;
  final String label;
  final String pluralLabel;
  final bool isConsumable;

  bool get isReusable => !isConsumable;

  String get groupLabel => switch (this) {
        LabCategory.componente => 'Componenti, mockup e simulacri',
        _ => pluralLabel,
      };

  static LabCategory fromString(String? s) => switch (s) {
        'strumento' => LabCategory.strumento,
        'componente' => LabCategory.componente,
        'consumabile' => LabCategory.consumabile,
        _ => LabCategory.attrezzo,
      };
}

String fmtLabNum(double v) {
  final r = roundLabQty(v);
  if (r == r.roundToDouble()) return r.toInt().toString();
  final fixed = r.toStringAsFixed(4).replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
  return fixed.replaceAll('.', ',');
}

double roundLabQty(double v) => double.parse(v.toStringAsFixed(4));

dynamic _jsonNum(double v) {
  final r = roundLabQty(v);
  return r == r.roundToDouble() ? r.toInt() : r;
}

enum LabCalibrationStatus { none, ok, expiringSoon, expired }

class LabItem {
  static const Object _s = Object();
  static const Set<String> knownKeys = {
    'id',
    'nome',
    'categoria',
    'unita',
    'giacenza',
    'ubicazione',
    'note',
    'scortaMin',
    'taratura',
  };

  final String id;
  final String nome;
  final LabCategory categoria;
  final String unita;
  final double giacenza;
  final String ubicazione;
  final String note;
  final double? scortaMin;
  final String? taratura;
  final Map<String, dynamic> extra;

  const LabItem({
    required this.id,
    required this.nome,
    required this.categoria,
    this.unita = 'pz',
    this.giacenza = 0,
    this.ubicazione = '',
    this.note = '',
    this.scortaMin,
    this.taratura,
    this.extra = const {},
  });

  bool get isLowStock => scortaMin != null && giacenza < scortaMin!;

  DateTime? get taraturaDate {
    if (categoria != LabCategory.strumento) return null;
    final t = taratura?.trim() ?? '';
    if (t.isEmpty) return null;
    return DateTime.tryParse(t);
  }

  LabCalibrationStatus calibrationStatus([DateTime? now]) {
    final exp = taraturaDate;
    if (exp == null) return LabCalibrationStatus.none;
    final ref = now ?? DateTime.now();
    final todayUtc = DateTime.utc(ref.year, ref.month, ref.day);
    final expUtc = DateTime.utc(exp.year, exp.month, exp.day);
    final diff = expUtc.difference(todayUtc).inDays;
    if (diff < 0) return LabCalibrationStatus.expired;
    if (diff <= 30) return LabCalibrationStatus.expiringSoon;
    return LabCalibrationStatus.ok;
  }

  bool calibrationDue([DateTime? now]) {
    final st = calibrationStatus(now);
    return st == LabCalibrationStatus.expired ||
        st == LabCalibrationStatus.expiringSoon;
  }

  factory LabItem.fromJson(Map<String, dynamic> j) {
    final rawTar = (j['taratura'] as String?)?.trim();
    return LabItem(
      id: j['id'] as String? ?? '',
      nome: j['nome'] as String? ?? '',
      categoria: LabCategory.fromString(j['categoria'] as String?),
      unita: (j['unita'] as String?)?.trim().isNotEmpty == true
          ? (j['unita'] as String).trim()
          : 'pz',
      giacenza: (j['giacenza'] as num?)?.toDouble() ?? 0,
      ubicazione: j['ubicazione'] as String? ?? '',
      note: j['note'] as String? ?? '',
      scortaMin: (j['scortaMin'] as num?)?.toDouble(),
      taratura: (rawTar != null && rawTar.isNotEmpty) ? rawTar : null,
      extra: {
        for (final e in j.entries)
          if (!knownKeys.contains(e.key)) e.key: e.value,
      },
    );
  }

  Map<String, dynamic> toJson() => {
        ...extra,
        'id': id,
        'nome': nome,
        'categoria': categoria.value,
        'unita': unita,
        'giacenza': _jsonNum(giacenza),
        'ubicazione': ubicazione,
        'note': note,
        if (scortaMin != null) 'scortaMin': _jsonNum(scortaMin!),
        if (taratura != null && taratura!.trim().isNotEmpty)
          'taratura': taratura!.trim(),
      };

  LabItem copyWith({
    String? id,
    String? nome,
    LabCategory? categoria,
    String? unita,
    double? giacenza,
    String? ubicazione,
    String? note,
    Object? scortaMin = _s,
    Object? taratura = _s,
    Map<String, dynamic>? extra,
  }) =>
      LabItem(
        id: id ?? this.id,
        nome: nome ?? this.nome,
        categoria: categoria ?? this.categoria,
        unita: unita ?? this.unita,
        giacenza: giacenza ?? this.giacenza,
        ubicazione: ubicazione ?? this.ubicazione,
        note: note ?? this.note,
        scortaMin: identical(scortaMin, _s)
            ? this.scortaMin
            : scortaMin as double?,
        taratura: identical(taratura, _s)
            ? this.taratura
            : taratura as String?,
        extra: extra ?? this.extra,
      );
}

class LabMovement {
  static const String carico = 'carico';
  static const String scarico = 'scarico';
  static const String consumoCorso = 'consumo corso';
  static const String rettifica = 'rettifica';

  static const Set<String> knownKeys = {
    'id',
    'data',
    'item',
    'qta',
    'causale',
    'corso',
    'note',
    'by',
  };

  final String id;
  final String data;
  final String item;
  final double qta;
  final String causale;
  final String? corso;
  final String note;
  final String by;
  final Map<String, dynamic> extra;

  const LabMovement({
    required this.id,
    required this.data,
    required this.item,
    required this.qta,
    required this.causale,
    this.corso,
    this.note = '',
    this.by = '',
    this.extra = const {},
  });

  String get causaleLabel => switch (causale) {
        carico => 'Carico',
        scarico => 'Scarico',
        consumoCorso => 'Consumo corso',
        rettifica => 'Rettifica',
        _ => causale,
      };

  factory LabMovement.fromJson(Map<String, dynamic> j) {
    final rawCorso = (j['corso'] as String?)?.trim();
    return LabMovement(
      id: j['id'] as String? ?? '',
      data: j['data'] as String? ?? '',
      item: j['item'] as String? ?? '',
      qta: (j['qta'] as num?)?.toDouble() ?? 0,
      causale: j['causale'] as String? ?? carico,
      corso: (rawCorso != null && rawCorso.isNotEmpty) ? rawCorso : null,
      note: j['note'] as String? ?? '',
      by: j['by'] as String? ?? '',
      extra: {
        for (final e in j.entries)
          if (!knownKeys.contains(e.key)) e.key: e.value,
      },
    );
  }

  Map<String, dynamic> toJson() => {
        ...extra,
        'id': id,
        'data': data,
        'item': item,
        'qta': _jsonNum(qta),
        'causale': causale,
        if (corso != null && corso!.trim().isNotEmpty) 'corso': corso!.trim(),
        'note': note,
        'by': by,
      };
}

class LabMaterial {
  static const String perPostazione = 'postazione';
  static const String perFrequentatore = 'frequentatore';

  final String item;
  final double qta;
  final String per;

  const LabMaterial({
    required this.item,
    this.qta = 1,
    this.per = perPostazione,
  });

  bool get isPerFrequentatore => per == perFrequentatore;

  factory LabMaterial.fromJson(Map<String, dynamic> j) {
    final rawPer = j['per'] as String?;
    return LabMaterial(
      item: j['item'] as String? ?? '',
      qta: (j['qta'] as num?)?.toDouble() ?? 1,
      per: rawPer == perFrequentatore ? perFrequentatore : perPostazione,
    );
  }

  Map<String, dynamic> toJson() => {
        'item': item,
        'qta': _jsonNum(qta),
        'per': isPerFrequentatore ? perFrequentatore : perPostazione,
      };

  LabMaterial copyWith({
    String? item,
    double? qta,
    String? per,
  }) =>
      LabMaterial(
        item: item ?? this.item,
        qta: qta ?? this.qta,
        per: per ?? this.per,
      );
}

class LabPlan {
  final String obiettivo;
  final String sicurezza;
  final int perPostazione;
  final List<String> passi;
  final List<LabMaterial> materiali;
  final int rev;
  final String agg;
  final bool bozza;

  const LabPlan({
    this.obiettivo = '',
    this.sicurezza = '',
    this.perPostazione = 2,
    this.passi = const [],
    this.materiali = const [],
    this.rev = 1,
    this.agg = '',
    this.bozza = true,
  });

  factory LabPlan.fromJson(Map<String, dynamic> j) => LabPlan(
        obiettivo: j['obiettivo'] as String? ?? '',
        sicurezza: j['sicurezza'] as String? ?? '',
        perPostazione: (j['perPostazione'] as num?)?.toInt() ?? 2,
        passi: [
          for (final p in j['passi'] as List? ?? const []) '$p',
        ],
        materiali: [
          for (final m in j['materiali'] as List? ?? const [])
            if (m is Map) LabMaterial.fromJson(Map<String, dynamic>.from(m)),
        ],
        rev: (j['rev'] as num?)?.toInt() ?? 1,
        agg: j['agg'] as String? ?? '',
        bozza: j['bozza'] == true,
      );

  Map<String, dynamic> toJson() => {
        'obiettivo': obiettivo,
        'sicurezza': sicurezza,
        'perPostazione': perPostazione,
        'passi': passi,
        'materiali': materiali.map((m) => m.toJson()).toList(),
        'rev': rev,
        'agg': agg,
        'bozza': bozza,
      };

  LabPlan copyWith({
    String? obiettivo,
    String? sicurezza,
    int? perPostazione,
    List<String>? passi,
    List<LabMaterial>? materiali,
    int? rev,
    String? agg,
    bool? bozza,
  }) =>
      LabPlan(
        obiettivo: obiettivo ?? this.obiettivo,
        sicurezza: sicurezza ?? this.sicurezza,
        perPostazione: perPostazione ?? this.perPostazione,
        passi: passi ?? this.passi,
        materiali: materiali ?? this.materiali,
        rev: rev ?? this.rev,
        agg: agg ?? this.agg,
        bozza: bozza ?? this.bozza,
      );
}
