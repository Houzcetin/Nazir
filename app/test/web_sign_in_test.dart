import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:wearable_companion/data/auth_repository.dart';
import 'package:wearable_companion/data/health_repository.dart';

void main() {
  late SupabaseClient client;
  setUp(() {
    client = SupabaseClient('http://127.0.0.1:9', 'synthetic-anon-key');
    addTearDown(client.dispose);
  });

  test('web sign-in starts Supabase redirect sign-in back to this page', () async {
    final calls = <String>[];
    final repository = SupabaseAuthRepository(
      client,
      isWeb: true,
      webSignIn: (_, redirectTo) async => calls.add(redirectTo),
      currentPage: () => Uri.parse(
        'https://houzcetin.github.io/Nazir/app/?code=abc#/coach',
      ),
    );
    await repository.signInWithGoogle();
    expect(calls, ['https://houzcetin.github.io/Nazir/app/']);
  });

  test('web sign-in failures become a friendly message', () async {
    final repository = SupabaseAuthRepository(
      client,
      isWeb: true,
      webSignIn: (_, _) => throw const AuthException('provider disabled'),
      currentPage: () => Uri.parse('http://localhost:5555/'),
    );
    await expectLater(
      repository.signInWithGoogle(),
      throwsA(isA<UserFacingException>()
          .having((e) => e.message, 'message', 'Could not sign in. Please try again.')),
    );
  });

  test('redirect URL keeps the page and drops query and route', () {
    expect(webRedirectUrl(Uri.parse('http://localhost:5555/?code=1#/today')),
        'http://localhost:5555/');
  });

  test('connecting Google Health on the web explains to use the phone app', () async {
    final repository = SupabaseHealthRepository(client, isWeb: true);
    await expectLater(
      repository.connect(),
      throwsA(isA<UserFacingException>()
          .having((e) => e.message, 'message', webConnectMessage)),
    );
  });
}
