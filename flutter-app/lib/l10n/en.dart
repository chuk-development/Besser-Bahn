import 'en/account.dart';
import 'en/connection_search.dart';
import 'en/core.dart';
import 'en/screens_misc.dart';
import 'en/widgets.dart';
import 'en/services.dart';

/// English catalog, German text → English text (#125).
///
/// One part file per area of the app, so several people can translate at
/// once without fighting over one map. Add a part file's map here when you
/// create one. A key in two parts must carry the same English text.
///
/// Not `const`: a const map refuses a key that two parts share, and shared
/// words ("Abbrechen") are normal. `test/l10n_test.dart` checks that shared
/// keys carry the same English.
final Map<String, String> en = {for (final part in enParts) ...part};

/// Every part file, for the catalog and for the consistency test.
final List<Map<String, String>> enParts = [
  enCore,
  enWidgets,
  enAccount,
  enScreensMisc,
  enConnectionSearch,
  enServices,
];
