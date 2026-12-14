// SPDX-FileCopyrightText: 2026 Webfish
// SPDX-License-Identifier: AGPL-3.0-or-later

/// An invite code that is on its way to the invite screen, kept in memory only.
///
/// Two things use it:
/// - an invite link (`/join/<code>`): the code leaves the address at once and is handed to the
///   invite screen without it;
/// - "Go to sign in" on the invite screen: after the sign-in the app returns to the invite, so
///   nobody types or scans the code a second time.
///
/// It is never written to disk and is forgotten after [lifetime], when the invite screen is
/// left, and when the app or the tab closes.
class PendingInvite {
  final String code;

  /// The host of the link the code came from, when it came from a link.
  final String? host;

  const PendingInvite._(this.code, this.host);

  static const lifetime = Duration(minutes: 15);

  static PendingInvite? _kept;
  static DateTime? _keptAt;

  static void keep(String code, {String? host, DateTime? now}) {
    if (code.isEmpty) {
      clear();
      return;
    }
    _kept = PendingInvite._(code, host);
    _keptAt = now ?? DateTime.now();
  }

  /// The kept invite, or null when there is none or it is older than [lifetime].
  static PendingInvite? peek({DateTime? now}) {
    final at = _keptAt;
    if (_kept == null || at == null) return null;
    if ((now ?? DateTime.now()).difference(at) > lifetime) {
      clear();
      return null;
    }
    return _kept;
  }

  static void clear() {
    _kept = null;
    _keptAt = null;
  }
}

/// Where the app goes after a sign-in: back to the invite when one is waiting, else [otherwise].
/// The invite stays kept, because a sign-in asks this more than once; the invite screen forgets it.
String webfishAfterSignIn(String otherwise, {DateTime? now}) =>
    PendingInvite.peek(now: now) == null ? otherwise : '/join';

/// What the sign-in screen says when the server refuses, in the person's language instead of
/// the server's English. [errcode] is the Matrix error code.
String webfishLoginErrorText(String errcode, {required bool english}) {
  switch (errcode) {
    case 'M_FORBIDDEN':
      return english
          ? 'The email address or password is not right.'
          : 'Het e-mailadres of wachtwoord klopt niet.';
    case 'M_LIMIT_EXCEEDED':
      return english
          ? 'Too many attempts. Wait a moment and try again.'
          : 'Te veel pogingen. Wacht even en probeer het opnieuw.';
    case 'M_USER_DEACTIVATED':
      return english
          ? 'This account has been closed.'
          : 'Dit account is gesloten.';
    default:
      return english
          ? 'Signing in failed ($errcode). Please try again.'
          : 'Inloggen lukte niet ($errcode). Probeer het opnieuw.';
  }
}
