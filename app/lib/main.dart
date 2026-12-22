import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/demo/demo_overrides.dart';
import 'core/env.dart';
import 'core/router.dart';
import 'core/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(_fontLicenses);
  // Demo mode never contacts a backend, even when SUPABASE_* are defined.
  if (Env.hasBackend && !Env.demoMode) {
    await Supabase.initialize(
      url: Env.supabaseUrl,
      publishableKey: Env.supabasePublishableKey,
    );
  }
  runApp(
    ProviderScope(
      overrides: Env.demoMode ? demoOverrides() : const [],
      child: const HealthCompanionApp(),
    ),
  );
}

class HealthCompanionApp extends ConsumerWidget {
  const HealthCompanionApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp.router(
      title: 'Nazir',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      routerConfig: ref.watch(routerProvider),
    );
  }
}

/// The challenge fonts are under the SIL Open Font License, shown in the licences page.
Stream<LicenseEntry> _fontLicenses() async* {
  const fonts = {
    'Barlow': ['Barlow', 'Barlow Condensed'],
    'BigShoulders': ['Big Shoulders'],
    'ChivoMono': ['Chivo Mono'],
  };
  for (final MapEntry(key: file, value: packages) in fonts.entries) {
    final text = await rootBundle.loadString('assets/fonts/OFL-$file.txt');
    yield LicenseEntryWithLineBreaks(packages, text);
  }
}
