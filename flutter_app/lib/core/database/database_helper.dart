import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';

/// Database Helper - Manages SQLite database for patients, diagnoses, and users
class DatabaseHelper {
  static final DatabaseHelper _instance = DatabaseHelper._internal();
  factory DatabaseHelper() => _instance;
  DatabaseHelper._internal();

  static Database? _database;

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDatabase();
    return _database!;
  }

  Future<Database> _initDatabase() async {
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, 'medical_eye_scanner.db');

    return await openDatabase(
      path,
      version: 2,
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
    );
  }

  Future<void> _onCreate(Database db, int version) async {
    // Users table (doctors/operators)
    await db.execute('''
      CREATE TABLE users (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        email TEXT UNIQUE NOT NULL,
        password_hash TEXT NOT NULL,
        role TEXT DEFAULT 'doctor',
        created_at TEXT NOT NULL,
        last_login TEXT
      )
    ''');

    // Patients table
    await db.execute('''
      CREATE TABLE patients (
        id TEXT PRIMARY KEY,
        user_id TEXT NOT NULL,
        name TEXT NOT NULL,
        age INTEGER NOT NULL,
        gender TEXT,
        phone TEXT,
        skin_tone INTEGER DEFAULT 3,
        notes TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        FOREIGN KEY (user_id) REFERENCES users (id)
      )
    ''');

    // Diagnoses table
    await db.execute('''
      CREATE TABLE diagnoses (
        id TEXT PRIMARY KEY,
        patient_id TEXT NOT NULL,
        user_id TEXT NOT NULL,
        timestamp TEXT NOT NULL,
        
        -- AI Results
        prediction TEXT NOT NULL,
        confidence REAL NOT NULL,
        probabilities TEXT,
        
        -- Sensor Data
        hemoglobin REAL,
        spo2 REAL,
        heart_rate REAL,
        sensor_vector TEXT,
        
        -- Images (paths)
        image_path TEXT,
        gradcam_path TEXT,
        
        -- Metadata
        was_overridden INTEGER DEFAULT 0,
        override_reason TEXT,
        doctor_notes TEXT,
        app_mode TEXT DEFAULT 'doctor',
        
        FOREIGN KEY (patient_id) REFERENCES patients (id),
        FOREIGN KEY (user_id) REFERENCES users (id)
      )
    ''');

    // Create indexes
    await db.execute('CREATE INDEX idx_diagnoses_patient ON diagnoses (patient_id)');
    await db.execute('CREATE INDEX idx_diagnoses_user ON diagnoses (user_id)');
    await db.execute('CREATE INDEX idx_patients_user ON patients (user_id)');
  }

  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      // Add app_mode column to diagnoses
      await db.execute("ALTER TABLE diagnoses ADD COLUMN app_mode TEXT DEFAULT 'doctor'");
    }
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // Generic CRUD Operations
  // ═══════════════════════════════════════════════════════════════════════════

  Future<int> insert(String table, Map<String, dynamic> data) async {
    final db = await database;
    return await db.insert(table, data, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<List<Map<String, dynamic>>> query(
    String table, {
    String? where,
    List<dynamic>? whereArgs,
    String? orderBy,
    int? limit,
  }) async {
    final db = await database;
    return await db.query(
      table,
      where: where,
      whereArgs: whereArgs,
      orderBy: orderBy,
      limit: limit,
    );
  }

  Future<int> update(
    String table,
    Map<String, dynamic> data, {
    required String where,
    required List<dynamic> whereArgs,
  }) async {
    final db = await database;
    return await db.update(table, data, where: where, whereArgs: whereArgs);
  }

  Future<int> delete(
    String table, {
    required String where,
    required List<dynamic> whereArgs,
  }) async {
    final db = await database;
    return await db.delete(table, where: where, whereArgs: whereArgs);
  }

  Future<void> close() async {
    final db = await database;
    await db.close();
    _database = null;
  }
}
