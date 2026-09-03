import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite/sqflite.dart' as sqflite_mobile;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Local SQLite cache (offline-first). Android-only supported build.
///
/// Firebase RTDB is the source of truth; this DB is an offline mirror.
/// Web is explicitly unsupported (uses dart:io + sqflite native).
class LocalDatabase {
  LocalDatabase._();

  static final LocalDatabase instance = LocalDatabase._();
  static Database? _database;

  Future<Database> get database async {
    if (_database != null) {
      return _database!;
    }

    _database = await _openDatabase();
    return _database!;
  }

  bool get _isMobile => Platform.isAndroid || Platform.isIOS;

  Future<Database> _openDatabase() async {
    if (kIsWeb) {
      throw UnsupportedError('Android-only build: web not supported.');
    }
    if (_isMobile) {
      final databasesPath = await sqflite_mobile.getDatabasesPath();
      final databasePath = path.join(databasesPath, 'fish_tank_temp.db');
      return sqflite_mobile.openDatabase(
        databasePath,
        version: 3,
        onCreate: (db, version) async {
          await _createTables(db);
        },
        onUpgrade: (db, oldVersion, newVersion) async {
          await _migrate(db, oldVersion);
        },
      );
    }

    // Desktop (Windows/Linux/macOS): FFI.
    sqfliteFfiInit();
    final databaseFactory = databaseFactoryFfi;
    final databasesPath = path.join(_baseDirectory.path, 'databases');
    final databasePath = path.join(databasesPath, 'fish_tank_temp.db');

    await Directory(databasesPath).create(recursive: true);

    return databaseFactory.openDatabase(
      databasePath,
      options: OpenDatabaseOptions(
        version: 3,
        onCreate: (db, version) async {
          await _createTables(db);
        },
        onUpgrade: (db, oldVersion, newVersion) async {
          await _migrate(db, oldVersion);
        },
      ),
    );
  }

  Future<void> _migrate(DatabaseExecutor db, int oldVersion) async {
    if (oldVersion < 2) {
      try {
        await db.execute(
          'ALTER TABLE feeding_schedules ADD COLUMN cloud_key TEXT',
        );
      } catch (_) {
        // Column already exists.
      }
    }
    if (oldVersion < 3) {
      try {
        await db.execute(
          'ALTER TABLE feed_logs ADD COLUMN portion REAL DEFAULT 1.0',
        );
      } catch (_) {
        // Column already exists.
      }
    }
  }

  Future<void> _createTables(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE feeding_schedules(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        hour INTEGER NOT NULL,
        minute INTEGER NOT NULL,
        cloud_key TEXT
      )
    ''');

    await db.execute('''
      CREATE TABLE feed_logs(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        fed_at TEXT NOT NULL,
        source TEXT NOT NULL,
        portion REAL NOT NULL DEFAULT 1.0
      )
    ''');
  }

  Directory get _baseDirectory {
    if (Platform.isWindows) {
      final appData = Platform.environment['LOCALAPPDATA'];
      if (appData != null && appData.isNotEmpty) {
        return Directory(path.join(appData, 'thesis_app_fish'));
      }

      final userProfile = Platform.environment['USERPROFILE'];
      if (userProfile != null && userProfile.isNotEmpty) {
        return Directory(
          path.join(userProfile, 'AppData', 'Local', 'thesis_app_fish'),
        );
      }
    }

    if (Platform.isMacOS) {
      return Directory(
        path.join(
          Platform.environment['HOME'] ?? Directory.current.path,
          'Library',
          'Application Support',
          'thesis_app_fish',
        ),
      );
    }

    if (Platform.isLinux) {
      return Directory(
        path.join(
          Platform.environment['HOME'] ?? Directory.current.path,
          '.local',
          'share',
          'thesis_app_fish',
        ),
      );
    }

    return Directory(path.join(Directory.systemTemp.path, 'thesis_app_fish'));
  }
}
