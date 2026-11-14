
import 'package:my_backend/database.dart';

void main() {
  final database = AppDatabase();

  final phoneHomes = database.db.select(
    'SELECT id FROM homes',
  );

  final emailHomes = database.db.select(
    'SELECT home_id FROM email_users',
  );

  final members = database.db.select(
    'SELECT role, status FROM home_members',
  );

  print('\n===== DATABASE REPORT =====');

  print('\nPhone registrations: ${phoneHomes.length}');
  for (final row in phoneHomes) {
    print('Phone Home ID: ${row['id']}');
  }

  print('\nEmail registrations: ${emailHomes.length}');
  for (final row in emailHomes) {
    print('Email Home ID: ${row['home_id']}');
  }

  print('\nHome Members: ${members.length}');
  for (final row in members) {
    print('Role: ${row['role']}, Status: ${row['status']}');
  }

  print('\n===== REPORT COMPLETE =====');

  database.close();
}

