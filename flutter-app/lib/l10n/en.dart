import 'en/core.dart';
import 'en/screens_misc.dart';

/// English catalog, German text → English text (#125).
///
/// One part file per area of the app, so several people can translate at
/// once without fighting over one map. Add a part file's map here when you
/// create one. A key in two parts must carry the same English text.
const Map<String, String> en = {...enCore, ...enScreensMisc};
