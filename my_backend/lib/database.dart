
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

        final homeColumns = db.select('PRAGMA table_info(homes)');
    if (!homeColumns.any((column) => column['name'] == 'owner_name')) {
      db.execute(
        "ALTER TABLE homes ADD COLUMN owner_name TEXT NOT NULL DEFAULT ''",
      );
    }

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
     // USER NAME + PASSWORD TABLE
    db.execute('''
      CREATE TABLE IF NOT EXISTS user_credentials (
        identity TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        password_hash TEXT NOT NULL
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
    // PHONE FAMILY MEMBERS TABLE
    // ==========================================

    db.execute('''
      CREATE TABLE IF NOT EXISTS phone_home_members (
        phone TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        home_id TEXT NOT NULL,
        role TEXT NOT NULL DEFAULT 'FAMILY'
          CHECK (role = 'FAMILY'),
        status TEXT NOT NULL DEFAULT 'PENDING'
          CHECK (status IN ('PENDING', 'ACTIVE'))
      )
    ''');

    db.execute('''
      CREATE INDEX IF NOT EXISTS phone_members_by_home
      ON phone_home_members(home_id)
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
  ensureRelayColumns(4);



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

  
    void updateOwnerName(String phone, String name) {
    db.execute(
      'UPDATE homes SET owner_name = ? WHERE owner_phone = ?',
      [name.trim(), phone],
    );
  }

  String getOwnerName(String phone) {
    final result = db.select(
      'SELECT owner_name FROM homes WHERE owner_phone = ? LIMIT 1',
      [phone],
    );

    if (result.isEmpty) return '';

    return result.first['owner_name'] as String? ?? '';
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
  // ADD PHONE FAMILY MEMBER
  // ==========================================

  bool addPhoneFamilyMember(
    String masterPhone,
    String memberName,
    String memberPhone,
  ) {
    final master = masterPhone.trim();
    final name = memberName.trim();
    final phone = memberPhone.trim();

    // Validate input.
    if (master.isEmpty || name.isEmpty || phone.isEmpty) {
      return false;
    }

    // Master cannot add themselves.
    if (master == phone) {
      return false;
    }

    // Find master's existing Home ID.
    final homeId = getHomeIdByPhone(master);

    if (homeId == null) {
      return false;
    }

    // Member cannot already be an independent owner.
    if (getHomeIdByPhone(phone) != null) {
      return false;
    }

    // Member phone must be unique.
    final existingMember = db.select(
      'SELECT phone FROM phone_home_members WHERE phone = ?',
      [phone],
    );

    if (existingMember.isNotEmpty) {
      return false;
    }

    // Save member with master's Home ID.
    final statement = db.prepare('''
      INSERT INTO phone_home_members (
        phone, name, home_id, role, status
      )
      VALUES (?, ?, ?, 'FAMILY', 'PENDING')
    ''');

    try {
      statement.execute([phone, name, homeId]);
      return true;
    } finally {
      statement.close();
    }
  }
    // ==========================================
  // GET FAMILY MEMBER HOME ID
  // ==========================================

  String? getFamilyHomeIdByPhone(String phone) {
    final result = db.select(
      '''
      SELECT home_id
      FROM phone_home_members
      WHERE phone = ? AND status = 'ACTIVE'
      LIMIT 1
      ''',
      [phone.trim()],
    );

    if (result.isEmpty) return null;

    return result.first['home_id'] as String;
  }
  String? getFamilyNameByPhone(String phone) {
  final result = db.select(
    '''
    SELECT name
    FROM phone_home_members
    WHERE phone = ?
    LIMIT 1
    ''',
    [phone.trim()],
  );

  if (result.isEmpty) return null;

  return result.first['name'] as String;
}
    // ==========================================
  // GET PENDING FAMILY MEMBER HOME ID
  // ==========================================

  String? getPendingFamilyHomeIdByPhone(String phone) {
    final result = db.select(
      '''
      SELECT home_id
      FROM phone_home_members
      WHERE phone = ? AND status = 'PENDING'
      LIMIT 1
      ''',
      [phone.trim()],
    );

    if (result.isEmpty) return null;

    return result.first['home_id'] as String;
  }
    // ==========================================
  // ACTIVATE PHONE FAMILY MEMBER
  // ==========================================

  bool activatePhoneFamilyMember(String phone) {
    final statement = db.prepare('''
      UPDATE phone_home_members
      SET status = 'ACTIVE'
      WHERE phone = ? AND status = 'PENDING'
    ''');

    try {
      statement.execute([phone.trim()]);

      final changes =
          db.select('SELECT changes() AS count').first['count'] as int;

      return changes == 1;
    } finally {
      statement.close();
    }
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
    void saveUserCredentials(
    String identity,
    String name,
    String passwordHash,
  ) {
    final statement = db.prepare(
      'INSERT OR REPLACE INTO user_credentials (identity, name, password_hash) VALUES (?, ?, ?)',
    );

    try {
      statement.execute([
        identity.trim().toLowerCase(),
        name.trim(),
        passwordHash,
      ]);
    } finally {
      statement.close();
    }
  }

  Map<String, String>? getUserCredentials(String identity) {
  final result = db.select(
    '''
    SELECT name, password_hash
    FROM user_credentials
    WHERE identity = ?
    LIMIT 1
    ''',
    [identity.trim().toLowerCase()],
  );

  if (result.isEmpty) return null;

  return {
    'name': result.first['name'] as String,
    'passwordHash': result.first['password_hash'] as String,
  };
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
    Map<String, dynamic>? extraData,
  }) {
    ensureRelayColumns(relay);

    final columns = <String>[
      'device_id',
      'home_id',
      'name',
      'type',
      'mac',
      'address',
      'relay',
      'connected',
      'room_name',
    ];
    final values = <dynamic>[
      deviceId,
      homeId,
      name,
      type,
      mac,
      address,
      relay,
      connected ? 1 : 0,
      roomName,
    ];

    for (var r = 1; r <= relay; r++) {
      columns.add('relay${r}_name');
      final rawName = extraData?['relay${r}Name']?.toString();
      values.add((rawName == null || rawName.isEmpty || rawName == 'Relay $r') ? 'Device $r' : rawName);

      columns.add('relay${r}_state');
      final rawState = extraData?['relay${r}State'] == true;
      values.add(rawState ? 1 : 0);
    }

    final placeholders = List.filled(columns.length, '?').join(', ');
    final sql = 'INSERT INTO devices (${columns.join(', ')}) VALUES ($placeholders)';
    db.execute(sql, values);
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
      'SELECT * FROM devices WHERE home_id = ? ORDER BY created_at DESC',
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
    Map<String, dynamic>? data,
  }) {
    ensureRelayColumns(relay);

    final setClauses = <String>[
      'name = ?',
      'room_name = ?',
      'relay = ?',
    ];
    final values = <dynamic>[
      name,
      roomName,
      relay,
    ];

    for (var r = 1; r <= relay; r++) {
      if (data != null && data.containsKey('relay${r}Name')) {
        setClauses.add('relay${r}_name = ?');
        final rawName = data['relay${r}Name']?.toString();
        values.add((rawName == null || rawName.isEmpty || rawName == 'Relay $r') ? 'Device $r' : rawName);
      }
      if (data != null && data.containsKey('relay${r}State')) {
        setClauses.add('relay${r}_state = ?');
        values.add(data['relay${r}State'] == true ? 1 : 0);
      }
    }

    values.add(deviceId);
    values.add(homeId);

    final sql = 'UPDATE devices SET ${setClauses.join(', ')} WHERE device_id = ? AND home_id = ?';
    print('[DB] updateDevice SQL: $sql with values: $values');
    final statement = db.prepare(sql);

    try {
      statement.execute(values);

      final changes = (db.select('SELECT changes() AS count').first['count'] as int?) ?? 0;
      print('[DB] updateDevice rows changed: $changes');
      return changes >= 1;
    } catch (e) {
      print('[DB] updateDevice error: $e');
      return false;
    } finally {
      statement.close();
    }
  }

  void ensureRelayColumns(int targetCount) {
    if (targetCount < 1) return;
    final columns = db.select('PRAGMA table_info(devices)');

    final existingColumns = columns
        .map((column) => column['name'] as String)
        .toSet();

    if (!existingColumns.contains('room_name')) {
      db.execute("ALTER TABLE devices ADD COLUMN room_name TEXT NOT NULL DEFAULT ''");
    }
    if (!existingColumns.contains('relay')) {
      db.execute('ALTER TABLE devices ADD COLUMN relay INTEGER NOT NULL DEFAULT 2');
    }

    final maxCount = targetCount > 4 ? targetCount : 4;
    for (var r = 1; r <= maxCount; r++) {
      final nameCol = 'relay${r}_name';
      final stateCol = 'relay${r}_state';
      if (!existingColumns.contains(nameCol)) {
        db.execute("ALTER TABLE devices ADD COLUMN $nameCol TEXT NOT NULL DEFAULT 'Device $r'");
      }
      if (!existingColumns.contains(stateCol)) {
        db.execute('ALTER TABLE devices ADD COLUMN $stateCol INTEGER NOT NULL DEFAULT 0');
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
