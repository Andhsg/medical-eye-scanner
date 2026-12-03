import 'dart:convert';

import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../models/vision_models.dart';

/// Local storage for all vision tests (separate DB file → no conflict with
/// the diagnosis database). يحفظ نتائج قياس النظر على الجهاز فقط.
class VisionRepository {
  VisionRepository._();
  static final VisionRepository instance = VisionRepository._();

  Database? _db;

  Future<Database> get _database async {
    if (_db != null) return _db!;
    final dir = await getDatabasesPath();
    _db = await openDatabase(
      '$dir/vision_records.db',
      version: 2,
      onCreate: (db, v) async {
        await db.execute('''
          CREATE TABLE records (
            id TEXT PRIMARY KEY,
            type TEXT NOT NULL,
            created_at INTEGER NOT NULL,
            patient TEXT,
            patient_id TEXT,
            payload TEXT NOT NULL
          )
        ''');
        await db.execute('CREATE INDEX idx_records_type ON records(type, created_at)');
        await db.execute('CREATE INDEX idx_records_patient ON records(patient_id, created_at)');
      },
      onUpgrade: (db, oldV, newV) async {
        if (oldV < 2) {
          await db.execute('ALTER TABLE records ADD COLUMN patient_id TEXT');
          await db.execute('CREATE INDEX IF NOT EXISTS idx_records_patient ON records(patient_id, created_at)');
        }
      },
    );
    return _db!;
  }

  Future<String> save(VisionRecordType type, Map<String, dynamic> payload, {String? patientName, String? patientId}) async {
    final db = await _database;
    final id = const Uuid().v4();
    await db.insert('records', {
      'id': id,
      'type': type.code,
      'created_at': DateTime.now().millisecondsSinceEpoch,
      'patient': (patientName == null || patientName.trim().isEmpty) ? null : patientName.trim(),
      'patient_id': (patientId == null || patientId.isEmpty) ? null : patientId,
      'payload': jsonEncode(payload),
    });
    return id;
  }

  Future<List<VisionRecord>> list({VisionRecordType? type, String? patient, String? patientId, int limit = 200}) async {
    final db = await _database;
    final where = <String>[];
    final args = <Object?>[];
    if (type != null) {
      where.add('type = ?');
      args.add(type.code);
    }
    if (patientId != null && patientId.isNotEmpty) {
      where.add('patient_id = ?');
      args.add(patientId);
    } else if (patient != null && patient.isNotEmpty) {
      where.add('patient = ?');
      args.add(patient);
    }
    final rows = await db.query(
      'records',
      where: where.isEmpty ? null : where.join(' AND '),
      whereArgs: args.isEmpty ? null : args,
      orderBy: 'created_at DESC',
      limit: limit,
    );
    return rows.map((r) {
      Map<String, dynamic> payload;
      try {
        payload = Map<String, dynamic>.from(jsonDecode(r['payload'] as String) as Map);
      } catch (_) {
        payload = {};
      }
      return VisionRecord(
        id: r['id'] as String,
        type: VisionRecordTypeX.fromCode(r['type'] as String),
        createdAt: DateTime.fromMillisecondsSinceEpoch(r['created_at'] as int),
        patientName: r['patient'] as String?,
        patientId: r['patient_id'] as String?,
        payload: payload,
      );
    }).toList();
  }

  Future<VisionRecord?> latest(VisionRecordType type, {String? patient, String? patientId}) async {
    final l = await list(type: type, patient: patient, patientId: patientId, limit: 1);
    return l.isEmpty ? null : l.first;
  }

  Future<void> delete(String id) async {
    final db = await _database;
    await db.delete('records', where: 'id = ?', whereArgs: [id]);
  }
}
