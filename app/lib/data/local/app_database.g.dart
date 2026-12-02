// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'app_database.dart';

// ignore_for_file: type=lint
class $ExercisesTable extends Exercises
    with TableInfo<$ExercisesTable, ExerciseRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ExercisesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _nameKoMeta = const VerificationMeta('nameKo');
  @override
  late final GeneratedColumn<String> nameKo = GeneratedColumn<String>(
    'name_ko',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _nameEnMeta = const VerificationMeta('nameEn');
  @override
  late final GeneratedColumn<String> nameEn = GeneratedColumn<String>(
    'name_en',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _typeMeta = const VerificationMeta('type');
  @override
  late final GeneratedColumn<String> type = GeneratedColumn<String>(
    'type',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _primaryMuscleMeta = const VerificationMeta(
    'primaryMuscle',
  );
  @override
  late final GeneratedColumn<String> primaryMuscle = GeneratedColumn<String>(
    'primary_muscle',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _secondaryMusclesMeta = const VerificationMeta(
    'secondaryMuscles',
  );
  @override
  late final GeneratedColumn<String> secondaryMuscles = GeneratedColumn<String>(
    'secondary_muscles',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _builtInMeta = const VerificationMeta(
    'builtIn',
  );
  @override
  late final GeneratedColumn<bool> builtIn = GeneratedColumn<bool>(
    'built_in',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("built_in" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<DateTime> updatedAt = GeneratedColumn<DateTime>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _deletedAtMeta = const VerificationMeta(
    'deletedAt',
  );
  @override
  late final GeneratedColumn<DateTime> deletedAt = GeneratedColumn<DateTime>(
    'deleted_at',
    aliasedName,
    true,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _sourceMeta = const VerificationMeta('source');
  @override
  late final GeneratedColumn<String> source = GeneratedColumn<String>(
    'source',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _importBatchIdMeta = const VerificationMeta(
    'importBatchId',
  );
  @override
  late final GeneratedColumn<String> importBatchId = GeneratedColumn<String>(
    'import_batch_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _equipmentMeta = const VerificationMeta(
    'equipment',
  );
  @override
  late final GeneratedColumn<String> equipment = GeneratedColumn<String>(
    'equipment',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _weightMeaningMeta = const VerificationMeta(
    'weightMeaning',
  );
  @override
  late final GeneratedColumn<String> weightMeaning = GeneratedColumn<String>(
    'weight_meaning',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _mergedIntoIdMeta = const VerificationMeta(
    'mergedIntoId',
  );
  @override
  late final GeneratedColumn<String> mergedIntoId = GeneratedColumn<String>(
    'merged_into_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    nameKo,
    nameEn,
    type,
    primaryMuscle,
    secondaryMuscles,
    builtIn,
    updatedAt,
    deletedAt,
    source,
    importBatchId,
    equipment,
    weightMeaning,
    mergedIntoId,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'exercises';
  @override
  VerificationContext validateIntegrity(
    Insertable<ExerciseRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('name_ko')) {
      context.handle(
        _nameKoMeta,
        nameKo.isAcceptableOrUnknown(data['name_ko']!, _nameKoMeta),
      );
    } else if (isInserting) {
      context.missing(_nameKoMeta);
    }
    if (data.containsKey('name_en')) {
      context.handle(
        _nameEnMeta,
        nameEn.isAcceptableOrUnknown(data['name_en']!, _nameEnMeta),
      );
    }
    if (data.containsKey('type')) {
      context.handle(
        _typeMeta,
        type.isAcceptableOrUnknown(data['type']!, _typeMeta),
      );
    } else if (isInserting) {
      context.missing(_typeMeta);
    }
    if (data.containsKey('primary_muscle')) {
      context.handle(
        _primaryMuscleMeta,
        primaryMuscle.isAcceptableOrUnknown(
          data['primary_muscle']!,
          _primaryMuscleMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_primaryMuscleMeta);
    }
    if (data.containsKey('secondary_muscles')) {
      context.handle(
        _secondaryMusclesMeta,
        secondaryMuscles.isAcceptableOrUnknown(
          data['secondary_muscles']!,
          _secondaryMusclesMeta,
        ),
      );
    }
    if (data.containsKey('built_in')) {
      context.handle(
        _builtInMeta,
        builtIn.isAcceptableOrUnknown(data['built_in']!, _builtInMeta),
      );
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    if (data.containsKey('deleted_at')) {
      context.handle(
        _deletedAtMeta,
        deletedAt.isAcceptableOrUnknown(data['deleted_at']!, _deletedAtMeta),
      );
    }
    if (data.containsKey('source')) {
      context.handle(
        _sourceMeta,
        source.isAcceptableOrUnknown(data['source']!, _sourceMeta),
      );
    }
    if (data.containsKey('import_batch_id')) {
      context.handle(
        _importBatchIdMeta,
        importBatchId.isAcceptableOrUnknown(
          data['import_batch_id']!,
          _importBatchIdMeta,
        ),
      );
    }
    if (data.containsKey('equipment')) {
      context.handle(
        _equipmentMeta,
        equipment.isAcceptableOrUnknown(data['equipment']!, _equipmentMeta),
      );
    }
    if (data.containsKey('weight_meaning')) {
      context.handle(
        _weightMeaningMeta,
        weightMeaning.isAcceptableOrUnknown(
          data['weight_meaning']!,
          _weightMeaningMeta,
        ),
      );
    }
    if (data.containsKey('merged_into_id')) {
      context.handle(
        _mergedIntoIdMeta,
        mergedIntoId.isAcceptableOrUnknown(
          data['merged_into_id']!,
          _mergedIntoIdMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  ExerciseRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ExerciseRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      nameKo: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name_ko'],
      )!,
      nameEn: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name_en'],
      ),
      type: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}type'],
      )!,
      primaryMuscle: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}primary_muscle'],
      )!,
      secondaryMuscles: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}secondary_muscles'],
      )!,
      builtIn: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}built_in'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}updated_at'],
      )!,
      deletedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}deleted_at'],
      ),
      source: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}source'],
      ),
      importBatchId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}import_batch_id'],
      ),
      equipment: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}equipment'],
      )!,
      weightMeaning: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}weight_meaning'],
      ),
      mergedIntoId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}merged_into_id'],
      ),
    );
  }

  @override
  $ExercisesTable createAlias(String alias) {
    return $ExercisesTable(attachedDatabase, alias);
  }
}

class ExerciseRow extends DataClass implements Insertable<ExerciseRow> {
  final String id;
  final String nameKo;
  final String? nameEn;
  final String type;
  final String primaryMuscle;

  /// 쉼표로 이은 Muscle 이름.
  final String secondaryMuscles;
  final bool builtIn;
  final DateTime updatedAt;
  final DateTime? deletedAt;
  final String? source;
  final String? importBatchId;
  final String equipment;
  final String? weightMeaning;
  final String? mergedIntoId;
  const ExerciseRow({
    required this.id,
    required this.nameKo,
    this.nameEn,
    required this.type,
    required this.primaryMuscle,
    required this.secondaryMuscles,
    required this.builtIn,
    required this.updatedAt,
    this.deletedAt,
    this.source,
    this.importBatchId,
    required this.equipment,
    this.weightMeaning,
    this.mergedIntoId,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['name_ko'] = Variable<String>(nameKo);
    if (!nullToAbsent || nameEn != null) {
      map['name_en'] = Variable<String>(nameEn);
    }
    map['type'] = Variable<String>(type);
    map['primary_muscle'] = Variable<String>(primaryMuscle);
    map['secondary_muscles'] = Variable<String>(secondaryMuscles);
    map['built_in'] = Variable<bool>(builtIn);
    map['updated_at'] = Variable<DateTime>(updatedAt);
    if (!nullToAbsent || deletedAt != null) {
      map['deleted_at'] = Variable<DateTime>(deletedAt);
    }
    if (!nullToAbsent || source != null) {
      map['source'] = Variable<String>(source);
    }
    if (!nullToAbsent || importBatchId != null) {
      map['import_batch_id'] = Variable<String>(importBatchId);
    }
    map['equipment'] = Variable<String>(equipment);
    if (!nullToAbsent || weightMeaning != null) {
      map['weight_meaning'] = Variable<String>(weightMeaning);
    }
    if (!nullToAbsent || mergedIntoId != null) {
      map['merged_into_id'] = Variable<String>(mergedIntoId);
    }
    return map;
  }

  ExercisesCompanion toCompanion(bool nullToAbsent) {
    return ExercisesCompanion(
      id: Value(id),
      nameKo: Value(nameKo),
      nameEn: nameEn == null && nullToAbsent
          ? const Value.absent()
          : Value(nameEn),
      type: Value(type),
      primaryMuscle: Value(primaryMuscle),
      secondaryMuscles: Value(secondaryMuscles),
      builtIn: Value(builtIn),
      updatedAt: Value(updatedAt),
      deletedAt: deletedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(deletedAt),
      source: source == null && nullToAbsent
          ? const Value.absent()
          : Value(source),
      importBatchId: importBatchId == null && nullToAbsent
          ? const Value.absent()
          : Value(importBatchId),
      equipment: Value(equipment),
      weightMeaning: weightMeaning == null && nullToAbsent
          ? const Value.absent()
          : Value(weightMeaning),
      mergedIntoId: mergedIntoId == null && nullToAbsent
          ? const Value.absent()
          : Value(mergedIntoId),
    );
  }

  factory ExerciseRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ExerciseRow(
      id: serializer.fromJson<String>(json['id']),
      nameKo: serializer.fromJson<String>(json['nameKo']),
      nameEn: serializer.fromJson<String?>(json['nameEn']),
      type: serializer.fromJson<String>(json['type']),
      primaryMuscle: serializer.fromJson<String>(json['primaryMuscle']),
      secondaryMuscles: serializer.fromJson<String>(json['secondaryMuscles']),
      builtIn: serializer.fromJson<bool>(json['builtIn']),
      updatedAt: serializer.fromJson<DateTime>(json['updatedAt']),
      deletedAt: serializer.fromJson<DateTime?>(json['deletedAt']),
      source: serializer.fromJson<String?>(json['source']),
      importBatchId: serializer.fromJson<String?>(json['importBatchId']),
      equipment: serializer.fromJson<String>(json['equipment']),
      weightMeaning: serializer.fromJson<String?>(json['weightMeaning']),
      mergedIntoId: serializer.fromJson<String?>(json['mergedIntoId']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'nameKo': serializer.toJson<String>(nameKo),
      'nameEn': serializer.toJson<String?>(nameEn),
      'type': serializer.toJson<String>(type),
      'primaryMuscle': serializer.toJson<String>(primaryMuscle),
      'secondaryMuscles': serializer.toJson<String>(secondaryMuscles),
      'builtIn': serializer.toJson<bool>(builtIn),
      'updatedAt': serializer.toJson<DateTime>(updatedAt),
      'deletedAt': serializer.toJson<DateTime?>(deletedAt),
      'source': serializer.toJson<String?>(source),
      'importBatchId': serializer.toJson<String?>(importBatchId),
      'equipment': serializer.toJson<String>(equipment),
      'weightMeaning': serializer.toJson<String?>(weightMeaning),
      'mergedIntoId': serializer.toJson<String?>(mergedIntoId),
    };
  }

  ExerciseRow copyWith({
    String? id,
    String? nameKo,
    Value<String?> nameEn = const Value.absent(),
    String? type,
    String? primaryMuscle,
    String? secondaryMuscles,
    bool? builtIn,
    DateTime? updatedAt,
    Value<DateTime?> deletedAt = const Value.absent(),
    Value<String?> source = const Value.absent(),
    Value<String?> importBatchId = const Value.absent(),
    String? equipment,
    Value<String?> weightMeaning = const Value.absent(),
    Value<String?> mergedIntoId = const Value.absent(),
  }) => ExerciseRow(
    id: id ?? this.id,
    nameKo: nameKo ?? this.nameKo,
    nameEn: nameEn.present ? nameEn.value : this.nameEn,
    type: type ?? this.type,
    primaryMuscle: primaryMuscle ?? this.primaryMuscle,
    secondaryMuscles: secondaryMuscles ?? this.secondaryMuscles,
    builtIn: builtIn ?? this.builtIn,
    updatedAt: updatedAt ?? this.updatedAt,
    deletedAt: deletedAt.present ? deletedAt.value : this.deletedAt,
    source: source.present ? source.value : this.source,
    importBatchId: importBatchId.present
        ? importBatchId.value
        : this.importBatchId,
    equipment: equipment ?? this.equipment,
    weightMeaning: weightMeaning.present
        ? weightMeaning.value
        : this.weightMeaning,
    mergedIntoId: mergedIntoId.present ? mergedIntoId.value : this.mergedIntoId,
  );
  ExerciseRow copyWithCompanion(ExercisesCompanion data) {
    return ExerciseRow(
      id: data.id.present ? data.id.value : this.id,
      nameKo: data.nameKo.present ? data.nameKo.value : this.nameKo,
      nameEn: data.nameEn.present ? data.nameEn.value : this.nameEn,
      type: data.type.present ? data.type.value : this.type,
      primaryMuscle: data.primaryMuscle.present
          ? data.primaryMuscle.value
          : this.primaryMuscle,
      secondaryMuscles: data.secondaryMuscles.present
          ? data.secondaryMuscles.value
          : this.secondaryMuscles,
      builtIn: data.builtIn.present ? data.builtIn.value : this.builtIn,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
      deletedAt: data.deletedAt.present ? data.deletedAt.value : this.deletedAt,
      source: data.source.present ? data.source.value : this.source,
      importBatchId: data.importBatchId.present
          ? data.importBatchId.value
          : this.importBatchId,
      equipment: data.equipment.present ? data.equipment.value : this.equipment,
      weightMeaning: data.weightMeaning.present
          ? data.weightMeaning.value
          : this.weightMeaning,
      mergedIntoId: data.mergedIntoId.present
          ? data.mergedIntoId.value
          : this.mergedIntoId,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ExerciseRow(')
          ..write('id: $id, ')
          ..write('nameKo: $nameKo, ')
          ..write('nameEn: $nameEn, ')
          ..write('type: $type, ')
          ..write('primaryMuscle: $primaryMuscle, ')
          ..write('secondaryMuscles: $secondaryMuscles, ')
          ..write('builtIn: $builtIn, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('deletedAt: $deletedAt, ')
          ..write('source: $source, ')
          ..write('importBatchId: $importBatchId, ')
          ..write('equipment: $equipment, ')
          ..write('weightMeaning: $weightMeaning, ')
          ..write('mergedIntoId: $mergedIntoId')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    nameKo,
    nameEn,
    type,
    primaryMuscle,
    secondaryMuscles,
    builtIn,
    updatedAt,
    deletedAt,
    source,
    importBatchId,
    equipment,
    weightMeaning,
    mergedIntoId,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ExerciseRow &&
          other.id == this.id &&
          other.nameKo == this.nameKo &&
          other.nameEn == this.nameEn &&
          other.type == this.type &&
          other.primaryMuscle == this.primaryMuscle &&
          other.secondaryMuscles == this.secondaryMuscles &&
          other.builtIn == this.builtIn &&
          other.updatedAt == this.updatedAt &&
          other.deletedAt == this.deletedAt &&
          other.source == this.source &&
          other.importBatchId == this.importBatchId &&
          other.equipment == this.equipment &&
          other.weightMeaning == this.weightMeaning &&
          other.mergedIntoId == this.mergedIntoId);
}

class ExercisesCompanion extends UpdateCompanion<ExerciseRow> {
  final Value<String> id;
  final Value<String> nameKo;
  final Value<String?> nameEn;
  final Value<String> type;
  final Value<String> primaryMuscle;
  final Value<String> secondaryMuscles;
  final Value<bool> builtIn;
  final Value<DateTime> updatedAt;
  final Value<DateTime?> deletedAt;
  final Value<String?> source;
  final Value<String?> importBatchId;
  final Value<String> equipment;
  final Value<String?> weightMeaning;
  final Value<String?> mergedIntoId;
  final Value<int> rowid;
  const ExercisesCompanion({
    this.id = const Value.absent(),
    this.nameKo = const Value.absent(),
    this.nameEn = const Value.absent(),
    this.type = const Value.absent(),
    this.primaryMuscle = const Value.absent(),
    this.secondaryMuscles = const Value.absent(),
    this.builtIn = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.deletedAt = const Value.absent(),
    this.source = const Value.absent(),
    this.importBatchId = const Value.absent(),
    this.equipment = const Value.absent(),
    this.weightMeaning = const Value.absent(),
    this.mergedIntoId = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ExercisesCompanion.insert({
    required String id,
    required String nameKo,
    this.nameEn = const Value.absent(),
    required String type,
    required String primaryMuscle,
    this.secondaryMuscles = const Value.absent(),
    this.builtIn = const Value.absent(),
    required DateTime updatedAt,
    this.deletedAt = const Value.absent(),
    this.source = const Value.absent(),
    this.importBatchId = const Value.absent(),
    this.equipment = const Value.absent(),
    this.weightMeaning = const Value.absent(),
    this.mergedIntoId = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       nameKo = Value(nameKo),
       type = Value(type),
       primaryMuscle = Value(primaryMuscle),
       updatedAt = Value(updatedAt);
  static Insertable<ExerciseRow> custom({
    Expression<String>? id,
    Expression<String>? nameKo,
    Expression<String>? nameEn,
    Expression<String>? type,
    Expression<String>? primaryMuscle,
    Expression<String>? secondaryMuscles,
    Expression<bool>? builtIn,
    Expression<DateTime>? updatedAt,
    Expression<DateTime>? deletedAt,
    Expression<String>? source,
    Expression<String>? importBatchId,
    Expression<String>? equipment,
    Expression<String>? weightMeaning,
    Expression<String>? mergedIntoId,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (nameKo != null) 'name_ko': nameKo,
      if (nameEn != null) 'name_en': nameEn,
      if (type != null) 'type': type,
      if (primaryMuscle != null) 'primary_muscle': primaryMuscle,
      if (secondaryMuscles != null) 'secondary_muscles': secondaryMuscles,
      if (builtIn != null) 'built_in': builtIn,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (deletedAt != null) 'deleted_at': deletedAt,
      if (source != null) 'source': source,
      if (importBatchId != null) 'import_batch_id': importBatchId,
      if (equipment != null) 'equipment': equipment,
      if (weightMeaning != null) 'weight_meaning': weightMeaning,
      if (mergedIntoId != null) 'merged_into_id': mergedIntoId,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ExercisesCompanion copyWith({
    Value<String>? id,
    Value<String>? nameKo,
    Value<String?>? nameEn,
    Value<String>? type,
    Value<String>? primaryMuscle,
    Value<String>? secondaryMuscles,
    Value<bool>? builtIn,
    Value<DateTime>? updatedAt,
    Value<DateTime?>? deletedAt,
    Value<String?>? source,
    Value<String?>? importBatchId,
    Value<String>? equipment,
    Value<String?>? weightMeaning,
    Value<String?>? mergedIntoId,
    Value<int>? rowid,
  }) {
    return ExercisesCompanion(
      id: id ?? this.id,
      nameKo: nameKo ?? this.nameKo,
      nameEn: nameEn ?? this.nameEn,
      type: type ?? this.type,
      primaryMuscle: primaryMuscle ?? this.primaryMuscle,
      secondaryMuscles: secondaryMuscles ?? this.secondaryMuscles,
      builtIn: builtIn ?? this.builtIn,
      updatedAt: updatedAt ?? this.updatedAt,
      deletedAt: deletedAt ?? this.deletedAt,
      source: source ?? this.source,
      importBatchId: importBatchId ?? this.importBatchId,
      equipment: equipment ?? this.equipment,
      weightMeaning: weightMeaning ?? this.weightMeaning,
      mergedIntoId: mergedIntoId ?? this.mergedIntoId,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (nameKo.present) {
      map['name_ko'] = Variable<String>(nameKo.value);
    }
    if (nameEn.present) {
      map['name_en'] = Variable<String>(nameEn.value);
    }
    if (type.present) {
      map['type'] = Variable<String>(type.value);
    }
    if (primaryMuscle.present) {
      map['primary_muscle'] = Variable<String>(primaryMuscle.value);
    }
    if (secondaryMuscles.present) {
      map['secondary_muscles'] = Variable<String>(secondaryMuscles.value);
    }
    if (builtIn.present) {
      map['built_in'] = Variable<bool>(builtIn.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<DateTime>(updatedAt.value);
    }
    if (deletedAt.present) {
      map['deleted_at'] = Variable<DateTime>(deletedAt.value);
    }
    if (source.present) {
      map['source'] = Variable<String>(source.value);
    }
    if (importBatchId.present) {
      map['import_batch_id'] = Variable<String>(importBatchId.value);
    }
    if (equipment.present) {
      map['equipment'] = Variable<String>(equipment.value);
    }
    if (weightMeaning.present) {
      map['weight_meaning'] = Variable<String>(weightMeaning.value);
    }
    if (mergedIntoId.present) {
      map['merged_into_id'] = Variable<String>(mergedIntoId.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ExercisesCompanion(')
          ..write('id: $id, ')
          ..write('nameKo: $nameKo, ')
          ..write('nameEn: $nameEn, ')
          ..write('type: $type, ')
          ..write('primaryMuscle: $primaryMuscle, ')
          ..write('secondaryMuscles: $secondaryMuscles, ')
          ..write('builtIn: $builtIn, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('deletedAt: $deletedAt, ')
          ..write('source: $source, ')
          ..write('importBatchId: $importBatchId, ')
          ..write('equipment: $equipment, ')
          ..write('weightMeaning: $weightMeaning, ')
          ..write('mergedIntoId: $mergedIntoId, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $SessionsTable extends Sessions
    with TableInfo<$SessionsTable, SessionRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SessionsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _startedAtMeta = const VerificationMeta(
    'startedAt',
  );
  @override
  late final GeneratedColumn<DateTime> startedAt = GeneratedColumn<DateTime>(
    'started_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _endedAtMeta = const VerificationMeta(
    'endedAt',
  );
  @override
  late final GeneratedColumn<DateTime> endedAt = GeneratedColumn<DateTime>(
    'ended_at',
    aliasedName,
    true,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _tzMeta = const VerificationMeta('tz');
  @override
  late final GeneratedColumn<String> tz = GeneratedColumn<String>(
    'tz',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _noteMeta = const VerificationMeta('note');
  @override
  late final GeneratedColumn<String> note = GeneratedColumn<String>(
    'note',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _sourceMeta = const VerificationMeta('source');
  @override
  late final GeneratedColumn<String> source = GeneratedColumn<String>(
    'source',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<DateTime> updatedAt = GeneratedColumn<DateTime>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _deletedAtMeta = const VerificationMeta(
    'deletedAt',
  );
  @override
  late final GeneratedColumn<DateTime> deletedAt = GeneratedColumn<DateTime>(
    'deleted_at',
    aliasedName,
    true,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _programInstanceIdMeta = const VerificationMeta(
    'programInstanceId',
  );
  @override
  late final GeneratedColumn<String> programInstanceId =
      GeneratedColumn<String>(
        'program_instance_id',
        aliasedName,
        true,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
      );
  static const VerificationMeta _planSeqMeta = const VerificationMeta(
    'planSeq',
  );
  @override
  late final GeneratedColumn<int> planSeq = GeneratedColumn<int>(
    'plan_seq',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _planDayKeyMeta = const VerificationMeta(
    'planDayKey',
  );
  @override
  late final GeneratedColumn<String> planDayKey = GeneratedColumn<String>(
    'plan_day_key',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _importBatchIdMeta = const VerificationMeta(
    'importBatchId',
  );
  @override
  late final GeneratedColumn<String> importBatchId = GeneratedColumn<String>(
    'import_batch_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _scheduledWorkoutIdMeta =
      const VerificationMeta('scheduledWorkoutId');
  @override
  late final GeneratedColumn<String> scheduledWorkoutId =
      GeneratedColumn<String>(
        'scheduled_workout_id',
        aliasedName,
        true,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
      );
  static const VerificationMeta _readinessSleepMeta = const VerificationMeta(
    'readinessSleep',
  );
  @override
  late final GeneratedColumn<int> readinessSleep = GeneratedColumn<int>(
    'readiness_sleep',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _readinessEnergyMeta = const VerificationMeta(
    'readinessEnergy',
  );
  @override
  late final GeneratedColumn<int> readinessEnergy = GeneratedColumn<int>(
    'readiness_energy',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _readinessSorenessMeta = const VerificationMeta(
    'readinessSoreness',
  );
  @override
  late final GeneratedColumn<int> readinessSoreness = GeneratedColumn<int>(
    'readiness_soreness',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _locationIdMeta = const VerificationMeta(
    'locationId',
  );
  @override
  late final GeneratedColumn<String> locationId = GeneratedColumn<String>(
    'location_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    startedAt,
    endedAt,
    tz,
    note,
    source,
    updatedAt,
    deletedAt,
    programInstanceId,
    planSeq,
    planDayKey,
    importBatchId,
    scheduledWorkoutId,
    readinessSleep,
    readinessEnergy,
    readinessSoreness,
    locationId,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'sessions';
  @override
  VerificationContext validateIntegrity(
    Insertable<SessionRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('started_at')) {
      context.handle(
        _startedAtMeta,
        startedAt.isAcceptableOrUnknown(data['started_at']!, _startedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_startedAtMeta);
    }
    if (data.containsKey('ended_at')) {
      context.handle(
        _endedAtMeta,
        endedAt.isAcceptableOrUnknown(data['ended_at']!, _endedAtMeta),
      );
    }
    if (data.containsKey('tz')) {
      context.handle(_tzMeta, tz.isAcceptableOrUnknown(data['tz']!, _tzMeta));
    } else if (isInserting) {
      context.missing(_tzMeta);
    }
    if (data.containsKey('note')) {
      context.handle(
        _noteMeta,
        note.isAcceptableOrUnknown(data['note']!, _noteMeta),
      );
    }
    if (data.containsKey('source')) {
      context.handle(
        _sourceMeta,
        source.isAcceptableOrUnknown(data['source']!, _sourceMeta),
      );
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    if (data.containsKey('deleted_at')) {
      context.handle(
        _deletedAtMeta,
        deletedAt.isAcceptableOrUnknown(data['deleted_at']!, _deletedAtMeta),
      );
    }
    if (data.containsKey('program_instance_id')) {
      context.handle(
        _programInstanceIdMeta,
        programInstanceId.isAcceptableOrUnknown(
          data['program_instance_id']!,
          _programInstanceIdMeta,
        ),
      );
    }
    if (data.containsKey('plan_seq')) {
      context.handle(
        _planSeqMeta,
        planSeq.isAcceptableOrUnknown(data['plan_seq']!, _planSeqMeta),
      );
    }
    if (data.containsKey('plan_day_key')) {
      context.handle(
        _planDayKeyMeta,
        planDayKey.isAcceptableOrUnknown(
          data['plan_day_key']!,
          _planDayKeyMeta,
        ),
      );
    }
    if (data.containsKey('import_batch_id')) {
      context.handle(
        _importBatchIdMeta,
        importBatchId.isAcceptableOrUnknown(
          data['import_batch_id']!,
          _importBatchIdMeta,
        ),
      );
    }
    if (data.containsKey('scheduled_workout_id')) {
      context.handle(
        _scheduledWorkoutIdMeta,
        scheduledWorkoutId.isAcceptableOrUnknown(
          data['scheduled_workout_id']!,
          _scheduledWorkoutIdMeta,
        ),
      );
    }
    if (data.containsKey('readiness_sleep')) {
      context.handle(
        _readinessSleepMeta,
        readinessSleep.isAcceptableOrUnknown(
          data['readiness_sleep']!,
          _readinessSleepMeta,
        ),
      );
    }
    if (data.containsKey('readiness_energy')) {
      context.handle(
        _readinessEnergyMeta,
        readinessEnergy.isAcceptableOrUnknown(
          data['readiness_energy']!,
          _readinessEnergyMeta,
        ),
      );
    }
    if (data.containsKey('readiness_soreness')) {
      context.handle(
        _readinessSorenessMeta,
        readinessSoreness.isAcceptableOrUnknown(
          data['readiness_soreness']!,
          _readinessSorenessMeta,
        ),
      );
    }
    if (data.containsKey('location_id')) {
      context.handle(
        _locationIdMeta,
        locationId.isAcceptableOrUnknown(data['location_id']!, _locationIdMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  SessionRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SessionRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      startedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}started_at'],
      )!,
      endedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}ended_at'],
      ),
      tz: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}tz'],
      )!,
      note: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}note'],
      ),
      source: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}source'],
      ),
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}updated_at'],
      )!,
      deletedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}deleted_at'],
      ),
      programInstanceId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}program_instance_id'],
      ),
      planSeq: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}plan_seq'],
      ),
      planDayKey: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}plan_day_key'],
      ),
      importBatchId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}import_batch_id'],
      ),
      scheduledWorkoutId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}scheduled_workout_id'],
      ),
      readinessSleep: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}readiness_sleep'],
      ),
      readinessEnergy: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}readiness_energy'],
      ),
      readinessSoreness: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}readiness_soreness'],
      ),
      locationId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}location_id'],
      ),
    );
  }

  @override
  $SessionsTable createAlias(String alias) {
    return $SessionsTable(attachedDatabase, alias);
  }
}

class SessionRow extends DataClass implements Insertable<SessionRow> {
  final String id;
  final DateTime startedAt;
  final DateTime? endedAt;
  final String tz;
  final String? note;
  final String? source;
  final DateTime updatedAt;
  final DateTime? deletedAt;
  final String? programInstanceId;
  final int? planSeq;
  final String? planDayKey;
  final String? importBatchId;
  final String? scheduledWorkoutId;
  final int? readinessSleep;
  final int? readinessEnergy;
  final int? readinessSoreness;
  final String? locationId;
  const SessionRow({
    required this.id,
    required this.startedAt,
    this.endedAt,
    required this.tz,
    this.note,
    this.source,
    required this.updatedAt,
    this.deletedAt,
    this.programInstanceId,
    this.planSeq,
    this.planDayKey,
    this.importBatchId,
    this.scheduledWorkoutId,
    this.readinessSleep,
    this.readinessEnergy,
    this.readinessSoreness,
    this.locationId,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['started_at'] = Variable<DateTime>(startedAt);
    if (!nullToAbsent || endedAt != null) {
      map['ended_at'] = Variable<DateTime>(endedAt);
    }
    map['tz'] = Variable<String>(tz);
    if (!nullToAbsent || note != null) {
      map['note'] = Variable<String>(note);
    }
    if (!nullToAbsent || source != null) {
      map['source'] = Variable<String>(source);
    }
    map['updated_at'] = Variable<DateTime>(updatedAt);
    if (!nullToAbsent || deletedAt != null) {
      map['deleted_at'] = Variable<DateTime>(deletedAt);
    }
    if (!nullToAbsent || programInstanceId != null) {
      map['program_instance_id'] = Variable<String>(programInstanceId);
    }
    if (!nullToAbsent || planSeq != null) {
      map['plan_seq'] = Variable<int>(planSeq);
    }
    if (!nullToAbsent || planDayKey != null) {
      map['plan_day_key'] = Variable<String>(planDayKey);
    }
    if (!nullToAbsent || importBatchId != null) {
      map['import_batch_id'] = Variable<String>(importBatchId);
    }
    if (!nullToAbsent || scheduledWorkoutId != null) {
      map['scheduled_workout_id'] = Variable<String>(scheduledWorkoutId);
    }
    if (!nullToAbsent || readinessSleep != null) {
      map['readiness_sleep'] = Variable<int>(readinessSleep);
    }
    if (!nullToAbsent || readinessEnergy != null) {
      map['readiness_energy'] = Variable<int>(readinessEnergy);
    }
    if (!nullToAbsent || readinessSoreness != null) {
      map['readiness_soreness'] = Variable<int>(readinessSoreness);
    }
    if (!nullToAbsent || locationId != null) {
      map['location_id'] = Variable<String>(locationId);
    }
    return map;
  }

  SessionsCompanion toCompanion(bool nullToAbsent) {
    return SessionsCompanion(
      id: Value(id),
      startedAt: Value(startedAt),
      endedAt: endedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(endedAt),
      tz: Value(tz),
      note: note == null && nullToAbsent ? const Value.absent() : Value(note),
      source: source == null && nullToAbsent
          ? const Value.absent()
          : Value(source),
      updatedAt: Value(updatedAt),
      deletedAt: deletedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(deletedAt),
      programInstanceId: programInstanceId == null && nullToAbsent
          ? const Value.absent()
          : Value(programInstanceId),
      planSeq: planSeq == null && nullToAbsent
          ? const Value.absent()
          : Value(planSeq),
      planDayKey: planDayKey == null && nullToAbsent
          ? const Value.absent()
          : Value(planDayKey),
      importBatchId: importBatchId == null && nullToAbsent
          ? const Value.absent()
          : Value(importBatchId),
      scheduledWorkoutId: scheduledWorkoutId == null && nullToAbsent
          ? const Value.absent()
          : Value(scheduledWorkoutId),
      readinessSleep: readinessSleep == null && nullToAbsent
          ? const Value.absent()
          : Value(readinessSleep),
      readinessEnergy: readinessEnergy == null && nullToAbsent
          ? const Value.absent()
          : Value(readinessEnergy),
      readinessSoreness: readinessSoreness == null && nullToAbsent
          ? const Value.absent()
          : Value(readinessSoreness),
      locationId: locationId == null && nullToAbsent
          ? const Value.absent()
          : Value(locationId),
    );
  }

  factory SessionRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SessionRow(
      id: serializer.fromJson<String>(json['id']),
      startedAt: serializer.fromJson<DateTime>(json['startedAt']),
      endedAt: serializer.fromJson<DateTime?>(json['endedAt']),
      tz: serializer.fromJson<String>(json['tz']),
      note: serializer.fromJson<String?>(json['note']),
      source: serializer.fromJson<String?>(json['source']),
      updatedAt: serializer.fromJson<DateTime>(json['updatedAt']),
      deletedAt: serializer.fromJson<DateTime?>(json['deletedAt']),
      programInstanceId: serializer.fromJson<String?>(
        json['programInstanceId'],
      ),
      planSeq: serializer.fromJson<int?>(json['planSeq']),
      planDayKey: serializer.fromJson<String?>(json['planDayKey']),
      importBatchId: serializer.fromJson<String?>(json['importBatchId']),
      scheduledWorkoutId: serializer.fromJson<String?>(
        json['scheduledWorkoutId'],
      ),
      readinessSleep: serializer.fromJson<int?>(json['readinessSleep']),
      readinessEnergy: serializer.fromJson<int?>(json['readinessEnergy']),
      readinessSoreness: serializer.fromJson<int?>(json['readinessSoreness']),
      locationId: serializer.fromJson<String?>(json['locationId']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'startedAt': serializer.toJson<DateTime>(startedAt),
      'endedAt': serializer.toJson<DateTime?>(endedAt),
      'tz': serializer.toJson<String>(tz),
      'note': serializer.toJson<String?>(note),
      'source': serializer.toJson<String?>(source),
      'updatedAt': serializer.toJson<DateTime>(updatedAt),
      'deletedAt': serializer.toJson<DateTime?>(deletedAt),
      'programInstanceId': serializer.toJson<String?>(programInstanceId),
      'planSeq': serializer.toJson<int?>(planSeq),
      'planDayKey': serializer.toJson<String?>(planDayKey),
      'importBatchId': serializer.toJson<String?>(importBatchId),
      'scheduledWorkoutId': serializer.toJson<String?>(scheduledWorkoutId),
      'readinessSleep': serializer.toJson<int?>(readinessSleep),
      'readinessEnergy': serializer.toJson<int?>(readinessEnergy),
      'readinessSoreness': serializer.toJson<int?>(readinessSoreness),
      'locationId': serializer.toJson<String?>(locationId),
    };
  }

  SessionRow copyWith({
    String? id,
    DateTime? startedAt,
    Value<DateTime?> endedAt = const Value.absent(),
    String? tz,
    Value<String?> note = const Value.absent(),
    Value<String?> source = const Value.absent(),
    DateTime? updatedAt,
    Value<DateTime?> deletedAt = const Value.absent(),
    Value<String?> programInstanceId = const Value.absent(),
    Value<int?> planSeq = const Value.absent(),
    Value<String?> planDayKey = const Value.absent(),
    Value<String?> importBatchId = const Value.absent(),
    Value<String?> scheduledWorkoutId = const Value.absent(),
    Value<int?> readinessSleep = const Value.absent(),
    Value<int?> readinessEnergy = const Value.absent(),
    Value<int?> readinessSoreness = const Value.absent(),
    Value<String?> locationId = const Value.absent(),
  }) => SessionRow(
    id: id ?? this.id,
    startedAt: startedAt ?? this.startedAt,
    endedAt: endedAt.present ? endedAt.value : this.endedAt,
    tz: tz ?? this.tz,
    note: note.present ? note.value : this.note,
    source: source.present ? source.value : this.source,
    updatedAt: updatedAt ?? this.updatedAt,
    deletedAt: deletedAt.present ? deletedAt.value : this.deletedAt,
    programInstanceId: programInstanceId.present
        ? programInstanceId.value
        : this.programInstanceId,
    planSeq: planSeq.present ? planSeq.value : this.planSeq,
    planDayKey: planDayKey.present ? planDayKey.value : this.planDayKey,
    importBatchId: importBatchId.present
        ? importBatchId.value
        : this.importBatchId,
    scheduledWorkoutId: scheduledWorkoutId.present
        ? scheduledWorkoutId.value
        : this.scheduledWorkoutId,
    readinessSleep: readinessSleep.present
        ? readinessSleep.value
        : this.readinessSleep,
    readinessEnergy: readinessEnergy.present
        ? readinessEnergy.value
        : this.readinessEnergy,
    readinessSoreness: readinessSoreness.present
        ? readinessSoreness.value
        : this.readinessSoreness,
    locationId: locationId.present ? locationId.value : this.locationId,
  );
  SessionRow copyWithCompanion(SessionsCompanion data) {
    return SessionRow(
      id: data.id.present ? data.id.value : this.id,
      startedAt: data.startedAt.present ? data.startedAt.value : this.startedAt,
      endedAt: data.endedAt.present ? data.endedAt.value : this.endedAt,
      tz: data.tz.present ? data.tz.value : this.tz,
      note: data.note.present ? data.note.value : this.note,
      source: data.source.present ? data.source.value : this.source,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
      deletedAt: data.deletedAt.present ? data.deletedAt.value : this.deletedAt,
      programInstanceId: data.programInstanceId.present
          ? data.programInstanceId.value
          : this.programInstanceId,
      planSeq: data.planSeq.present ? data.planSeq.value : this.planSeq,
      planDayKey: data.planDayKey.present
          ? data.planDayKey.value
          : this.planDayKey,
      importBatchId: data.importBatchId.present
          ? data.importBatchId.value
          : this.importBatchId,
      scheduledWorkoutId: data.scheduledWorkoutId.present
          ? data.scheduledWorkoutId.value
          : this.scheduledWorkoutId,
      readinessSleep: data.readinessSleep.present
          ? data.readinessSleep.value
          : this.readinessSleep,
      readinessEnergy: data.readinessEnergy.present
          ? data.readinessEnergy.value
          : this.readinessEnergy,
      readinessSoreness: data.readinessSoreness.present
          ? data.readinessSoreness.value
          : this.readinessSoreness,
      locationId: data.locationId.present
          ? data.locationId.value
          : this.locationId,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SessionRow(')
          ..write('id: $id, ')
          ..write('startedAt: $startedAt, ')
          ..write('endedAt: $endedAt, ')
          ..write('tz: $tz, ')
          ..write('note: $note, ')
          ..write('source: $source, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('deletedAt: $deletedAt, ')
          ..write('programInstanceId: $programInstanceId, ')
          ..write('planSeq: $planSeq, ')
          ..write('planDayKey: $planDayKey, ')
          ..write('importBatchId: $importBatchId, ')
          ..write('scheduledWorkoutId: $scheduledWorkoutId, ')
          ..write('readinessSleep: $readinessSleep, ')
          ..write('readinessEnergy: $readinessEnergy, ')
          ..write('readinessSoreness: $readinessSoreness, ')
          ..write('locationId: $locationId')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    startedAt,
    endedAt,
    tz,
    note,
    source,
    updatedAt,
    deletedAt,
    programInstanceId,
    planSeq,
    planDayKey,
    importBatchId,
    scheduledWorkoutId,
    readinessSleep,
    readinessEnergy,
    readinessSoreness,
    locationId,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SessionRow &&
          other.id == this.id &&
          other.startedAt == this.startedAt &&
          other.endedAt == this.endedAt &&
          other.tz == this.tz &&
          other.note == this.note &&
          other.source == this.source &&
          other.updatedAt == this.updatedAt &&
          other.deletedAt == this.deletedAt &&
          other.programInstanceId == this.programInstanceId &&
          other.planSeq == this.planSeq &&
          other.planDayKey == this.planDayKey &&
          other.importBatchId == this.importBatchId &&
          other.scheduledWorkoutId == this.scheduledWorkoutId &&
          other.readinessSleep == this.readinessSleep &&
          other.readinessEnergy == this.readinessEnergy &&
          other.readinessSoreness == this.readinessSoreness &&
          other.locationId == this.locationId);
}

class SessionsCompanion extends UpdateCompanion<SessionRow> {
  final Value<String> id;
  final Value<DateTime> startedAt;
  final Value<DateTime?> endedAt;
  final Value<String> tz;
  final Value<String?> note;
  final Value<String?> source;
  final Value<DateTime> updatedAt;
  final Value<DateTime?> deletedAt;
  final Value<String?> programInstanceId;
  final Value<int?> planSeq;
  final Value<String?> planDayKey;
  final Value<String?> importBatchId;
  final Value<String?> scheduledWorkoutId;
  final Value<int?> readinessSleep;
  final Value<int?> readinessEnergy;
  final Value<int?> readinessSoreness;
  final Value<String?> locationId;
  final Value<int> rowid;
  const SessionsCompanion({
    this.id = const Value.absent(),
    this.startedAt = const Value.absent(),
    this.endedAt = const Value.absent(),
    this.tz = const Value.absent(),
    this.note = const Value.absent(),
    this.source = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.deletedAt = const Value.absent(),
    this.programInstanceId = const Value.absent(),
    this.planSeq = const Value.absent(),
    this.planDayKey = const Value.absent(),
    this.importBatchId = const Value.absent(),
    this.scheduledWorkoutId = const Value.absent(),
    this.readinessSleep = const Value.absent(),
    this.readinessEnergy = const Value.absent(),
    this.readinessSoreness = const Value.absent(),
    this.locationId = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  SessionsCompanion.insert({
    required String id,
    required DateTime startedAt,
    this.endedAt = const Value.absent(),
    required String tz,
    this.note = const Value.absent(),
    this.source = const Value.absent(),
    required DateTime updatedAt,
    this.deletedAt = const Value.absent(),
    this.programInstanceId = const Value.absent(),
    this.planSeq = const Value.absent(),
    this.planDayKey = const Value.absent(),
    this.importBatchId = const Value.absent(),
    this.scheduledWorkoutId = const Value.absent(),
    this.readinessSleep = const Value.absent(),
    this.readinessEnergy = const Value.absent(),
    this.readinessSoreness = const Value.absent(),
    this.locationId = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       startedAt = Value(startedAt),
       tz = Value(tz),
       updatedAt = Value(updatedAt);
  static Insertable<SessionRow> custom({
    Expression<String>? id,
    Expression<DateTime>? startedAt,
    Expression<DateTime>? endedAt,
    Expression<String>? tz,
    Expression<String>? note,
    Expression<String>? source,
    Expression<DateTime>? updatedAt,
    Expression<DateTime>? deletedAt,
    Expression<String>? programInstanceId,
    Expression<int>? planSeq,
    Expression<String>? planDayKey,
    Expression<String>? importBatchId,
    Expression<String>? scheduledWorkoutId,
    Expression<int>? readinessSleep,
    Expression<int>? readinessEnergy,
    Expression<int>? readinessSoreness,
    Expression<String>? locationId,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (startedAt != null) 'started_at': startedAt,
      if (endedAt != null) 'ended_at': endedAt,
      if (tz != null) 'tz': tz,
      if (note != null) 'note': note,
      if (source != null) 'source': source,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (deletedAt != null) 'deleted_at': deletedAt,
      if (programInstanceId != null) 'program_instance_id': programInstanceId,
      if (planSeq != null) 'plan_seq': planSeq,
      if (planDayKey != null) 'plan_day_key': planDayKey,
      if (importBatchId != null) 'import_batch_id': importBatchId,
      if (scheduledWorkoutId != null)
        'scheduled_workout_id': scheduledWorkoutId,
      if (readinessSleep != null) 'readiness_sleep': readinessSleep,
      if (readinessEnergy != null) 'readiness_energy': readinessEnergy,
      if (readinessSoreness != null) 'readiness_soreness': readinessSoreness,
      if (locationId != null) 'location_id': locationId,
      if (rowid != null) 'rowid': rowid,
    });
  }

  SessionsCompanion copyWith({
    Value<String>? id,
    Value<DateTime>? startedAt,
    Value<DateTime?>? endedAt,
    Value<String>? tz,
    Value<String?>? note,
    Value<String?>? source,
    Value<DateTime>? updatedAt,
    Value<DateTime?>? deletedAt,
    Value<String?>? programInstanceId,
    Value<int?>? planSeq,
    Value<String?>? planDayKey,
    Value<String?>? importBatchId,
    Value<String?>? scheduledWorkoutId,
    Value<int?>? readinessSleep,
    Value<int?>? readinessEnergy,
    Value<int?>? readinessSoreness,
    Value<String?>? locationId,
    Value<int>? rowid,
  }) {
    return SessionsCompanion(
      id: id ?? this.id,
      startedAt: startedAt ?? this.startedAt,
      endedAt: endedAt ?? this.endedAt,
      tz: tz ?? this.tz,
      note: note ?? this.note,
      source: source ?? this.source,
      updatedAt: updatedAt ?? this.updatedAt,
      deletedAt: deletedAt ?? this.deletedAt,
      programInstanceId: programInstanceId ?? this.programInstanceId,
      planSeq: planSeq ?? this.planSeq,
      planDayKey: planDayKey ?? this.planDayKey,
      importBatchId: importBatchId ?? this.importBatchId,
      scheduledWorkoutId: scheduledWorkoutId ?? this.scheduledWorkoutId,
      readinessSleep: readinessSleep ?? this.readinessSleep,
      readinessEnergy: readinessEnergy ?? this.readinessEnergy,
      readinessSoreness: readinessSoreness ?? this.readinessSoreness,
      locationId: locationId ?? this.locationId,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (startedAt.present) {
      map['started_at'] = Variable<DateTime>(startedAt.value);
    }
    if (endedAt.present) {
      map['ended_at'] = Variable<DateTime>(endedAt.value);
    }
    if (tz.present) {
      map['tz'] = Variable<String>(tz.value);
    }
    if (note.present) {
      map['note'] = Variable<String>(note.value);
    }
    if (source.present) {
      map['source'] = Variable<String>(source.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<DateTime>(updatedAt.value);
    }
    if (deletedAt.present) {
      map['deleted_at'] = Variable<DateTime>(deletedAt.value);
    }
    if (programInstanceId.present) {
      map['program_instance_id'] = Variable<String>(programInstanceId.value);
    }
    if (planSeq.present) {
      map['plan_seq'] = Variable<int>(planSeq.value);
    }
    if (planDayKey.present) {
      map['plan_day_key'] = Variable<String>(planDayKey.value);
    }
    if (importBatchId.present) {
      map['import_batch_id'] = Variable<String>(importBatchId.value);
    }
    if (scheduledWorkoutId.present) {
      map['scheduled_workout_id'] = Variable<String>(scheduledWorkoutId.value);
    }
    if (readinessSleep.present) {
      map['readiness_sleep'] = Variable<int>(readinessSleep.value);
    }
    if (readinessEnergy.present) {
      map['readiness_energy'] = Variable<int>(readinessEnergy.value);
    }
    if (readinessSoreness.present) {
      map['readiness_soreness'] = Variable<int>(readinessSoreness.value);
    }
    if (locationId.present) {
      map['location_id'] = Variable<String>(locationId.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SessionsCompanion(')
          ..write('id: $id, ')
          ..write('startedAt: $startedAt, ')
          ..write('endedAt: $endedAt, ')
          ..write('tz: $tz, ')
          ..write('note: $note, ')
          ..write('source: $source, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('deletedAt: $deletedAt, ')
          ..write('programInstanceId: $programInstanceId, ')
          ..write('planSeq: $planSeq, ')
          ..write('planDayKey: $planDayKey, ')
          ..write('importBatchId: $importBatchId, ')
          ..write('scheduledWorkoutId: $scheduledWorkoutId, ')
          ..write('readinessSleep: $readinessSleep, ')
          ..write('readinessEnergy: $readinessEnergy, ')
          ..write('readinessSoreness: $readinessSoreness, ')
          ..write('locationId: $locationId, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $SessionExercisesTable extends SessionExercises
    with TableInfo<$SessionExercisesTable, SessionExerciseRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SessionExercisesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _sessionIdMeta = const VerificationMeta(
    'sessionId',
  );
  @override
  late final GeneratedColumn<String> sessionId = GeneratedColumn<String>(
    'session_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _exerciseIdMeta = const VerificationMeta(
    'exerciseId',
  );
  @override
  late final GeneratedColumn<String> exerciseId = GeneratedColumn<String>(
    'exercise_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _positionMeta = const VerificationMeta(
    'position',
  );
  @override
  late final GeneratedColumn<int> position = GeneratedColumn<int>(
    'position',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _noteMeta = const VerificationMeta('note');
  @override
  late final GeneratedColumn<String> note = GeneratedColumn<String>(
    'note',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<DateTime> updatedAt = GeneratedColumn<DateTime>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _deletedAtMeta = const VerificationMeta(
    'deletedAt',
  );
  @override
  late final GeneratedColumn<DateTime> deletedAt = GeneratedColumn<DateTime>(
    'deleted_at',
    aliasedName,
    true,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _liftKeyMeta = const VerificationMeta(
    'liftKey',
  );
  @override
  late final GeneratedColumn<String> liftKey = GeneratedColumn<String>(
    'lift_key',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _accessoryMeta = const VerificationMeta(
    'accessory',
  );
  @override
  late final GeneratedColumn<bool> accessory = GeneratedColumn<bool>(
    'accessory',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("accessory" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _supersetGroupMeta = const VerificationMeta(
    'supersetGroup',
  );
  @override
  late final GeneratedColumn<String> supersetGroup = GeneratedColumn<String>(
    'superset_group',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _machineIdMeta = const VerificationMeta(
    'machineId',
  );
  @override
  late final GeneratedColumn<String> machineId = GeneratedColumn<String>(
    'machine_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _machineNameMeta = const VerificationMeta(
    'machineName',
  );
  @override
  late final GeneratedColumn<String> machineName = GeneratedColumn<String>(
    'machine_name',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    sessionId,
    exerciseId,
    position,
    note,
    updatedAt,
    deletedAt,
    liftKey,
    accessory,
    supersetGroup,
    machineId,
    machineName,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'session_exercises';
  @override
  VerificationContext validateIntegrity(
    Insertable<SessionExerciseRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('session_id')) {
      context.handle(
        _sessionIdMeta,
        sessionId.isAcceptableOrUnknown(data['session_id']!, _sessionIdMeta),
      );
    } else if (isInserting) {
      context.missing(_sessionIdMeta);
    }
    if (data.containsKey('exercise_id')) {
      context.handle(
        _exerciseIdMeta,
        exerciseId.isAcceptableOrUnknown(data['exercise_id']!, _exerciseIdMeta),
      );
    } else if (isInserting) {
      context.missing(_exerciseIdMeta);
    }
    if (data.containsKey('position')) {
      context.handle(
        _positionMeta,
        position.isAcceptableOrUnknown(data['position']!, _positionMeta),
      );
    } else if (isInserting) {
      context.missing(_positionMeta);
    }
    if (data.containsKey('note')) {
      context.handle(
        _noteMeta,
        note.isAcceptableOrUnknown(data['note']!, _noteMeta),
      );
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    if (data.containsKey('deleted_at')) {
      context.handle(
        _deletedAtMeta,
        deletedAt.isAcceptableOrUnknown(data['deleted_at']!, _deletedAtMeta),
      );
    }
    if (data.containsKey('lift_key')) {
      context.handle(
        _liftKeyMeta,
        liftKey.isAcceptableOrUnknown(data['lift_key']!, _liftKeyMeta),
      );
    }
    if (data.containsKey('accessory')) {
      context.handle(
        _accessoryMeta,
        accessory.isAcceptableOrUnknown(data['accessory']!, _accessoryMeta),
      );
    }
    if (data.containsKey('superset_group')) {
      context.handle(
        _supersetGroupMeta,
        supersetGroup.isAcceptableOrUnknown(
          data['superset_group']!,
          _supersetGroupMeta,
        ),
      );
    }
    if (data.containsKey('machine_id')) {
      context.handle(
        _machineIdMeta,
        machineId.isAcceptableOrUnknown(data['machine_id']!, _machineIdMeta),
      );
    }
    if (data.containsKey('machine_name')) {
      context.handle(
        _machineNameMeta,
        machineName.isAcceptableOrUnknown(
          data['machine_name']!,
          _machineNameMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  SessionExerciseRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SessionExerciseRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      sessionId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}session_id'],
      )!,
      exerciseId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}exercise_id'],
      )!,
      position: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}position'],
      )!,
      note: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}note'],
      ),
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}updated_at'],
      )!,
      deletedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}deleted_at'],
      ),
      liftKey: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}lift_key'],
      ),
      accessory: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}accessory'],
      )!,
      supersetGroup: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}superset_group'],
      ),
      machineId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}machine_id'],
      ),
      machineName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}machine_name'],
      ),
    );
  }

  @override
  $SessionExercisesTable createAlias(String alias) {
    return $SessionExercisesTable(attachedDatabase, alias);
  }
}

class SessionExerciseRow extends DataClass
    implements Insertable<SessionExerciseRow> {
  final String id;
  final String sessionId;
  final String exerciseId;
  final int position;
  final String? note;
  final DateTime updatedAt;
  final DateTime? deletedAt;
  final String? liftKey;
  final bool accessory;
  final String? supersetGroup;
  final String? machineId;
  final String? machineName;
  const SessionExerciseRow({
    required this.id,
    required this.sessionId,
    required this.exerciseId,
    required this.position,
    this.note,
    required this.updatedAt,
    this.deletedAt,
    this.liftKey,
    required this.accessory,
    this.supersetGroup,
    this.machineId,
    this.machineName,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['session_id'] = Variable<String>(sessionId);
    map['exercise_id'] = Variable<String>(exerciseId);
    map['position'] = Variable<int>(position);
    if (!nullToAbsent || note != null) {
      map['note'] = Variable<String>(note);
    }
    map['updated_at'] = Variable<DateTime>(updatedAt);
    if (!nullToAbsent || deletedAt != null) {
      map['deleted_at'] = Variable<DateTime>(deletedAt);
    }
    if (!nullToAbsent || liftKey != null) {
      map['lift_key'] = Variable<String>(liftKey);
    }
    map['accessory'] = Variable<bool>(accessory);
    if (!nullToAbsent || supersetGroup != null) {
      map['superset_group'] = Variable<String>(supersetGroup);
    }
    if (!nullToAbsent || machineId != null) {
      map['machine_id'] = Variable<String>(machineId);
    }
    if (!nullToAbsent || machineName != null) {
      map['machine_name'] = Variable<String>(machineName);
    }
    return map;
  }

  SessionExercisesCompanion toCompanion(bool nullToAbsent) {
    return SessionExercisesCompanion(
      id: Value(id),
      sessionId: Value(sessionId),
      exerciseId: Value(exerciseId),
      position: Value(position),
      note: note == null && nullToAbsent ? const Value.absent() : Value(note),
      updatedAt: Value(updatedAt),
      deletedAt: deletedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(deletedAt),
      liftKey: liftKey == null && nullToAbsent
          ? const Value.absent()
          : Value(liftKey),
      accessory: Value(accessory),
      supersetGroup: supersetGroup == null && nullToAbsent
          ? const Value.absent()
          : Value(supersetGroup),
      machineId: machineId == null && nullToAbsent
          ? const Value.absent()
          : Value(machineId),
      machineName: machineName == null && nullToAbsent
          ? const Value.absent()
          : Value(machineName),
    );
  }

  factory SessionExerciseRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SessionExerciseRow(
      id: serializer.fromJson<String>(json['id']),
      sessionId: serializer.fromJson<String>(json['sessionId']),
      exerciseId: serializer.fromJson<String>(json['exerciseId']),
      position: serializer.fromJson<int>(json['position']),
      note: serializer.fromJson<String?>(json['note']),
      updatedAt: serializer.fromJson<DateTime>(json['updatedAt']),
      deletedAt: serializer.fromJson<DateTime?>(json['deletedAt']),
      liftKey: serializer.fromJson<String?>(json['liftKey']),
      accessory: serializer.fromJson<bool>(json['accessory']),
      supersetGroup: serializer.fromJson<String?>(json['supersetGroup']),
      machineId: serializer.fromJson<String?>(json['machineId']),
      machineName: serializer.fromJson<String?>(json['machineName']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'sessionId': serializer.toJson<String>(sessionId),
      'exerciseId': serializer.toJson<String>(exerciseId),
      'position': serializer.toJson<int>(position),
      'note': serializer.toJson<String?>(note),
      'updatedAt': serializer.toJson<DateTime>(updatedAt),
      'deletedAt': serializer.toJson<DateTime?>(deletedAt),
      'liftKey': serializer.toJson<String?>(liftKey),
      'accessory': serializer.toJson<bool>(accessory),
      'supersetGroup': serializer.toJson<String?>(supersetGroup),
      'machineId': serializer.toJson<String?>(machineId),
      'machineName': serializer.toJson<String?>(machineName),
    };
  }

  SessionExerciseRow copyWith({
    String? id,
    String? sessionId,
    String? exerciseId,
    int? position,
    Value<String?> note = const Value.absent(),
    DateTime? updatedAt,
    Value<DateTime?> deletedAt = const Value.absent(),
    Value<String?> liftKey = const Value.absent(),
    bool? accessory,
    Value<String?> supersetGroup = const Value.absent(),
    Value<String?> machineId = const Value.absent(),
    Value<String?> machineName = const Value.absent(),
  }) => SessionExerciseRow(
    id: id ?? this.id,
    sessionId: sessionId ?? this.sessionId,
    exerciseId: exerciseId ?? this.exerciseId,
    position: position ?? this.position,
    note: note.present ? note.value : this.note,
    updatedAt: updatedAt ?? this.updatedAt,
    deletedAt: deletedAt.present ? deletedAt.value : this.deletedAt,
    liftKey: liftKey.present ? liftKey.value : this.liftKey,
    accessory: accessory ?? this.accessory,
    supersetGroup: supersetGroup.present
        ? supersetGroup.value
        : this.supersetGroup,
    machineId: machineId.present ? machineId.value : this.machineId,
    machineName: machineName.present ? machineName.value : this.machineName,
  );
  SessionExerciseRow copyWithCompanion(SessionExercisesCompanion data) {
    return SessionExerciseRow(
      id: data.id.present ? data.id.value : this.id,
      sessionId: data.sessionId.present ? data.sessionId.value : this.sessionId,
      exerciseId: data.exerciseId.present
          ? data.exerciseId.value
          : this.exerciseId,
      position: data.position.present ? data.position.value : this.position,
      note: data.note.present ? data.note.value : this.note,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
      deletedAt: data.deletedAt.present ? data.deletedAt.value : this.deletedAt,
      liftKey: data.liftKey.present ? data.liftKey.value : this.liftKey,
      accessory: data.accessory.present ? data.accessory.value : this.accessory,
      supersetGroup: data.supersetGroup.present
          ? data.supersetGroup.value
          : this.supersetGroup,
      machineId: data.machineId.present ? data.machineId.value : this.machineId,
      machineName: data.machineName.present
          ? data.machineName.value
          : this.machineName,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SessionExerciseRow(')
          ..write('id: $id, ')
          ..write('sessionId: $sessionId, ')
          ..write('exerciseId: $exerciseId, ')
          ..write('position: $position, ')
          ..write('note: $note, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('deletedAt: $deletedAt, ')
          ..write('liftKey: $liftKey, ')
          ..write('accessory: $accessory, ')
          ..write('supersetGroup: $supersetGroup, ')
          ..write('machineId: $machineId, ')
          ..write('machineName: $machineName')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    sessionId,
    exerciseId,
    position,
    note,
    updatedAt,
    deletedAt,
    liftKey,
    accessory,
    supersetGroup,
    machineId,
    machineName,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SessionExerciseRow &&
          other.id == this.id &&
          other.sessionId == this.sessionId &&
          other.exerciseId == this.exerciseId &&
          other.position == this.position &&
          other.note == this.note &&
          other.updatedAt == this.updatedAt &&
          other.deletedAt == this.deletedAt &&
          other.liftKey == this.liftKey &&
          other.accessory == this.accessory &&
          other.supersetGroup == this.supersetGroup &&
          other.machineId == this.machineId &&
          other.machineName == this.machineName);
}

class SessionExercisesCompanion extends UpdateCompanion<SessionExerciseRow> {
  final Value<String> id;
  final Value<String> sessionId;
  final Value<String> exerciseId;
  final Value<int> position;
  final Value<String?> note;
  final Value<DateTime> updatedAt;
  final Value<DateTime?> deletedAt;
  final Value<String?> liftKey;
  final Value<bool> accessory;
  final Value<String?> supersetGroup;
  final Value<String?> machineId;
  final Value<String?> machineName;
  final Value<int> rowid;
  const SessionExercisesCompanion({
    this.id = const Value.absent(),
    this.sessionId = const Value.absent(),
    this.exerciseId = const Value.absent(),
    this.position = const Value.absent(),
    this.note = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.deletedAt = const Value.absent(),
    this.liftKey = const Value.absent(),
    this.accessory = const Value.absent(),
    this.supersetGroup = const Value.absent(),
    this.machineId = const Value.absent(),
    this.machineName = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  SessionExercisesCompanion.insert({
    required String id,
    required String sessionId,
    required String exerciseId,
    required int position,
    this.note = const Value.absent(),
    required DateTime updatedAt,
    this.deletedAt = const Value.absent(),
    this.liftKey = const Value.absent(),
    this.accessory = const Value.absent(),
    this.supersetGroup = const Value.absent(),
    this.machineId = const Value.absent(),
    this.machineName = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       sessionId = Value(sessionId),
       exerciseId = Value(exerciseId),
       position = Value(position),
       updatedAt = Value(updatedAt);
  static Insertable<SessionExerciseRow> custom({
    Expression<String>? id,
    Expression<String>? sessionId,
    Expression<String>? exerciseId,
    Expression<int>? position,
    Expression<String>? note,
    Expression<DateTime>? updatedAt,
    Expression<DateTime>? deletedAt,
    Expression<String>? liftKey,
    Expression<bool>? accessory,
    Expression<String>? supersetGroup,
    Expression<String>? machineId,
    Expression<String>? machineName,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (sessionId != null) 'session_id': sessionId,
      if (exerciseId != null) 'exercise_id': exerciseId,
      if (position != null) 'position': position,
      if (note != null) 'note': note,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (deletedAt != null) 'deleted_at': deletedAt,
      if (liftKey != null) 'lift_key': liftKey,
      if (accessory != null) 'accessory': accessory,
      if (supersetGroup != null) 'superset_group': supersetGroup,
      if (machineId != null) 'machine_id': machineId,
      if (machineName != null) 'machine_name': machineName,
      if (rowid != null) 'rowid': rowid,
    });
  }

  SessionExercisesCompanion copyWith({
    Value<String>? id,
    Value<String>? sessionId,
    Value<String>? exerciseId,
    Value<int>? position,
    Value<String?>? note,
    Value<DateTime>? updatedAt,
    Value<DateTime?>? deletedAt,
    Value<String?>? liftKey,
    Value<bool>? accessory,
    Value<String?>? supersetGroup,
    Value<String?>? machineId,
    Value<String?>? machineName,
    Value<int>? rowid,
  }) {
    return SessionExercisesCompanion(
      id: id ?? this.id,
      sessionId: sessionId ?? this.sessionId,
      exerciseId: exerciseId ?? this.exerciseId,
      position: position ?? this.position,
      note: note ?? this.note,
      updatedAt: updatedAt ?? this.updatedAt,
      deletedAt: deletedAt ?? this.deletedAt,
      liftKey: liftKey ?? this.liftKey,
      accessory: accessory ?? this.accessory,
      supersetGroup: supersetGroup ?? this.supersetGroup,
      machineId: machineId ?? this.machineId,
      machineName: machineName ?? this.machineName,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (sessionId.present) {
      map['session_id'] = Variable<String>(sessionId.value);
    }
    if (exerciseId.present) {
      map['exercise_id'] = Variable<String>(exerciseId.value);
    }
    if (position.present) {
      map['position'] = Variable<int>(position.value);
    }
    if (note.present) {
      map['note'] = Variable<String>(note.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<DateTime>(updatedAt.value);
    }
    if (deletedAt.present) {
      map['deleted_at'] = Variable<DateTime>(deletedAt.value);
    }
    if (liftKey.present) {
      map['lift_key'] = Variable<String>(liftKey.value);
    }
    if (accessory.present) {
      map['accessory'] = Variable<bool>(accessory.value);
    }
    if (supersetGroup.present) {
      map['superset_group'] = Variable<String>(supersetGroup.value);
    }
    if (machineId.present) {
      map['machine_id'] = Variable<String>(machineId.value);
    }
    if (machineName.present) {
      map['machine_name'] = Variable<String>(machineName.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SessionExercisesCompanion(')
          ..write('id: $id, ')
          ..write('sessionId: $sessionId, ')
          ..write('exerciseId: $exerciseId, ')
          ..write('position: $position, ')
          ..write('note: $note, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('deletedAt: $deletedAt, ')
          ..write('liftKey: $liftKey, ')
          ..write('accessory: $accessory, ')
          ..write('supersetGroup: $supersetGroup, ')
          ..write('machineId: $machineId, ')
          ..write('machineName: $machineName, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $WorkoutSetsTable extends WorkoutSets
    with TableInfo<$WorkoutSetsTable, WorkoutSetRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $WorkoutSetsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _sessionExerciseIdMeta = const VerificationMeta(
    'sessionExerciseId',
  );
  @override
  late final GeneratedColumn<String> sessionExerciseId =
      GeneratedColumn<String>(
        'session_exercise_id',
        aliasedName,
        false,
        type: DriftSqlType.string,
        requiredDuringInsert: true,
      );
  static const VerificationMeta _positionMeta = const VerificationMeta(
    'position',
  );
  @override
  late final GeneratedColumn<int> position = GeneratedColumn<int>(
    'position',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _isWarmupMeta = const VerificationMeta(
    'isWarmup',
  );
  @override
  late final GeneratedColumn<bool> isWarmup = GeneratedColumn<bool>(
    'is_warmup',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("is_warmup" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _weightKgMeta = const VerificationMeta(
    'weightKg',
  );
  @override
  late final GeneratedColumn<double> weightKg = GeneratedColumn<double>(
    'weight_kg',
    aliasedName,
    true,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _addedWeightKgMeta = const VerificationMeta(
    'addedWeightKg',
  );
  @override
  late final GeneratedColumn<double> addedWeightKg = GeneratedColumn<double>(
    'added_weight_kg',
    aliasedName,
    true,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _repsMeta = const VerificationMeta('reps');
  @override
  late final GeneratedColumn<int> reps = GeneratedColumn<int>(
    'reps',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _durationSecMeta = const VerificationMeta(
    'durationSec',
  );
  @override
  late final GeneratedColumn<int> durationSec = GeneratedColumn<int>(
    'duration_sec',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _distanceMMeta = const VerificationMeta(
    'distanceM',
  );
  @override
  late final GeneratedColumn<double> distanceM = GeneratedColumn<double>(
    'distance_m',
    aliasedName,
    true,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _bandLevelMeta = const VerificationMeta(
    'bandLevel',
  );
  @override
  late final GeneratedColumn<String> bandLevel = GeneratedColumn<String>(
    'band_level',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _rpeMeta = const VerificationMeta('rpe');
  @override
  late final GeneratedColumn<double> rpe = GeneratedColumn<double>(
    'rpe',
    aliasedName,
    true,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _rirMeta = const VerificationMeta('rir');
  @override
  late final GeneratedColumn<int> rir = GeneratedColumn<int>(
    'rir',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _restSecMeta = const VerificationMeta(
    'restSec',
  );
  @override
  late final GeneratedColumn<int> restSec = GeneratedColumn<int>(
    'rest_sec',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _noteMeta = const VerificationMeta('note');
  @override
  late final GeneratedColumn<String> note = GeneratedColumn<String>(
    'note',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _completedAtMeta = const VerificationMeta(
    'completedAt',
  );
  @override
  late final GeneratedColumn<DateTime> completedAt = GeneratedColumn<DateTime>(
    'completed_at',
    aliasedName,
    true,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<DateTime> updatedAt = GeneratedColumn<DateTime>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _deletedAtMeta = const VerificationMeta(
    'deletedAt',
  );
  @override
  late final GeneratedColumn<DateTime> deletedAt = GeneratedColumn<DateTime>(
    'deleted_at',
    aliasedName,
    true,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _plannedSetKeyMeta = const VerificationMeta(
    'plannedSetKey',
  );
  @override
  late final GeneratedColumn<String> plannedSetKey = GeneratedColumn<String>(
    'planned_set_key',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _targetRepsMeta = const VerificationMeta(
    'targetReps',
  );
  @override
  late final GeneratedColumn<int> targetReps = GeneratedColumn<int>(
    'target_reps',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _targetWeightKgMeta = const VerificationMeta(
    'targetWeightKg',
  );
  @override
  late final GeneratedColumn<double> targetWeightKg = GeneratedColumn<double>(
    'target_weight_kg',
    aliasedName,
    true,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _isAmrapMeta = const VerificationMeta(
    'isAmrap',
  );
  @override
  late final GeneratedColumn<bool> isAmrap = GeneratedColumn<bool>(
    'is_amrap',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("is_amrap" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _targetRepsMaxMeta = const VerificationMeta(
    'targetRepsMax',
  );
  @override
  late final GeneratedColumn<int> targetRepsMax = GeneratedColumn<int>(
    'target_reps_max',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _targetRirMeta = const VerificationMeta(
    'targetRir',
  );
  @override
  late final GeneratedColumn<int> targetRir = GeneratedColumn<int>(
    'target_rir',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _targetRestSecMeta = const VerificationMeta(
    'targetRestSec',
  );
  @override
  late final GeneratedColumn<int> targetRestSec = GeneratedColumn<int>(
    'target_rest_sec',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _setTypeMeta = const VerificationMeta(
    'setType',
  );
  @override
  late final GeneratedColumn<String> setType = GeneratedColumn<String>(
    'set_type',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('NORMAL'),
  );
  static const VerificationMeta _targetRpeMeta = const VerificationMeta(
    'targetRpe',
  );
  @override
  late final GeneratedColumn<double> targetRpe = GeneratedColumn<double>(
    'target_rpe',
    aliasedName,
    true,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _targetDurationSecMeta = const VerificationMeta(
    'targetDurationSec',
  );
  @override
  late final GeneratedColumn<int> targetDurationSec = GeneratedColumn<int>(
    'target_duration_sec',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _targetDurationMaxSecMeta =
      const VerificationMeta('targetDurationMaxSec');
  @override
  late final GeneratedColumn<int> targetDurationMaxSec = GeneratedColumn<int>(
    'target_duration_max_sec',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _totalRepsMinMeta = const VerificationMeta(
    'totalRepsMin',
  );
  @override
  late final GeneratedColumn<int> totalRepsMin = GeneratedColumn<int>(
    'total_reps_min',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _totalRepsMaxMeta = const VerificationMeta(
    'totalRepsMax',
  );
  @override
  late final GeneratedColumn<int> totalRepsMax = GeneratedColumn<int>(
    'total_reps_max',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    sessionExerciseId,
    position,
    isWarmup,
    weightKg,
    addedWeightKg,
    reps,
    durationSec,
    distanceM,
    bandLevel,
    rpe,
    rir,
    restSec,
    note,
    completedAt,
    updatedAt,
    deletedAt,
    plannedSetKey,
    targetReps,
    targetWeightKg,
    isAmrap,
    targetRepsMax,
    targetRir,
    targetRestSec,
    setType,
    targetRpe,
    targetDurationSec,
    targetDurationMaxSec,
    totalRepsMin,
    totalRepsMax,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'workout_sets';
  @override
  VerificationContext validateIntegrity(
    Insertable<WorkoutSetRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('session_exercise_id')) {
      context.handle(
        _sessionExerciseIdMeta,
        sessionExerciseId.isAcceptableOrUnknown(
          data['session_exercise_id']!,
          _sessionExerciseIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_sessionExerciseIdMeta);
    }
    if (data.containsKey('position')) {
      context.handle(
        _positionMeta,
        position.isAcceptableOrUnknown(data['position']!, _positionMeta),
      );
    } else if (isInserting) {
      context.missing(_positionMeta);
    }
    if (data.containsKey('is_warmup')) {
      context.handle(
        _isWarmupMeta,
        isWarmup.isAcceptableOrUnknown(data['is_warmup']!, _isWarmupMeta),
      );
    }
    if (data.containsKey('weight_kg')) {
      context.handle(
        _weightKgMeta,
        weightKg.isAcceptableOrUnknown(data['weight_kg']!, _weightKgMeta),
      );
    }
    if (data.containsKey('added_weight_kg')) {
      context.handle(
        _addedWeightKgMeta,
        addedWeightKg.isAcceptableOrUnknown(
          data['added_weight_kg']!,
          _addedWeightKgMeta,
        ),
      );
    }
    if (data.containsKey('reps')) {
      context.handle(
        _repsMeta,
        reps.isAcceptableOrUnknown(data['reps']!, _repsMeta),
      );
    }
    if (data.containsKey('duration_sec')) {
      context.handle(
        _durationSecMeta,
        durationSec.isAcceptableOrUnknown(
          data['duration_sec']!,
          _durationSecMeta,
        ),
      );
    }
    if (data.containsKey('distance_m')) {
      context.handle(
        _distanceMMeta,
        distanceM.isAcceptableOrUnknown(data['distance_m']!, _distanceMMeta),
      );
    }
    if (data.containsKey('band_level')) {
      context.handle(
        _bandLevelMeta,
        bandLevel.isAcceptableOrUnknown(data['band_level']!, _bandLevelMeta),
      );
    }
    if (data.containsKey('rpe')) {
      context.handle(
        _rpeMeta,
        rpe.isAcceptableOrUnknown(data['rpe']!, _rpeMeta),
      );
    }
    if (data.containsKey('rir')) {
      context.handle(
        _rirMeta,
        rir.isAcceptableOrUnknown(data['rir']!, _rirMeta),
      );
    }
    if (data.containsKey('rest_sec')) {
      context.handle(
        _restSecMeta,
        restSec.isAcceptableOrUnknown(data['rest_sec']!, _restSecMeta),
      );
    }
    if (data.containsKey('note')) {
      context.handle(
        _noteMeta,
        note.isAcceptableOrUnknown(data['note']!, _noteMeta),
      );
    }
    if (data.containsKey('completed_at')) {
      context.handle(
        _completedAtMeta,
        completedAt.isAcceptableOrUnknown(
          data['completed_at']!,
          _completedAtMeta,
        ),
      );
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    if (data.containsKey('deleted_at')) {
      context.handle(
        _deletedAtMeta,
        deletedAt.isAcceptableOrUnknown(data['deleted_at']!, _deletedAtMeta),
      );
    }
    if (data.containsKey('planned_set_key')) {
      context.handle(
        _plannedSetKeyMeta,
        plannedSetKey.isAcceptableOrUnknown(
          data['planned_set_key']!,
          _plannedSetKeyMeta,
        ),
      );
    }
    if (data.containsKey('target_reps')) {
      context.handle(
        _targetRepsMeta,
        targetReps.isAcceptableOrUnknown(data['target_reps']!, _targetRepsMeta),
      );
    }
    if (data.containsKey('target_weight_kg')) {
      context.handle(
        _targetWeightKgMeta,
        targetWeightKg.isAcceptableOrUnknown(
          data['target_weight_kg']!,
          _targetWeightKgMeta,
        ),
      );
    }
    if (data.containsKey('is_amrap')) {
      context.handle(
        _isAmrapMeta,
        isAmrap.isAcceptableOrUnknown(data['is_amrap']!, _isAmrapMeta),
      );
    }
    if (data.containsKey('target_reps_max')) {
      context.handle(
        _targetRepsMaxMeta,
        targetRepsMax.isAcceptableOrUnknown(
          data['target_reps_max']!,
          _targetRepsMaxMeta,
        ),
      );
    }
    if (data.containsKey('target_rir')) {
      context.handle(
        _targetRirMeta,
        targetRir.isAcceptableOrUnknown(data['target_rir']!, _targetRirMeta),
      );
    }
    if (data.containsKey('target_rest_sec')) {
      context.handle(
        _targetRestSecMeta,
        targetRestSec.isAcceptableOrUnknown(
          data['target_rest_sec']!,
          _targetRestSecMeta,
        ),
      );
    }
    if (data.containsKey('set_type')) {
      context.handle(
        _setTypeMeta,
        setType.isAcceptableOrUnknown(data['set_type']!, _setTypeMeta),
      );
    }
    if (data.containsKey('target_rpe')) {
      context.handle(
        _targetRpeMeta,
        targetRpe.isAcceptableOrUnknown(data['target_rpe']!, _targetRpeMeta),
      );
    }
    if (data.containsKey('target_duration_sec')) {
      context.handle(
        _targetDurationSecMeta,
        targetDurationSec.isAcceptableOrUnknown(
          data['target_duration_sec']!,
          _targetDurationSecMeta,
        ),
      );
    }
    if (data.containsKey('target_duration_max_sec')) {
      context.handle(
        _targetDurationMaxSecMeta,
        targetDurationMaxSec.isAcceptableOrUnknown(
          data['target_duration_max_sec']!,
          _targetDurationMaxSecMeta,
        ),
      );
    }
    if (data.containsKey('total_reps_min')) {
      context.handle(
        _totalRepsMinMeta,
        totalRepsMin.isAcceptableOrUnknown(
          data['total_reps_min']!,
          _totalRepsMinMeta,
        ),
      );
    }
    if (data.containsKey('total_reps_max')) {
      context.handle(
        _totalRepsMaxMeta,
        totalRepsMax.isAcceptableOrUnknown(
          data['total_reps_max']!,
          _totalRepsMaxMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  WorkoutSetRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return WorkoutSetRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      sessionExerciseId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}session_exercise_id'],
      )!,
      position: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}position'],
      )!,
      isWarmup: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_warmup'],
      )!,
      weightKg: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}weight_kg'],
      ),
      addedWeightKg: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}added_weight_kg'],
      ),
      reps: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}reps'],
      ),
      durationSec: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}duration_sec'],
      ),
      distanceM: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}distance_m'],
      ),
      bandLevel: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}band_level'],
      ),
      rpe: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}rpe'],
      ),
      rir: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}rir'],
      ),
      restSec: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}rest_sec'],
      ),
      note: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}note'],
      ),
      completedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}completed_at'],
      ),
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}updated_at'],
      )!,
      deletedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}deleted_at'],
      ),
      plannedSetKey: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}planned_set_key'],
      ),
      targetReps: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}target_reps'],
      ),
      targetWeightKg: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}target_weight_kg'],
      ),
      isAmrap: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_amrap'],
      )!,
      targetRepsMax: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}target_reps_max'],
      ),
      targetRir: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}target_rir'],
      ),
      targetRestSec: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}target_rest_sec'],
      ),
      setType: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}set_type'],
      )!,
      targetRpe: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}target_rpe'],
      ),
      targetDurationSec: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}target_duration_sec'],
      ),
      targetDurationMaxSec: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}target_duration_max_sec'],
      ),
      totalRepsMin: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}total_reps_min'],
      ),
      totalRepsMax: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}total_reps_max'],
      ),
    );
  }

  @override
  $WorkoutSetsTable createAlias(String alias) {
    return $WorkoutSetsTable(attachedDatabase, alias);
  }
}

class WorkoutSetRow extends DataClass implements Insertable<WorkoutSetRow> {
  final String id;
  final String sessionExerciseId;
  final int position;
  final bool isWarmup;
  final double? weightKg;
  final double? addedWeightKg;
  final int? reps;
  final int? durationSec;
  final double? distanceM;
  final String? bandLevel;
  final double? rpe;
  final int? rir;
  final int? restSec;
  final String? note;
  final DateTime? completedAt;
  final DateTime updatedAt;
  final DateTime? deletedAt;
  final String? plannedSetKey;
  final int? targetReps;
  final double? targetWeightKg;
  final bool isAmrap;
  final int? targetRepsMax;
  final int? targetRir;
  final int? targetRestSec;
  final String setType;
  final double? targetRpe;
  final int? targetDurationSec;
  final int? targetDurationMaxSec;
  final int? totalRepsMin;
  final int? totalRepsMax;
  const WorkoutSetRow({
    required this.id,
    required this.sessionExerciseId,
    required this.position,
    required this.isWarmup,
    this.weightKg,
    this.addedWeightKg,
    this.reps,
    this.durationSec,
    this.distanceM,
    this.bandLevel,
    this.rpe,
    this.rir,
    this.restSec,
    this.note,
    this.completedAt,
    required this.updatedAt,
    this.deletedAt,
    this.plannedSetKey,
    this.targetReps,
    this.targetWeightKg,
    required this.isAmrap,
    this.targetRepsMax,
    this.targetRir,
    this.targetRestSec,
    required this.setType,
    this.targetRpe,
    this.targetDurationSec,
    this.targetDurationMaxSec,
    this.totalRepsMin,
    this.totalRepsMax,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['session_exercise_id'] = Variable<String>(sessionExerciseId);
    map['position'] = Variable<int>(position);
    map['is_warmup'] = Variable<bool>(isWarmup);
    if (!nullToAbsent || weightKg != null) {
      map['weight_kg'] = Variable<double>(weightKg);
    }
    if (!nullToAbsent || addedWeightKg != null) {
      map['added_weight_kg'] = Variable<double>(addedWeightKg);
    }
    if (!nullToAbsent || reps != null) {
      map['reps'] = Variable<int>(reps);
    }
    if (!nullToAbsent || durationSec != null) {
      map['duration_sec'] = Variable<int>(durationSec);
    }
    if (!nullToAbsent || distanceM != null) {
      map['distance_m'] = Variable<double>(distanceM);
    }
    if (!nullToAbsent || bandLevel != null) {
      map['band_level'] = Variable<String>(bandLevel);
    }
    if (!nullToAbsent || rpe != null) {
      map['rpe'] = Variable<double>(rpe);
    }
    if (!nullToAbsent || rir != null) {
      map['rir'] = Variable<int>(rir);
    }
    if (!nullToAbsent || restSec != null) {
      map['rest_sec'] = Variable<int>(restSec);
    }
    if (!nullToAbsent || note != null) {
      map['note'] = Variable<String>(note);
    }
    if (!nullToAbsent || completedAt != null) {
      map['completed_at'] = Variable<DateTime>(completedAt);
    }
    map['updated_at'] = Variable<DateTime>(updatedAt);
    if (!nullToAbsent || deletedAt != null) {
      map['deleted_at'] = Variable<DateTime>(deletedAt);
    }
    if (!nullToAbsent || plannedSetKey != null) {
      map['planned_set_key'] = Variable<String>(plannedSetKey);
    }
    if (!nullToAbsent || targetReps != null) {
      map['target_reps'] = Variable<int>(targetReps);
    }
    if (!nullToAbsent || targetWeightKg != null) {
      map['target_weight_kg'] = Variable<double>(targetWeightKg);
    }
    map['is_amrap'] = Variable<bool>(isAmrap);
    if (!nullToAbsent || targetRepsMax != null) {
      map['target_reps_max'] = Variable<int>(targetRepsMax);
    }
    if (!nullToAbsent || targetRir != null) {
      map['target_rir'] = Variable<int>(targetRir);
    }
    if (!nullToAbsent || targetRestSec != null) {
      map['target_rest_sec'] = Variable<int>(targetRestSec);
    }
    map['set_type'] = Variable<String>(setType);
    if (!nullToAbsent || targetRpe != null) {
      map['target_rpe'] = Variable<double>(targetRpe);
    }
    if (!nullToAbsent || targetDurationSec != null) {
      map['target_duration_sec'] = Variable<int>(targetDurationSec);
    }
    if (!nullToAbsent || targetDurationMaxSec != null) {
      map['target_duration_max_sec'] = Variable<int>(targetDurationMaxSec);
    }
    if (!nullToAbsent || totalRepsMin != null) {
      map['total_reps_min'] = Variable<int>(totalRepsMin);
    }
    if (!nullToAbsent || totalRepsMax != null) {
      map['total_reps_max'] = Variable<int>(totalRepsMax);
    }
    return map;
  }

  WorkoutSetsCompanion toCompanion(bool nullToAbsent) {
    return WorkoutSetsCompanion(
      id: Value(id),
      sessionExerciseId: Value(sessionExerciseId),
      position: Value(position),
      isWarmup: Value(isWarmup),
      weightKg: weightKg == null && nullToAbsent
          ? const Value.absent()
          : Value(weightKg),
      addedWeightKg: addedWeightKg == null && nullToAbsent
          ? const Value.absent()
          : Value(addedWeightKg),
      reps: reps == null && nullToAbsent ? const Value.absent() : Value(reps),
      durationSec: durationSec == null && nullToAbsent
          ? const Value.absent()
          : Value(durationSec),
      distanceM: distanceM == null && nullToAbsent
          ? const Value.absent()
          : Value(distanceM),
      bandLevel: bandLevel == null && nullToAbsent
          ? const Value.absent()
          : Value(bandLevel),
      rpe: rpe == null && nullToAbsent ? const Value.absent() : Value(rpe),
      rir: rir == null && nullToAbsent ? const Value.absent() : Value(rir),
      restSec: restSec == null && nullToAbsent
          ? const Value.absent()
          : Value(restSec),
      note: note == null && nullToAbsent ? const Value.absent() : Value(note),
      completedAt: completedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(completedAt),
      updatedAt: Value(updatedAt),
      deletedAt: deletedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(deletedAt),
      plannedSetKey: plannedSetKey == null && nullToAbsent
          ? const Value.absent()
          : Value(plannedSetKey),
      targetReps: targetReps == null && nullToAbsent
          ? const Value.absent()
          : Value(targetReps),
      targetWeightKg: targetWeightKg == null && nullToAbsent
          ? const Value.absent()
          : Value(targetWeightKg),
      isAmrap: Value(isAmrap),
      targetRepsMax: targetRepsMax == null && nullToAbsent
          ? const Value.absent()
          : Value(targetRepsMax),
      targetRir: targetRir == null && nullToAbsent
          ? const Value.absent()
          : Value(targetRir),
      targetRestSec: targetRestSec == null && nullToAbsent
          ? const Value.absent()
          : Value(targetRestSec),
      setType: Value(setType),
      targetRpe: targetRpe == null && nullToAbsent
          ? const Value.absent()
          : Value(targetRpe),
      targetDurationSec: targetDurationSec == null && nullToAbsent
          ? const Value.absent()
          : Value(targetDurationSec),
      targetDurationMaxSec: targetDurationMaxSec == null && nullToAbsent
          ? const Value.absent()
          : Value(targetDurationMaxSec),
      totalRepsMin: totalRepsMin == null && nullToAbsent
          ? const Value.absent()
          : Value(totalRepsMin),
      totalRepsMax: totalRepsMax == null && nullToAbsent
          ? const Value.absent()
          : Value(totalRepsMax),
    );
  }

  factory WorkoutSetRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return WorkoutSetRow(
      id: serializer.fromJson<String>(json['id']),
      sessionExerciseId: serializer.fromJson<String>(json['sessionExerciseId']),
      position: serializer.fromJson<int>(json['position']),
      isWarmup: serializer.fromJson<bool>(json['isWarmup']),
      weightKg: serializer.fromJson<double?>(json['weightKg']),
      addedWeightKg: serializer.fromJson<double?>(json['addedWeightKg']),
      reps: serializer.fromJson<int?>(json['reps']),
      durationSec: serializer.fromJson<int?>(json['durationSec']),
      distanceM: serializer.fromJson<double?>(json['distanceM']),
      bandLevel: serializer.fromJson<String?>(json['bandLevel']),
      rpe: serializer.fromJson<double?>(json['rpe']),
      rir: serializer.fromJson<int?>(json['rir']),
      restSec: serializer.fromJson<int?>(json['restSec']),
      note: serializer.fromJson<String?>(json['note']),
      completedAt: serializer.fromJson<DateTime?>(json['completedAt']),
      updatedAt: serializer.fromJson<DateTime>(json['updatedAt']),
      deletedAt: serializer.fromJson<DateTime?>(json['deletedAt']),
      plannedSetKey: serializer.fromJson<String?>(json['plannedSetKey']),
      targetReps: serializer.fromJson<int?>(json['targetReps']),
      targetWeightKg: serializer.fromJson<double?>(json['targetWeightKg']),
      isAmrap: serializer.fromJson<bool>(json['isAmrap']),
      targetRepsMax: serializer.fromJson<int?>(json['targetRepsMax']),
      targetRir: serializer.fromJson<int?>(json['targetRir']),
      targetRestSec: serializer.fromJson<int?>(json['targetRestSec']),
      setType: serializer.fromJson<String>(json['setType']),
      targetRpe: serializer.fromJson<double?>(json['targetRpe']),
      targetDurationSec: serializer.fromJson<int?>(json['targetDurationSec']),
      targetDurationMaxSec: serializer.fromJson<int?>(
        json['targetDurationMaxSec'],
      ),
      totalRepsMin: serializer.fromJson<int?>(json['totalRepsMin']),
      totalRepsMax: serializer.fromJson<int?>(json['totalRepsMax']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'sessionExerciseId': serializer.toJson<String>(sessionExerciseId),
      'position': serializer.toJson<int>(position),
      'isWarmup': serializer.toJson<bool>(isWarmup),
      'weightKg': serializer.toJson<double?>(weightKg),
      'addedWeightKg': serializer.toJson<double?>(addedWeightKg),
      'reps': serializer.toJson<int?>(reps),
      'durationSec': serializer.toJson<int?>(durationSec),
      'distanceM': serializer.toJson<double?>(distanceM),
      'bandLevel': serializer.toJson<String?>(bandLevel),
      'rpe': serializer.toJson<double?>(rpe),
      'rir': serializer.toJson<int?>(rir),
      'restSec': serializer.toJson<int?>(restSec),
      'note': serializer.toJson<String?>(note),
      'completedAt': serializer.toJson<DateTime?>(completedAt),
      'updatedAt': serializer.toJson<DateTime>(updatedAt),
      'deletedAt': serializer.toJson<DateTime?>(deletedAt),
      'plannedSetKey': serializer.toJson<String?>(plannedSetKey),
      'targetReps': serializer.toJson<int?>(targetReps),
      'targetWeightKg': serializer.toJson<double?>(targetWeightKg),
      'isAmrap': serializer.toJson<bool>(isAmrap),
      'targetRepsMax': serializer.toJson<int?>(targetRepsMax),
      'targetRir': serializer.toJson<int?>(targetRir),
      'targetRestSec': serializer.toJson<int?>(targetRestSec),
      'setType': serializer.toJson<String>(setType),
      'targetRpe': serializer.toJson<double?>(targetRpe),
      'targetDurationSec': serializer.toJson<int?>(targetDurationSec),
      'targetDurationMaxSec': serializer.toJson<int?>(targetDurationMaxSec),
      'totalRepsMin': serializer.toJson<int?>(totalRepsMin),
      'totalRepsMax': serializer.toJson<int?>(totalRepsMax),
    };
  }

  WorkoutSetRow copyWith({
    String? id,
    String? sessionExerciseId,
    int? position,
    bool? isWarmup,
    Value<double?> weightKg = const Value.absent(),
    Value<double?> addedWeightKg = const Value.absent(),
    Value<int?> reps = const Value.absent(),
    Value<int?> durationSec = const Value.absent(),
    Value<double?> distanceM = const Value.absent(),
    Value<String?> bandLevel = const Value.absent(),
    Value<double?> rpe = const Value.absent(),
    Value<int?> rir = const Value.absent(),
    Value<int?> restSec = const Value.absent(),
    Value<String?> note = const Value.absent(),
    Value<DateTime?> completedAt = const Value.absent(),
    DateTime? updatedAt,
    Value<DateTime?> deletedAt = const Value.absent(),
    Value<String?> plannedSetKey = const Value.absent(),
    Value<int?> targetReps = const Value.absent(),
    Value<double?> targetWeightKg = const Value.absent(),
    bool? isAmrap,
    Value<int?> targetRepsMax = const Value.absent(),
    Value<int?> targetRir = const Value.absent(),
    Value<int?> targetRestSec = const Value.absent(),
    String? setType,
    Value<double?> targetRpe = const Value.absent(),
    Value<int?> targetDurationSec = const Value.absent(),
    Value<int?> targetDurationMaxSec = const Value.absent(),
    Value<int?> totalRepsMin = const Value.absent(),
    Value<int?> totalRepsMax = const Value.absent(),
  }) => WorkoutSetRow(
    id: id ?? this.id,
    sessionExerciseId: sessionExerciseId ?? this.sessionExerciseId,
    position: position ?? this.position,
    isWarmup: isWarmup ?? this.isWarmup,
    weightKg: weightKg.present ? weightKg.value : this.weightKg,
    addedWeightKg: addedWeightKg.present
        ? addedWeightKg.value
        : this.addedWeightKg,
    reps: reps.present ? reps.value : this.reps,
    durationSec: durationSec.present ? durationSec.value : this.durationSec,
    distanceM: distanceM.present ? distanceM.value : this.distanceM,
    bandLevel: bandLevel.present ? bandLevel.value : this.bandLevel,
    rpe: rpe.present ? rpe.value : this.rpe,
    rir: rir.present ? rir.value : this.rir,
    restSec: restSec.present ? restSec.value : this.restSec,
    note: note.present ? note.value : this.note,
    completedAt: completedAt.present ? completedAt.value : this.completedAt,
    updatedAt: updatedAt ?? this.updatedAt,
    deletedAt: deletedAt.present ? deletedAt.value : this.deletedAt,
    plannedSetKey: plannedSetKey.present
        ? plannedSetKey.value
        : this.plannedSetKey,
    targetReps: targetReps.present ? targetReps.value : this.targetReps,
    targetWeightKg: targetWeightKg.present
        ? targetWeightKg.value
        : this.targetWeightKg,
    isAmrap: isAmrap ?? this.isAmrap,
    targetRepsMax: targetRepsMax.present
        ? targetRepsMax.value
        : this.targetRepsMax,
    targetRir: targetRir.present ? targetRir.value : this.targetRir,
    targetRestSec: targetRestSec.present
        ? targetRestSec.value
        : this.targetRestSec,
    setType: setType ?? this.setType,
    targetRpe: targetRpe.present ? targetRpe.value : this.targetRpe,
    targetDurationSec: targetDurationSec.present
        ? targetDurationSec.value
        : this.targetDurationSec,
    targetDurationMaxSec: targetDurationMaxSec.present
        ? targetDurationMaxSec.value
        : this.targetDurationMaxSec,
    totalRepsMin: totalRepsMin.present ? totalRepsMin.value : this.totalRepsMin,
    totalRepsMax: totalRepsMax.present ? totalRepsMax.value : this.totalRepsMax,
  );
  WorkoutSetRow copyWithCompanion(WorkoutSetsCompanion data) {
    return WorkoutSetRow(
      id: data.id.present ? data.id.value : this.id,
      sessionExerciseId: data.sessionExerciseId.present
          ? data.sessionExerciseId.value
          : this.sessionExerciseId,
      position: data.position.present ? data.position.value : this.position,
      isWarmup: data.isWarmup.present ? data.isWarmup.value : this.isWarmup,
      weightKg: data.weightKg.present ? data.weightKg.value : this.weightKg,
      addedWeightKg: data.addedWeightKg.present
          ? data.addedWeightKg.value
          : this.addedWeightKg,
      reps: data.reps.present ? data.reps.value : this.reps,
      durationSec: data.durationSec.present
          ? data.durationSec.value
          : this.durationSec,
      distanceM: data.distanceM.present ? data.distanceM.value : this.distanceM,
      bandLevel: data.bandLevel.present ? data.bandLevel.value : this.bandLevel,
      rpe: data.rpe.present ? data.rpe.value : this.rpe,
      rir: data.rir.present ? data.rir.value : this.rir,
      restSec: data.restSec.present ? data.restSec.value : this.restSec,
      note: data.note.present ? data.note.value : this.note,
      completedAt: data.completedAt.present
          ? data.completedAt.value
          : this.completedAt,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
      deletedAt: data.deletedAt.present ? data.deletedAt.value : this.deletedAt,
      plannedSetKey: data.plannedSetKey.present
          ? data.plannedSetKey.value
          : this.plannedSetKey,
      targetReps: data.targetReps.present
          ? data.targetReps.value
          : this.targetReps,
      targetWeightKg: data.targetWeightKg.present
          ? data.targetWeightKg.value
          : this.targetWeightKg,
      isAmrap: data.isAmrap.present ? data.isAmrap.value : this.isAmrap,
      targetRepsMax: data.targetRepsMax.present
          ? data.targetRepsMax.value
          : this.targetRepsMax,
      targetRir: data.targetRir.present ? data.targetRir.value : this.targetRir,
      targetRestSec: data.targetRestSec.present
          ? data.targetRestSec.value
          : this.targetRestSec,
      setType: data.setType.present ? data.setType.value : this.setType,
      targetRpe: data.targetRpe.present ? data.targetRpe.value : this.targetRpe,
      targetDurationSec: data.targetDurationSec.present
          ? data.targetDurationSec.value
          : this.targetDurationSec,
      targetDurationMaxSec: data.targetDurationMaxSec.present
          ? data.targetDurationMaxSec.value
          : this.targetDurationMaxSec,
      totalRepsMin: data.totalRepsMin.present
          ? data.totalRepsMin.value
          : this.totalRepsMin,
      totalRepsMax: data.totalRepsMax.present
          ? data.totalRepsMax.value
          : this.totalRepsMax,
    );
  }

  @override
  String toString() {
    return (StringBuffer('WorkoutSetRow(')
          ..write('id: $id, ')
          ..write('sessionExerciseId: $sessionExerciseId, ')
          ..write('position: $position, ')
          ..write('isWarmup: $isWarmup, ')
          ..write('weightKg: $weightKg, ')
          ..write('addedWeightKg: $addedWeightKg, ')
          ..write('reps: $reps, ')
          ..write('durationSec: $durationSec, ')
          ..write('distanceM: $distanceM, ')
          ..write('bandLevel: $bandLevel, ')
          ..write('rpe: $rpe, ')
          ..write('rir: $rir, ')
          ..write('restSec: $restSec, ')
          ..write('note: $note, ')
          ..write('completedAt: $completedAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('deletedAt: $deletedAt, ')
          ..write('plannedSetKey: $plannedSetKey, ')
          ..write('targetReps: $targetReps, ')
          ..write('targetWeightKg: $targetWeightKg, ')
          ..write('isAmrap: $isAmrap, ')
          ..write('targetRepsMax: $targetRepsMax, ')
          ..write('targetRir: $targetRir, ')
          ..write('targetRestSec: $targetRestSec, ')
          ..write('setType: $setType, ')
          ..write('targetRpe: $targetRpe, ')
          ..write('targetDurationSec: $targetDurationSec, ')
          ..write('targetDurationMaxSec: $targetDurationMaxSec, ')
          ..write('totalRepsMin: $totalRepsMin, ')
          ..write('totalRepsMax: $totalRepsMax')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hashAll([
    id,
    sessionExerciseId,
    position,
    isWarmup,
    weightKg,
    addedWeightKg,
    reps,
    durationSec,
    distanceM,
    bandLevel,
    rpe,
    rir,
    restSec,
    note,
    completedAt,
    updatedAt,
    deletedAt,
    plannedSetKey,
    targetReps,
    targetWeightKg,
    isAmrap,
    targetRepsMax,
    targetRir,
    targetRestSec,
    setType,
    targetRpe,
    targetDurationSec,
    targetDurationMaxSec,
    totalRepsMin,
    totalRepsMax,
  ]);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is WorkoutSetRow &&
          other.id == this.id &&
          other.sessionExerciseId == this.sessionExerciseId &&
          other.position == this.position &&
          other.isWarmup == this.isWarmup &&
          other.weightKg == this.weightKg &&
          other.addedWeightKg == this.addedWeightKg &&
          other.reps == this.reps &&
          other.durationSec == this.durationSec &&
          other.distanceM == this.distanceM &&
          other.bandLevel == this.bandLevel &&
          other.rpe == this.rpe &&
          other.rir == this.rir &&
          other.restSec == this.restSec &&
          other.note == this.note &&
          other.completedAt == this.completedAt &&
          other.updatedAt == this.updatedAt &&
          other.deletedAt == this.deletedAt &&
          other.plannedSetKey == this.plannedSetKey &&
          other.targetReps == this.targetReps &&
          other.targetWeightKg == this.targetWeightKg &&
          other.isAmrap == this.isAmrap &&
          other.targetRepsMax == this.targetRepsMax &&
          other.targetRir == this.targetRir &&
          other.targetRestSec == this.targetRestSec &&
          other.setType == this.setType &&
          other.targetRpe == this.targetRpe &&
          other.targetDurationSec == this.targetDurationSec &&
          other.targetDurationMaxSec == this.targetDurationMaxSec &&
          other.totalRepsMin == this.totalRepsMin &&
          other.totalRepsMax == this.totalRepsMax);
}

class WorkoutSetsCompanion extends UpdateCompanion<WorkoutSetRow> {
  final Value<String> id;
  final Value<String> sessionExerciseId;
  final Value<int> position;
  final Value<bool> isWarmup;
  final Value<double?> weightKg;
  final Value<double?> addedWeightKg;
  final Value<int?> reps;
  final Value<int?> durationSec;
  final Value<double?> distanceM;
  final Value<String?> bandLevel;
  final Value<double?> rpe;
  final Value<int?> rir;
  final Value<int?> restSec;
  final Value<String?> note;
  final Value<DateTime?> completedAt;
  final Value<DateTime> updatedAt;
  final Value<DateTime?> deletedAt;
  final Value<String?> plannedSetKey;
  final Value<int?> targetReps;
  final Value<double?> targetWeightKg;
  final Value<bool> isAmrap;
  final Value<int?> targetRepsMax;
  final Value<int?> targetRir;
  final Value<int?> targetRestSec;
  final Value<String> setType;
  final Value<double?> targetRpe;
  final Value<int?> targetDurationSec;
  final Value<int?> targetDurationMaxSec;
  final Value<int?> totalRepsMin;
  final Value<int?> totalRepsMax;
  final Value<int> rowid;
  const WorkoutSetsCompanion({
    this.id = const Value.absent(),
    this.sessionExerciseId = const Value.absent(),
    this.position = const Value.absent(),
    this.isWarmup = const Value.absent(),
    this.weightKg = const Value.absent(),
    this.addedWeightKg = const Value.absent(),
    this.reps = const Value.absent(),
    this.durationSec = const Value.absent(),
    this.distanceM = const Value.absent(),
    this.bandLevel = const Value.absent(),
    this.rpe = const Value.absent(),
    this.rir = const Value.absent(),
    this.restSec = const Value.absent(),
    this.note = const Value.absent(),
    this.completedAt = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.deletedAt = const Value.absent(),
    this.plannedSetKey = const Value.absent(),
    this.targetReps = const Value.absent(),
    this.targetWeightKg = const Value.absent(),
    this.isAmrap = const Value.absent(),
    this.targetRepsMax = const Value.absent(),
    this.targetRir = const Value.absent(),
    this.targetRestSec = const Value.absent(),
    this.setType = const Value.absent(),
    this.targetRpe = const Value.absent(),
    this.targetDurationSec = const Value.absent(),
    this.targetDurationMaxSec = const Value.absent(),
    this.totalRepsMin = const Value.absent(),
    this.totalRepsMax = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  WorkoutSetsCompanion.insert({
    required String id,
    required String sessionExerciseId,
    required int position,
    this.isWarmup = const Value.absent(),
    this.weightKg = const Value.absent(),
    this.addedWeightKg = const Value.absent(),
    this.reps = const Value.absent(),
    this.durationSec = const Value.absent(),
    this.distanceM = const Value.absent(),
    this.bandLevel = const Value.absent(),
    this.rpe = const Value.absent(),
    this.rir = const Value.absent(),
    this.restSec = const Value.absent(),
    this.note = const Value.absent(),
    this.completedAt = const Value.absent(),
    required DateTime updatedAt,
    this.deletedAt = const Value.absent(),
    this.plannedSetKey = const Value.absent(),
    this.targetReps = const Value.absent(),
    this.targetWeightKg = const Value.absent(),
    this.isAmrap = const Value.absent(),
    this.targetRepsMax = const Value.absent(),
    this.targetRir = const Value.absent(),
    this.targetRestSec = const Value.absent(),
    this.setType = const Value.absent(),
    this.targetRpe = const Value.absent(),
    this.targetDurationSec = const Value.absent(),
    this.targetDurationMaxSec = const Value.absent(),
    this.totalRepsMin = const Value.absent(),
    this.totalRepsMax = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       sessionExerciseId = Value(sessionExerciseId),
       position = Value(position),
       updatedAt = Value(updatedAt);
  static Insertable<WorkoutSetRow> custom({
    Expression<String>? id,
    Expression<String>? sessionExerciseId,
    Expression<int>? position,
    Expression<bool>? isWarmup,
    Expression<double>? weightKg,
    Expression<double>? addedWeightKg,
    Expression<int>? reps,
    Expression<int>? durationSec,
    Expression<double>? distanceM,
    Expression<String>? bandLevel,
    Expression<double>? rpe,
    Expression<int>? rir,
    Expression<int>? restSec,
    Expression<String>? note,
    Expression<DateTime>? completedAt,
    Expression<DateTime>? updatedAt,
    Expression<DateTime>? deletedAt,
    Expression<String>? plannedSetKey,
    Expression<int>? targetReps,
    Expression<double>? targetWeightKg,
    Expression<bool>? isAmrap,
    Expression<int>? targetRepsMax,
    Expression<int>? targetRir,
    Expression<int>? targetRestSec,
    Expression<String>? setType,
    Expression<double>? targetRpe,
    Expression<int>? targetDurationSec,
    Expression<int>? targetDurationMaxSec,
    Expression<int>? totalRepsMin,
    Expression<int>? totalRepsMax,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (sessionExerciseId != null) 'session_exercise_id': sessionExerciseId,
      if (position != null) 'position': position,
      if (isWarmup != null) 'is_warmup': isWarmup,
      if (weightKg != null) 'weight_kg': weightKg,
      if (addedWeightKg != null) 'added_weight_kg': addedWeightKg,
      if (reps != null) 'reps': reps,
      if (durationSec != null) 'duration_sec': durationSec,
      if (distanceM != null) 'distance_m': distanceM,
      if (bandLevel != null) 'band_level': bandLevel,
      if (rpe != null) 'rpe': rpe,
      if (rir != null) 'rir': rir,
      if (restSec != null) 'rest_sec': restSec,
      if (note != null) 'note': note,
      if (completedAt != null) 'completed_at': completedAt,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (deletedAt != null) 'deleted_at': deletedAt,
      if (plannedSetKey != null) 'planned_set_key': plannedSetKey,
      if (targetReps != null) 'target_reps': targetReps,
      if (targetWeightKg != null) 'target_weight_kg': targetWeightKg,
      if (isAmrap != null) 'is_amrap': isAmrap,
      if (targetRepsMax != null) 'target_reps_max': targetRepsMax,
      if (targetRir != null) 'target_rir': targetRir,
      if (targetRestSec != null) 'target_rest_sec': targetRestSec,
      if (setType != null) 'set_type': setType,
      if (targetRpe != null) 'target_rpe': targetRpe,
      if (targetDurationSec != null) 'target_duration_sec': targetDurationSec,
      if (targetDurationMaxSec != null)
        'target_duration_max_sec': targetDurationMaxSec,
      if (totalRepsMin != null) 'total_reps_min': totalRepsMin,
      if (totalRepsMax != null) 'total_reps_max': totalRepsMax,
      if (rowid != null) 'rowid': rowid,
    });
  }

  WorkoutSetsCompanion copyWith({
    Value<String>? id,
    Value<String>? sessionExerciseId,
    Value<int>? position,
    Value<bool>? isWarmup,
    Value<double?>? weightKg,
    Value<double?>? addedWeightKg,
    Value<int?>? reps,
    Value<int?>? durationSec,
    Value<double?>? distanceM,
    Value<String?>? bandLevel,
    Value<double?>? rpe,
    Value<int?>? rir,
    Value<int?>? restSec,
    Value<String?>? note,
    Value<DateTime?>? completedAt,
    Value<DateTime>? updatedAt,
    Value<DateTime?>? deletedAt,
    Value<String?>? plannedSetKey,
    Value<int?>? targetReps,
    Value<double?>? targetWeightKg,
    Value<bool>? isAmrap,
    Value<int?>? targetRepsMax,
    Value<int?>? targetRir,
    Value<int?>? targetRestSec,
    Value<String>? setType,
    Value<double?>? targetRpe,
    Value<int?>? targetDurationSec,
    Value<int?>? targetDurationMaxSec,
    Value<int?>? totalRepsMin,
    Value<int?>? totalRepsMax,
    Value<int>? rowid,
  }) {
    return WorkoutSetsCompanion(
      id: id ?? this.id,
      sessionExerciseId: sessionExerciseId ?? this.sessionExerciseId,
      position: position ?? this.position,
      isWarmup: isWarmup ?? this.isWarmup,
      weightKg: weightKg ?? this.weightKg,
      addedWeightKg: addedWeightKg ?? this.addedWeightKg,
      reps: reps ?? this.reps,
      durationSec: durationSec ?? this.durationSec,
      distanceM: distanceM ?? this.distanceM,
      bandLevel: bandLevel ?? this.bandLevel,
      rpe: rpe ?? this.rpe,
      rir: rir ?? this.rir,
      restSec: restSec ?? this.restSec,
      note: note ?? this.note,
      completedAt: completedAt ?? this.completedAt,
      updatedAt: updatedAt ?? this.updatedAt,
      deletedAt: deletedAt ?? this.deletedAt,
      plannedSetKey: plannedSetKey ?? this.plannedSetKey,
      targetReps: targetReps ?? this.targetReps,
      targetWeightKg: targetWeightKg ?? this.targetWeightKg,
      isAmrap: isAmrap ?? this.isAmrap,
      targetRepsMax: targetRepsMax ?? this.targetRepsMax,
      targetRir: targetRir ?? this.targetRir,
      targetRestSec: targetRestSec ?? this.targetRestSec,
      setType: setType ?? this.setType,
      targetRpe: targetRpe ?? this.targetRpe,
      targetDurationSec: targetDurationSec ?? this.targetDurationSec,
      targetDurationMaxSec: targetDurationMaxSec ?? this.targetDurationMaxSec,
      totalRepsMin: totalRepsMin ?? this.totalRepsMin,
      totalRepsMax: totalRepsMax ?? this.totalRepsMax,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (sessionExerciseId.present) {
      map['session_exercise_id'] = Variable<String>(sessionExerciseId.value);
    }
    if (position.present) {
      map['position'] = Variable<int>(position.value);
    }
    if (isWarmup.present) {
      map['is_warmup'] = Variable<bool>(isWarmup.value);
    }
    if (weightKg.present) {
      map['weight_kg'] = Variable<double>(weightKg.value);
    }
    if (addedWeightKg.present) {
      map['added_weight_kg'] = Variable<double>(addedWeightKg.value);
    }
    if (reps.present) {
      map['reps'] = Variable<int>(reps.value);
    }
    if (durationSec.present) {
      map['duration_sec'] = Variable<int>(durationSec.value);
    }
    if (distanceM.present) {
      map['distance_m'] = Variable<double>(distanceM.value);
    }
    if (bandLevel.present) {
      map['band_level'] = Variable<String>(bandLevel.value);
    }
    if (rpe.present) {
      map['rpe'] = Variable<double>(rpe.value);
    }
    if (rir.present) {
      map['rir'] = Variable<int>(rir.value);
    }
    if (restSec.present) {
      map['rest_sec'] = Variable<int>(restSec.value);
    }
    if (note.present) {
      map['note'] = Variable<String>(note.value);
    }
    if (completedAt.present) {
      map['completed_at'] = Variable<DateTime>(completedAt.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<DateTime>(updatedAt.value);
    }
    if (deletedAt.present) {
      map['deleted_at'] = Variable<DateTime>(deletedAt.value);
    }
    if (plannedSetKey.present) {
      map['planned_set_key'] = Variable<String>(plannedSetKey.value);
    }
    if (targetReps.present) {
      map['target_reps'] = Variable<int>(targetReps.value);
    }
    if (targetWeightKg.present) {
      map['target_weight_kg'] = Variable<double>(targetWeightKg.value);
    }
    if (isAmrap.present) {
      map['is_amrap'] = Variable<bool>(isAmrap.value);
    }
    if (targetRepsMax.present) {
      map['target_reps_max'] = Variable<int>(targetRepsMax.value);
    }
    if (targetRir.present) {
      map['target_rir'] = Variable<int>(targetRir.value);
    }
    if (targetRestSec.present) {
      map['target_rest_sec'] = Variable<int>(targetRestSec.value);
    }
    if (setType.present) {
      map['set_type'] = Variable<String>(setType.value);
    }
    if (targetRpe.present) {
      map['target_rpe'] = Variable<double>(targetRpe.value);
    }
    if (targetDurationSec.present) {
      map['target_duration_sec'] = Variable<int>(targetDurationSec.value);
    }
    if (targetDurationMaxSec.present) {
      map['target_duration_max_sec'] = Variable<int>(
        targetDurationMaxSec.value,
      );
    }
    if (totalRepsMin.present) {
      map['total_reps_min'] = Variable<int>(totalRepsMin.value);
    }
    if (totalRepsMax.present) {
      map['total_reps_max'] = Variable<int>(totalRepsMax.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('WorkoutSetsCompanion(')
          ..write('id: $id, ')
          ..write('sessionExerciseId: $sessionExerciseId, ')
          ..write('position: $position, ')
          ..write('isWarmup: $isWarmup, ')
          ..write('weightKg: $weightKg, ')
          ..write('addedWeightKg: $addedWeightKg, ')
          ..write('reps: $reps, ')
          ..write('durationSec: $durationSec, ')
          ..write('distanceM: $distanceM, ')
          ..write('bandLevel: $bandLevel, ')
          ..write('rpe: $rpe, ')
          ..write('rir: $rir, ')
          ..write('restSec: $restSec, ')
          ..write('note: $note, ')
          ..write('completedAt: $completedAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('deletedAt: $deletedAt, ')
          ..write('plannedSetKey: $plannedSetKey, ')
          ..write('targetReps: $targetReps, ')
          ..write('targetWeightKg: $targetWeightKg, ')
          ..write('isAmrap: $isAmrap, ')
          ..write('targetRepsMax: $targetRepsMax, ')
          ..write('targetRir: $targetRir, ')
          ..write('targetRestSec: $targetRestSec, ')
          ..write('setType: $setType, ')
          ..write('targetRpe: $targetRpe, ')
          ..write('targetDurationSec: $targetDurationSec, ')
          ..write('targetDurationMaxSec: $targetDurationMaxSec, ')
          ..write('totalRepsMin: $totalRepsMin, ')
          ..write('totalRepsMax: $totalRepsMax, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $BodyMeasurementsTable extends BodyMeasurements
    with TableInfo<$BodyMeasurementsTable, BodyMeasurementRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $BodyMeasurementsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _measuredAtMeta = const VerificationMeta(
    'measuredAt',
  );
  @override
  late final GeneratedColumn<DateTime> measuredAt = GeneratedColumn<DateTime>(
    'measured_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _weightKgMeta = const VerificationMeta(
    'weightKg',
  );
  @override
  late final GeneratedColumn<double> weightKg = GeneratedColumn<double>(
    'weight_kg',
    aliasedName,
    true,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _sourceMeta = const VerificationMeta('source');
  @override
  late final GeneratedColumn<String> source = GeneratedColumn<String>(
    'source',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('MANUAL'),
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<DateTime> updatedAt = GeneratedColumn<DateTime>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _deletedAtMeta = const VerificationMeta(
    'deletedAt',
  );
  @override
  late final GeneratedColumn<DateTime> deletedAt = GeneratedColumn<DateTime>(
    'deleted_at',
    aliasedName,
    true,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _importBatchIdMeta = const VerificationMeta(
    'importBatchId',
  );
  @override
  late final GeneratedColumn<String> importBatchId = GeneratedColumn<String>(
    'import_batch_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _bodyFatPctMeta = const VerificationMeta(
    'bodyFatPct',
  );
  @override
  late final GeneratedColumn<double> bodyFatPct = GeneratedColumn<double>(
    'body_fat_pct',
    aliasedName,
    true,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _skeletalMuscleKgMeta = const VerificationMeta(
    'skeletalMuscleKg',
  );
  @override
  late final GeneratedColumn<double> skeletalMuscleKg = GeneratedColumn<double>(
    'skeletal_muscle_kg',
    aliasedName,
    true,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _bodyFatMassKgMeta = const VerificationMeta(
    'bodyFatMassKg',
  );
  @override
  late final GeneratedColumn<double> bodyFatMassKg = GeneratedColumn<double>(
    'body_fat_mass_kg',
    aliasedName,
    true,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _leanBodyMassKgMeta = const VerificationMeta(
    'leanBodyMassKg',
  );
  @override
  late final GeneratedColumn<double> leanBodyMassKg = GeneratedColumn<double>(
    'lean_body_mass_kg',
    aliasedName,
    true,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _totalBodyWaterKgMeta = const VerificationMeta(
    'totalBodyWaterKg',
  );
  @override
  late final GeneratedColumn<double> totalBodyWaterKg = GeneratedColumn<double>(
    'total_body_water_kg',
    aliasedName,
    true,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _proteinKgMeta = const VerificationMeta(
    'proteinKg',
  );
  @override
  late final GeneratedColumn<double> proteinKg = GeneratedColumn<double>(
    'protein_kg',
    aliasedName,
    true,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _mineralKgMeta = const VerificationMeta(
    'mineralKg',
  );
  @override
  late final GeneratedColumn<double> mineralKg = GeneratedColumn<double>(
    'mineral_kg',
    aliasedName,
    true,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _boneMassKgMeta = const VerificationMeta(
    'boneMassKg',
  );
  @override
  late final GeneratedColumn<double> boneMassKg = GeneratedColumn<double>(
    'bone_mass_kg',
    aliasedName,
    true,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _visceralFatLevelMeta = const VerificationMeta(
    'visceralFatLevel',
  );
  @override
  late final GeneratedColumn<int> visceralFatLevel = GeneratedColumn<int>(
    'visceral_fat_level',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _bmrKcalMeta = const VerificationMeta(
    'bmrKcal',
  );
  @override
  late final GeneratedColumn<int> bmrKcal = GeneratedColumn<int>(
    'bmr_kcal',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _inbodyScoreMeta = const VerificationMeta(
    'inbodyScore',
  );
  @override
  late final GeneratedColumn<int> inbodyScore = GeneratedColumn<int>(
    'inbody_score',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _externalKeyMeta = const VerificationMeta(
    'externalKey',
  );
  @override
  late final GeneratedColumn<String> externalKey = GeneratedColumn<String>(
    'external_key',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    measuredAt,
    weightKg,
    source,
    updatedAt,
    deletedAt,
    importBatchId,
    bodyFatPct,
    skeletalMuscleKg,
    bodyFatMassKg,
    leanBodyMassKg,
    totalBodyWaterKg,
    proteinKg,
    mineralKg,
    boneMassKg,
    visceralFatLevel,
    bmrKcal,
    inbodyScore,
    externalKey,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'body_measurements';
  @override
  VerificationContext validateIntegrity(
    Insertable<BodyMeasurementRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('measured_at')) {
      context.handle(
        _measuredAtMeta,
        measuredAt.isAcceptableOrUnknown(data['measured_at']!, _measuredAtMeta),
      );
    } else if (isInserting) {
      context.missing(_measuredAtMeta);
    }
    if (data.containsKey('weight_kg')) {
      context.handle(
        _weightKgMeta,
        weightKg.isAcceptableOrUnknown(data['weight_kg']!, _weightKgMeta),
      );
    }
    if (data.containsKey('source')) {
      context.handle(
        _sourceMeta,
        source.isAcceptableOrUnknown(data['source']!, _sourceMeta),
      );
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    if (data.containsKey('deleted_at')) {
      context.handle(
        _deletedAtMeta,
        deletedAt.isAcceptableOrUnknown(data['deleted_at']!, _deletedAtMeta),
      );
    }
    if (data.containsKey('import_batch_id')) {
      context.handle(
        _importBatchIdMeta,
        importBatchId.isAcceptableOrUnknown(
          data['import_batch_id']!,
          _importBatchIdMeta,
        ),
      );
    }
    if (data.containsKey('body_fat_pct')) {
      context.handle(
        _bodyFatPctMeta,
        bodyFatPct.isAcceptableOrUnknown(
          data['body_fat_pct']!,
          _bodyFatPctMeta,
        ),
      );
    }
    if (data.containsKey('skeletal_muscle_kg')) {
      context.handle(
        _skeletalMuscleKgMeta,
        skeletalMuscleKg.isAcceptableOrUnknown(
          data['skeletal_muscle_kg']!,
          _skeletalMuscleKgMeta,
        ),
      );
    }
    if (data.containsKey('body_fat_mass_kg')) {
      context.handle(
        _bodyFatMassKgMeta,
        bodyFatMassKg.isAcceptableOrUnknown(
          data['body_fat_mass_kg']!,
          _bodyFatMassKgMeta,
        ),
      );
    }
    if (data.containsKey('lean_body_mass_kg')) {
      context.handle(
        _leanBodyMassKgMeta,
        leanBodyMassKg.isAcceptableOrUnknown(
          data['lean_body_mass_kg']!,
          _leanBodyMassKgMeta,
        ),
      );
    }
    if (data.containsKey('total_body_water_kg')) {
      context.handle(
        _totalBodyWaterKgMeta,
        totalBodyWaterKg.isAcceptableOrUnknown(
          data['total_body_water_kg']!,
          _totalBodyWaterKgMeta,
        ),
      );
    }
    if (data.containsKey('protein_kg')) {
      context.handle(
        _proteinKgMeta,
        proteinKg.isAcceptableOrUnknown(data['protein_kg']!, _proteinKgMeta),
      );
    }
    if (data.containsKey('mineral_kg')) {
      context.handle(
        _mineralKgMeta,
        mineralKg.isAcceptableOrUnknown(data['mineral_kg']!, _mineralKgMeta),
      );
    }
    if (data.containsKey('bone_mass_kg')) {
      context.handle(
        _boneMassKgMeta,
        boneMassKg.isAcceptableOrUnknown(
          data['bone_mass_kg']!,
          _boneMassKgMeta,
        ),
      );
    }
    if (data.containsKey('visceral_fat_level')) {
      context.handle(
        _visceralFatLevelMeta,
        visceralFatLevel.isAcceptableOrUnknown(
          data['visceral_fat_level']!,
          _visceralFatLevelMeta,
        ),
      );
    }
    if (data.containsKey('bmr_kcal')) {
      context.handle(
        _bmrKcalMeta,
        bmrKcal.isAcceptableOrUnknown(data['bmr_kcal']!, _bmrKcalMeta),
      );
    }
    if (data.containsKey('inbody_score')) {
      context.handle(
        _inbodyScoreMeta,
        inbodyScore.isAcceptableOrUnknown(
          data['inbody_score']!,
          _inbodyScoreMeta,
        ),
      );
    }
    if (data.containsKey('external_key')) {
      context.handle(
        _externalKeyMeta,
        externalKey.isAcceptableOrUnknown(
          data['external_key']!,
          _externalKeyMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  BodyMeasurementRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return BodyMeasurementRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      measuredAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}measured_at'],
      )!,
      weightKg: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}weight_kg'],
      ),
      source: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}source'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}updated_at'],
      )!,
      deletedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}deleted_at'],
      ),
      importBatchId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}import_batch_id'],
      ),
      bodyFatPct: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}body_fat_pct'],
      ),
      skeletalMuscleKg: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}skeletal_muscle_kg'],
      ),
      bodyFatMassKg: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}body_fat_mass_kg'],
      ),
      leanBodyMassKg: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}lean_body_mass_kg'],
      ),
      totalBodyWaterKg: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}total_body_water_kg'],
      ),
      proteinKg: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}protein_kg'],
      ),
      mineralKg: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}mineral_kg'],
      ),
      boneMassKg: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}bone_mass_kg'],
      ),
      visceralFatLevel: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}visceral_fat_level'],
      ),
      bmrKcal: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}bmr_kcal'],
      ),
      inbodyScore: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}inbody_score'],
      ),
      externalKey: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}external_key'],
      ),
    );
  }

  @override
  $BodyMeasurementsTable createAlias(String alias) {
    return $BodyMeasurementsTable(attachedDatabase, alias);
  }
}

class BodyMeasurementRow extends DataClass
    implements Insertable<BodyMeasurementRow> {
  final String id;
  final DateTime measuredAt;

  /// v6: 체중도 비울 수 있다(체지방률·골격근량만 잰 날). 셋 중 하나 이상은 앱이 보장한다.
  final double? weightKg;
  final String source;
  final DateTime updatedAt;
  final DateTime? deletedAt;
  final String? importBatchId;
  final double? bodyFatPct;
  final double? skeletalMuscleKg;
  final double? bodyFatMassKg;
  final double? leanBodyMassKg;
  final double? totalBodyWaterKg;
  final double? proteinKg;
  final double? mineralKg;
  final double? boneMassKg;
  final int? visceralFatLevel;
  final int? bmrKcal;
  final int? inbodyScore;
  final String? externalKey;
  const BodyMeasurementRow({
    required this.id,
    required this.measuredAt,
    this.weightKg,
    required this.source,
    required this.updatedAt,
    this.deletedAt,
    this.importBatchId,
    this.bodyFatPct,
    this.skeletalMuscleKg,
    this.bodyFatMassKg,
    this.leanBodyMassKg,
    this.totalBodyWaterKg,
    this.proteinKg,
    this.mineralKg,
    this.boneMassKg,
    this.visceralFatLevel,
    this.bmrKcal,
    this.inbodyScore,
    this.externalKey,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['measured_at'] = Variable<DateTime>(measuredAt);
    if (!nullToAbsent || weightKg != null) {
      map['weight_kg'] = Variable<double>(weightKg);
    }
    map['source'] = Variable<String>(source);
    map['updated_at'] = Variable<DateTime>(updatedAt);
    if (!nullToAbsent || deletedAt != null) {
      map['deleted_at'] = Variable<DateTime>(deletedAt);
    }
    if (!nullToAbsent || importBatchId != null) {
      map['import_batch_id'] = Variable<String>(importBatchId);
    }
    if (!nullToAbsent || bodyFatPct != null) {
      map['body_fat_pct'] = Variable<double>(bodyFatPct);
    }
    if (!nullToAbsent || skeletalMuscleKg != null) {
      map['skeletal_muscle_kg'] = Variable<double>(skeletalMuscleKg);
    }
    if (!nullToAbsent || bodyFatMassKg != null) {
      map['body_fat_mass_kg'] = Variable<double>(bodyFatMassKg);
    }
    if (!nullToAbsent || leanBodyMassKg != null) {
      map['lean_body_mass_kg'] = Variable<double>(leanBodyMassKg);
    }
    if (!nullToAbsent || totalBodyWaterKg != null) {
      map['total_body_water_kg'] = Variable<double>(totalBodyWaterKg);
    }
    if (!nullToAbsent || proteinKg != null) {
      map['protein_kg'] = Variable<double>(proteinKg);
    }
    if (!nullToAbsent || mineralKg != null) {
      map['mineral_kg'] = Variable<double>(mineralKg);
    }
    if (!nullToAbsent || boneMassKg != null) {
      map['bone_mass_kg'] = Variable<double>(boneMassKg);
    }
    if (!nullToAbsent || visceralFatLevel != null) {
      map['visceral_fat_level'] = Variable<int>(visceralFatLevel);
    }
    if (!nullToAbsent || bmrKcal != null) {
      map['bmr_kcal'] = Variable<int>(bmrKcal);
    }
    if (!nullToAbsent || inbodyScore != null) {
      map['inbody_score'] = Variable<int>(inbodyScore);
    }
    if (!nullToAbsent || externalKey != null) {
      map['external_key'] = Variable<String>(externalKey);
    }
    return map;
  }

  BodyMeasurementsCompanion toCompanion(bool nullToAbsent) {
    return BodyMeasurementsCompanion(
      id: Value(id),
      measuredAt: Value(measuredAt),
      weightKg: weightKg == null && nullToAbsent
          ? const Value.absent()
          : Value(weightKg),
      source: Value(source),
      updatedAt: Value(updatedAt),
      deletedAt: deletedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(deletedAt),
      importBatchId: importBatchId == null && nullToAbsent
          ? const Value.absent()
          : Value(importBatchId),
      bodyFatPct: bodyFatPct == null && nullToAbsent
          ? const Value.absent()
          : Value(bodyFatPct),
      skeletalMuscleKg: skeletalMuscleKg == null && nullToAbsent
          ? const Value.absent()
          : Value(skeletalMuscleKg),
      bodyFatMassKg: bodyFatMassKg == null && nullToAbsent
          ? const Value.absent()
          : Value(bodyFatMassKg),
      leanBodyMassKg: leanBodyMassKg == null && nullToAbsent
          ? const Value.absent()
          : Value(leanBodyMassKg),
      totalBodyWaterKg: totalBodyWaterKg == null && nullToAbsent
          ? const Value.absent()
          : Value(totalBodyWaterKg),
      proteinKg: proteinKg == null && nullToAbsent
          ? const Value.absent()
          : Value(proteinKg),
      mineralKg: mineralKg == null && nullToAbsent
          ? const Value.absent()
          : Value(mineralKg),
      boneMassKg: boneMassKg == null && nullToAbsent
          ? const Value.absent()
          : Value(boneMassKg),
      visceralFatLevel: visceralFatLevel == null && nullToAbsent
          ? const Value.absent()
          : Value(visceralFatLevel),
      bmrKcal: bmrKcal == null && nullToAbsent
          ? const Value.absent()
          : Value(bmrKcal),
      inbodyScore: inbodyScore == null && nullToAbsent
          ? const Value.absent()
          : Value(inbodyScore),
      externalKey: externalKey == null && nullToAbsent
          ? const Value.absent()
          : Value(externalKey),
    );
  }

  factory BodyMeasurementRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return BodyMeasurementRow(
      id: serializer.fromJson<String>(json['id']),
      measuredAt: serializer.fromJson<DateTime>(json['measuredAt']),
      weightKg: serializer.fromJson<double?>(json['weightKg']),
      source: serializer.fromJson<String>(json['source']),
      updatedAt: serializer.fromJson<DateTime>(json['updatedAt']),
      deletedAt: serializer.fromJson<DateTime?>(json['deletedAt']),
      importBatchId: serializer.fromJson<String?>(json['importBatchId']),
      bodyFatPct: serializer.fromJson<double?>(json['bodyFatPct']),
      skeletalMuscleKg: serializer.fromJson<double?>(json['skeletalMuscleKg']),
      bodyFatMassKg: serializer.fromJson<double?>(json['bodyFatMassKg']),
      leanBodyMassKg: serializer.fromJson<double?>(json['leanBodyMassKg']),
      totalBodyWaterKg: serializer.fromJson<double?>(json['totalBodyWaterKg']),
      proteinKg: serializer.fromJson<double?>(json['proteinKg']),
      mineralKg: serializer.fromJson<double?>(json['mineralKg']),
      boneMassKg: serializer.fromJson<double?>(json['boneMassKg']),
      visceralFatLevel: serializer.fromJson<int?>(json['visceralFatLevel']),
      bmrKcal: serializer.fromJson<int?>(json['bmrKcal']),
      inbodyScore: serializer.fromJson<int?>(json['inbodyScore']),
      externalKey: serializer.fromJson<String?>(json['externalKey']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'measuredAt': serializer.toJson<DateTime>(measuredAt),
      'weightKg': serializer.toJson<double?>(weightKg),
      'source': serializer.toJson<String>(source),
      'updatedAt': serializer.toJson<DateTime>(updatedAt),
      'deletedAt': serializer.toJson<DateTime?>(deletedAt),
      'importBatchId': serializer.toJson<String?>(importBatchId),
      'bodyFatPct': serializer.toJson<double?>(bodyFatPct),
      'skeletalMuscleKg': serializer.toJson<double?>(skeletalMuscleKg),
      'bodyFatMassKg': serializer.toJson<double?>(bodyFatMassKg),
      'leanBodyMassKg': serializer.toJson<double?>(leanBodyMassKg),
      'totalBodyWaterKg': serializer.toJson<double?>(totalBodyWaterKg),
      'proteinKg': serializer.toJson<double?>(proteinKg),
      'mineralKg': serializer.toJson<double?>(mineralKg),
      'boneMassKg': serializer.toJson<double?>(boneMassKg),
      'visceralFatLevel': serializer.toJson<int?>(visceralFatLevel),
      'bmrKcal': serializer.toJson<int?>(bmrKcal),
      'inbodyScore': serializer.toJson<int?>(inbodyScore),
      'externalKey': serializer.toJson<String?>(externalKey),
    };
  }

  BodyMeasurementRow copyWith({
    String? id,
    DateTime? measuredAt,
    Value<double?> weightKg = const Value.absent(),
    String? source,
    DateTime? updatedAt,
    Value<DateTime?> deletedAt = const Value.absent(),
    Value<String?> importBatchId = const Value.absent(),
    Value<double?> bodyFatPct = const Value.absent(),
    Value<double?> skeletalMuscleKg = const Value.absent(),
    Value<double?> bodyFatMassKg = const Value.absent(),
    Value<double?> leanBodyMassKg = const Value.absent(),
    Value<double?> totalBodyWaterKg = const Value.absent(),
    Value<double?> proteinKg = const Value.absent(),
    Value<double?> mineralKg = const Value.absent(),
    Value<double?> boneMassKg = const Value.absent(),
    Value<int?> visceralFatLevel = const Value.absent(),
    Value<int?> bmrKcal = const Value.absent(),
    Value<int?> inbodyScore = const Value.absent(),
    Value<String?> externalKey = const Value.absent(),
  }) => BodyMeasurementRow(
    id: id ?? this.id,
    measuredAt: measuredAt ?? this.measuredAt,
    weightKg: weightKg.present ? weightKg.value : this.weightKg,
    source: source ?? this.source,
    updatedAt: updatedAt ?? this.updatedAt,
    deletedAt: deletedAt.present ? deletedAt.value : this.deletedAt,
    importBatchId: importBatchId.present
        ? importBatchId.value
        : this.importBatchId,
    bodyFatPct: bodyFatPct.present ? bodyFatPct.value : this.bodyFatPct,
    skeletalMuscleKg: skeletalMuscleKg.present
        ? skeletalMuscleKg.value
        : this.skeletalMuscleKg,
    bodyFatMassKg: bodyFatMassKg.present
        ? bodyFatMassKg.value
        : this.bodyFatMassKg,
    leanBodyMassKg: leanBodyMassKg.present
        ? leanBodyMassKg.value
        : this.leanBodyMassKg,
    totalBodyWaterKg: totalBodyWaterKg.present
        ? totalBodyWaterKg.value
        : this.totalBodyWaterKg,
    proteinKg: proteinKg.present ? proteinKg.value : this.proteinKg,
    mineralKg: mineralKg.present ? mineralKg.value : this.mineralKg,
    boneMassKg: boneMassKg.present ? boneMassKg.value : this.boneMassKg,
    visceralFatLevel: visceralFatLevel.present
        ? visceralFatLevel.value
        : this.visceralFatLevel,
    bmrKcal: bmrKcal.present ? bmrKcal.value : this.bmrKcal,
    inbodyScore: inbodyScore.present ? inbodyScore.value : this.inbodyScore,
    externalKey: externalKey.present ? externalKey.value : this.externalKey,
  );
  BodyMeasurementRow copyWithCompanion(BodyMeasurementsCompanion data) {
    return BodyMeasurementRow(
      id: data.id.present ? data.id.value : this.id,
      measuredAt: data.measuredAt.present
          ? data.measuredAt.value
          : this.measuredAt,
      weightKg: data.weightKg.present ? data.weightKg.value : this.weightKg,
      source: data.source.present ? data.source.value : this.source,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
      deletedAt: data.deletedAt.present ? data.deletedAt.value : this.deletedAt,
      importBatchId: data.importBatchId.present
          ? data.importBatchId.value
          : this.importBatchId,
      bodyFatPct: data.bodyFatPct.present
          ? data.bodyFatPct.value
          : this.bodyFatPct,
      skeletalMuscleKg: data.skeletalMuscleKg.present
          ? data.skeletalMuscleKg.value
          : this.skeletalMuscleKg,
      bodyFatMassKg: data.bodyFatMassKg.present
          ? data.bodyFatMassKg.value
          : this.bodyFatMassKg,
      leanBodyMassKg: data.leanBodyMassKg.present
          ? data.leanBodyMassKg.value
          : this.leanBodyMassKg,
      totalBodyWaterKg: data.totalBodyWaterKg.present
          ? data.totalBodyWaterKg.value
          : this.totalBodyWaterKg,
      proteinKg: data.proteinKg.present ? data.proteinKg.value : this.proteinKg,
      mineralKg: data.mineralKg.present ? data.mineralKg.value : this.mineralKg,
      boneMassKg: data.boneMassKg.present
          ? data.boneMassKg.value
          : this.boneMassKg,
      visceralFatLevel: data.visceralFatLevel.present
          ? data.visceralFatLevel.value
          : this.visceralFatLevel,
      bmrKcal: data.bmrKcal.present ? data.bmrKcal.value : this.bmrKcal,
      inbodyScore: data.inbodyScore.present
          ? data.inbodyScore.value
          : this.inbodyScore,
      externalKey: data.externalKey.present
          ? data.externalKey.value
          : this.externalKey,
    );
  }

  @override
  String toString() {
    return (StringBuffer('BodyMeasurementRow(')
          ..write('id: $id, ')
          ..write('measuredAt: $measuredAt, ')
          ..write('weightKg: $weightKg, ')
          ..write('source: $source, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('deletedAt: $deletedAt, ')
          ..write('importBatchId: $importBatchId, ')
          ..write('bodyFatPct: $bodyFatPct, ')
          ..write('skeletalMuscleKg: $skeletalMuscleKg, ')
          ..write('bodyFatMassKg: $bodyFatMassKg, ')
          ..write('leanBodyMassKg: $leanBodyMassKg, ')
          ..write('totalBodyWaterKg: $totalBodyWaterKg, ')
          ..write('proteinKg: $proteinKg, ')
          ..write('mineralKg: $mineralKg, ')
          ..write('boneMassKg: $boneMassKg, ')
          ..write('visceralFatLevel: $visceralFatLevel, ')
          ..write('bmrKcal: $bmrKcal, ')
          ..write('inbodyScore: $inbodyScore, ')
          ..write('externalKey: $externalKey')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    measuredAt,
    weightKg,
    source,
    updatedAt,
    deletedAt,
    importBatchId,
    bodyFatPct,
    skeletalMuscleKg,
    bodyFatMassKg,
    leanBodyMassKg,
    totalBodyWaterKg,
    proteinKg,
    mineralKg,
    boneMassKg,
    visceralFatLevel,
    bmrKcal,
    inbodyScore,
    externalKey,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is BodyMeasurementRow &&
          other.id == this.id &&
          other.measuredAt == this.measuredAt &&
          other.weightKg == this.weightKg &&
          other.source == this.source &&
          other.updatedAt == this.updatedAt &&
          other.deletedAt == this.deletedAt &&
          other.importBatchId == this.importBatchId &&
          other.bodyFatPct == this.bodyFatPct &&
          other.skeletalMuscleKg == this.skeletalMuscleKg &&
          other.bodyFatMassKg == this.bodyFatMassKg &&
          other.leanBodyMassKg == this.leanBodyMassKg &&
          other.totalBodyWaterKg == this.totalBodyWaterKg &&
          other.proteinKg == this.proteinKg &&
          other.mineralKg == this.mineralKg &&
          other.boneMassKg == this.boneMassKg &&
          other.visceralFatLevel == this.visceralFatLevel &&
          other.bmrKcal == this.bmrKcal &&
          other.inbodyScore == this.inbodyScore &&
          other.externalKey == this.externalKey);
}

class BodyMeasurementsCompanion extends UpdateCompanion<BodyMeasurementRow> {
  final Value<String> id;
  final Value<DateTime> measuredAt;
  final Value<double?> weightKg;
  final Value<String> source;
  final Value<DateTime> updatedAt;
  final Value<DateTime?> deletedAt;
  final Value<String?> importBatchId;
  final Value<double?> bodyFatPct;
  final Value<double?> skeletalMuscleKg;
  final Value<double?> bodyFatMassKg;
  final Value<double?> leanBodyMassKg;
  final Value<double?> totalBodyWaterKg;
  final Value<double?> proteinKg;
  final Value<double?> mineralKg;
  final Value<double?> boneMassKg;
  final Value<int?> visceralFatLevel;
  final Value<int?> bmrKcal;
  final Value<int?> inbodyScore;
  final Value<String?> externalKey;
  final Value<int> rowid;
  const BodyMeasurementsCompanion({
    this.id = const Value.absent(),
    this.measuredAt = const Value.absent(),
    this.weightKg = const Value.absent(),
    this.source = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.deletedAt = const Value.absent(),
    this.importBatchId = const Value.absent(),
    this.bodyFatPct = const Value.absent(),
    this.skeletalMuscleKg = const Value.absent(),
    this.bodyFatMassKg = const Value.absent(),
    this.leanBodyMassKg = const Value.absent(),
    this.totalBodyWaterKg = const Value.absent(),
    this.proteinKg = const Value.absent(),
    this.mineralKg = const Value.absent(),
    this.boneMassKg = const Value.absent(),
    this.visceralFatLevel = const Value.absent(),
    this.bmrKcal = const Value.absent(),
    this.inbodyScore = const Value.absent(),
    this.externalKey = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  BodyMeasurementsCompanion.insert({
    required String id,
    required DateTime measuredAt,
    this.weightKg = const Value.absent(),
    this.source = const Value.absent(),
    required DateTime updatedAt,
    this.deletedAt = const Value.absent(),
    this.importBatchId = const Value.absent(),
    this.bodyFatPct = const Value.absent(),
    this.skeletalMuscleKg = const Value.absent(),
    this.bodyFatMassKg = const Value.absent(),
    this.leanBodyMassKg = const Value.absent(),
    this.totalBodyWaterKg = const Value.absent(),
    this.proteinKg = const Value.absent(),
    this.mineralKg = const Value.absent(),
    this.boneMassKg = const Value.absent(),
    this.visceralFatLevel = const Value.absent(),
    this.bmrKcal = const Value.absent(),
    this.inbodyScore = const Value.absent(),
    this.externalKey = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       measuredAt = Value(measuredAt),
       updatedAt = Value(updatedAt);
  static Insertable<BodyMeasurementRow> custom({
    Expression<String>? id,
    Expression<DateTime>? measuredAt,
    Expression<double>? weightKg,
    Expression<String>? source,
    Expression<DateTime>? updatedAt,
    Expression<DateTime>? deletedAt,
    Expression<String>? importBatchId,
    Expression<double>? bodyFatPct,
    Expression<double>? skeletalMuscleKg,
    Expression<double>? bodyFatMassKg,
    Expression<double>? leanBodyMassKg,
    Expression<double>? totalBodyWaterKg,
    Expression<double>? proteinKg,
    Expression<double>? mineralKg,
    Expression<double>? boneMassKg,
    Expression<int>? visceralFatLevel,
    Expression<int>? bmrKcal,
    Expression<int>? inbodyScore,
    Expression<String>? externalKey,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (measuredAt != null) 'measured_at': measuredAt,
      if (weightKg != null) 'weight_kg': weightKg,
      if (source != null) 'source': source,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (deletedAt != null) 'deleted_at': deletedAt,
      if (importBatchId != null) 'import_batch_id': importBatchId,
      if (bodyFatPct != null) 'body_fat_pct': bodyFatPct,
      if (skeletalMuscleKg != null) 'skeletal_muscle_kg': skeletalMuscleKg,
      if (bodyFatMassKg != null) 'body_fat_mass_kg': bodyFatMassKg,
      if (leanBodyMassKg != null) 'lean_body_mass_kg': leanBodyMassKg,
      if (totalBodyWaterKg != null) 'total_body_water_kg': totalBodyWaterKg,
      if (proteinKg != null) 'protein_kg': proteinKg,
      if (mineralKg != null) 'mineral_kg': mineralKg,
      if (boneMassKg != null) 'bone_mass_kg': boneMassKg,
      if (visceralFatLevel != null) 'visceral_fat_level': visceralFatLevel,
      if (bmrKcal != null) 'bmr_kcal': bmrKcal,
      if (inbodyScore != null) 'inbody_score': inbodyScore,
      if (externalKey != null) 'external_key': externalKey,
      if (rowid != null) 'rowid': rowid,
    });
  }

  BodyMeasurementsCompanion copyWith({
    Value<String>? id,
    Value<DateTime>? measuredAt,
    Value<double?>? weightKg,
    Value<String>? source,
    Value<DateTime>? updatedAt,
    Value<DateTime?>? deletedAt,
    Value<String?>? importBatchId,
    Value<double?>? bodyFatPct,
    Value<double?>? skeletalMuscleKg,
    Value<double?>? bodyFatMassKg,
    Value<double?>? leanBodyMassKg,
    Value<double?>? totalBodyWaterKg,
    Value<double?>? proteinKg,
    Value<double?>? mineralKg,
    Value<double?>? boneMassKg,
    Value<int?>? visceralFatLevel,
    Value<int?>? bmrKcal,
    Value<int?>? inbodyScore,
    Value<String?>? externalKey,
    Value<int>? rowid,
  }) {
    return BodyMeasurementsCompanion(
      id: id ?? this.id,
      measuredAt: measuredAt ?? this.measuredAt,
      weightKg: weightKg ?? this.weightKg,
      source: source ?? this.source,
      updatedAt: updatedAt ?? this.updatedAt,
      deletedAt: deletedAt ?? this.deletedAt,
      importBatchId: importBatchId ?? this.importBatchId,
      bodyFatPct: bodyFatPct ?? this.bodyFatPct,
      skeletalMuscleKg: skeletalMuscleKg ?? this.skeletalMuscleKg,
      bodyFatMassKg: bodyFatMassKg ?? this.bodyFatMassKg,
      leanBodyMassKg: leanBodyMassKg ?? this.leanBodyMassKg,
      totalBodyWaterKg: totalBodyWaterKg ?? this.totalBodyWaterKg,
      proteinKg: proteinKg ?? this.proteinKg,
      mineralKg: mineralKg ?? this.mineralKg,
      boneMassKg: boneMassKg ?? this.boneMassKg,
      visceralFatLevel: visceralFatLevel ?? this.visceralFatLevel,
      bmrKcal: bmrKcal ?? this.bmrKcal,
      inbodyScore: inbodyScore ?? this.inbodyScore,
      externalKey: externalKey ?? this.externalKey,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (measuredAt.present) {
      map['measured_at'] = Variable<DateTime>(measuredAt.value);
    }
    if (weightKg.present) {
      map['weight_kg'] = Variable<double>(weightKg.value);
    }
    if (source.present) {
      map['source'] = Variable<String>(source.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<DateTime>(updatedAt.value);
    }
    if (deletedAt.present) {
      map['deleted_at'] = Variable<DateTime>(deletedAt.value);
    }
    if (importBatchId.present) {
      map['import_batch_id'] = Variable<String>(importBatchId.value);
    }
    if (bodyFatPct.present) {
      map['body_fat_pct'] = Variable<double>(bodyFatPct.value);
    }
    if (skeletalMuscleKg.present) {
      map['skeletal_muscle_kg'] = Variable<double>(skeletalMuscleKg.value);
    }
    if (bodyFatMassKg.present) {
      map['body_fat_mass_kg'] = Variable<double>(bodyFatMassKg.value);
    }
    if (leanBodyMassKg.present) {
      map['lean_body_mass_kg'] = Variable<double>(leanBodyMassKg.value);
    }
    if (totalBodyWaterKg.present) {
      map['total_body_water_kg'] = Variable<double>(totalBodyWaterKg.value);
    }
    if (proteinKg.present) {
      map['protein_kg'] = Variable<double>(proteinKg.value);
    }
    if (mineralKg.present) {
      map['mineral_kg'] = Variable<double>(mineralKg.value);
    }
    if (boneMassKg.present) {
      map['bone_mass_kg'] = Variable<double>(boneMassKg.value);
    }
    if (visceralFatLevel.present) {
      map['visceral_fat_level'] = Variable<int>(visceralFatLevel.value);
    }
    if (bmrKcal.present) {
      map['bmr_kcal'] = Variable<int>(bmrKcal.value);
    }
    if (inbodyScore.present) {
      map['inbody_score'] = Variable<int>(inbodyScore.value);
    }
    if (externalKey.present) {
      map['external_key'] = Variable<String>(externalKey.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('BodyMeasurementsCompanion(')
          ..write('id: $id, ')
          ..write('measuredAt: $measuredAt, ')
          ..write('weightKg: $weightKg, ')
          ..write('source: $source, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('deletedAt: $deletedAt, ')
          ..write('importBatchId: $importBatchId, ')
          ..write('bodyFatPct: $bodyFatPct, ')
          ..write('skeletalMuscleKg: $skeletalMuscleKg, ')
          ..write('bodyFatMassKg: $bodyFatMassKg, ')
          ..write('leanBodyMassKg: $leanBodyMassKg, ')
          ..write('totalBodyWaterKg: $totalBodyWaterKg, ')
          ..write('proteinKg: $proteinKg, ')
          ..write('mineralKg: $mineralKg, ')
          ..write('boneMassKg: $boneMassKg, ')
          ..write('visceralFatLevel: $visceralFatLevel, ')
          ..write('bmrKcal: $bmrKcal, ')
          ..write('inbodyScore: $inbodyScore, ')
          ..write('externalKey: $externalKey, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $OneRmMeasurementsTable extends OneRmMeasurements
    with TableInfo<$OneRmMeasurementsTable, OneRmRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $OneRmMeasurementsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _exerciseIdMeta = const VerificationMeta(
    'exerciseId',
  );
  @override
  late final GeneratedColumn<String> exerciseId = GeneratedColumn<String>(
    'exercise_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _weightKgMeta = const VerificationMeta(
    'weightKg',
  );
  @override
  late final GeneratedColumn<double> weightKg = GeneratedColumn<double>(
    'weight_kg',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _measuredAtMeta = const VerificationMeta(
    'measuredAt',
  );
  @override
  late final GeneratedColumn<DateTime> measuredAt = GeneratedColumn<DateTime>(
    'measured_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _methodMeta = const VerificationMeta('method');
  @override
  late final GeneratedColumn<String> method = GeneratedColumn<String>(
    'method',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('TESTED'),
  );
  static const VerificationMeta _repsMeta = const VerificationMeta('reps');
  @override
  late final GeneratedColumn<int> reps = GeneratedColumn<int>(
    'reps',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _sourceWeightKgMeta = const VerificationMeta(
    'sourceWeightKg',
  );
  @override
  late final GeneratedColumn<double> sourceWeightKg = GeneratedColumn<double>(
    'source_weight_kg',
    aliasedName,
    true,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _noteMeta = const VerificationMeta('note');
  @override
  late final GeneratedColumn<String> note = GeneratedColumn<String>(
    'note',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _importBatchIdMeta = const VerificationMeta(
    'importBatchId',
  );
  @override
  late final GeneratedColumn<String> importBatchId = GeneratedColumn<String>(
    'import_batch_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<DateTime> updatedAt = GeneratedColumn<DateTime>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _deletedAtMeta = const VerificationMeta(
    'deletedAt',
  );
  @override
  late final GeneratedColumn<DateTime> deletedAt = GeneratedColumn<DateTime>(
    'deleted_at',
    aliasedName,
    true,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _machineIdMeta = const VerificationMeta(
    'machineId',
  );
  @override
  late final GeneratedColumn<String> machineId = GeneratedColumn<String>(
    'machine_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _machineNameMeta = const VerificationMeta(
    'machineName',
  );
  @override
  late final GeneratedColumn<String> machineName = GeneratedColumn<String>(
    'machine_name',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    exerciseId,
    weightKg,
    measuredAt,
    method,
    reps,
    sourceWeightKg,
    note,
    importBatchId,
    updatedAt,
    deletedAt,
    machineId,
    machineName,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'one_rm_measurements';
  @override
  VerificationContext validateIntegrity(
    Insertable<OneRmRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('exercise_id')) {
      context.handle(
        _exerciseIdMeta,
        exerciseId.isAcceptableOrUnknown(data['exercise_id']!, _exerciseIdMeta),
      );
    } else if (isInserting) {
      context.missing(_exerciseIdMeta);
    }
    if (data.containsKey('weight_kg')) {
      context.handle(
        _weightKgMeta,
        weightKg.isAcceptableOrUnknown(data['weight_kg']!, _weightKgMeta),
      );
    } else if (isInserting) {
      context.missing(_weightKgMeta);
    }
    if (data.containsKey('measured_at')) {
      context.handle(
        _measuredAtMeta,
        measuredAt.isAcceptableOrUnknown(data['measured_at']!, _measuredAtMeta),
      );
    } else if (isInserting) {
      context.missing(_measuredAtMeta);
    }
    if (data.containsKey('method')) {
      context.handle(
        _methodMeta,
        method.isAcceptableOrUnknown(data['method']!, _methodMeta),
      );
    }
    if (data.containsKey('reps')) {
      context.handle(
        _repsMeta,
        reps.isAcceptableOrUnknown(data['reps']!, _repsMeta),
      );
    }
    if (data.containsKey('source_weight_kg')) {
      context.handle(
        _sourceWeightKgMeta,
        sourceWeightKg.isAcceptableOrUnknown(
          data['source_weight_kg']!,
          _sourceWeightKgMeta,
        ),
      );
    }
    if (data.containsKey('note')) {
      context.handle(
        _noteMeta,
        note.isAcceptableOrUnknown(data['note']!, _noteMeta),
      );
    }
    if (data.containsKey('import_batch_id')) {
      context.handle(
        _importBatchIdMeta,
        importBatchId.isAcceptableOrUnknown(
          data['import_batch_id']!,
          _importBatchIdMeta,
        ),
      );
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    if (data.containsKey('deleted_at')) {
      context.handle(
        _deletedAtMeta,
        deletedAt.isAcceptableOrUnknown(data['deleted_at']!, _deletedAtMeta),
      );
    }
    if (data.containsKey('machine_id')) {
      context.handle(
        _machineIdMeta,
        machineId.isAcceptableOrUnknown(data['machine_id']!, _machineIdMeta),
      );
    }
    if (data.containsKey('machine_name')) {
      context.handle(
        _machineNameMeta,
        machineName.isAcceptableOrUnknown(
          data['machine_name']!,
          _machineNameMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  OneRmRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return OneRmRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      exerciseId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}exercise_id'],
      )!,
      weightKg: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}weight_kg'],
      )!,
      measuredAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}measured_at'],
      )!,
      method: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}method'],
      )!,
      reps: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}reps'],
      ),
      sourceWeightKg: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}source_weight_kg'],
      ),
      note: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}note'],
      ),
      importBatchId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}import_batch_id'],
      ),
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}updated_at'],
      )!,
      deletedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}deleted_at'],
      ),
      machineId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}machine_id'],
      ),
      machineName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}machine_name'],
      ),
    );
  }

  @override
  $OneRmMeasurementsTable createAlias(String alias) {
    return $OneRmMeasurementsTable(attachedDatabase, alias);
  }
}

class OneRmRow extends DataClass implements Insertable<OneRmRow> {
  final String id;
  final String exerciseId;
  final double weightKg;
  final DateTime measuredAt;

  /// TESTED | CALCULATED
  final String method;
  final int? reps;
  final double? sourceWeightKg;
  final String? note;
  final String? importBatchId;
  final DateTime updatedAt;
  final DateTime? deletedAt;

  /// v13(종목–기구 연동 3단계): 측정에 붙인 기구. 이름은 스냅샷.
  final String? machineId;
  final String? machineName;
  const OneRmRow({
    required this.id,
    required this.exerciseId,
    required this.weightKg,
    required this.measuredAt,
    required this.method,
    this.reps,
    this.sourceWeightKg,
    this.note,
    this.importBatchId,
    required this.updatedAt,
    this.deletedAt,
    this.machineId,
    this.machineName,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['exercise_id'] = Variable<String>(exerciseId);
    map['weight_kg'] = Variable<double>(weightKg);
    map['measured_at'] = Variable<DateTime>(measuredAt);
    map['method'] = Variable<String>(method);
    if (!nullToAbsent || reps != null) {
      map['reps'] = Variable<int>(reps);
    }
    if (!nullToAbsent || sourceWeightKg != null) {
      map['source_weight_kg'] = Variable<double>(sourceWeightKg);
    }
    if (!nullToAbsent || note != null) {
      map['note'] = Variable<String>(note);
    }
    if (!nullToAbsent || importBatchId != null) {
      map['import_batch_id'] = Variable<String>(importBatchId);
    }
    map['updated_at'] = Variable<DateTime>(updatedAt);
    if (!nullToAbsent || deletedAt != null) {
      map['deleted_at'] = Variable<DateTime>(deletedAt);
    }
    if (!nullToAbsent || machineId != null) {
      map['machine_id'] = Variable<String>(machineId);
    }
    if (!nullToAbsent || machineName != null) {
      map['machine_name'] = Variable<String>(machineName);
    }
    return map;
  }

  OneRmMeasurementsCompanion toCompanion(bool nullToAbsent) {
    return OneRmMeasurementsCompanion(
      id: Value(id),
      exerciseId: Value(exerciseId),
      weightKg: Value(weightKg),
      measuredAt: Value(measuredAt),
      method: Value(method),
      reps: reps == null && nullToAbsent ? const Value.absent() : Value(reps),
      sourceWeightKg: sourceWeightKg == null && nullToAbsent
          ? const Value.absent()
          : Value(sourceWeightKg),
      note: note == null && nullToAbsent ? const Value.absent() : Value(note),
      importBatchId: importBatchId == null && nullToAbsent
          ? const Value.absent()
          : Value(importBatchId),
      updatedAt: Value(updatedAt),
      deletedAt: deletedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(deletedAt),
      machineId: machineId == null && nullToAbsent
          ? const Value.absent()
          : Value(machineId),
      machineName: machineName == null && nullToAbsent
          ? const Value.absent()
          : Value(machineName),
    );
  }

  factory OneRmRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return OneRmRow(
      id: serializer.fromJson<String>(json['id']),
      exerciseId: serializer.fromJson<String>(json['exerciseId']),
      weightKg: serializer.fromJson<double>(json['weightKg']),
      measuredAt: serializer.fromJson<DateTime>(json['measuredAt']),
      method: serializer.fromJson<String>(json['method']),
      reps: serializer.fromJson<int?>(json['reps']),
      sourceWeightKg: serializer.fromJson<double?>(json['sourceWeightKg']),
      note: serializer.fromJson<String?>(json['note']),
      importBatchId: serializer.fromJson<String?>(json['importBatchId']),
      updatedAt: serializer.fromJson<DateTime>(json['updatedAt']),
      deletedAt: serializer.fromJson<DateTime?>(json['deletedAt']),
      machineId: serializer.fromJson<String?>(json['machineId']),
      machineName: serializer.fromJson<String?>(json['machineName']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'exerciseId': serializer.toJson<String>(exerciseId),
      'weightKg': serializer.toJson<double>(weightKg),
      'measuredAt': serializer.toJson<DateTime>(measuredAt),
      'method': serializer.toJson<String>(method),
      'reps': serializer.toJson<int?>(reps),
      'sourceWeightKg': serializer.toJson<double?>(sourceWeightKg),
      'note': serializer.toJson<String?>(note),
      'importBatchId': serializer.toJson<String?>(importBatchId),
      'updatedAt': serializer.toJson<DateTime>(updatedAt),
      'deletedAt': serializer.toJson<DateTime?>(deletedAt),
      'machineId': serializer.toJson<String?>(machineId),
      'machineName': serializer.toJson<String?>(machineName),
    };
  }

  OneRmRow copyWith({
    String? id,
    String? exerciseId,
    double? weightKg,
    DateTime? measuredAt,
    String? method,
    Value<int?> reps = const Value.absent(),
    Value<double?> sourceWeightKg = const Value.absent(),
    Value<String?> note = const Value.absent(),
    Value<String?> importBatchId = const Value.absent(),
    DateTime? updatedAt,
    Value<DateTime?> deletedAt = const Value.absent(),
    Value<String?> machineId = const Value.absent(),
    Value<String?> machineName = const Value.absent(),
  }) => OneRmRow(
    id: id ?? this.id,
    exerciseId: exerciseId ?? this.exerciseId,
    weightKg: weightKg ?? this.weightKg,
    measuredAt: measuredAt ?? this.measuredAt,
    method: method ?? this.method,
    reps: reps.present ? reps.value : this.reps,
    sourceWeightKg: sourceWeightKg.present
        ? sourceWeightKg.value
        : this.sourceWeightKg,
    note: note.present ? note.value : this.note,
    importBatchId: importBatchId.present
        ? importBatchId.value
        : this.importBatchId,
    updatedAt: updatedAt ?? this.updatedAt,
    deletedAt: deletedAt.present ? deletedAt.value : this.deletedAt,
    machineId: machineId.present ? machineId.value : this.machineId,
    machineName: machineName.present ? machineName.value : this.machineName,
  );
  OneRmRow copyWithCompanion(OneRmMeasurementsCompanion data) {
    return OneRmRow(
      id: data.id.present ? data.id.value : this.id,
      exerciseId: data.exerciseId.present
          ? data.exerciseId.value
          : this.exerciseId,
      weightKg: data.weightKg.present ? data.weightKg.value : this.weightKg,
      measuredAt: data.measuredAt.present
          ? data.measuredAt.value
          : this.measuredAt,
      method: data.method.present ? data.method.value : this.method,
      reps: data.reps.present ? data.reps.value : this.reps,
      sourceWeightKg: data.sourceWeightKg.present
          ? data.sourceWeightKg.value
          : this.sourceWeightKg,
      note: data.note.present ? data.note.value : this.note,
      importBatchId: data.importBatchId.present
          ? data.importBatchId.value
          : this.importBatchId,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
      deletedAt: data.deletedAt.present ? data.deletedAt.value : this.deletedAt,
      machineId: data.machineId.present ? data.machineId.value : this.machineId,
      machineName: data.machineName.present
          ? data.machineName.value
          : this.machineName,
    );
  }

  @override
  String toString() {
    return (StringBuffer('OneRmRow(')
          ..write('id: $id, ')
          ..write('exerciseId: $exerciseId, ')
          ..write('weightKg: $weightKg, ')
          ..write('measuredAt: $measuredAt, ')
          ..write('method: $method, ')
          ..write('reps: $reps, ')
          ..write('sourceWeightKg: $sourceWeightKg, ')
          ..write('note: $note, ')
          ..write('importBatchId: $importBatchId, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('deletedAt: $deletedAt, ')
          ..write('machineId: $machineId, ')
          ..write('machineName: $machineName')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    exerciseId,
    weightKg,
    measuredAt,
    method,
    reps,
    sourceWeightKg,
    note,
    importBatchId,
    updatedAt,
    deletedAt,
    machineId,
    machineName,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is OneRmRow &&
          other.id == this.id &&
          other.exerciseId == this.exerciseId &&
          other.weightKg == this.weightKg &&
          other.measuredAt == this.measuredAt &&
          other.method == this.method &&
          other.reps == this.reps &&
          other.sourceWeightKg == this.sourceWeightKg &&
          other.note == this.note &&
          other.importBatchId == this.importBatchId &&
          other.updatedAt == this.updatedAt &&
          other.deletedAt == this.deletedAt &&
          other.machineId == this.machineId &&
          other.machineName == this.machineName);
}

class OneRmMeasurementsCompanion extends UpdateCompanion<OneRmRow> {
  final Value<String> id;
  final Value<String> exerciseId;
  final Value<double> weightKg;
  final Value<DateTime> measuredAt;
  final Value<String> method;
  final Value<int?> reps;
  final Value<double?> sourceWeightKg;
  final Value<String?> note;
  final Value<String?> importBatchId;
  final Value<DateTime> updatedAt;
  final Value<DateTime?> deletedAt;
  final Value<String?> machineId;
  final Value<String?> machineName;
  final Value<int> rowid;
  const OneRmMeasurementsCompanion({
    this.id = const Value.absent(),
    this.exerciseId = const Value.absent(),
    this.weightKg = const Value.absent(),
    this.measuredAt = const Value.absent(),
    this.method = const Value.absent(),
    this.reps = const Value.absent(),
    this.sourceWeightKg = const Value.absent(),
    this.note = const Value.absent(),
    this.importBatchId = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.deletedAt = const Value.absent(),
    this.machineId = const Value.absent(),
    this.machineName = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  OneRmMeasurementsCompanion.insert({
    required String id,
    required String exerciseId,
    required double weightKg,
    required DateTime measuredAt,
    this.method = const Value.absent(),
    this.reps = const Value.absent(),
    this.sourceWeightKg = const Value.absent(),
    this.note = const Value.absent(),
    this.importBatchId = const Value.absent(),
    required DateTime updatedAt,
    this.deletedAt = const Value.absent(),
    this.machineId = const Value.absent(),
    this.machineName = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       exerciseId = Value(exerciseId),
       weightKg = Value(weightKg),
       measuredAt = Value(measuredAt),
       updatedAt = Value(updatedAt);
  static Insertable<OneRmRow> custom({
    Expression<String>? id,
    Expression<String>? exerciseId,
    Expression<double>? weightKg,
    Expression<DateTime>? measuredAt,
    Expression<String>? method,
    Expression<int>? reps,
    Expression<double>? sourceWeightKg,
    Expression<String>? note,
    Expression<String>? importBatchId,
    Expression<DateTime>? updatedAt,
    Expression<DateTime>? deletedAt,
    Expression<String>? machineId,
    Expression<String>? machineName,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (exerciseId != null) 'exercise_id': exerciseId,
      if (weightKg != null) 'weight_kg': weightKg,
      if (measuredAt != null) 'measured_at': measuredAt,
      if (method != null) 'method': method,
      if (reps != null) 'reps': reps,
      if (sourceWeightKg != null) 'source_weight_kg': sourceWeightKg,
      if (note != null) 'note': note,
      if (importBatchId != null) 'import_batch_id': importBatchId,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (deletedAt != null) 'deleted_at': deletedAt,
      if (machineId != null) 'machine_id': machineId,
      if (machineName != null) 'machine_name': machineName,
      if (rowid != null) 'rowid': rowid,
    });
  }

  OneRmMeasurementsCompanion copyWith({
    Value<String>? id,
    Value<String>? exerciseId,
    Value<double>? weightKg,
    Value<DateTime>? measuredAt,
    Value<String>? method,
    Value<int?>? reps,
    Value<double?>? sourceWeightKg,
    Value<String?>? note,
    Value<String?>? importBatchId,
    Value<DateTime>? updatedAt,
    Value<DateTime?>? deletedAt,
    Value<String?>? machineId,
    Value<String?>? machineName,
    Value<int>? rowid,
  }) {
    return OneRmMeasurementsCompanion(
      id: id ?? this.id,
      exerciseId: exerciseId ?? this.exerciseId,
      weightKg: weightKg ?? this.weightKg,
      measuredAt: measuredAt ?? this.measuredAt,
      method: method ?? this.method,
      reps: reps ?? this.reps,
      sourceWeightKg: sourceWeightKg ?? this.sourceWeightKg,
      note: note ?? this.note,
      importBatchId: importBatchId ?? this.importBatchId,
      updatedAt: updatedAt ?? this.updatedAt,
      deletedAt: deletedAt ?? this.deletedAt,
      machineId: machineId ?? this.machineId,
      machineName: machineName ?? this.machineName,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (exerciseId.present) {
      map['exercise_id'] = Variable<String>(exerciseId.value);
    }
    if (weightKg.present) {
      map['weight_kg'] = Variable<double>(weightKg.value);
    }
    if (measuredAt.present) {
      map['measured_at'] = Variable<DateTime>(measuredAt.value);
    }
    if (method.present) {
      map['method'] = Variable<String>(method.value);
    }
    if (reps.present) {
      map['reps'] = Variable<int>(reps.value);
    }
    if (sourceWeightKg.present) {
      map['source_weight_kg'] = Variable<double>(sourceWeightKg.value);
    }
    if (note.present) {
      map['note'] = Variable<String>(note.value);
    }
    if (importBatchId.present) {
      map['import_batch_id'] = Variable<String>(importBatchId.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<DateTime>(updatedAt.value);
    }
    if (deletedAt.present) {
      map['deleted_at'] = Variable<DateTime>(deletedAt.value);
    }
    if (machineId.present) {
      map['machine_id'] = Variable<String>(machineId.value);
    }
    if (machineName.present) {
      map['machine_name'] = Variable<String>(machineName.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('OneRmMeasurementsCompanion(')
          ..write('id: $id, ')
          ..write('exerciseId: $exerciseId, ')
          ..write('weightKg: $weightKg, ')
          ..write('measuredAt: $measuredAt, ')
          ..write('method: $method, ')
          ..write('reps: $reps, ')
          ..write('sourceWeightKg: $sourceWeightKg, ')
          ..write('note: $note, ')
          ..write('importBatchId: $importBatchId, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('deletedAt: $deletedAt, ')
          ..write('machineId: $machineId, ')
          ..write('machineName: $machineName, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $ScheduledWorkoutsTable extends ScheduledWorkouts
    with TableInfo<$ScheduledWorkoutsTable, ScheduledWorkoutRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ScheduledWorkoutsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _plannedDateMeta = const VerificationMeta(
    'plannedDate',
  );
  @override
  late final GeneratedColumn<String> plannedDate = GeneratedColumn<String>(
    'planned_date',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _titleMeta = const VerificationMeta('title');
  @override
  late final GeneratedColumn<String> title = GeneratedColumn<String>(
    'title',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _noteMeta = const VerificationMeta('note');
  @override
  late final GeneratedColumn<String> note = GeneratedColumn<String>(
    'note',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _itemsJsonMeta = const VerificationMeta(
    'itemsJson',
  );
  @override
  late final GeneratedColumn<String> itemsJson = GeneratedColumn<String>(
    'items_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('[]'),
  );
  static const VerificationMeta _skippedAtMeta = const VerificationMeta(
    'skippedAt',
  );
  @override
  late final GeneratedColumn<DateTime> skippedAt = GeneratedColumn<DateTime>(
    'skipped_at',
    aliasedName,
    true,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _sourceMeta = const VerificationMeta('source');
  @override
  late final GeneratedColumn<String> source = GeneratedColumn<String>(
    'source',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _importBatchIdMeta = const VerificationMeta(
    'importBatchId',
  );
  @override
  late final GeneratedColumn<String> importBatchId = GeneratedColumn<String>(
    'import_batch_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<DateTime> updatedAt = GeneratedColumn<DateTime>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _deletedAtMeta = const VerificationMeta(
    'deletedAt',
  );
  @override
  late final GeneratedColumn<DateTime> deletedAt = GeneratedColumn<DateTime>(
    'deleted_at',
    aliasedName,
    true,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    plannedDate,
    title,
    note,
    itemsJson,
    skippedAt,
    source,
    importBatchId,
    updatedAt,
    deletedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'scheduled_workouts';
  @override
  VerificationContext validateIntegrity(
    Insertable<ScheduledWorkoutRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('planned_date')) {
      context.handle(
        _plannedDateMeta,
        plannedDate.isAcceptableOrUnknown(
          data['planned_date']!,
          _plannedDateMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_plannedDateMeta);
    }
    if (data.containsKey('title')) {
      context.handle(
        _titleMeta,
        title.isAcceptableOrUnknown(data['title']!, _titleMeta),
      );
    } else if (isInserting) {
      context.missing(_titleMeta);
    }
    if (data.containsKey('note')) {
      context.handle(
        _noteMeta,
        note.isAcceptableOrUnknown(data['note']!, _noteMeta),
      );
    }
    if (data.containsKey('items_json')) {
      context.handle(
        _itemsJsonMeta,
        itemsJson.isAcceptableOrUnknown(data['items_json']!, _itemsJsonMeta),
      );
    }
    if (data.containsKey('skipped_at')) {
      context.handle(
        _skippedAtMeta,
        skippedAt.isAcceptableOrUnknown(data['skipped_at']!, _skippedAtMeta),
      );
    }
    if (data.containsKey('source')) {
      context.handle(
        _sourceMeta,
        source.isAcceptableOrUnknown(data['source']!, _sourceMeta),
      );
    }
    if (data.containsKey('import_batch_id')) {
      context.handle(
        _importBatchIdMeta,
        importBatchId.isAcceptableOrUnknown(
          data['import_batch_id']!,
          _importBatchIdMeta,
        ),
      );
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    if (data.containsKey('deleted_at')) {
      context.handle(
        _deletedAtMeta,
        deletedAt.isAcceptableOrUnknown(data['deleted_at']!, _deletedAtMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  ScheduledWorkoutRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ScheduledWorkoutRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      plannedDate: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}planned_date'],
      )!,
      title: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title'],
      )!,
      note: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}note'],
      ),
      itemsJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}items_json'],
      )!,
      skippedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}skipped_at'],
      ),
      source: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}source'],
      ),
      importBatchId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}import_batch_id'],
      ),
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}updated_at'],
      )!,
      deletedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}deleted_at'],
      ),
    );
  }

  @override
  $ScheduledWorkoutsTable createAlias(String alias) {
    return $ScheduledWorkoutsTable(attachedDatabase, alias);
  }
}

class ScheduledWorkoutRow extends DataClass
    implements Insertable<ScheduledWorkoutRow> {
  final String id;

  /// YYYY-MM-DD(현지 날짜).
  final String plannedDate;
  final String title;
  final String? note;

  /// ScheduledItem 목록 JSON.
  final String itemsJson;
  final DateTime? skippedAt;
  final String? source;
  final String? importBatchId;
  final DateTime updatedAt;
  final DateTime? deletedAt;
  const ScheduledWorkoutRow({
    required this.id,
    required this.plannedDate,
    required this.title,
    this.note,
    required this.itemsJson,
    this.skippedAt,
    this.source,
    this.importBatchId,
    required this.updatedAt,
    this.deletedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['planned_date'] = Variable<String>(plannedDate);
    map['title'] = Variable<String>(title);
    if (!nullToAbsent || note != null) {
      map['note'] = Variable<String>(note);
    }
    map['items_json'] = Variable<String>(itemsJson);
    if (!nullToAbsent || skippedAt != null) {
      map['skipped_at'] = Variable<DateTime>(skippedAt);
    }
    if (!nullToAbsent || source != null) {
      map['source'] = Variable<String>(source);
    }
    if (!nullToAbsent || importBatchId != null) {
      map['import_batch_id'] = Variable<String>(importBatchId);
    }
    map['updated_at'] = Variable<DateTime>(updatedAt);
    if (!nullToAbsent || deletedAt != null) {
      map['deleted_at'] = Variable<DateTime>(deletedAt);
    }
    return map;
  }

  ScheduledWorkoutsCompanion toCompanion(bool nullToAbsent) {
    return ScheduledWorkoutsCompanion(
      id: Value(id),
      plannedDate: Value(plannedDate),
      title: Value(title),
      note: note == null && nullToAbsent ? const Value.absent() : Value(note),
      itemsJson: Value(itemsJson),
      skippedAt: skippedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(skippedAt),
      source: source == null && nullToAbsent
          ? const Value.absent()
          : Value(source),
      importBatchId: importBatchId == null && nullToAbsent
          ? const Value.absent()
          : Value(importBatchId),
      updatedAt: Value(updatedAt),
      deletedAt: deletedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(deletedAt),
    );
  }

  factory ScheduledWorkoutRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ScheduledWorkoutRow(
      id: serializer.fromJson<String>(json['id']),
      plannedDate: serializer.fromJson<String>(json['plannedDate']),
      title: serializer.fromJson<String>(json['title']),
      note: serializer.fromJson<String?>(json['note']),
      itemsJson: serializer.fromJson<String>(json['itemsJson']),
      skippedAt: serializer.fromJson<DateTime?>(json['skippedAt']),
      source: serializer.fromJson<String?>(json['source']),
      importBatchId: serializer.fromJson<String?>(json['importBatchId']),
      updatedAt: serializer.fromJson<DateTime>(json['updatedAt']),
      deletedAt: serializer.fromJson<DateTime?>(json['deletedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'plannedDate': serializer.toJson<String>(plannedDate),
      'title': serializer.toJson<String>(title),
      'note': serializer.toJson<String?>(note),
      'itemsJson': serializer.toJson<String>(itemsJson),
      'skippedAt': serializer.toJson<DateTime?>(skippedAt),
      'source': serializer.toJson<String?>(source),
      'importBatchId': serializer.toJson<String?>(importBatchId),
      'updatedAt': serializer.toJson<DateTime>(updatedAt),
      'deletedAt': serializer.toJson<DateTime?>(deletedAt),
    };
  }

  ScheduledWorkoutRow copyWith({
    String? id,
    String? plannedDate,
    String? title,
    Value<String?> note = const Value.absent(),
    String? itemsJson,
    Value<DateTime?> skippedAt = const Value.absent(),
    Value<String?> source = const Value.absent(),
    Value<String?> importBatchId = const Value.absent(),
    DateTime? updatedAt,
    Value<DateTime?> deletedAt = const Value.absent(),
  }) => ScheduledWorkoutRow(
    id: id ?? this.id,
    plannedDate: plannedDate ?? this.plannedDate,
    title: title ?? this.title,
    note: note.present ? note.value : this.note,
    itemsJson: itemsJson ?? this.itemsJson,
    skippedAt: skippedAt.present ? skippedAt.value : this.skippedAt,
    source: source.present ? source.value : this.source,
    importBatchId: importBatchId.present
        ? importBatchId.value
        : this.importBatchId,
    updatedAt: updatedAt ?? this.updatedAt,
    deletedAt: deletedAt.present ? deletedAt.value : this.deletedAt,
  );
  ScheduledWorkoutRow copyWithCompanion(ScheduledWorkoutsCompanion data) {
    return ScheduledWorkoutRow(
      id: data.id.present ? data.id.value : this.id,
      plannedDate: data.plannedDate.present
          ? data.plannedDate.value
          : this.plannedDate,
      title: data.title.present ? data.title.value : this.title,
      note: data.note.present ? data.note.value : this.note,
      itemsJson: data.itemsJson.present ? data.itemsJson.value : this.itemsJson,
      skippedAt: data.skippedAt.present ? data.skippedAt.value : this.skippedAt,
      source: data.source.present ? data.source.value : this.source,
      importBatchId: data.importBatchId.present
          ? data.importBatchId.value
          : this.importBatchId,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
      deletedAt: data.deletedAt.present ? data.deletedAt.value : this.deletedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ScheduledWorkoutRow(')
          ..write('id: $id, ')
          ..write('plannedDate: $plannedDate, ')
          ..write('title: $title, ')
          ..write('note: $note, ')
          ..write('itemsJson: $itemsJson, ')
          ..write('skippedAt: $skippedAt, ')
          ..write('source: $source, ')
          ..write('importBatchId: $importBatchId, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('deletedAt: $deletedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    plannedDate,
    title,
    note,
    itemsJson,
    skippedAt,
    source,
    importBatchId,
    updatedAt,
    deletedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ScheduledWorkoutRow &&
          other.id == this.id &&
          other.plannedDate == this.plannedDate &&
          other.title == this.title &&
          other.note == this.note &&
          other.itemsJson == this.itemsJson &&
          other.skippedAt == this.skippedAt &&
          other.source == this.source &&
          other.importBatchId == this.importBatchId &&
          other.updatedAt == this.updatedAt &&
          other.deletedAt == this.deletedAt);
}

class ScheduledWorkoutsCompanion extends UpdateCompanion<ScheduledWorkoutRow> {
  final Value<String> id;
  final Value<String> plannedDate;
  final Value<String> title;
  final Value<String?> note;
  final Value<String> itemsJson;
  final Value<DateTime?> skippedAt;
  final Value<String?> source;
  final Value<String?> importBatchId;
  final Value<DateTime> updatedAt;
  final Value<DateTime?> deletedAt;
  final Value<int> rowid;
  const ScheduledWorkoutsCompanion({
    this.id = const Value.absent(),
    this.plannedDate = const Value.absent(),
    this.title = const Value.absent(),
    this.note = const Value.absent(),
    this.itemsJson = const Value.absent(),
    this.skippedAt = const Value.absent(),
    this.source = const Value.absent(),
    this.importBatchId = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.deletedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ScheduledWorkoutsCompanion.insert({
    required String id,
    required String plannedDate,
    required String title,
    this.note = const Value.absent(),
    this.itemsJson = const Value.absent(),
    this.skippedAt = const Value.absent(),
    this.source = const Value.absent(),
    this.importBatchId = const Value.absent(),
    required DateTime updatedAt,
    this.deletedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       plannedDate = Value(plannedDate),
       title = Value(title),
       updatedAt = Value(updatedAt);
  static Insertable<ScheduledWorkoutRow> custom({
    Expression<String>? id,
    Expression<String>? plannedDate,
    Expression<String>? title,
    Expression<String>? note,
    Expression<String>? itemsJson,
    Expression<DateTime>? skippedAt,
    Expression<String>? source,
    Expression<String>? importBatchId,
    Expression<DateTime>? updatedAt,
    Expression<DateTime>? deletedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (plannedDate != null) 'planned_date': plannedDate,
      if (title != null) 'title': title,
      if (note != null) 'note': note,
      if (itemsJson != null) 'items_json': itemsJson,
      if (skippedAt != null) 'skipped_at': skippedAt,
      if (source != null) 'source': source,
      if (importBatchId != null) 'import_batch_id': importBatchId,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (deletedAt != null) 'deleted_at': deletedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ScheduledWorkoutsCompanion copyWith({
    Value<String>? id,
    Value<String>? plannedDate,
    Value<String>? title,
    Value<String?>? note,
    Value<String>? itemsJson,
    Value<DateTime?>? skippedAt,
    Value<String?>? source,
    Value<String?>? importBatchId,
    Value<DateTime>? updatedAt,
    Value<DateTime?>? deletedAt,
    Value<int>? rowid,
  }) {
    return ScheduledWorkoutsCompanion(
      id: id ?? this.id,
      plannedDate: plannedDate ?? this.plannedDate,
      title: title ?? this.title,
      note: note ?? this.note,
      itemsJson: itemsJson ?? this.itemsJson,
      skippedAt: skippedAt ?? this.skippedAt,
      source: source ?? this.source,
      importBatchId: importBatchId ?? this.importBatchId,
      updatedAt: updatedAt ?? this.updatedAt,
      deletedAt: deletedAt ?? this.deletedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (plannedDate.present) {
      map['planned_date'] = Variable<String>(plannedDate.value);
    }
    if (title.present) {
      map['title'] = Variable<String>(title.value);
    }
    if (note.present) {
      map['note'] = Variable<String>(note.value);
    }
    if (itemsJson.present) {
      map['items_json'] = Variable<String>(itemsJson.value);
    }
    if (skippedAt.present) {
      map['skipped_at'] = Variable<DateTime>(skippedAt.value);
    }
    if (source.present) {
      map['source'] = Variable<String>(source.value);
    }
    if (importBatchId.present) {
      map['import_batch_id'] = Variable<String>(importBatchId.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<DateTime>(updatedAt.value);
    }
    if (deletedAt.present) {
      map['deleted_at'] = Variable<DateTime>(deletedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ScheduledWorkoutsCompanion(')
          ..write('id: $id, ')
          ..write('plannedDate: $plannedDate, ')
          ..write('title: $title, ')
          ..write('note: $note, ')
          ..write('itemsJson: $itemsJson, ')
          ..write('skippedAt: $skippedAt, ')
          ..write('source: $source, ')
          ..write('importBatchId: $importBatchId, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('deletedAt: $deletedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $OutboxTable extends Outbox with TableInfo<$OutboxTable, OutboxRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $OutboxTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _entityMeta = const VerificationMeta('entity');
  @override
  late final GeneratedColumn<String> entity = GeneratedColumn<String>(
    'entity',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _entityIdMeta = const VerificationMeta(
    'entityId',
  );
  @override
  late final GeneratedColumn<String> entityId = GeneratedColumn<String>(
    'entity_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _opMeta = const VerificationMeta('op');
  @override
  late final GeneratedColumn<String> op = GeneratedColumn<String>(
    'op',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _parentIdMeta = const VerificationMeta(
    'parentId',
  );
  @override
  late final GeneratedColumn<String> parentId = GeneratedColumn<String>(
    'parent_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _payloadMeta = const VerificationMeta(
    'payload',
  );
  @override
  late final GeneratedColumn<String> payload = GeneratedColumn<String>(
    'payload',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _clientUpdatedAtMeta = const VerificationMeta(
    'clientUpdatedAt',
  );
  @override
  late final GeneratedColumn<DateTime> clientUpdatedAt =
      GeneratedColumn<DateTime>(
        'client_updated_at',
        aliasedName,
        false,
        type: DriftSqlType.dateTime,
        requiredDuringInsert: true,
      );
  static const VerificationMeta _attemptsMeta = const VerificationMeta(
    'attempts',
  );
  @override
  late final GeneratedColumn<int> attempts = GeneratedColumn<int>(
    'attempts',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _lastErrorMeta = const VerificationMeta(
    'lastError',
  );
  @override
  late final GeneratedColumn<String> lastError = GeneratedColumn<String>(
    'last_error',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    entity,
    entityId,
    op,
    parentId,
    payload,
    clientUpdatedAt,
    attempts,
    lastError,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'outbox';
  @override
  VerificationContext validateIntegrity(
    Insertable<OutboxRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('entity')) {
      context.handle(
        _entityMeta,
        entity.isAcceptableOrUnknown(data['entity']!, _entityMeta),
      );
    } else if (isInserting) {
      context.missing(_entityMeta);
    }
    if (data.containsKey('entity_id')) {
      context.handle(
        _entityIdMeta,
        entityId.isAcceptableOrUnknown(data['entity_id']!, _entityIdMeta),
      );
    } else if (isInserting) {
      context.missing(_entityIdMeta);
    }
    if (data.containsKey('op')) {
      context.handle(_opMeta, op.isAcceptableOrUnknown(data['op']!, _opMeta));
    } else if (isInserting) {
      context.missing(_opMeta);
    }
    if (data.containsKey('parent_id')) {
      context.handle(
        _parentIdMeta,
        parentId.isAcceptableOrUnknown(data['parent_id']!, _parentIdMeta),
      );
    }
    if (data.containsKey('payload')) {
      context.handle(
        _payloadMeta,
        payload.isAcceptableOrUnknown(data['payload']!, _payloadMeta),
      );
    }
    if (data.containsKey('client_updated_at')) {
      context.handle(
        _clientUpdatedAtMeta,
        clientUpdatedAt.isAcceptableOrUnknown(
          data['client_updated_at']!,
          _clientUpdatedAtMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_clientUpdatedAtMeta);
    }
    if (data.containsKey('attempts')) {
      context.handle(
        _attemptsMeta,
        attempts.isAcceptableOrUnknown(data['attempts']!, _attemptsMeta),
      );
    }
    if (data.containsKey('last_error')) {
      context.handle(
        _lastErrorMeta,
        lastError.isAcceptableOrUnknown(data['last_error']!, _lastErrorMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  OutboxRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return OutboxRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      entity: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}entity'],
      )!,
      entityId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}entity_id'],
      )!,
      op: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}op'],
      )!,
      parentId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}parent_id'],
      ),
      payload: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}payload'],
      ),
      clientUpdatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}client_updated_at'],
      )!,
      attempts: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}attempts'],
      )!,
      lastError: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}last_error'],
      ),
    );
  }

  @override
  $OutboxTable createAlias(String alias) {
    return $OutboxTable(attachedDatabase, alias);
  }
}

class OutboxRow extends DataClass implements Insertable<OutboxRow> {
  final int id;

  /// [SyncEntity] 이름(workout_session 등).
  final String entity;
  final String entityId;

  /// [ChangeOp] 이름.
  final String op;
  final String? parentId;

  /// UPSERT의 엔티티 필드 JSON(중첩 없음). DELETE면 null.
  final String? payload;
  final DateTime clientUpdatedAt;
  final int attempts;
  final String? lastError;
  const OutboxRow({
    required this.id,
    required this.entity,
    required this.entityId,
    required this.op,
    this.parentId,
    this.payload,
    required this.clientUpdatedAt,
    required this.attempts,
    this.lastError,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['entity'] = Variable<String>(entity);
    map['entity_id'] = Variable<String>(entityId);
    map['op'] = Variable<String>(op);
    if (!nullToAbsent || parentId != null) {
      map['parent_id'] = Variable<String>(parentId);
    }
    if (!nullToAbsent || payload != null) {
      map['payload'] = Variable<String>(payload);
    }
    map['client_updated_at'] = Variable<DateTime>(clientUpdatedAt);
    map['attempts'] = Variable<int>(attempts);
    if (!nullToAbsent || lastError != null) {
      map['last_error'] = Variable<String>(lastError);
    }
    return map;
  }

  OutboxCompanion toCompanion(bool nullToAbsent) {
    return OutboxCompanion(
      id: Value(id),
      entity: Value(entity),
      entityId: Value(entityId),
      op: Value(op),
      parentId: parentId == null && nullToAbsent
          ? const Value.absent()
          : Value(parentId),
      payload: payload == null && nullToAbsent
          ? const Value.absent()
          : Value(payload),
      clientUpdatedAt: Value(clientUpdatedAt),
      attempts: Value(attempts),
      lastError: lastError == null && nullToAbsent
          ? const Value.absent()
          : Value(lastError),
    );
  }

  factory OutboxRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return OutboxRow(
      id: serializer.fromJson<int>(json['id']),
      entity: serializer.fromJson<String>(json['entity']),
      entityId: serializer.fromJson<String>(json['entityId']),
      op: serializer.fromJson<String>(json['op']),
      parentId: serializer.fromJson<String?>(json['parentId']),
      payload: serializer.fromJson<String?>(json['payload']),
      clientUpdatedAt: serializer.fromJson<DateTime>(json['clientUpdatedAt']),
      attempts: serializer.fromJson<int>(json['attempts']),
      lastError: serializer.fromJson<String?>(json['lastError']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'entity': serializer.toJson<String>(entity),
      'entityId': serializer.toJson<String>(entityId),
      'op': serializer.toJson<String>(op),
      'parentId': serializer.toJson<String?>(parentId),
      'payload': serializer.toJson<String?>(payload),
      'clientUpdatedAt': serializer.toJson<DateTime>(clientUpdatedAt),
      'attempts': serializer.toJson<int>(attempts),
      'lastError': serializer.toJson<String?>(lastError),
    };
  }

  OutboxRow copyWith({
    int? id,
    String? entity,
    String? entityId,
    String? op,
    Value<String?> parentId = const Value.absent(),
    Value<String?> payload = const Value.absent(),
    DateTime? clientUpdatedAt,
    int? attempts,
    Value<String?> lastError = const Value.absent(),
  }) => OutboxRow(
    id: id ?? this.id,
    entity: entity ?? this.entity,
    entityId: entityId ?? this.entityId,
    op: op ?? this.op,
    parentId: parentId.present ? parentId.value : this.parentId,
    payload: payload.present ? payload.value : this.payload,
    clientUpdatedAt: clientUpdatedAt ?? this.clientUpdatedAt,
    attempts: attempts ?? this.attempts,
    lastError: lastError.present ? lastError.value : this.lastError,
  );
  OutboxRow copyWithCompanion(OutboxCompanion data) {
    return OutboxRow(
      id: data.id.present ? data.id.value : this.id,
      entity: data.entity.present ? data.entity.value : this.entity,
      entityId: data.entityId.present ? data.entityId.value : this.entityId,
      op: data.op.present ? data.op.value : this.op,
      parentId: data.parentId.present ? data.parentId.value : this.parentId,
      payload: data.payload.present ? data.payload.value : this.payload,
      clientUpdatedAt: data.clientUpdatedAt.present
          ? data.clientUpdatedAt.value
          : this.clientUpdatedAt,
      attempts: data.attempts.present ? data.attempts.value : this.attempts,
      lastError: data.lastError.present ? data.lastError.value : this.lastError,
    );
  }

  @override
  String toString() {
    return (StringBuffer('OutboxRow(')
          ..write('id: $id, ')
          ..write('entity: $entity, ')
          ..write('entityId: $entityId, ')
          ..write('op: $op, ')
          ..write('parentId: $parentId, ')
          ..write('payload: $payload, ')
          ..write('clientUpdatedAt: $clientUpdatedAt, ')
          ..write('attempts: $attempts, ')
          ..write('lastError: $lastError')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    entity,
    entityId,
    op,
    parentId,
    payload,
    clientUpdatedAt,
    attempts,
    lastError,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is OutboxRow &&
          other.id == this.id &&
          other.entity == this.entity &&
          other.entityId == this.entityId &&
          other.op == this.op &&
          other.parentId == this.parentId &&
          other.payload == this.payload &&
          other.clientUpdatedAt == this.clientUpdatedAt &&
          other.attempts == this.attempts &&
          other.lastError == this.lastError);
}

class OutboxCompanion extends UpdateCompanion<OutboxRow> {
  final Value<int> id;
  final Value<String> entity;
  final Value<String> entityId;
  final Value<String> op;
  final Value<String?> parentId;
  final Value<String?> payload;
  final Value<DateTime> clientUpdatedAt;
  final Value<int> attempts;
  final Value<String?> lastError;
  const OutboxCompanion({
    this.id = const Value.absent(),
    this.entity = const Value.absent(),
    this.entityId = const Value.absent(),
    this.op = const Value.absent(),
    this.parentId = const Value.absent(),
    this.payload = const Value.absent(),
    this.clientUpdatedAt = const Value.absent(),
    this.attempts = const Value.absent(),
    this.lastError = const Value.absent(),
  });
  OutboxCompanion.insert({
    this.id = const Value.absent(),
    required String entity,
    required String entityId,
    required String op,
    this.parentId = const Value.absent(),
    this.payload = const Value.absent(),
    required DateTime clientUpdatedAt,
    this.attempts = const Value.absent(),
    this.lastError = const Value.absent(),
  }) : entity = Value(entity),
       entityId = Value(entityId),
       op = Value(op),
       clientUpdatedAt = Value(clientUpdatedAt);
  static Insertable<OutboxRow> custom({
    Expression<int>? id,
    Expression<String>? entity,
    Expression<String>? entityId,
    Expression<String>? op,
    Expression<String>? parentId,
    Expression<String>? payload,
    Expression<DateTime>? clientUpdatedAt,
    Expression<int>? attempts,
    Expression<String>? lastError,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (entity != null) 'entity': entity,
      if (entityId != null) 'entity_id': entityId,
      if (op != null) 'op': op,
      if (parentId != null) 'parent_id': parentId,
      if (payload != null) 'payload': payload,
      if (clientUpdatedAt != null) 'client_updated_at': clientUpdatedAt,
      if (attempts != null) 'attempts': attempts,
      if (lastError != null) 'last_error': lastError,
    });
  }

  OutboxCompanion copyWith({
    Value<int>? id,
    Value<String>? entity,
    Value<String>? entityId,
    Value<String>? op,
    Value<String?>? parentId,
    Value<String?>? payload,
    Value<DateTime>? clientUpdatedAt,
    Value<int>? attempts,
    Value<String?>? lastError,
  }) {
    return OutboxCompanion(
      id: id ?? this.id,
      entity: entity ?? this.entity,
      entityId: entityId ?? this.entityId,
      op: op ?? this.op,
      parentId: parentId ?? this.parentId,
      payload: payload ?? this.payload,
      clientUpdatedAt: clientUpdatedAt ?? this.clientUpdatedAt,
      attempts: attempts ?? this.attempts,
      lastError: lastError ?? this.lastError,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (entity.present) {
      map['entity'] = Variable<String>(entity.value);
    }
    if (entityId.present) {
      map['entity_id'] = Variable<String>(entityId.value);
    }
    if (op.present) {
      map['op'] = Variable<String>(op.value);
    }
    if (parentId.present) {
      map['parent_id'] = Variable<String>(parentId.value);
    }
    if (payload.present) {
      map['payload'] = Variable<String>(payload.value);
    }
    if (clientUpdatedAt.present) {
      map['client_updated_at'] = Variable<DateTime>(clientUpdatedAt.value);
    }
    if (attempts.present) {
      map['attempts'] = Variable<int>(attempts.value);
    }
    if (lastError.present) {
      map['last_error'] = Variable<String>(lastError.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('OutboxCompanion(')
          ..write('id: $id, ')
          ..write('entity: $entity, ')
          ..write('entityId: $entityId, ')
          ..write('op: $op, ')
          ..write('parentId: $parentId, ')
          ..write('payload: $payload, ')
          ..write('clientUpdatedAt: $clientUpdatedAt, ')
          ..write('attempts: $attempts, ')
          ..write('lastError: $lastError')
          ..write(')'))
        .toString();
  }
}

class $SyncStateTable extends SyncState
    with TableInfo<$SyncStateTable, SyncStateRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SyncStateTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _lastServerSeqMeta = const VerificationMeta(
    'lastServerSeq',
  );
  @override
  late final GeneratedColumn<int> lastServerSeq = GeneratedColumn<int>(
    'last_server_seq',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  @override
  List<GeneratedColumn> get $columns => [id, lastServerSeq];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'sync_state';
  @override
  VerificationContext validateIntegrity(
    Insertable<SyncStateRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('last_server_seq')) {
      context.handle(
        _lastServerSeqMeta,
        lastServerSeq.isAcceptableOrUnknown(
          data['last_server_seq']!,
          _lastServerSeqMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  SyncStateRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SyncStateRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      lastServerSeq: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}last_server_seq'],
      )!,
    );
  }

  @override
  $SyncStateTable createAlias(String alias) {
    return $SyncStateTable(attachedDatabase, alias);
  }
}

class SyncStateRow extends DataClass implements Insertable<SyncStateRow> {
  /// 항상 1.
  final int id;
  final int lastServerSeq;
  const SyncStateRow({required this.id, required this.lastServerSeq});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['last_server_seq'] = Variable<int>(lastServerSeq);
    return map;
  }

  SyncStateCompanion toCompanion(bool nullToAbsent) {
    return SyncStateCompanion(
      id: Value(id),
      lastServerSeq: Value(lastServerSeq),
    );
  }

  factory SyncStateRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SyncStateRow(
      id: serializer.fromJson<int>(json['id']),
      lastServerSeq: serializer.fromJson<int>(json['lastServerSeq']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'lastServerSeq': serializer.toJson<int>(lastServerSeq),
    };
  }

  SyncStateRow copyWith({int? id, int? lastServerSeq}) => SyncStateRow(
    id: id ?? this.id,
    lastServerSeq: lastServerSeq ?? this.lastServerSeq,
  );
  SyncStateRow copyWithCompanion(SyncStateCompanion data) {
    return SyncStateRow(
      id: data.id.present ? data.id.value : this.id,
      lastServerSeq: data.lastServerSeq.present
          ? data.lastServerSeq.value
          : this.lastServerSeq,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SyncStateRow(')
          ..write('id: $id, ')
          ..write('lastServerSeq: $lastServerSeq')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, lastServerSeq);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SyncStateRow &&
          other.id == this.id &&
          other.lastServerSeq == this.lastServerSeq);
}

class SyncStateCompanion extends UpdateCompanion<SyncStateRow> {
  final Value<int> id;
  final Value<int> lastServerSeq;
  const SyncStateCompanion({
    this.id = const Value.absent(),
    this.lastServerSeq = const Value.absent(),
  });
  SyncStateCompanion.insert({
    this.id = const Value.absent(),
    this.lastServerSeq = const Value.absent(),
  });
  static Insertable<SyncStateRow> custom({
    Expression<int>? id,
    Expression<int>? lastServerSeq,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (lastServerSeq != null) 'last_server_seq': lastServerSeq,
    });
  }

  SyncStateCompanion copyWith({Value<int>? id, Value<int>? lastServerSeq}) {
    return SyncStateCompanion(
      id: id ?? this.id,
      lastServerSeq: lastServerSeq ?? this.lastServerSeq,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (lastServerSeq.present) {
      map['last_server_seq'] = Variable<int>(lastServerSeq.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SyncStateCompanion(')
          ..write('id: $id, ')
          ..write('lastServerSeq: $lastServerSeq')
          ..write(')'))
        .toString();
  }
}

abstract class _$AppDatabase extends GeneratedDatabase {
  _$AppDatabase(QueryExecutor e) : super(e);
  $AppDatabaseManager get managers => $AppDatabaseManager(this);
  late final $ExercisesTable exercises = $ExercisesTable(this);
  late final $SessionsTable sessions = $SessionsTable(this);
  late final $SessionExercisesTable sessionExercises = $SessionExercisesTable(
    this,
  );
  late final $WorkoutSetsTable workoutSets = $WorkoutSetsTable(this);
  late final $BodyMeasurementsTable bodyMeasurements = $BodyMeasurementsTable(
    this,
  );
  late final $OneRmMeasurementsTable oneRmMeasurements =
      $OneRmMeasurementsTable(this);
  late final $ScheduledWorkoutsTable scheduledWorkouts =
      $ScheduledWorkoutsTable(this);
  late final $OutboxTable outbox = $OutboxTable(this);
  late final $SyncStateTable syncState = $SyncStateTable(this);
  late final Index idxExercisesDeleted = Index(
    'idx_exercises_deleted',
    'CREATE INDEX idx_exercises_deleted ON exercises (deleted_at)',
  );
  late final Index idxSessionsStarted = Index(
    'idx_sessions_started',
    'CREATE INDEX idx_sessions_started ON sessions (started_at)',
  );
  late final Index idxSessionsEnded = Index(
    'idx_sessions_ended',
    'CREATE INDEX idx_sessions_ended ON sessions (ended_at)',
  );
  late final Index idxSeSession = Index(
    'idx_se_session',
    'CREATE INDEX idx_se_session ON session_exercises (session_id)',
  );
  late final Index idxSeExercise = Index(
    'idx_se_exercise',
    'CREATE INDEX idx_se_exercise ON session_exercises (exercise_id)',
  );
  late final Index idxSetsSe = Index(
    'idx_sets_se',
    'CREATE INDEX idx_sets_se ON workout_sets (session_exercise_id)',
  );
  late final Index idxBodyMeasured = Index(
    'idx_body_measured',
    'CREATE INDEX idx_body_measured ON body_measurements (measured_at)',
  );
  late final Index idxOneRmExercise = Index(
    'idx_one_rm_exercise',
    'CREATE INDEX idx_one_rm_exercise ON one_rm_measurements (exercise_id, measured_at)',
  );
  late final Index idxScheduledDate = Index(
    'idx_scheduled_date',
    'CREATE INDEX idx_scheduled_date ON scheduled_workouts (planned_date)',
  );
  late final Index idxOutboxEntity = Index(
    'idx_outbox_entity',
    'CREATE UNIQUE INDEX idx_outbox_entity ON outbox (entity, entity_id)',
  );
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
    exercises,
    sessions,
    sessionExercises,
    workoutSets,
    bodyMeasurements,
    oneRmMeasurements,
    scheduledWorkouts,
    outbox,
    syncState,
    idxExercisesDeleted,
    idxSessionsStarted,
    idxSessionsEnded,
    idxSeSession,
    idxSeExercise,
    idxSetsSe,
    idxBodyMeasured,
    idxOneRmExercise,
    idxScheduledDate,
    idxOutboxEntity,
  ];
  @override
  DriftDatabaseOptions get options =>
      const DriftDatabaseOptions(storeDateTimeAsText: true);
}

typedef $$ExercisesTableCreateCompanionBuilder = ExercisesCompanion Function({
  required String id,
  required String nameKo,
  Value<String?> nameEn,
  required String type,
  required String primaryMuscle,
  Value<String> secondaryMuscles,
  Value<bool> builtIn,
  required DateTime updatedAt,
  Value<DateTime?> deletedAt,
  Value<String?> source,
  Value<String?> importBatchId,
  Value<String> equipment,
  Value<String?> weightMeaning,
  Value<String?> mergedIntoId,
  Value<int> rowid,
});
typedef $$ExercisesTableUpdateCompanionBuilder = ExercisesCompanion Function({
  Value<String> id,
  Value<String> nameKo,
  Value<String?> nameEn,
  Value<String> type,
  Value<String> primaryMuscle,
  Value<String> secondaryMuscles,
  Value<bool> builtIn,
  Value<DateTime> updatedAt,
  Value<DateTime?> deletedAt,
  Value<String?> source,
  Value<String?> importBatchId,
  Value<String> equipment,
  Value<String?> weightMeaning,
  Value<String?> mergedIntoId,
  Value<int> rowid,
});

class $$ExercisesTableFilterComposer
    extends Composer<_$AppDatabase, $ExercisesTable> {
  $$ExercisesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get nameKo => $composableBuilder(
    column: $table.nameKo,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get nameEn => $composableBuilder(
    column: $table.nameEn,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get type => $composableBuilder(
    column: $table.type,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get primaryMuscle => $composableBuilder(
    column: $table.primaryMuscle,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get secondaryMuscles => $composableBuilder(
    column: $table.secondaryMuscles,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get builtIn => $composableBuilder(
    column: $table.builtIn,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get deletedAt => $composableBuilder(
    column: $table.deletedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get source => $composableBuilder(
    column: $table.source,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get importBatchId => $composableBuilder(
    column: $table.importBatchId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get equipment => $composableBuilder(
    column: $table.equipment,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get weightMeaning => $composableBuilder(
    column: $table.weightMeaning,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get mergedIntoId => $composableBuilder(
    column: $table.mergedIntoId,
    builder: (column) => ColumnFilters(column),
  );
}

class $$ExercisesTableOrderingComposer
    extends Composer<_$AppDatabase, $ExercisesTable> {
  $$ExercisesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get nameKo => $composableBuilder(
    column: $table.nameKo,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get nameEn => $composableBuilder(
    column: $table.nameEn,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get type => $composableBuilder(
    column: $table.type,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get primaryMuscle => $composableBuilder(
    column: $table.primaryMuscle,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get secondaryMuscles => $composableBuilder(
    column: $table.secondaryMuscles,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get builtIn => $composableBuilder(
    column: $table.builtIn,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get deletedAt => $composableBuilder(
    column: $table.deletedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get source => $composableBuilder(
    column: $table.source,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get importBatchId => $composableBuilder(
    column: $table.importBatchId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get equipment => $composableBuilder(
    column: $table.equipment,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get weightMeaning => $composableBuilder(
    column: $table.weightMeaning,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get mergedIntoId => $composableBuilder(
    column: $table.mergedIntoId,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$ExercisesTableAnnotationComposer
    extends Composer<_$AppDatabase, $ExercisesTable> {
  $$ExercisesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get nameKo =>
      $composableBuilder(column: $table.nameKo, builder: (column) => column);

  GeneratedColumn<String> get nameEn =>
      $composableBuilder(column: $table.nameEn, builder: (column) => column);

  GeneratedColumn<String> get type =>
      $composableBuilder(column: $table.type, builder: (column) => column);

  GeneratedColumn<String> get primaryMuscle => $composableBuilder(
    column: $table.primaryMuscle,
    builder: (column) => column,
  );

  GeneratedColumn<String> get secondaryMuscles => $composableBuilder(
    column: $table.secondaryMuscles,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get builtIn =>
      $composableBuilder(column: $table.builtIn, builder: (column) => column);

  GeneratedColumn<DateTime> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  GeneratedColumn<DateTime> get deletedAt =>
      $composableBuilder(column: $table.deletedAt, builder: (column) => column);

  GeneratedColumn<String> get source =>
      $composableBuilder(column: $table.source, builder: (column) => column);

  GeneratedColumn<String> get importBatchId => $composableBuilder(
    column: $table.importBatchId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get equipment =>
      $composableBuilder(column: $table.equipment, builder: (column) => column);

  GeneratedColumn<String> get weightMeaning => $composableBuilder(
    column: $table.weightMeaning,
    builder: (column) => column,
  );

  GeneratedColumn<String> get mergedIntoId => $composableBuilder(
    column: $table.mergedIntoId,
    builder: (column) => column,
  );
}

class $$ExercisesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $ExercisesTable,
          ExerciseRow,
          $$ExercisesTableFilterComposer,
          $$ExercisesTableOrderingComposer,
          $$ExercisesTableAnnotationComposer,
          $$ExercisesTableCreateCompanionBuilder,
          $$ExercisesTableUpdateCompanionBuilder,
          (
            ExerciseRow,
            BaseReferences<_$AppDatabase, $ExercisesTable, ExerciseRow>,
          ),
          ExerciseRow,
          PrefetchHooks Function()
        > {
  $$ExercisesTableTableManager(_$AppDatabase db, $ExercisesTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ExercisesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ExercisesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ExercisesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> nameKo = const Value.absent(),
                Value<String?> nameEn = const Value.absent(),
                Value<String> type = const Value.absent(),
                Value<String> primaryMuscle = const Value.absent(),
                Value<String> secondaryMuscles = const Value.absent(),
                Value<bool> builtIn = const Value.absent(),
                Value<DateTime> updatedAt = const Value.absent(),
                Value<DateTime?> deletedAt = const Value.absent(),
                Value<String?> source = const Value.absent(),
                Value<String?> importBatchId = const Value.absent(),
                Value<String> equipment = const Value.absent(),
                Value<String?> weightMeaning = const Value.absent(),
                Value<String?> mergedIntoId = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ExercisesCompanion(
                id: id,
                nameKo: nameKo,
                nameEn: nameEn,
                type: type,
                primaryMuscle: primaryMuscle,
                secondaryMuscles: secondaryMuscles,
                builtIn: builtIn,
                updatedAt: updatedAt,
                deletedAt: deletedAt,
                source: source,
                importBatchId: importBatchId,
                equipment: equipment,
                weightMeaning: weightMeaning,
                mergedIntoId: mergedIntoId,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String nameKo,
                Value<String?> nameEn = const Value.absent(),
                required String type,
                required String primaryMuscle,
                Value<String> secondaryMuscles = const Value.absent(),
                Value<bool> builtIn = const Value.absent(),
                required DateTime updatedAt,
                Value<DateTime?> deletedAt = const Value.absent(),
                Value<String?> source = const Value.absent(),
                Value<String?> importBatchId = const Value.absent(),
                Value<String> equipment = const Value.absent(),
                Value<String?> weightMeaning = const Value.absent(),
                Value<String?> mergedIntoId = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ExercisesCompanion.insert(
                id: id,
                nameKo: nameKo,
                nameEn: nameEn,
                type: type,
                primaryMuscle: primaryMuscle,
                secondaryMuscles: secondaryMuscles,
                builtIn: builtIn,
                updatedAt: updatedAt,
                deletedAt: deletedAt,
                source: source,
                importBatchId: importBatchId,
                equipment: equipment,
                weightMeaning: weightMeaning,
                mergedIntoId: mergedIntoId,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ExercisesTable, ExerciseRow>(table),
                  BaseReferences<_$AppDatabase, $ExercisesTable, ExerciseRow>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$ExercisesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $ExercisesTable,
      ExerciseRow,
      $$ExercisesTableFilterComposer,
      $$ExercisesTableOrderingComposer,
      $$ExercisesTableAnnotationComposer,
      $$ExercisesTableCreateCompanionBuilder,
      $$ExercisesTableUpdateCompanionBuilder,
      (
        ExerciseRow,
        BaseReferences<_$AppDatabase, $ExercisesTable, ExerciseRow>,
      ),
      ExerciseRow,
      PrefetchHooks Function()
    >;
typedef $$SessionsTableCreateCompanionBuilder = SessionsCompanion Function({
  required String id,
  required DateTime startedAt,
  Value<DateTime?> endedAt,
  required String tz,
  Value<String?> note,
  Value<String?> source,
  required DateTime updatedAt,
  Value<DateTime?> deletedAt,
  Value<String?> programInstanceId,
  Value<int?> planSeq,
  Value<String?> planDayKey,
  Value<String?> importBatchId,
  Value<String?> scheduledWorkoutId,
  Value<int?> readinessSleep,
  Value<int?> readinessEnergy,
  Value<int?> readinessSoreness,
  Value<String?> locationId,
  Value<int> rowid,
});
typedef $$SessionsTableUpdateCompanionBuilder = SessionsCompanion Function({
  Value<String> id,
  Value<DateTime> startedAt,
  Value<DateTime?> endedAt,
  Value<String> tz,
  Value<String?> note,
  Value<String?> source,
  Value<DateTime> updatedAt,
  Value<DateTime?> deletedAt,
  Value<String?> programInstanceId,
  Value<int?> planSeq,
  Value<String?> planDayKey,
  Value<String?> importBatchId,
  Value<String?> scheduledWorkoutId,
  Value<int?> readinessSleep,
  Value<int?> readinessEnergy,
  Value<int?> readinessSoreness,
  Value<String?> locationId,
  Value<int> rowid,
});

class $$SessionsTableFilterComposer
    extends Composer<_$AppDatabase, $SessionsTable> {
  $$SessionsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get startedAt => $composableBuilder(
    column: $table.startedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get endedAt => $composableBuilder(
    column: $table.endedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get tz => $composableBuilder(
    column: $table.tz,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get note => $composableBuilder(
    column: $table.note,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get source => $composableBuilder(
    column: $table.source,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get deletedAt => $composableBuilder(
    column: $table.deletedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get programInstanceId => $composableBuilder(
    column: $table.programInstanceId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get planSeq => $composableBuilder(
    column: $table.planSeq,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get planDayKey => $composableBuilder(
    column: $table.planDayKey,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get importBatchId => $composableBuilder(
    column: $table.importBatchId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get scheduledWorkoutId => $composableBuilder(
    column: $table.scheduledWorkoutId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get readinessSleep => $composableBuilder(
    column: $table.readinessSleep,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get readinessEnergy => $composableBuilder(
    column: $table.readinessEnergy,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get readinessSoreness => $composableBuilder(
    column: $table.readinessSoreness,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get locationId => $composableBuilder(
    column: $table.locationId,
    builder: (column) => ColumnFilters(column),
  );
}

class $$SessionsTableOrderingComposer
    extends Composer<_$AppDatabase, $SessionsTable> {
  $$SessionsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get startedAt => $composableBuilder(
    column: $table.startedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get endedAt => $composableBuilder(
    column: $table.endedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get tz => $composableBuilder(
    column: $table.tz,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get note => $composableBuilder(
    column: $table.note,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get source => $composableBuilder(
    column: $table.source,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get deletedAt => $composableBuilder(
    column: $table.deletedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get programInstanceId => $composableBuilder(
    column: $table.programInstanceId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get planSeq => $composableBuilder(
    column: $table.planSeq,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get planDayKey => $composableBuilder(
    column: $table.planDayKey,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get importBatchId => $composableBuilder(
    column: $table.importBatchId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get scheduledWorkoutId => $composableBuilder(
    column: $table.scheduledWorkoutId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get readinessSleep => $composableBuilder(
    column: $table.readinessSleep,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get readinessEnergy => $composableBuilder(
    column: $table.readinessEnergy,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get readinessSoreness => $composableBuilder(
    column: $table.readinessSoreness,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get locationId => $composableBuilder(
    column: $table.locationId,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$SessionsTableAnnotationComposer
    extends Composer<_$AppDatabase, $SessionsTable> {
  $$SessionsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<DateTime> get startedAt =>
      $composableBuilder(column: $table.startedAt, builder: (column) => column);

  GeneratedColumn<DateTime> get endedAt =>
      $composableBuilder(column: $table.endedAt, builder: (column) => column);

  GeneratedColumn<String> get tz =>
      $composableBuilder(column: $table.tz, builder: (column) => column);

  GeneratedColumn<String> get note =>
      $composableBuilder(column: $table.note, builder: (column) => column);

  GeneratedColumn<String> get source =>
      $composableBuilder(column: $table.source, builder: (column) => column);

  GeneratedColumn<DateTime> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  GeneratedColumn<DateTime> get deletedAt =>
      $composableBuilder(column: $table.deletedAt, builder: (column) => column);

  GeneratedColumn<String> get programInstanceId => $composableBuilder(
    column: $table.programInstanceId,
    builder: (column) => column,
  );

  GeneratedColumn<int> get planSeq =>
      $composableBuilder(column: $table.planSeq, builder: (column) => column);

  GeneratedColumn<String> get planDayKey => $composableBuilder(
    column: $table.planDayKey,
    builder: (column) => column,
  );

  GeneratedColumn<String> get importBatchId => $composableBuilder(
    column: $table.importBatchId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get scheduledWorkoutId => $composableBuilder(
    column: $table.scheduledWorkoutId,
    builder: (column) => column,
  );

  GeneratedColumn<int> get readinessSleep => $composableBuilder(
    column: $table.readinessSleep,
    builder: (column) => column,
  );

  GeneratedColumn<int> get readinessEnergy => $composableBuilder(
    column: $table.readinessEnergy,
    builder: (column) => column,
  );

  GeneratedColumn<int> get readinessSoreness => $composableBuilder(
    column: $table.readinessSoreness,
    builder: (column) => column,
  );

  GeneratedColumn<String> get locationId => $composableBuilder(
    column: $table.locationId,
    builder: (column) => column,
  );
}

class $$SessionsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $SessionsTable,
          SessionRow,
          $$SessionsTableFilterComposer,
          $$SessionsTableOrderingComposer,
          $$SessionsTableAnnotationComposer,
          $$SessionsTableCreateCompanionBuilder,
          $$SessionsTableUpdateCompanionBuilder,
          (
            SessionRow,
            BaseReferences<_$AppDatabase, $SessionsTable, SessionRow>,
          ),
          SessionRow,
          PrefetchHooks Function()
        > {
  $$SessionsTableTableManager(_$AppDatabase db, $SessionsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SessionsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SessionsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SessionsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<DateTime> startedAt = const Value.absent(),
                Value<DateTime?> endedAt = const Value.absent(),
                Value<String> tz = const Value.absent(),
                Value<String?> note = const Value.absent(),
                Value<String?> source = const Value.absent(),
                Value<DateTime> updatedAt = const Value.absent(),
                Value<DateTime?> deletedAt = const Value.absent(),
                Value<String?> programInstanceId = const Value.absent(),
                Value<int?> planSeq = const Value.absent(),
                Value<String?> planDayKey = const Value.absent(),
                Value<String?> importBatchId = const Value.absent(),
                Value<String?> scheduledWorkoutId = const Value.absent(),
                Value<int?> readinessSleep = const Value.absent(),
                Value<int?> readinessEnergy = const Value.absent(),
                Value<int?> readinessSoreness = const Value.absent(),
                Value<String?> locationId = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => SessionsCompanion(
                id: id,
                startedAt: startedAt,
                endedAt: endedAt,
                tz: tz,
                note: note,
                source: source,
                updatedAt: updatedAt,
                deletedAt: deletedAt,
                programInstanceId: programInstanceId,
                planSeq: planSeq,
                planDayKey: planDayKey,
                importBatchId: importBatchId,
                scheduledWorkoutId: scheduledWorkoutId,
                readinessSleep: readinessSleep,
                readinessEnergy: readinessEnergy,
                readinessSoreness: readinessSoreness,
                locationId: locationId,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required DateTime startedAt,
                Value<DateTime?> endedAt = const Value.absent(),
                required String tz,
                Value<String?> note = const Value.absent(),
                Value<String?> source = const Value.absent(),
                required DateTime updatedAt,
                Value<DateTime?> deletedAt = const Value.absent(),
                Value<String?> programInstanceId = const Value.absent(),
                Value<int?> planSeq = const Value.absent(),
                Value<String?> planDayKey = const Value.absent(),
                Value<String?> importBatchId = const Value.absent(),
                Value<String?> scheduledWorkoutId = const Value.absent(),
                Value<int?> readinessSleep = const Value.absent(),
                Value<int?> readinessEnergy = const Value.absent(),
                Value<int?> readinessSoreness = const Value.absent(),
                Value<String?> locationId = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => SessionsCompanion.insert(
                id: id,
                startedAt: startedAt,
                endedAt: endedAt,
                tz: tz,
                note: note,
                source: source,
                updatedAt: updatedAt,
                deletedAt: deletedAt,
                programInstanceId: programInstanceId,
                planSeq: planSeq,
                planDayKey: planDayKey,
                importBatchId: importBatchId,
                scheduledWorkoutId: scheduledWorkoutId,
                readinessSleep: readinessSleep,
                readinessEnergy: readinessEnergy,
                readinessSoreness: readinessSoreness,
                locationId: locationId,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$SessionsTable, SessionRow>(table),
                  BaseReferences<_$AppDatabase, $SessionsTable, SessionRow>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$SessionsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $SessionsTable,
      SessionRow,
      $$SessionsTableFilterComposer,
      $$SessionsTableOrderingComposer,
      $$SessionsTableAnnotationComposer,
      $$SessionsTableCreateCompanionBuilder,
      $$SessionsTableUpdateCompanionBuilder,
      (SessionRow, BaseReferences<_$AppDatabase, $SessionsTable, SessionRow>),
      SessionRow,
      PrefetchHooks Function()
    >;
typedef $$SessionExercisesTableCreateCompanionBuilder =
    SessionExercisesCompanion Function({
      required String id,
      required String sessionId,
      required String exerciseId,
      required int position,
      Value<String?> note,
      required DateTime updatedAt,
      Value<DateTime?> deletedAt,
      Value<String?> liftKey,
      Value<bool> accessory,
      Value<String?> supersetGroup,
      Value<String?> machineId,
      Value<String?> machineName,
      Value<int> rowid,
    });
typedef $$SessionExercisesTableUpdateCompanionBuilder =
    SessionExercisesCompanion Function({
      Value<String> id,
      Value<String> sessionId,
      Value<String> exerciseId,
      Value<int> position,
      Value<String?> note,
      Value<DateTime> updatedAt,
      Value<DateTime?> deletedAt,
      Value<String?> liftKey,
      Value<bool> accessory,
      Value<String?> supersetGroup,
      Value<String?> machineId,
      Value<String?> machineName,
      Value<int> rowid,
    });

class $$SessionExercisesTableFilterComposer
    extends Composer<_$AppDatabase, $SessionExercisesTable> {
  $$SessionExercisesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get sessionId => $composableBuilder(
    column: $table.sessionId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get exerciseId => $composableBuilder(
    column: $table.exerciseId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get position => $composableBuilder(
    column: $table.position,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get note => $composableBuilder(
    column: $table.note,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get deletedAt => $composableBuilder(
    column: $table.deletedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get liftKey => $composableBuilder(
    column: $table.liftKey,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get accessory => $composableBuilder(
    column: $table.accessory,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get supersetGroup => $composableBuilder(
    column: $table.supersetGroup,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get machineId => $composableBuilder(
    column: $table.machineId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get machineName => $composableBuilder(
    column: $table.machineName,
    builder: (column) => ColumnFilters(column),
  );
}

class $$SessionExercisesTableOrderingComposer
    extends Composer<_$AppDatabase, $SessionExercisesTable> {
  $$SessionExercisesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get sessionId => $composableBuilder(
    column: $table.sessionId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get exerciseId => $composableBuilder(
    column: $table.exerciseId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get position => $composableBuilder(
    column: $table.position,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get note => $composableBuilder(
    column: $table.note,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get deletedAt => $composableBuilder(
    column: $table.deletedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get liftKey => $composableBuilder(
    column: $table.liftKey,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get accessory => $composableBuilder(
    column: $table.accessory,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get supersetGroup => $composableBuilder(
    column: $table.supersetGroup,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get machineId => $composableBuilder(
    column: $table.machineId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get machineName => $composableBuilder(
    column: $table.machineName,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$SessionExercisesTableAnnotationComposer
    extends Composer<_$AppDatabase, $SessionExercisesTable> {
  $$SessionExercisesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get sessionId =>
      $composableBuilder(column: $table.sessionId, builder: (column) => column);

  GeneratedColumn<String> get exerciseId => $composableBuilder(
    column: $table.exerciseId,
    builder: (column) => column,
  );

  GeneratedColumn<int> get position =>
      $composableBuilder(column: $table.position, builder: (column) => column);

  GeneratedColumn<String> get note =>
      $composableBuilder(column: $table.note, builder: (column) => column);

  GeneratedColumn<DateTime> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  GeneratedColumn<DateTime> get deletedAt =>
      $composableBuilder(column: $table.deletedAt, builder: (column) => column);

  GeneratedColumn<String> get liftKey =>
      $composableBuilder(column: $table.liftKey, builder: (column) => column);

  GeneratedColumn<bool> get accessory =>
      $composableBuilder(column: $table.accessory, builder: (column) => column);

  GeneratedColumn<String> get supersetGroup => $composableBuilder(
    column: $table.supersetGroup,
    builder: (column) => column,
  );

  GeneratedColumn<String> get machineId =>
      $composableBuilder(column: $table.machineId, builder: (column) => column);

  GeneratedColumn<String> get machineName => $composableBuilder(
    column: $table.machineName,
    builder: (column) => column,
  );
}

class $$SessionExercisesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $SessionExercisesTable,
          SessionExerciseRow,
          $$SessionExercisesTableFilterComposer,
          $$SessionExercisesTableOrderingComposer,
          $$SessionExercisesTableAnnotationComposer,
          $$SessionExercisesTableCreateCompanionBuilder,
          $$SessionExercisesTableUpdateCompanionBuilder,
          (
            SessionExerciseRow,
            BaseReferences<
              _$AppDatabase,
              $SessionExercisesTable,
              SessionExerciseRow
            >,
          ),
          SessionExerciseRow,
          PrefetchHooks Function()
        > {
  $$SessionExercisesTableTableManager(
    _$AppDatabase db,
    $SessionExercisesTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SessionExercisesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SessionExercisesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SessionExercisesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> sessionId = const Value.absent(),
                Value<String> exerciseId = const Value.absent(),
                Value<int> position = const Value.absent(),
                Value<String?> note = const Value.absent(),
                Value<DateTime> updatedAt = const Value.absent(),
                Value<DateTime?> deletedAt = const Value.absent(),
                Value<String?> liftKey = const Value.absent(),
                Value<bool> accessory = const Value.absent(),
                Value<String?> supersetGroup = const Value.absent(),
                Value<String?> machineId = const Value.absent(),
                Value<String?> machineName = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => SessionExercisesCompanion(
                id: id,
                sessionId: sessionId,
                exerciseId: exerciseId,
                position: position,
                note: note,
                updatedAt: updatedAt,
                deletedAt: deletedAt,
                liftKey: liftKey,
                accessory: accessory,
                supersetGroup: supersetGroup,
                machineId: machineId,
                machineName: machineName,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String sessionId,
                required String exerciseId,
                required int position,
                Value<String?> note = const Value.absent(),
                required DateTime updatedAt,
                Value<DateTime?> deletedAt = const Value.absent(),
                Value<String?> liftKey = const Value.absent(),
                Value<bool> accessory = const Value.absent(),
                Value<String?> supersetGroup = const Value.absent(),
                Value<String?> machineId = const Value.absent(),
                Value<String?> machineName = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => SessionExercisesCompanion.insert(
                id: id,
                sessionId: sessionId,
                exerciseId: exerciseId,
                position: position,
                note: note,
                updatedAt: updatedAt,
                deletedAt: deletedAt,
                liftKey: liftKey,
                accessory: accessory,
                supersetGroup: supersetGroup,
                machineId: machineId,
                machineName: machineName,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$SessionExercisesTable, SessionExerciseRow>(
                    table,
                  ),
                  BaseReferences<
                    _$AppDatabase,
                    $SessionExercisesTable,
                    SessionExerciseRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$SessionExercisesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $SessionExercisesTable,
      SessionExerciseRow,
      $$SessionExercisesTableFilterComposer,
      $$SessionExercisesTableOrderingComposer,
      $$SessionExercisesTableAnnotationComposer,
      $$SessionExercisesTableCreateCompanionBuilder,
      $$SessionExercisesTableUpdateCompanionBuilder,
      (
        SessionExerciseRow,
        BaseReferences<
          _$AppDatabase,
          $SessionExercisesTable,
          SessionExerciseRow
        >,
      ),
      SessionExerciseRow,
      PrefetchHooks Function()
    >;
typedef $$WorkoutSetsTableCreateCompanionBuilder =
    WorkoutSetsCompanion Function({
      required String id,
      required String sessionExerciseId,
      required int position,
      Value<bool> isWarmup,
      Value<double?> weightKg,
      Value<double?> addedWeightKg,
      Value<int?> reps,
      Value<int?> durationSec,
      Value<double?> distanceM,
      Value<String?> bandLevel,
      Value<double?> rpe,
      Value<int?> rir,
      Value<int?> restSec,
      Value<String?> note,
      Value<DateTime?> completedAt,
      required DateTime updatedAt,
      Value<DateTime?> deletedAt,
      Value<String?> plannedSetKey,
      Value<int?> targetReps,
      Value<double?> targetWeightKg,
      Value<bool> isAmrap,
      Value<int?> targetRepsMax,
      Value<int?> targetRir,
      Value<int?> targetRestSec,
      Value<String> setType,
      Value<double?> targetRpe,
      Value<int?> targetDurationSec,
      Value<int?> targetDurationMaxSec,
      Value<int?> totalRepsMin,
      Value<int?> totalRepsMax,
      Value<int> rowid,
    });
typedef $$WorkoutSetsTableUpdateCompanionBuilder =
    WorkoutSetsCompanion Function({
      Value<String> id,
      Value<String> sessionExerciseId,
      Value<int> position,
      Value<bool> isWarmup,
      Value<double?> weightKg,
      Value<double?> addedWeightKg,
      Value<int?> reps,
      Value<int?> durationSec,
      Value<double?> distanceM,
      Value<String?> bandLevel,
      Value<double?> rpe,
      Value<int?> rir,
      Value<int?> restSec,
      Value<String?> note,
      Value<DateTime?> completedAt,
      Value<DateTime> updatedAt,
      Value<DateTime?> deletedAt,
      Value<String?> plannedSetKey,
      Value<int?> targetReps,
      Value<double?> targetWeightKg,
      Value<bool> isAmrap,
      Value<int?> targetRepsMax,
      Value<int?> targetRir,
      Value<int?> targetRestSec,
      Value<String> setType,
      Value<double?> targetRpe,
      Value<int?> targetDurationSec,
      Value<int?> targetDurationMaxSec,
      Value<int?> totalRepsMin,
      Value<int?> totalRepsMax,
      Value<int> rowid,
    });

class $$WorkoutSetsTableFilterComposer
    extends Composer<_$AppDatabase, $WorkoutSetsTable> {
  $$WorkoutSetsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get sessionExerciseId => $composableBuilder(
    column: $table.sessionExerciseId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get position => $composableBuilder(
    column: $table.position,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get isWarmup => $composableBuilder(
    column: $table.isWarmup,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get weightKg => $composableBuilder(
    column: $table.weightKg,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get addedWeightKg => $composableBuilder(
    column: $table.addedWeightKg,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get reps => $composableBuilder(
    column: $table.reps,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get durationSec => $composableBuilder(
    column: $table.durationSec,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get distanceM => $composableBuilder(
    column: $table.distanceM,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get bandLevel => $composableBuilder(
    column: $table.bandLevel,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get rpe => $composableBuilder(
    column: $table.rpe,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get rir => $composableBuilder(
    column: $table.rir,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get restSec => $composableBuilder(
    column: $table.restSec,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get note => $composableBuilder(
    column: $table.note,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get completedAt => $composableBuilder(
    column: $table.completedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get deletedAt => $composableBuilder(
    column: $table.deletedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get plannedSetKey => $composableBuilder(
    column: $table.plannedSetKey,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get targetReps => $composableBuilder(
    column: $table.targetReps,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get targetWeightKg => $composableBuilder(
    column: $table.targetWeightKg,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get isAmrap => $composableBuilder(
    column: $table.isAmrap,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get targetRepsMax => $composableBuilder(
    column: $table.targetRepsMax,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get targetRir => $composableBuilder(
    column: $table.targetRir,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get targetRestSec => $composableBuilder(
    column: $table.targetRestSec,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get setType => $composableBuilder(
    column: $table.setType,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get targetRpe => $composableBuilder(
    column: $table.targetRpe,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get targetDurationSec => $composableBuilder(
    column: $table.targetDurationSec,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get targetDurationMaxSec => $composableBuilder(
    column: $table.targetDurationMaxSec,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get totalRepsMin => $composableBuilder(
    column: $table.totalRepsMin,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get totalRepsMax => $composableBuilder(
    column: $table.totalRepsMax,
    builder: (column) => ColumnFilters(column),
  );
}

class $$WorkoutSetsTableOrderingComposer
    extends Composer<_$AppDatabase, $WorkoutSetsTable> {
  $$WorkoutSetsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get sessionExerciseId => $composableBuilder(
    column: $table.sessionExerciseId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get position => $composableBuilder(
    column: $table.position,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get isWarmup => $composableBuilder(
    column: $table.isWarmup,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get weightKg => $composableBuilder(
    column: $table.weightKg,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get addedWeightKg => $composableBuilder(
    column: $table.addedWeightKg,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get reps => $composableBuilder(
    column: $table.reps,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get durationSec => $composableBuilder(
    column: $table.durationSec,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get distanceM => $composableBuilder(
    column: $table.distanceM,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get bandLevel => $composableBuilder(
    column: $table.bandLevel,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get rpe => $composableBuilder(
    column: $table.rpe,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get rir => $composableBuilder(
    column: $table.rir,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get restSec => $composableBuilder(
    column: $table.restSec,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get note => $composableBuilder(
    column: $table.note,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get completedAt => $composableBuilder(
    column: $table.completedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get deletedAt => $composableBuilder(
    column: $table.deletedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get plannedSetKey => $composableBuilder(
    column: $table.plannedSetKey,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get targetReps => $composableBuilder(
    column: $table.targetReps,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get targetWeightKg => $composableBuilder(
    column: $table.targetWeightKg,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get isAmrap => $composableBuilder(
    column: $table.isAmrap,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get targetRepsMax => $composableBuilder(
    column: $table.targetRepsMax,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get targetRir => $composableBuilder(
    column: $table.targetRir,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get targetRestSec => $composableBuilder(
    column: $table.targetRestSec,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get setType => $composableBuilder(
    column: $table.setType,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get targetRpe => $composableBuilder(
    column: $table.targetRpe,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get targetDurationSec => $composableBuilder(
    column: $table.targetDurationSec,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get targetDurationMaxSec => $composableBuilder(
    column: $table.targetDurationMaxSec,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get totalRepsMin => $composableBuilder(
    column: $table.totalRepsMin,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get totalRepsMax => $composableBuilder(
    column: $table.totalRepsMax,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$WorkoutSetsTableAnnotationComposer
    extends Composer<_$AppDatabase, $WorkoutSetsTable> {
  $$WorkoutSetsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get sessionExerciseId => $composableBuilder(
    column: $table.sessionExerciseId,
    builder: (column) => column,
  );

  GeneratedColumn<int> get position =>
      $composableBuilder(column: $table.position, builder: (column) => column);

  GeneratedColumn<bool> get isWarmup =>
      $composableBuilder(column: $table.isWarmup, builder: (column) => column);

  GeneratedColumn<double> get weightKg =>
      $composableBuilder(column: $table.weightKg, builder: (column) => column);

  GeneratedColumn<double> get addedWeightKg => $composableBuilder(
    column: $table.addedWeightKg,
    builder: (column) => column,
  );

  GeneratedColumn<int> get reps =>
      $composableBuilder(column: $table.reps, builder: (column) => column);

  GeneratedColumn<int> get durationSec => $composableBuilder(
    column: $table.durationSec,
    builder: (column) => column,
  );

  GeneratedColumn<double> get distanceM =>
      $composableBuilder(column: $table.distanceM, builder: (column) => column);

  GeneratedColumn<String> get bandLevel =>
      $composableBuilder(column: $table.bandLevel, builder: (column) => column);

  GeneratedColumn<double> get rpe =>
      $composableBuilder(column: $table.rpe, builder: (column) => column);

  GeneratedColumn<int> get rir =>
      $composableBuilder(column: $table.rir, builder: (column) => column);

  GeneratedColumn<int> get restSec =>
      $composableBuilder(column: $table.restSec, builder: (column) => column);

  GeneratedColumn<String> get note =>
      $composableBuilder(column: $table.note, builder: (column) => column);

  GeneratedColumn<DateTime> get completedAt => $composableBuilder(
    column: $table.completedAt,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  GeneratedColumn<DateTime> get deletedAt =>
      $composableBuilder(column: $table.deletedAt, builder: (column) => column);

  GeneratedColumn<String> get plannedSetKey => $composableBuilder(
    column: $table.plannedSetKey,
    builder: (column) => column,
  );

  GeneratedColumn<int> get targetReps => $composableBuilder(
    column: $table.targetReps,
    builder: (column) => column,
  );

  GeneratedColumn<double> get targetWeightKg => $composableBuilder(
    column: $table.targetWeightKg,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get isAmrap =>
      $composableBuilder(column: $table.isAmrap, builder: (column) => column);

  GeneratedColumn<int> get targetRepsMax => $composableBuilder(
    column: $table.targetRepsMax,
    builder: (column) => column,
  );

  GeneratedColumn<int> get targetRir =>
      $composableBuilder(column: $table.targetRir, builder: (column) => column);

  GeneratedColumn<int> get targetRestSec => $composableBuilder(
    column: $table.targetRestSec,
    builder: (column) => column,
  );

  GeneratedColumn<String> get setType =>
      $composableBuilder(column: $table.setType, builder: (column) => column);

  GeneratedColumn<double> get targetRpe =>
      $composableBuilder(column: $table.targetRpe, builder: (column) => column);

  GeneratedColumn<int> get targetDurationSec => $composableBuilder(
    column: $table.targetDurationSec,
    builder: (column) => column,
  );

  GeneratedColumn<int> get targetDurationMaxSec => $composableBuilder(
    column: $table.targetDurationMaxSec,
    builder: (column) => column,
  );

  GeneratedColumn<int> get totalRepsMin => $composableBuilder(
    column: $table.totalRepsMin,
    builder: (column) => column,
  );

  GeneratedColumn<int> get totalRepsMax => $composableBuilder(
    column: $table.totalRepsMax,
    builder: (column) => column,
  );
}

class $$WorkoutSetsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $WorkoutSetsTable,
          WorkoutSetRow,
          $$WorkoutSetsTableFilterComposer,
          $$WorkoutSetsTableOrderingComposer,
          $$WorkoutSetsTableAnnotationComposer,
          $$WorkoutSetsTableCreateCompanionBuilder,
          $$WorkoutSetsTableUpdateCompanionBuilder,
          (
            WorkoutSetRow,
            BaseReferences<_$AppDatabase, $WorkoutSetsTable, WorkoutSetRow>,
          ),
          WorkoutSetRow,
          PrefetchHooks Function()
        > {
  $$WorkoutSetsTableTableManager(_$AppDatabase db, $WorkoutSetsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$WorkoutSetsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$WorkoutSetsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$WorkoutSetsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> sessionExerciseId = const Value.absent(),
                Value<int> position = const Value.absent(),
                Value<bool> isWarmup = const Value.absent(),
                Value<double?> weightKg = const Value.absent(),
                Value<double?> addedWeightKg = const Value.absent(),
                Value<int?> reps = const Value.absent(),
                Value<int?> durationSec = const Value.absent(),
                Value<double?> distanceM = const Value.absent(),
                Value<String?> bandLevel = const Value.absent(),
                Value<double?> rpe = const Value.absent(),
                Value<int?> rir = const Value.absent(),
                Value<int?> restSec = const Value.absent(),
                Value<String?> note = const Value.absent(),
                Value<DateTime?> completedAt = const Value.absent(),
                Value<DateTime> updatedAt = const Value.absent(),
                Value<DateTime?> deletedAt = const Value.absent(),
                Value<String?> plannedSetKey = const Value.absent(),
                Value<int?> targetReps = const Value.absent(),
                Value<double?> targetWeightKg = const Value.absent(),
                Value<bool> isAmrap = const Value.absent(),
                Value<int?> targetRepsMax = const Value.absent(),
                Value<int?> targetRir = const Value.absent(),
                Value<int?> targetRestSec = const Value.absent(),
                Value<String> setType = const Value.absent(),
                Value<double?> targetRpe = const Value.absent(),
                Value<int?> targetDurationSec = const Value.absent(),
                Value<int?> targetDurationMaxSec = const Value.absent(),
                Value<int?> totalRepsMin = const Value.absent(),
                Value<int?> totalRepsMax = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => WorkoutSetsCompanion(
                id: id,
                sessionExerciseId: sessionExerciseId,
                position: position,
                isWarmup: isWarmup,
                weightKg: weightKg,
                addedWeightKg: addedWeightKg,
                reps: reps,
                durationSec: durationSec,
                distanceM: distanceM,
                bandLevel: bandLevel,
                rpe: rpe,
                rir: rir,
                restSec: restSec,
                note: note,
                completedAt: completedAt,
                updatedAt: updatedAt,
                deletedAt: deletedAt,
                plannedSetKey: plannedSetKey,
                targetReps: targetReps,
                targetWeightKg: targetWeightKg,
                isAmrap: isAmrap,
                targetRepsMax: targetRepsMax,
                targetRir: targetRir,
                targetRestSec: targetRestSec,
                setType: setType,
                targetRpe: targetRpe,
                targetDurationSec: targetDurationSec,
                targetDurationMaxSec: targetDurationMaxSec,
                totalRepsMin: totalRepsMin,
                totalRepsMax: totalRepsMax,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String sessionExerciseId,
                required int position,
                Value<bool> isWarmup = const Value.absent(),
                Value<double?> weightKg = const Value.absent(),
                Value<double?> addedWeightKg = const Value.absent(),
                Value<int?> reps = const Value.absent(),
                Value<int?> durationSec = const Value.absent(),
                Value<double?> distanceM = const Value.absent(),
                Value<String?> bandLevel = const Value.absent(),
                Value<double?> rpe = const Value.absent(),
                Value<int?> rir = const Value.absent(),
                Value<int?> restSec = const Value.absent(),
                Value<String?> note = const Value.absent(),
                Value<DateTime?> completedAt = const Value.absent(),
                required DateTime updatedAt,
                Value<DateTime?> deletedAt = const Value.absent(),
                Value<String?> plannedSetKey = const Value.absent(),
                Value<int?> targetReps = const Value.absent(),
                Value<double?> targetWeightKg = const Value.absent(),
                Value<bool> isAmrap = const Value.absent(),
                Value<int?> targetRepsMax = const Value.absent(),
                Value<int?> targetRir = const Value.absent(),
                Value<int?> targetRestSec = const Value.absent(),
                Value<String> setType = const Value.absent(),
                Value<double?> targetRpe = const Value.absent(),
                Value<int?> targetDurationSec = const Value.absent(),
                Value<int?> targetDurationMaxSec = const Value.absent(),
                Value<int?> totalRepsMin = const Value.absent(),
                Value<int?> totalRepsMax = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => WorkoutSetsCompanion.insert(
                id: id,
                sessionExerciseId: sessionExerciseId,
                position: position,
                isWarmup: isWarmup,
                weightKg: weightKg,
                addedWeightKg: addedWeightKg,
                reps: reps,
                durationSec: durationSec,
                distanceM: distanceM,
                bandLevel: bandLevel,
                rpe: rpe,
                rir: rir,
                restSec: restSec,
                note: note,
                completedAt: completedAt,
                updatedAt: updatedAt,
                deletedAt: deletedAt,
                plannedSetKey: plannedSetKey,
                targetReps: targetReps,
                targetWeightKg: targetWeightKg,
                isAmrap: isAmrap,
                targetRepsMax: targetRepsMax,
                targetRir: targetRir,
                targetRestSec: targetRestSec,
                setType: setType,
                targetRpe: targetRpe,
                targetDurationSec: targetDurationSec,
                targetDurationMaxSec: targetDurationMaxSec,
                totalRepsMin: totalRepsMin,
                totalRepsMax: totalRepsMax,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$WorkoutSetsTable, WorkoutSetRow>(table),
                  BaseReferences<
                    _$AppDatabase,
                    $WorkoutSetsTable,
                    WorkoutSetRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$WorkoutSetsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $WorkoutSetsTable,
      WorkoutSetRow,
      $$WorkoutSetsTableFilterComposer,
      $$WorkoutSetsTableOrderingComposer,
      $$WorkoutSetsTableAnnotationComposer,
      $$WorkoutSetsTableCreateCompanionBuilder,
      $$WorkoutSetsTableUpdateCompanionBuilder,
      (
        WorkoutSetRow,
        BaseReferences<_$AppDatabase, $WorkoutSetsTable, WorkoutSetRow>,
      ),
      WorkoutSetRow,
      PrefetchHooks Function()
    >;
typedef $$BodyMeasurementsTableCreateCompanionBuilder =
    BodyMeasurementsCompanion Function({
      required String id,
      required DateTime measuredAt,
      Value<double?> weightKg,
      Value<String> source,
      required DateTime updatedAt,
      Value<DateTime?> deletedAt,
      Value<String?> importBatchId,
      Value<double?> bodyFatPct,
      Value<double?> skeletalMuscleKg,
      Value<double?> bodyFatMassKg,
      Value<double?> leanBodyMassKg,
      Value<double?> totalBodyWaterKg,
      Value<double?> proteinKg,
      Value<double?> mineralKg,
      Value<double?> boneMassKg,
      Value<int?> visceralFatLevel,
      Value<int?> bmrKcal,
      Value<int?> inbodyScore,
      Value<String?> externalKey,
      Value<int> rowid,
    });
typedef $$BodyMeasurementsTableUpdateCompanionBuilder =
    BodyMeasurementsCompanion Function({
      Value<String> id,
      Value<DateTime> measuredAt,
      Value<double?> weightKg,
      Value<String> source,
      Value<DateTime> updatedAt,
      Value<DateTime?> deletedAt,
      Value<String?> importBatchId,
      Value<double?> bodyFatPct,
      Value<double?> skeletalMuscleKg,
      Value<double?> bodyFatMassKg,
      Value<double?> leanBodyMassKg,
      Value<double?> totalBodyWaterKg,
      Value<double?> proteinKg,
      Value<double?> mineralKg,
      Value<double?> boneMassKg,
      Value<int?> visceralFatLevel,
      Value<int?> bmrKcal,
      Value<int?> inbodyScore,
      Value<String?> externalKey,
      Value<int> rowid,
    });

class $$BodyMeasurementsTableFilterComposer
    extends Composer<_$AppDatabase, $BodyMeasurementsTable> {
  $$BodyMeasurementsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get measuredAt => $composableBuilder(
    column: $table.measuredAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get weightKg => $composableBuilder(
    column: $table.weightKg,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get source => $composableBuilder(
    column: $table.source,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get deletedAt => $composableBuilder(
    column: $table.deletedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get importBatchId => $composableBuilder(
    column: $table.importBatchId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get bodyFatPct => $composableBuilder(
    column: $table.bodyFatPct,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get skeletalMuscleKg => $composableBuilder(
    column: $table.skeletalMuscleKg,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get bodyFatMassKg => $composableBuilder(
    column: $table.bodyFatMassKg,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get leanBodyMassKg => $composableBuilder(
    column: $table.leanBodyMassKg,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get totalBodyWaterKg => $composableBuilder(
    column: $table.totalBodyWaterKg,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get proteinKg => $composableBuilder(
    column: $table.proteinKg,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get mineralKg => $composableBuilder(
    column: $table.mineralKg,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get boneMassKg => $composableBuilder(
    column: $table.boneMassKg,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get visceralFatLevel => $composableBuilder(
    column: $table.visceralFatLevel,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get bmrKcal => $composableBuilder(
    column: $table.bmrKcal,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get inbodyScore => $composableBuilder(
    column: $table.inbodyScore,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get externalKey => $composableBuilder(
    column: $table.externalKey,
    builder: (column) => ColumnFilters(column),
  );
}

class $$BodyMeasurementsTableOrderingComposer
    extends Composer<_$AppDatabase, $BodyMeasurementsTable> {
  $$BodyMeasurementsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get measuredAt => $composableBuilder(
    column: $table.measuredAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get weightKg => $composableBuilder(
    column: $table.weightKg,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get source => $composableBuilder(
    column: $table.source,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get deletedAt => $composableBuilder(
    column: $table.deletedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get importBatchId => $composableBuilder(
    column: $table.importBatchId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get bodyFatPct => $composableBuilder(
    column: $table.bodyFatPct,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get skeletalMuscleKg => $composableBuilder(
    column: $table.skeletalMuscleKg,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get bodyFatMassKg => $composableBuilder(
    column: $table.bodyFatMassKg,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get leanBodyMassKg => $composableBuilder(
    column: $table.leanBodyMassKg,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get totalBodyWaterKg => $composableBuilder(
    column: $table.totalBodyWaterKg,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get proteinKg => $composableBuilder(
    column: $table.proteinKg,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get mineralKg => $composableBuilder(
    column: $table.mineralKg,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get boneMassKg => $composableBuilder(
    column: $table.boneMassKg,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get visceralFatLevel => $composableBuilder(
    column: $table.visceralFatLevel,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get bmrKcal => $composableBuilder(
    column: $table.bmrKcal,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get inbodyScore => $composableBuilder(
    column: $table.inbodyScore,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get externalKey => $composableBuilder(
    column: $table.externalKey,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$BodyMeasurementsTableAnnotationComposer
    extends Composer<_$AppDatabase, $BodyMeasurementsTable> {
  $$BodyMeasurementsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<DateTime> get measuredAt => $composableBuilder(
    column: $table.measuredAt,
    builder: (column) => column,
  );

  GeneratedColumn<double> get weightKg =>
      $composableBuilder(column: $table.weightKg, builder: (column) => column);

  GeneratedColumn<String> get source =>
      $composableBuilder(column: $table.source, builder: (column) => column);

  GeneratedColumn<DateTime> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  GeneratedColumn<DateTime> get deletedAt =>
      $composableBuilder(column: $table.deletedAt, builder: (column) => column);

  GeneratedColumn<String> get importBatchId => $composableBuilder(
    column: $table.importBatchId,
    builder: (column) => column,
  );

  GeneratedColumn<double> get bodyFatPct => $composableBuilder(
    column: $table.bodyFatPct,
    builder: (column) => column,
  );

  GeneratedColumn<double> get skeletalMuscleKg => $composableBuilder(
    column: $table.skeletalMuscleKg,
    builder: (column) => column,
  );

  GeneratedColumn<double> get bodyFatMassKg => $composableBuilder(
    column: $table.bodyFatMassKg,
    builder: (column) => column,
  );

  GeneratedColumn<double> get leanBodyMassKg => $composableBuilder(
    column: $table.leanBodyMassKg,
    builder: (column) => column,
  );

  GeneratedColumn<double> get totalBodyWaterKg => $composableBuilder(
    column: $table.totalBodyWaterKg,
    builder: (column) => column,
  );

  GeneratedColumn<double> get proteinKg =>
      $composableBuilder(column: $table.proteinKg, builder: (column) => column);

  GeneratedColumn<double> get mineralKg =>
      $composableBuilder(column: $table.mineralKg, builder: (column) => column);

  GeneratedColumn<double> get boneMassKg => $composableBuilder(
    column: $table.boneMassKg,
    builder: (column) => column,
  );

  GeneratedColumn<int> get visceralFatLevel => $composableBuilder(
    column: $table.visceralFatLevel,
    builder: (column) => column,
  );

  GeneratedColumn<int> get bmrKcal =>
      $composableBuilder(column: $table.bmrKcal, builder: (column) => column);

  GeneratedColumn<int> get inbodyScore => $composableBuilder(
    column: $table.inbodyScore,
    builder: (column) => column,
  );

  GeneratedColumn<String> get externalKey => $composableBuilder(
    column: $table.externalKey,
    builder: (column) => column,
  );
}

class $$BodyMeasurementsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $BodyMeasurementsTable,
          BodyMeasurementRow,
          $$BodyMeasurementsTableFilterComposer,
          $$BodyMeasurementsTableOrderingComposer,
          $$BodyMeasurementsTableAnnotationComposer,
          $$BodyMeasurementsTableCreateCompanionBuilder,
          $$BodyMeasurementsTableUpdateCompanionBuilder,
          (
            BodyMeasurementRow,
            BaseReferences<
              _$AppDatabase,
              $BodyMeasurementsTable,
              BodyMeasurementRow
            >,
          ),
          BodyMeasurementRow,
          PrefetchHooks Function()
        > {
  $$BodyMeasurementsTableTableManager(
    _$AppDatabase db,
    $BodyMeasurementsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$BodyMeasurementsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$BodyMeasurementsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$BodyMeasurementsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<DateTime> measuredAt = const Value.absent(),
                Value<double?> weightKg = const Value.absent(),
                Value<String> source = const Value.absent(),
                Value<DateTime> updatedAt = const Value.absent(),
                Value<DateTime?> deletedAt = const Value.absent(),
                Value<String?> importBatchId = const Value.absent(),
                Value<double?> bodyFatPct = const Value.absent(),
                Value<double?> skeletalMuscleKg = const Value.absent(),
                Value<double?> bodyFatMassKg = const Value.absent(),
                Value<double?> leanBodyMassKg = const Value.absent(),
                Value<double?> totalBodyWaterKg = const Value.absent(),
                Value<double?> proteinKg = const Value.absent(),
                Value<double?> mineralKg = const Value.absent(),
                Value<double?> boneMassKg = const Value.absent(),
                Value<int?> visceralFatLevel = const Value.absent(),
                Value<int?> bmrKcal = const Value.absent(),
                Value<int?> inbodyScore = const Value.absent(),
                Value<String?> externalKey = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => BodyMeasurementsCompanion(
                id: id,
                measuredAt: measuredAt,
                weightKg: weightKg,
                source: source,
                updatedAt: updatedAt,
                deletedAt: deletedAt,
                importBatchId: importBatchId,
                bodyFatPct: bodyFatPct,
                skeletalMuscleKg: skeletalMuscleKg,
                bodyFatMassKg: bodyFatMassKg,
                leanBodyMassKg: leanBodyMassKg,
                totalBodyWaterKg: totalBodyWaterKg,
                proteinKg: proteinKg,
                mineralKg: mineralKg,
                boneMassKg: boneMassKg,
                visceralFatLevel: visceralFatLevel,
                bmrKcal: bmrKcal,
                inbodyScore: inbodyScore,
                externalKey: externalKey,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required DateTime measuredAt,
                Value<double?> weightKg = const Value.absent(),
                Value<String> source = const Value.absent(),
                required DateTime updatedAt,
                Value<DateTime?> deletedAt = const Value.absent(),
                Value<String?> importBatchId = const Value.absent(),
                Value<double?> bodyFatPct = const Value.absent(),
                Value<double?> skeletalMuscleKg = const Value.absent(),
                Value<double?> bodyFatMassKg = const Value.absent(),
                Value<double?> leanBodyMassKg = const Value.absent(),
                Value<double?> totalBodyWaterKg = const Value.absent(),
                Value<double?> proteinKg = const Value.absent(),
                Value<double?> mineralKg = const Value.absent(),
                Value<double?> boneMassKg = const Value.absent(),
                Value<int?> visceralFatLevel = const Value.absent(),
                Value<int?> bmrKcal = const Value.absent(),
                Value<int?> inbodyScore = const Value.absent(),
                Value<String?> externalKey = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => BodyMeasurementsCompanion.insert(
                id: id,
                measuredAt: measuredAt,
                weightKg: weightKg,
                source: source,
                updatedAt: updatedAt,
                deletedAt: deletedAt,
                importBatchId: importBatchId,
                bodyFatPct: bodyFatPct,
                skeletalMuscleKg: skeletalMuscleKg,
                bodyFatMassKg: bodyFatMassKg,
                leanBodyMassKg: leanBodyMassKg,
                totalBodyWaterKg: totalBodyWaterKg,
                proteinKg: proteinKg,
                mineralKg: mineralKg,
                boneMassKg: boneMassKg,
                visceralFatLevel: visceralFatLevel,
                bmrKcal: bmrKcal,
                inbodyScore: inbodyScore,
                externalKey: externalKey,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$BodyMeasurementsTable, BodyMeasurementRow>(
                    table,
                  ),
                  BaseReferences<
                    _$AppDatabase,
                    $BodyMeasurementsTable,
                    BodyMeasurementRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$BodyMeasurementsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $BodyMeasurementsTable,
      BodyMeasurementRow,
      $$BodyMeasurementsTableFilterComposer,
      $$BodyMeasurementsTableOrderingComposer,
      $$BodyMeasurementsTableAnnotationComposer,
      $$BodyMeasurementsTableCreateCompanionBuilder,
      $$BodyMeasurementsTableUpdateCompanionBuilder,
      (
        BodyMeasurementRow,
        BaseReferences<
          _$AppDatabase,
          $BodyMeasurementsTable,
          BodyMeasurementRow
        >,
      ),
      BodyMeasurementRow,
      PrefetchHooks Function()
    >;
typedef $$OneRmMeasurementsTableCreateCompanionBuilder =
    OneRmMeasurementsCompanion Function({
      required String id,
      required String exerciseId,
      required double weightKg,
      required DateTime measuredAt,
      Value<String> method,
      Value<int?> reps,
      Value<double?> sourceWeightKg,
      Value<String?> note,
      Value<String?> importBatchId,
      required DateTime updatedAt,
      Value<DateTime?> deletedAt,
      Value<String?> machineId,
      Value<String?> machineName,
      Value<int> rowid,
    });
typedef $$OneRmMeasurementsTableUpdateCompanionBuilder =
    OneRmMeasurementsCompanion Function({
      Value<String> id,
      Value<String> exerciseId,
      Value<double> weightKg,
      Value<DateTime> measuredAt,
      Value<String> method,
      Value<int?> reps,
      Value<double?> sourceWeightKg,
      Value<String?> note,
      Value<String?> importBatchId,
      Value<DateTime> updatedAt,
      Value<DateTime?> deletedAt,
      Value<String?> machineId,
      Value<String?> machineName,
      Value<int> rowid,
    });

class $$OneRmMeasurementsTableFilterComposer
    extends Composer<_$AppDatabase, $OneRmMeasurementsTable> {
  $$OneRmMeasurementsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get exerciseId => $composableBuilder(
    column: $table.exerciseId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get weightKg => $composableBuilder(
    column: $table.weightKg,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get measuredAt => $composableBuilder(
    column: $table.measuredAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get method => $composableBuilder(
    column: $table.method,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get reps => $composableBuilder(
    column: $table.reps,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get sourceWeightKg => $composableBuilder(
    column: $table.sourceWeightKg,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get note => $composableBuilder(
    column: $table.note,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get importBatchId => $composableBuilder(
    column: $table.importBatchId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get deletedAt => $composableBuilder(
    column: $table.deletedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get machineId => $composableBuilder(
    column: $table.machineId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get machineName => $composableBuilder(
    column: $table.machineName,
    builder: (column) => ColumnFilters(column),
  );
}

class $$OneRmMeasurementsTableOrderingComposer
    extends Composer<_$AppDatabase, $OneRmMeasurementsTable> {
  $$OneRmMeasurementsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get exerciseId => $composableBuilder(
    column: $table.exerciseId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get weightKg => $composableBuilder(
    column: $table.weightKg,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get measuredAt => $composableBuilder(
    column: $table.measuredAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get method => $composableBuilder(
    column: $table.method,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get reps => $composableBuilder(
    column: $table.reps,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get sourceWeightKg => $composableBuilder(
    column: $table.sourceWeightKg,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get note => $composableBuilder(
    column: $table.note,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get importBatchId => $composableBuilder(
    column: $table.importBatchId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get deletedAt => $composableBuilder(
    column: $table.deletedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get machineId => $composableBuilder(
    column: $table.machineId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get machineName => $composableBuilder(
    column: $table.machineName,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$OneRmMeasurementsTableAnnotationComposer
    extends Composer<_$AppDatabase, $OneRmMeasurementsTable> {
  $$OneRmMeasurementsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get exerciseId => $composableBuilder(
    column: $table.exerciseId,
    builder: (column) => column,
  );

  GeneratedColumn<double> get weightKg =>
      $composableBuilder(column: $table.weightKg, builder: (column) => column);

  GeneratedColumn<DateTime> get measuredAt => $composableBuilder(
    column: $table.measuredAt,
    builder: (column) => column,
  );

  GeneratedColumn<String> get method =>
      $composableBuilder(column: $table.method, builder: (column) => column);

  GeneratedColumn<int> get reps =>
      $composableBuilder(column: $table.reps, builder: (column) => column);

  GeneratedColumn<double> get sourceWeightKg => $composableBuilder(
    column: $table.sourceWeightKg,
    builder: (column) => column,
  );

  GeneratedColumn<String> get note =>
      $composableBuilder(column: $table.note, builder: (column) => column);

  GeneratedColumn<String> get importBatchId => $composableBuilder(
    column: $table.importBatchId,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  GeneratedColumn<DateTime> get deletedAt =>
      $composableBuilder(column: $table.deletedAt, builder: (column) => column);

  GeneratedColumn<String> get machineId =>
      $composableBuilder(column: $table.machineId, builder: (column) => column);

  GeneratedColumn<String> get machineName => $composableBuilder(
    column: $table.machineName,
    builder: (column) => column,
  );
}

class $$OneRmMeasurementsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $OneRmMeasurementsTable,
          OneRmRow,
          $$OneRmMeasurementsTableFilterComposer,
          $$OneRmMeasurementsTableOrderingComposer,
          $$OneRmMeasurementsTableAnnotationComposer,
          $$OneRmMeasurementsTableCreateCompanionBuilder,
          $$OneRmMeasurementsTableUpdateCompanionBuilder,
          (
            OneRmRow,
            BaseReferences<_$AppDatabase, $OneRmMeasurementsTable, OneRmRow>,
          ),
          OneRmRow,
          PrefetchHooks Function()
        > {
  $$OneRmMeasurementsTableTableManager(
    _$AppDatabase db,
    $OneRmMeasurementsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$OneRmMeasurementsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$OneRmMeasurementsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$OneRmMeasurementsTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> exerciseId = const Value.absent(),
                Value<double> weightKg = const Value.absent(),
                Value<DateTime> measuredAt = const Value.absent(),
                Value<String> method = const Value.absent(),
                Value<int?> reps = const Value.absent(),
                Value<double?> sourceWeightKg = const Value.absent(),
                Value<String?> note = const Value.absent(),
                Value<String?> importBatchId = const Value.absent(),
                Value<DateTime> updatedAt = const Value.absent(),
                Value<DateTime?> deletedAt = const Value.absent(),
                Value<String?> machineId = const Value.absent(),
                Value<String?> machineName = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => OneRmMeasurementsCompanion(
                id: id,
                exerciseId: exerciseId,
                weightKg: weightKg,
                measuredAt: measuredAt,
                method: method,
                reps: reps,
                sourceWeightKg: sourceWeightKg,
                note: note,
                importBatchId: importBatchId,
                updatedAt: updatedAt,
                deletedAt: deletedAt,
                machineId: machineId,
                machineName: machineName,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String exerciseId,
                required double weightKg,
                required DateTime measuredAt,
                Value<String> method = const Value.absent(),
                Value<int?> reps = const Value.absent(),
                Value<double?> sourceWeightKg = const Value.absent(),
                Value<String?> note = const Value.absent(),
                Value<String?> importBatchId = const Value.absent(),
                required DateTime updatedAt,
                Value<DateTime?> deletedAt = const Value.absent(),
                Value<String?> machineId = const Value.absent(),
                Value<String?> machineName = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => OneRmMeasurementsCompanion.insert(
                id: id,
                exerciseId: exerciseId,
                weightKg: weightKg,
                measuredAt: measuredAt,
                method: method,
                reps: reps,
                sourceWeightKg: sourceWeightKg,
                note: note,
                importBatchId: importBatchId,
                updatedAt: updatedAt,
                deletedAt: deletedAt,
                machineId: machineId,
                machineName: machineName,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$OneRmMeasurementsTable, OneRmRow>(table),
                  BaseReferences<
                    _$AppDatabase,
                    $OneRmMeasurementsTable,
                    OneRmRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$OneRmMeasurementsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $OneRmMeasurementsTable,
      OneRmRow,
      $$OneRmMeasurementsTableFilterComposer,
      $$OneRmMeasurementsTableOrderingComposer,
      $$OneRmMeasurementsTableAnnotationComposer,
      $$OneRmMeasurementsTableCreateCompanionBuilder,
      $$OneRmMeasurementsTableUpdateCompanionBuilder,
      (
        OneRmRow,
        BaseReferences<_$AppDatabase, $OneRmMeasurementsTable, OneRmRow>,
      ),
      OneRmRow,
      PrefetchHooks Function()
    >;
typedef $$ScheduledWorkoutsTableCreateCompanionBuilder =
    ScheduledWorkoutsCompanion Function({
      required String id,
      required String plannedDate,
      required String title,
      Value<String?> note,
      Value<String> itemsJson,
      Value<DateTime?> skippedAt,
      Value<String?> source,
      Value<String?> importBatchId,
      required DateTime updatedAt,
      Value<DateTime?> deletedAt,
      Value<int> rowid,
    });
typedef $$ScheduledWorkoutsTableUpdateCompanionBuilder =
    ScheduledWorkoutsCompanion Function({
      Value<String> id,
      Value<String> plannedDate,
      Value<String> title,
      Value<String?> note,
      Value<String> itemsJson,
      Value<DateTime?> skippedAt,
      Value<String?> source,
      Value<String?> importBatchId,
      Value<DateTime> updatedAt,
      Value<DateTime?> deletedAt,
      Value<int> rowid,
    });

class $$ScheduledWorkoutsTableFilterComposer
    extends Composer<_$AppDatabase, $ScheduledWorkoutsTable> {
  $$ScheduledWorkoutsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get plannedDate => $composableBuilder(
    column: $table.plannedDate,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get note => $composableBuilder(
    column: $table.note,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get itemsJson => $composableBuilder(
    column: $table.itemsJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get skippedAt => $composableBuilder(
    column: $table.skippedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get source => $composableBuilder(
    column: $table.source,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get importBatchId => $composableBuilder(
    column: $table.importBatchId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get deletedAt => $composableBuilder(
    column: $table.deletedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$ScheduledWorkoutsTableOrderingComposer
    extends Composer<_$AppDatabase, $ScheduledWorkoutsTable> {
  $$ScheduledWorkoutsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get plannedDate => $composableBuilder(
    column: $table.plannedDate,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get note => $composableBuilder(
    column: $table.note,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get itemsJson => $composableBuilder(
    column: $table.itemsJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get skippedAt => $composableBuilder(
    column: $table.skippedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get source => $composableBuilder(
    column: $table.source,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get importBatchId => $composableBuilder(
    column: $table.importBatchId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get deletedAt => $composableBuilder(
    column: $table.deletedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$ScheduledWorkoutsTableAnnotationComposer
    extends Composer<_$AppDatabase, $ScheduledWorkoutsTable> {
  $$ScheduledWorkoutsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get plannedDate => $composableBuilder(
    column: $table.plannedDate,
    builder: (column) => column,
  );

  GeneratedColumn<String> get title =>
      $composableBuilder(column: $table.title, builder: (column) => column);

  GeneratedColumn<String> get note =>
      $composableBuilder(column: $table.note, builder: (column) => column);

  GeneratedColumn<String> get itemsJson =>
      $composableBuilder(column: $table.itemsJson, builder: (column) => column);

  GeneratedColumn<DateTime> get skippedAt =>
      $composableBuilder(column: $table.skippedAt, builder: (column) => column);

  GeneratedColumn<String> get source =>
      $composableBuilder(column: $table.source, builder: (column) => column);

  GeneratedColumn<String> get importBatchId => $composableBuilder(
    column: $table.importBatchId,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  GeneratedColumn<DateTime> get deletedAt =>
      $composableBuilder(column: $table.deletedAt, builder: (column) => column);
}

class $$ScheduledWorkoutsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $ScheduledWorkoutsTable,
          ScheduledWorkoutRow,
          $$ScheduledWorkoutsTableFilterComposer,
          $$ScheduledWorkoutsTableOrderingComposer,
          $$ScheduledWorkoutsTableAnnotationComposer,
          $$ScheduledWorkoutsTableCreateCompanionBuilder,
          $$ScheduledWorkoutsTableUpdateCompanionBuilder,
          (
            ScheduledWorkoutRow,
            BaseReferences<
              _$AppDatabase,
              $ScheduledWorkoutsTable,
              ScheduledWorkoutRow
            >,
          ),
          ScheduledWorkoutRow,
          PrefetchHooks Function()
        > {
  $$ScheduledWorkoutsTableTableManager(
    _$AppDatabase db,
    $ScheduledWorkoutsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ScheduledWorkoutsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ScheduledWorkoutsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ScheduledWorkoutsTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> plannedDate = const Value.absent(),
                Value<String> title = const Value.absent(),
                Value<String?> note = const Value.absent(),
                Value<String> itemsJson = const Value.absent(),
                Value<DateTime?> skippedAt = const Value.absent(),
                Value<String?> source = const Value.absent(),
                Value<String?> importBatchId = const Value.absent(),
                Value<DateTime> updatedAt = const Value.absent(),
                Value<DateTime?> deletedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ScheduledWorkoutsCompanion(
                id: id,
                plannedDate: plannedDate,
                title: title,
                note: note,
                itemsJson: itemsJson,
                skippedAt: skippedAt,
                source: source,
                importBatchId: importBatchId,
                updatedAt: updatedAt,
                deletedAt: deletedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String plannedDate,
                required String title,
                Value<String?> note = const Value.absent(),
                Value<String> itemsJson = const Value.absent(),
                Value<DateTime?> skippedAt = const Value.absent(),
                Value<String?> source = const Value.absent(),
                Value<String?> importBatchId = const Value.absent(),
                required DateTime updatedAt,
                Value<DateTime?> deletedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ScheduledWorkoutsCompanion.insert(
                id: id,
                plannedDate: plannedDate,
                title: title,
                note: note,
                itemsJson: itemsJson,
                skippedAt: skippedAt,
                source: source,
                importBatchId: importBatchId,
                updatedAt: updatedAt,
                deletedAt: deletedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ScheduledWorkoutsTable, ScheduledWorkoutRow>(
                    table,
                  ),
                  BaseReferences<
                    _$AppDatabase,
                    $ScheduledWorkoutsTable,
                    ScheduledWorkoutRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$ScheduledWorkoutsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $ScheduledWorkoutsTable,
      ScheduledWorkoutRow,
      $$ScheduledWorkoutsTableFilterComposer,
      $$ScheduledWorkoutsTableOrderingComposer,
      $$ScheduledWorkoutsTableAnnotationComposer,
      $$ScheduledWorkoutsTableCreateCompanionBuilder,
      $$ScheduledWorkoutsTableUpdateCompanionBuilder,
      (
        ScheduledWorkoutRow,
        BaseReferences<
          _$AppDatabase,
          $ScheduledWorkoutsTable,
          ScheduledWorkoutRow
        >,
      ),
      ScheduledWorkoutRow,
      PrefetchHooks Function()
    >;
typedef $$OutboxTableCreateCompanionBuilder = OutboxCompanion Function({
  Value<int> id,
  required String entity,
  required String entityId,
  required String op,
  Value<String?> parentId,
  Value<String?> payload,
  required DateTime clientUpdatedAt,
  Value<int> attempts,
  Value<String?> lastError,
});
typedef $$OutboxTableUpdateCompanionBuilder = OutboxCompanion Function({
  Value<int> id,
  Value<String> entity,
  Value<String> entityId,
  Value<String> op,
  Value<String?> parentId,
  Value<String?> payload,
  Value<DateTime> clientUpdatedAt,
  Value<int> attempts,
  Value<String?> lastError,
});

class $$OutboxTableFilterComposer
    extends Composer<_$AppDatabase, $OutboxTable> {
  $$OutboxTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get entity => $composableBuilder(
    column: $table.entity,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get entityId => $composableBuilder(
    column: $table.entityId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get op => $composableBuilder(
    column: $table.op,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get parentId => $composableBuilder(
    column: $table.parentId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get payload => $composableBuilder(
    column: $table.payload,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get clientUpdatedAt => $composableBuilder(
    column: $table.clientUpdatedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get attempts => $composableBuilder(
    column: $table.attempts,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get lastError => $composableBuilder(
    column: $table.lastError,
    builder: (column) => ColumnFilters(column),
  );
}

class $$OutboxTableOrderingComposer
    extends Composer<_$AppDatabase, $OutboxTable> {
  $$OutboxTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get entity => $composableBuilder(
    column: $table.entity,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get entityId => $composableBuilder(
    column: $table.entityId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get op => $composableBuilder(
    column: $table.op,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get parentId => $composableBuilder(
    column: $table.parentId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get payload => $composableBuilder(
    column: $table.payload,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get clientUpdatedAt => $composableBuilder(
    column: $table.clientUpdatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get attempts => $composableBuilder(
    column: $table.attempts,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get lastError => $composableBuilder(
    column: $table.lastError,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$OutboxTableAnnotationComposer
    extends Composer<_$AppDatabase, $OutboxTable> {
  $$OutboxTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get entity =>
      $composableBuilder(column: $table.entity, builder: (column) => column);

  GeneratedColumn<String> get entityId =>
      $composableBuilder(column: $table.entityId, builder: (column) => column);

  GeneratedColumn<String> get op =>
      $composableBuilder(column: $table.op, builder: (column) => column);

  GeneratedColumn<String> get parentId =>
      $composableBuilder(column: $table.parentId, builder: (column) => column);

  GeneratedColumn<String> get payload =>
      $composableBuilder(column: $table.payload, builder: (column) => column);

  GeneratedColumn<DateTime> get clientUpdatedAt => $composableBuilder(
    column: $table.clientUpdatedAt,
    builder: (column) => column,
  );

  GeneratedColumn<int> get attempts =>
      $composableBuilder(column: $table.attempts, builder: (column) => column);

  GeneratedColumn<String> get lastError =>
      $composableBuilder(column: $table.lastError, builder: (column) => column);
}

class $$OutboxTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $OutboxTable,
          OutboxRow,
          $$OutboxTableFilterComposer,
          $$OutboxTableOrderingComposer,
          $$OutboxTableAnnotationComposer,
          $$OutboxTableCreateCompanionBuilder,
          $$OutboxTableUpdateCompanionBuilder,
          (OutboxRow, BaseReferences<_$AppDatabase, $OutboxTable, OutboxRow>),
          OutboxRow,
          PrefetchHooks Function()
        > {
  $$OutboxTableTableManager(_$AppDatabase db, $OutboxTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$OutboxTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$OutboxTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$OutboxTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> entity = const Value.absent(),
                Value<String> entityId = const Value.absent(),
                Value<String> op = const Value.absent(),
                Value<String?> parentId = const Value.absent(),
                Value<String?> payload = const Value.absent(),
                Value<DateTime> clientUpdatedAt = const Value.absent(),
                Value<int> attempts = const Value.absent(),
                Value<String?> lastError = const Value.absent(),
              }) => OutboxCompanion(
                id: id,
                entity: entity,
                entityId: entityId,
                op: op,
                parentId: parentId,
                payload: payload,
                clientUpdatedAt: clientUpdatedAt,
                attempts: attempts,
                lastError: lastError,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required String entity,
                required String entityId,
                required String op,
                Value<String?> parentId = const Value.absent(),
                Value<String?> payload = const Value.absent(),
                required DateTime clientUpdatedAt,
                Value<int> attempts = const Value.absent(),
                Value<String?> lastError = const Value.absent(),
              }) => OutboxCompanion.insert(
                id: id,
                entity: entity,
                entityId: entityId,
                op: op,
                parentId: parentId,
                payload: payload,
                clientUpdatedAt: clientUpdatedAt,
                attempts: attempts,
                lastError: lastError,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$OutboxTable, OutboxRow>(table),
                  BaseReferences<_$AppDatabase, $OutboxTable, OutboxRow>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$OutboxTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $OutboxTable,
      OutboxRow,
      $$OutboxTableFilterComposer,
      $$OutboxTableOrderingComposer,
      $$OutboxTableAnnotationComposer,
      $$OutboxTableCreateCompanionBuilder,
      $$OutboxTableUpdateCompanionBuilder,
      (OutboxRow, BaseReferences<_$AppDatabase, $OutboxTable, OutboxRow>),
      OutboxRow,
      PrefetchHooks Function()
    >;
typedef $$SyncStateTableCreateCompanionBuilder = SyncStateCompanion Function({
  Value<int> id,
  Value<int> lastServerSeq,
});
typedef $$SyncStateTableUpdateCompanionBuilder = SyncStateCompanion Function({
  Value<int> id,
  Value<int> lastServerSeq,
});

class $$SyncStateTableFilterComposer
    extends Composer<_$AppDatabase, $SyncStateTable> {
  $$SyncStateTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get lastServerSeq => $composableBuilder(
    column: $table.lastServerSeq,
    builder: (column) => ColumnFilters(column),
  );
}

class $$SyncStateTableOrderingComposer
    extends Composer<_$AppDatabase, $SyncStateTable> {
  $$SyncStateTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get lastServerSeq => $composableBuilder(
    column: $table.lastServerSeq,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$SyncStateTableAnnotationComposer
    extends Composer<_$AppDatabase, $SyncStateTable> {
  $$SyncStateTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<int> get lastServerSeq => $composableBuilder(
    column: $table.lastServerSeq,
    builder: (column) => column,
  );
}

class $$SyncStateTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $SyncStateTable,
          SyncStateRow,
          $$SyncStateTableFilterComposer,
          $$SyncStateTableOrderingComposer,
          $$SyncStateTableAnnotationComposer,
          $$SyncStateTableCreateCompanionBuilder,
          $$SyncStateTableUpdateCompanionBuilder,
          (
            SyncStateRow,
            BaseReferences<_$AppDatabase, $SyncStateTable, SyncStateRow>,
          ),
          SyncStateRow,
          PrefetchHooks Function()
        > {
  $$SyncStateTableTableManager(_$AppDatabase db, $SyncStateTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SyncStateTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SyncStateTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SyncStateTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback: ({
            Value<int> id = const Value.absent(),
            Value<int> lastServerSeq = const Value.absent(),
          }) => SyncStateCompanion(id: id, lastServerSeq: lastServerSeq),
          createCompanionCallback: ({
            Value<int> id = const Value.absent(),
            Value<int> lastServerSeq = const Value.absent(),
          }) => SyncStateCompanion.insert(id: id, lastServerSeq: lastServerSeq),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$SyncStateTable, SyncStateRow>(table),
                  BaseReferences<_$AppDatabase, $SyncStateTable, SyncStateRow>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$SyncStateTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $SyncStateTable,
      SyncStateRow,
      $$SyncStateTableFilterComposer,
      $$SyncStateTableOrderingComposer,
      $$SyncStateTableAnnotationComposer,
      $$SyncStateTableCreateCompanionBuilder,
      $$SyncStateTableUpdateCompanionBuilder,
      (
        SyncStateRow,
        BaseReferences<_$AppDatabase, $SyncStateTable, SyncStateRow>,
      ),
      SyncStateRow,
      PrefetchHooks Function()
    >;

class $AppDatabaseManager {
  final _$AppDatabase _db;
  $AppDatabaseManager(this._db);
  $$ExercisesTableTableManager get exercises =>
      $$ExercisesTableTableManager(_db, _db.exercises);
  $$SessionsTableTableManager get sessions =>
      $$SessionsTableTableManager(_db, _db.sessions);
  $$SessionExercisesTableTableManager get sessionExercises =>
      $$SessionExercisesTableTableManager(_db, _db.sessionExercises);
  $$WorkoutSetsTableTableManager get workoutSets =>
      $$WorkoutSetsTableTableManager(_db, _db.workoutSets);
  $$BodyMeasurementsTableTableManager get bodyMeasurements =>
      $$BodyMeasurementsTableTableManager(_db, _db.bodyMeasurements);
  $$OneRmMeasurementsTableTableManager get oneRmMeasurements =>
      $$OneRmMeasurementsTableTableManager(_db, _db.oneRmMeasurements);
  $$ScheduledWorkoutsTableTableManager get scheduledWorkouts =>
      $$ScheduledWorkoutsTableTableManager(_db, _db.scheduledWorkouts);
  $$OutboxTableTableManager get outbox =>
      $$OutboxTableTableManager(_db, _db.outbox);
  $$SyncStateTableTableManager get syncState =>
      $$SyncStateTableTableManager(_db, _db.syncState);
}
