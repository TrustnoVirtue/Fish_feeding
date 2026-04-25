import 'dart:io';

import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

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

  Future<Database> _openDatabase() async {
    if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
      sqfliteFfiInit();
    }

    final databaseFactory = databaseFactoryFfi;
    final databasesPath = path.join(_baseDirectory.path, 'databases');
    final databasePath = path.join(databasesPath, 'fish_tank_temp.db');

    await Directory(databasesPath).create(recursive: true);

    return databaseFactory.openDatabase(
      databasePath,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, version) async {
          await db.execute('''
          CREATE TABLE feeding_schedules(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            hour INTEGER NOT NULL,
            minute INTEGER NOT NULL
          )
        ''');

          await db.execute('''
          CREATE TABLE feed_logs(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            fed_at TEXT NOT NULL,
            source TEXT NOT NULL
          )
        ''');
        },
      ),
    );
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
