
import 'package:sqlite3/sqlite3.dart';

class AppDatabase {
  late final Database db;

  AppDatabase() {
    db = sqlite3.open('smart_home.db');

    // ==========================================
    // 1. PHONE OWNER TABLE
    // ==========================================

    db.execute('''
      CREATE TABLE IF NOT EXISTS homes (
        id TEXT PRIMARY KEY,
        owner_phone TEXT NOT NULL
      )
    ''');

    // ==========================================
    // 2. EMAIL OWNER TABLE
    // ==========================================

    db.execute('''
      CREATE TABLE IF NOT EXISTS email_users (
        email TEXT PRIMARY KEY,
        phone TEXT,
        home_id TEXT NOT NULL UNIQUE
      )
    ''');

    // ==========================================
    // 3. MASTER + FAMILY MEMBERS TABLE
    // ==========================================

    db.execute('''
      CREATE TABLE IF NOT EXISTS home_members (
        email TEXT PRIMARY KEY,
        home_id TEXT NOT NULL,
        role TEXT NOT NULL
          CHECK (role IN ('MASTER', 'FAMILY')),
        status TEXT NOT NULL DEFAULT 'PENDING'
          CHECK (status IN ('PENDING', 'ACTIVE'))
      )
    ''');

    // ==========================================
    // 4. ONLY ONE MASTER PER HOME
    // ==========================================

    db.execute('''
      CREATE UNIQUE INDEX IF NOT EXISTS one_master_per_home
      ON home_members(home_id)
      WHERE role = 'MASTER'
    ''');

    // ==========================================
    // 5. DEVICES TABLE
    // ==========================================

   db.execute('''
  CREATE TABLE IF NOT EXISTS devices (
    device_id TEXT PRIMARY KEY,
    home_id TEXT NOT NULL,
    name TEXT NOT NULL,
    type TEXT NOT NULL,
    mac TEXT,
    address TEXT,
    relay INTEGER NOT NULL DEFAULT 2,
    connected INTEGER NOT NULL DEFAULT 0,
    room_name TEXT NOT NULL DEFAULT '',
    relay1_name TEXT NOT NULL DEFAULT 'Relay 1',
    relay2_name TEXT NOT NULL DEFAULT 'Relay 2',
    relay1_state INTEGER NOT NULL DEFAULT 0,
    relay2_state INTEGER NOT NULL DEFAULT 0,
    created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
  )
''');
  _addMissingDeviceColumns();



    db.execute('''
      CREATE INDEX IF NOT EXISTS devices_by_home
      ON devices(home_id)
    ''');
  }

  // ==========================================
  // PHONE OWNER FUNCTIONS
  // ==========================================

  void registerOwner(String homeId, String phone) {
    final statement = db.prepare(
      'INSERT INTO homes (id, owner_phone) VALUES (?, ?)',
    );

    try {
      statement.execute([homeId, phone]);
    } finally {
      statement.close();
    }
  }

  String? getOwnerPhone(String homeId) {
    final result = db.select(
      'SELECT owner_phone FROM homes WHERE id = ?',
      [homeId],
    );

    if (result.isEmpty) return null;

    return result.first['owner_phone'] as String;
  }

  String? getHomeIdByPhone(String phone) {
    final result = db.select(
      'SELECT id FROM homes WHERE owner_phone = ? LIMIT 1',
      [phone],
    );

    if (result.isEmpty) return null;

    return result.first['id'] as String;
  }

  // ==========================================
  // EMAIL OWNER FUNCTIONS
  // ==========================================

  void registerEmailOwner(String email, String homeId) {
    final statement = db.prepare(
      'INSERT INTO email_users (email, home_id) VALUES (?, ?)',
    );

    try {
      statement.execute([
        email.toLowerCase().trim(),
        homeId,
      ]);
    } finally {
      statement.close();
    }
  }

  String? getHomeIdByEmail(String email) {
    final result = db.select(
      'SELECT home_id FROM email_users WHERE email = ? LIMIT 1',
      [email.toLowerCase().trim()],
    );

    if (result.isEmpty) return null;

    return result.first['home_id'] as String;
  }

  void updateEmailUserPhone(String email, String phone) {
    final statement = db.prepare(
      'UPDATE email_users SET phone = ? WHERE email = ?',
    );

    try {
      statement.execute([
        phone,
        email.toLowerCase().trim(),
      ]);
    } finally {
      statement.close();
    }
  }

  bool emailHomeIdExists(String homeId) {
    final result = db.select(
      'SELECT 1 FROM email_users WHERE home_id = ? LIMIT 1',
      [homeId],
    );

    return result.isNotEmpty;
  }

  // ==========================================
  // REGISTER EMAIL AS MASTER
  // ==========================================

  bool registerMaster(String email) {
    final normalizedEmail = email.trim().toLowerCase();

    final homeId = getHomeIdByEmail(normalizedEmail);

    if (homeId == null) {
      return false;
    }

    final existingMaster = db.select(
      '''
      SELECT email
      FROM home_members
      WHERE home_id = ? AND role = 'MASTER'
      LIMIT 1
      ''',
      [homeId],
    );

    if (existingMaster.isNotEmpty) {
      return existingMaster.first['email'] == normalizedEmail;
    }

    final existingMember = db.select(
      '''
      SELECT email
      FROM home_members
      WHERE email = ?
      LIMIT 1
      ''',
      [normalizedEmail],
    );

    if (existingMember.isNotEmpty) {
      return false;
    }

    final statement = db.prepare('''
      INSERT INTO home_members (
        email,
        home_id,
        role,
        status
      )
      VALUES (?, ?, 'MASTER', 'ACTIVE')
    ''');

    try {
      statement.execute([
        normalizedEmail,
        homeId,
      ]);

      return true;
    } finally {
      statement.close();
    }
  }

  // ==========================================
  // INVITE FAMILY MEMBER
  // ==========================================

  bool inviteFamilyMember(
    String masterEmail,
    String familyEmail,
  ) {
    final normalizedMaster = masterEmail.trim().toLowerCase();
    final normalizedFamily = familyEmail.trim().toLowerCase();

    // Do not allow inviting yourself.
    if (normalizedMaster == normalizedFamily) {
      return false;
    }

    // Check ACTIVE MASTER.
    final masterResult = db.select(
      '''
      SELECT home_id
      FROM home_members
      WHERE email = ?
        AND role = 'MASTER'
        AND status = 'ACTIVE'
      LIMIT 1
      ''',
      [normalizedMaster],
    );

    if (masterResult.isEmpty) {
      return false;
    }

    final homeId = masterResult.first['home_id'] as String;

    // Check existing family member.
    final existingMember = db.select(
      '''
      SELECT email
      FROM home_members
      WHERE email = ?
      LIMIT 1
      ''',
      [normalizedFamily],
    );

    if (existingMember.isNotEmpty) {
      return false;
    }

    // Check existing independent email owner.
    final existingOwner = getHomeIdByEmail(normalizedFamily);

    if (existingOwner != null) {
      return false;
    }

    // Save FAMILY member as PENDING.
    final statement = db.prepare('''
      INSERT INTO home_members (
        email,
        home_id,
        role,
        status
      )
      VALUES (?, ?, 'FAMILY', 'PENDING')
    ''');

    try {
      statement.execute([
        normalizedFamily,
        homeId,
      ]);

      return true;
    } finally {
      statement.close();
    }
  }

  // ==========================================
  // DEVICE FUNCTIONS
  // ==========================================

  // 1. ADD DEVICE

 void addDevice({
  required String deviceId,
  required String homeId,
  required String name,
  required String type,
  String? mac,
  String? address,
  int relay = 2,
  bool connected = false,
  String roomName = '',
  String relay1Name = 'Relay 1',
  String relay2Name = 'Relay 2',
  bool relay1State = false,
  bool relay2State = false,
}) {
  db.execute(
    '''
    INSERT INTO devices (
      device_id,
      home_id,
      name,
      type,
      mac,
      address,
      relay,
      connected,
      room_name,
      relay1_name,
      relay2_name,
      relay1_state,
      relay2_state
    )
    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
    ''',
    [
      deviceId,
      homeId,
      name,
      type,
      mac,
      address,
      relay,
      connected ? 1 : 0,
      roomName,
      relay1Name,
      relay2Name,
      relay1State ? 1 : 0,
      relay2State ? 1 : 0,
    ],
  );
}

  // 2. GET ALL DEVICES OF A HOME

  String? getHomeIdByMac(String mac) {
    final clean = mac.trim().toLowerCase();
    if (clean.isEmpty) return null;

    final result = db.select(
      'SELECT home_id FROM devices WHERE LOWER(TRIM(mac)) = ? LIMIT 1',
      [clean],
    );

    if (result.isEmpty) return null;
    return result.first['home_id'] as String;
  }

  List<Map<String, Object?>> getDevicesByHome(String homeId) {
  final result = db.select(
    '''
    SELECT
      device_id,
      home_id,
      name,
      type,
      mac,
      address,
      relay,
      connected,
      room_name,
      relay1_name,
      relay2_name,
      relay1_state,
      relay2_state,
      created_at
    FROM devices
    WHERE home_id = ?
    ORDER BY created_at DESC
    ''',
    [homeId],
  );

  return result
      .map((row) => Map<String, Object?>.from(row))
      .toList();
}

  // 3. DELETE DEVICE

  bool deleteDevice(String deviceId, String homeId) {
    final statement = db.prepare(
      '''
      DELETE FROM devices
      WHERE device_id = ? AND home_id = ?
      ''',
    );

    try {
      statement.execute([deviceId, homeId]);

      return db.select(
        'SELECT changes() AS count',
      ).first['count'] == 1;
    } finally {
      statement.close();
    }
  }
  bool updateDevice({
    required String deviceId,
    required String homeId,
    required String name,
    required String roomName,
    int relay = 2,
    required String relay1Name,
    required String relay2Name,
    String relay3Name = 'Relay 3',
    String relay4Name = 'Relay 4',
    required bool relay1State,
    required bool relay2State,
    bool relay3State = false,
    bool relay4State = false,
  }) {
    final statement = db.prepare('''
      UPDATE devices
      SET
        name = ?,
        room_name = ?,
        relay = ?,
        relay1_name = ?,
        relay2_name = ?,
        relay3_name = ?,
        relay4_name = ?,
        relay1_state = ?,
        relay2_state = ?,
        relay3_state = ?,
        relay4_state = ?
      WHERE device_id = ? AND home_id = ?
    ''');

    try {
      statement.execute([
        name,
        roomName,
        relay,
        relay1Name,
        relay2Name,
        relay3Name,
        relay4Name,
        relay1State ? 1 : 0,
        relay2State ? 1 : 0,
        relay3State ? 1 : 0,
        relay4State ? 1 : 0,
        deviceId,
        homeId,
      ]);

      return db.select(
        'SELECT changes() AS count',
      ).first['count'] == 1;
    } finally {
      statement.close();
    }
  }

  void _addMissingDeviceColumns() {
    final columns = db.select('PRAGMA table_info(devices)');

    final existingColumns = columns
        .map((column) => column['name'] as String)
        .toSet();

    final newColumns = {
      'room_name': "TEXT NOT NULL DEFAULT ''",
      'relay': 'INTEGER NOT NULL DEFAULT 2',
      'relay1_name': "TEXT NOT NULL DEFAULT 'Relay 1'",
      'relay2_name': "TEXT NOT NULL DEFAULT 'Relay 2'",
      'relay1_state': 'INTEGER NOT NULL DEFAULT 0',
      'relay2_state': 'INTEGER NOT NULL DEFAULT 0',
      'relay3_name': "TEXT NOT NULL DEFAULT 'Relay 3'",
      'relay4_name': "TEXT NOT NULL DEFAULT 'Relay 4'",
      'relay3_state': 'INTEGER NOT NULL DEFAULT 0',
      'relay4_state': 'INTEGER NOT NULL DEFAULT 0',
    };

    for (final entry in newColumns.entries) {
      if (!existingColumns.contains(entry.key)) {
        db.execute(
          'ALTER TABLE devices ADD COLUMN ${entry.key} ${entry.value}',
        );
      }
    }
  }

  // ==========================================
  // CLOSE DATABASE
  // ==========================================

  void close() {
    db.close();
  }
}
