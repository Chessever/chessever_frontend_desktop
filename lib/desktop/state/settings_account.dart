import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:chessever/chat/ai_sharing_consent.dart';
import 'package:chessever/desktop/services/desktop_supabase_init.dart';

/// What the Settings page shows about the signed-in account. Read from the
/// live Supabase session, the same source the page used before the redesign,
/// so tests and previews can supply one without a backend.
@immutable
class SettingsAccount {
  const SettingsAccount({
    required this.userId,
    required this.isAnonymous,
    this.email,
    this.displayName,
    this.signInProvider,
  });

  final String userId;
  final bool isAnonymous;
  final String? email;
  final String? displayName;

  /// 'google', 'apple', 'email' … from the account's identities.
  final String? signInProvider;

  bool get isPermanent => !isAnonymous;

  /// "Google", "Apple", or null when unknown.
  String? get signInProviderLabel => switch (signInProvider) {
    'google' => 'Google',
    'apple' => 'Apple',
    'email' => 'Email',
    _ => null,
  };

  static SettingsAccount? fromUser(User? user) {
    if (user == null) return null;
    final identities = user.identities ?? const <UserIdentity>[];
    final provider =
        user.appMetadata['provider'] as String? ??
        (identities.isEmpty ? null : identities.first.provider);
    final metadata = user.userMetadata ?? const <String, dynamic>{};
    final name = (metadata['full_name'] ?? metadata['name']) as String?;
    return SettingsAccount(
      userId: user.id,
      isAnonymous: user.isAnonymous,
      email: user.email,
      displayName: name?.trim().isEmpty ?? true ? null : name!.trim(),
      signInProvider: provider,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is SettingsAccount &&
      other.userId == userId &&
      other.isAnonymous == isAnonymous &&
      other.email == email &&
      other.displayName == displayName &&
      other.signInProvider == signInProvider;

  @override
  int get hashCode =>
      Object.hash(userId, isAnonymous, email, displayName, signInProvider);
}

/// The current account, or null when signed out. Known from the first
/// frame (no "signed out" flash before the session is read) and follows
/// auth changes.
final settingsAccountProvider =
    NotifierProvider<SettingsAccountNotifier, SettingsAccount?>(
      SettingsAccountNotifier.new,
    );

class SettingsAccountNotifier extends Notifier<SettingsAccount?> {
  @override
  SettingsAccount? build() {
    if (!DesktopSupabaseInit.isInitialized) return null;
    final auth = Supabase.instance.client.auth;
    final sub = auth.onAuthStateChange.listen(
      (event) => state = SettingsAccount.fromUser(event.session?.user),
    );
    ref.onDispose(sub.cancel);
    return SettingsAccount.fromUser(auth.currentSession?.user);
  }
}

/// Whether the account allowed Botvinnik chats to be shared, for the row's
/// description. Re-read after the consent dialog closes.
final settingsAiSharingProvider = FutureProvider.autoDispose
    .family<bool, String>(
      (ref, accountId) => AiSharingConsent.instance.isGranted(accountId),
    );
