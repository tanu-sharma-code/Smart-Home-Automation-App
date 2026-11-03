import 'package:my_backend/database.dart';

void main() {
  final database = AppDatabase();

  final phone = database.getOwnerPhone('HOME001');

  print('Home ID: HOME001');
  print('Owner Phone: ${phone ?? "Not found"}');

  database.close();
}
