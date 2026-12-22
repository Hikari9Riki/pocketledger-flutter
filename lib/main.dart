import 'package:material_ui/material_ui.dart';
import 'data/ledger.dart';
import 'ui/app.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(PocketLedger(await Ledger.open()));
}
