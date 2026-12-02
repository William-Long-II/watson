import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../apps/apps_source.dart';
import '../platform/platform.dart';
import '../search/engine.dart';
import '../search/usage.dart';
import '../timings.dart';
import 'icon_store.dart';

// The operating system and the disk. `main` supplies the real ones and
// tests supply fakes; nothing has a default, so a test cannot touch the
// real machine by forgetting an override.

final barWindowProvider = Provider<BarWindow>(
  (ref) => throw UnimplementedError('barWindowProvider has no override'),
);

final openerProvider = Provider<Opener>(
  (ref) => throw UnimplementedError('openerProvider has no override'),
);

final iconSourceProvider = Provider<IconSource>(
  (ref) => throw UnimplementedError('iconSourceProvider has no override'),
);

final iconStoreProvider = Provider<IconStore>(
  (ref) => throw UnimplementedError('iconStoreProvider has no override'),
);

final appCatalogProvider = Provider<AppCatalog>(
  (ref) => throw UnimplementedError('appCatalogProvider has no override'),
);

final usageStoreProvider = Provider<UsageStore>(
  (ref) => throw UnimplementedError('usageStoreProvider has no override'),
);

final timingsProvider = Provider<Timings>((ref) => const Timings.off());

final appsSourceProvider = Provider<AppsSource>(
  (ref) => AppsSource(ref.watch(appCatalogProvider)),
);

final searchEngineProvider = Provider<SearchEngine>(
  (ref) => SearchEngine([
    ref.watch(appsSourceProvider),
  ], ref.watch(usageStoreProvider)),
);
