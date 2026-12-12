// SPDX-FileCopyrightText: 2026 Webfish
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/utils/webfish_invite.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final start = DateTime(2026, 12, 12, 10);

  setUp(PendingInvite.clear);

  test('a kept code is handed on with the host of its link', () {
    expect(PendingInvite.peek(now: start), isNull);
    PendingInvite.keep('ABCDE23456', host: 'chat.example.org', now: start);
    final kept = PendingInvite.peek(now: start);
    expect(kept?.code, 'ABCDE23456');
    expect(kept?.host, 'chat.example.org');
    PendingInvite.clear();
    expect(PendingInvite.peek(now: start), isNull);
  });

  test('after a sign-in the app returns to the invite, however often it asks', () {
    expect(webfishAfterSignIn('/rooms', now: start), '/rooms');
    PendingInvite.keep('ABCDE23456', now: start);
    expect(webfishAfterSignIn('/rooms', now: start), '/join');
    expect(webfishAfterSignIn('/backup', now: start), '/join');
    expect(PendingInvite.peek(now: start)?.code, 'ABCDE23456');
    PendingInvite.clear();
    expect(webfishAfterSignIn('/rooms', now: start), '/rooms');
  });

  test('a kept code is forgotten after a quarter of an hour', () {
    PendingInvite.keep('ABCDE23456', now: start);
    final soon = start.add(const Duration(minutes: 14));
    final late = start.add(const Duration(minutes: 16));
    expect(webfishAfterSignIn('/rooms', now: soon), '/join');
    expect(webfishAfterSignIn('/rooms', now: late), '/rooms');
    expect(PendingInvite.peek(now: soon), isNull, reason: 'it came back');
  });

  test('keeping an empty code keeps nothing', () {
    PendingInvite.keep('ABCDE23456', now: start);
    PendingInvite.keep('', now: start);
    expect(PendingInvite.peek(now: start), isNull);
  });

  test('a refused sign-in is explained in Dutch, or in English', () {
    expect(
      webfishLoginErrorText('M_FORBIDDEN', english: false),
      'Het e-mailadres of wachtwoord klopt niet.',
    );
    expect(
      webfishLoginErrorText('M_FORBIDDEN', english: true),
      'The email address or password is not right.',
    );
    expect(
      webfishLoginErrorText('M_LIMIT_EXCEEDED', english: false),
      contains('Te veel pogingen'),
    );
    expect(
      webfishLoginErrorText('M_USER_DEACTIVATED', english: true),
      contains('closed'),
    );
    // anything else: our own sentence with the code, never the server's text
    expect(
      webfishLoginErrorText('M_UNKNOWN', english: false),
      'Inloggen lukte niet (M_UNKNOWN). Probeer het opnieuw.',
    );
  });
}
