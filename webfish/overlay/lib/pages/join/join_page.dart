// SPDX-FileCopyrightText: 2026 Webfish
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:fluffychat/utils/webfish_invite.dart';
import 'package:fluffychat/widgets/fluffy_chat_app.dart';
import 'package:fluffychat/widgets/layouts/login_scaffold.dart';
import 'package:fluffychat/widgets/matrix.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// Dutch first: English on a device that is set to English, Dutch for everyone else.
String webfishText(String nl, String en) =>
    WidgetsBinding.instance.platformDispatcher.locale.languageCode == 'en'
    ? en
    : nl;

/// Why the server refused a sign-in, in the person's language instead of the server's English.
String webfishLoginError(MatrixException e) => webfishLoginErrorText(
  e.errcode,
  english:
      WidgetsBinding.instance.platformDispatcher.locale.languageCode == 'en',
);

/// An invite by code or QR code.
///
/// The QR code holds `https://<chat host>/join/<code>`. With Android App Links the phone opens
/// that address in this app, on this page, with the code filled in. The person chooses a
/// password; the chat server sets it; the app logs in with the email address and that password
/// and goes to the chats. Without a code the page asks for it ("Ik heb een code").
///
/// Someone who is signed in already does not choose a password: the code adds the company to
/// the account they have ("Bedrijf toevoegen"). Their password and sign-ins stay as they are.
///
/// A link's code does not stay in the address: the page takes it, and goes on at `/join`. And
/// someone who has to sign in first comes back here after it, with the code still filled in
/// (see [PendingInvite]).
///
/// The server is the one compiled into the app. The host in the link is only checked against
/// it: a link to another server is refused, never followed.
class JoinPage extends StatefulWidget {
  final String? code;

  /// The host of the link that opened the app, when it was a link.
  final String? linkHost;

  const JoinPage({this.code, this.linkHost, super.key});

  @override
  State<JoinPage> createState() => _JoinPageState();
}

class _Invite {
  final String name;
  final String email;
  final String org;
  final int minPassword;

  /// The chat the invite is for, when the server names it.
  final String chat;

  /// Whether the invited address has an account already: then no password is chosen.
  final bool hasAccount;

  const _Invite(
    this.name,
    this.email,
    this.org,
    this.minPassword,
    this.chat,
    this.hasAccount,
  );
}

class _JoinPageState extends State<JoinPage> {
  final _code = TextEditingController();
  final _password = TextEditingController();
  final _again = TextEditingController();

  _Invite? _invite;
  String? _error;
  bool _busy = false;
  bool _passwordSet = false;

  /// This page handed its code on (to the page without the code in its address, or to the
  /// sign-in): leaving it then does not forget the code.
  bool _handedOn = false;

  /// The host of the invite links, when it is not the homeserver. Filled in by
  /// webfish/apply.sh from WEBFISH_JOIN_HOST.
  static const _joinHost = '';

  /// The Matrix server of this app, e.g. `chat.example.org`.
  String get _homeserver {
    final preset = AppSettings.presetHomeserver.value;
    return preset.isNotEmpty ? preset : AppSettings.defaultHomeserver.value;
  }

  /// The host that hands out the invites: the join host, or else the homeserver.
  String get _server => _joinHost.isNotEmpty ? _joinHost : _homeserver;

  Uri _api(String path) => Uri.https(_server, path);

  static String _unreachable() => webfishText(
    'De chatserver is niet bereikbaar. Probeer het zo nog eens.',
    'The chat server cannot be reached. Please try again in a moment.',
  );

  /// The bare code out of what was typed or scanned: capitals and digits only.
  static String _clean(String input) =>
      input.toUpperCase().replaceAll(RegExp('[^A-Z0-9]'), '');

  @override
  void initState() {
    super.initState();
    final fromLink = _clean(widget.code ?? '');
    if (fromLink.isNotEmpty) {
      // An invite link. The code leaves the address, and the browser's history, straight away:
      // this page keeps it in memory and goes on at /join, which picks it up below.
      PendingInvite.keep(fromLink, host: widget.linkHost);
      _handedOn = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (kIsWeb) {
          // the entry with the code is replaced, not left behind for the back button
          SystemNavigator.routeInformationUpdated(
            uri: Uri(path: '/join'),
            replace: true,
          );
        }
        Router.neglect(context, () => context.go('/join'));
      });
      return;
    }
    final kept = PendingInvite.peek();
    final code = kept?.code ?? '';
    final host = kept?.host;
    if (host != null && host.isNotEmpty && host != _server) {
      _error = webfishText(
        'Deze uitnodiging is voor een andere server ($host).',
        'This invitation is for another server ($host).',
      );
    } else if (code.isNotEmpty) {
      _code.text = code;
      WidgetsBinding.instance.addPostFrameCallback((_) => _lookUp());
    }
  }

  @override
  void dispose() {
    if (!_handedOn) PendingInvite.clear();
    _code.dispose();
    _password.dispose();
    _again.dispose();
    super.dispose();
  }

  String _errorOf(http.Response response) {
    try {
      final body = jsonDecode(utf8.decode(response.bodyBytes));
      if (body is Map && body['error'] is String) return body['error'];
    } catch (_) {
      // not JSON
    }
    return webfishText(
      'Er ging iets mis (${response.statusCode}).',
      'Something went wrong (${response.statusCode}).',
    );
  }

  Future<void> _lookUp() async {
    final code = _clean(_code.text);
    if (code.length != 10) {
      setState(
        () => _error = webfishText(
          'De code heeft 10 tekens (XXXXX-XXXXX).',
          'The code has 10 characters (XXXXX-XXXXX).',
        ),
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      // in a header, so the code is in no access log
      // Signed in: the server also hears who asks, so that it can say at once when this code
      // is not for this account, before it shows whose invite it is.
      final token = Matrix.of(context).client.accessToken;
      final response = await http
          .get(
            _api('/api/chat/invite'),
            headers: {
              'X-Invite-Token': code,
              if (token != null) 'Authorization': 'Bearer $token',
            },
          )
          .timeout(const Duration(seconds: 20));
      if (response.statusCode != 200) {
        setState(() => _error = _errorOf(response));
        return;
      }
      final body = jsonDecode(utf8.decode(response.bodyBytes)) as Map;
      setState(
        () => _invite = _Invite(
          '${body['name'] ?? ''}',
          '${body['email'] ?? ''}',
          '${body['org'] ?? ''}',
          body['min_password'] is int ? body['min_password'] : 10,
          '${body['client'] ?? ''}',
          body['needs'] == 'sign-in',
        ),
      );
    } catch (e) {
      setState(() => _error = _unreachable());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _choosePassword() async {
    final invite = _invite;
    if (invite == null) return;
    final password = _password.text;
    if (password.length < invite.minPassword) {
      setState(
        () => _error = webfishText(
          'Kies een wachtwoord van minstens ${invite.minPassword} tekens.',
          'Choose a password of at least ${invite.minPassword} characters.',
        ),
      );
      return;
    }
    if (password != _again.text) {
      setState(
        () => _error = webfishText(
          'De twee wachtwoorden zijn niet gelijk.',
          'The two passwords are not the same.',
        ),
      );
      return;
    }
    final matrix = Matrix.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (!_passwordSet) {
        final response = await http
            .post(
              _api('/api/chat/invite'),
              headers: {
                'Content-Type': 'application/json',
                'X-Requested-With': 'webchat',
              },
              body: jsonEncode({
                'token': _clean(_code.text),
                'password': password,
              }),
            )
            .timeout(const Duration(seconds: 30));
        if (response.statusCode != 200) {
          setState(() => _error = _errorOf(response));
          return;
        }
        // the code is used up now: a retry of the login below must not send it again
        _passwordSet = true;
        PendingInvite.clear();
      }
      final client = await matrix.getLoginClient();
      await client.checkHomeserver(Uri.https(_homeserver, ''));
      await client.login(
        LoginType.mLoginPassword,
        identifier: AuthenticationThirdPartyIdentifier(
          medium: 'email',
          address: invite.email,
        ),
        password: password,
        initialDeviceDisplayName: PlatformInfos.appDisplayName,
      );
      if (mounted) context.go('/rooms');
      // This page may be gone by now (the app's own login listener also goes to the chat list).
      // A customer has one chat: open it, so nobody has to find it first.
      final only = await _onlyChat(client);
      if (only != null) FluffyChatApp.router.go('/rooms/$only');
    } on MatrixException catch (e) {
      setState(
        () => _error = webfishText(
          'Je wachtwoord is opgeslagen, maar inloggen lukte niet. ${webfishLoginError(e)}',
          'Your password is saved, but signing in failed. ${webfishLoginError(e)}',
        ),
      );
    } catch (e) {
      setState(
        () => _error = _passwordSet
            ? webfishText(
                'Je wachtwoord is opgeslagen, maar inloggen lukte niet. Probeer het opnieuw.',
                'Your password is saved, but signing in failed. Please try again.',
              )
            : _unreachable(),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Adds the company of the invite to the account this app is signed in with. The server gets
  /// the code and this app's own sign-in, and answers with the chat to open. No password is
  /// chosen, changed or sent.
  Future<void> _addToAccount() async {
    final client = Matrix.of(context).client;
    final token = client.accessToken;
    if (token == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final response = await http
          .post(
            _api('/api/chat/memberships/redeem'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $token',
            },
            body: jsonEncode({'code': _clean(_code.text)}),
          )
          .timeout(const Duration(seconds: 30));
      if (response.statusCode != 200) {
        setState(() => _error = _errorOf(response));
        return;
      }
      final body = jsonDecode(utf8.decode(response.bodyBytes));
      final room = body is Map && body['room'] is String
          ? body['room'] as String
          : null;
      // Wait until this app has JOINED the chat, not only heard of it: the server invites and
      // joins in one go, and a chat opened while it is still an invitation never loads its messages.
      bool joined() =>
          room != null &&
          client.getRoomById(room)?.membership == Membership.join;
      if (room != null && !joined()) {
        try {
          await client
              .waitForRoomInSync(room, join: true)
              .timeout(const Duration(seconds: 15));
        } catch (_) {
          // not here in time: the chat list shows it when it arrives
        }
      }
      if (!mounted) return;
      context.go(joined() ? '/rooms/$room' : '/rooms');
    } catch (e) {
      setState(() => _error = _unreachable());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// "Go to sign in": the code is kept, and the sign-in returns here with it.
  void _goSignIn() {
    PendingInvite.keep(_clean(_code.text));
    _handedOn = true;
    context.go('/');
  }

  /// The id of the person's chat when there is exactly one, after the first sync.
  Future<String?> _onlyChat(Client client) async {
    try {
      if (client.prevBatch == null) {
        await client.onSync.stream.first.timeout(const Duration(seconds: 15));
      }
    } catch (_) {
      // no sync in time: the chat list is fine
    }
    final chats = client.rooms.where((room) => !room.isSpace).toList();
    return chats.length == 1 ? chats.single.id : null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final invite = _invite;
    final error = _error;
    final signedIn = Matrix.of(context).client.isLogged();
    // the invited address has an account, and nobody is signed in: sign in first
    final signInFirst = invite != null && !signedIn && invite.hasAccount;
    final where = invite == null || invite.chat.isEmpty
        ? ''
        : webfishText(
            ' voor de chat van ${invite.chat}',
            ' to the chat of ${invite.chat}',
          );
    return LoginScaffold(
      appBar: AppBar(
        leading: BackButton(
          onPressed: _busy
              ? null
              : () => context.canPop()
                    ? context.pop()
                    : context.go(signedIn ? '/rooms' : '/'),
        ),
        title: Text(
          signedIn
              ? webfishText('Bedrijf toevoegen', 'Add a company')
              : invite == null
              ? webfishText('Ik heb een code', 'I have a code')
              : signInFirst
              ? webfishText('Log eerst in', 'Sign in first')
              : webfishText(
                  'Welkom, ${invite.name}',
                  'Welcome, ${invite.name}',
                ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          if (invite == null) ...[
            Text(
              webfishText(
                'Vul de code in die je hebt gekregen, of scan de QR-code met de camera van je telefoon.',
                'Enter the code you were given, or scan the QR code with your phone\'s camera.',
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _code,
              readOnly: _busy,
              autofocus: _code.text.isEmpty,
              autocorrect: false,
              textCapitalization: TextCapitalization.characters,
              textInputAction: TextInputAction.go,
              onSubmitted: (_) => _lookUp(),
              decoration: const InputDecoration(
                labelText: 'Code',
                hintText: 'XXXXX-XXXXX',
                prefixIcon: Icon(Icons.qr_code_2_outlined),
              ),
            ),
          ] else if (signedIn) ...[
            Text(
              webfishText(
                '${invite.org} nodigt je uit$where.',
                '${invite.org} invites you$where.',
              ),
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            Text(
              webfishText(
                'Voeg ${invite.org} toe aan het account waarmee je bent ingelogd. Je wachtwoord blijft zoals het is.',
                'Add ${invite.org} to the account you are signed in with. Your password stays as it is.',
              ),
            ),
          ] else if (signInFirst) ...[
            Text(
              webfishText(
                '${invite.org} nodigt je uit$where. Je hebt al een account met ${invite.email}.',
                '${invite.org} invites you$where. You already have an account with ${invite.email}.',
              ),
            ),
            const SizedBox(height: 12),
            Text(
              webfishText(
                'Log eerst in. Daarna kom je hier terug om ${invite.org} aan je account toe te voegen. Je hoeft geen nieuw wachtwoord te kiezen.',
                'Sign in first. After that you come back here to add ${invite.org} to your account. You do not need a new password.',
              ),
            ),
          ] else ...[
            Text(
              webfishText(
                'Kies een wachtwoord. Daarna log je in met ${invite.email} en dit wachtwoord.',
                'Choose a password. After that you sign in with ${invite.email} and this password.',
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _password,
              readOnly: _busy,
              autofocus: true,
              obscureText: true,
              autofillHints: const [AutofillHints.newPassword],
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(
                labelText: webfishText('Wachtwoord', 'Password'),
                helperText: webfishText(
                  'Minstens ${invite.minPassword} tekens',
                  'At least ${invite.minPassword} characters',
                ),
                prefixIcon: const Icon(Icons.lock_outlined),
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _again,
              readOnly: _busy,
              obscureText: true,
              autofillHints: const [AutofillHints.newPassword],
              textInputAction: TextInputAction.go,
              onSubmitted: (_) => _choosePassword(),
              decoration: InputDecoration(
                labelText: webfishText('Nog een keer', 'Once more'),
                prefixIcon: const Icon(Icons.lock_outlined),
              ),
            ),
          ],
          if (error != null) ...[
            const SizedBox(height: 16),
            Text(error, style: TextStyle(color: theme.colorScheme.error)),
          ],
          const SizedBox(height: 24),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: theme.colorScheme.primary,
              foregroundColor: theme.colorScheme.onPrimary,
            ),
            onPressed: _busy
                ? null
                : invite == null
                ? _lookUp
                : signedIn
                ? _addToAccount
                : signInFirst
                ? _goSignIn
                : _choosePassword,
            child: _busy
                ? const LinearProgressIndicator()
                : Text(
                    invite == null
                        ? webfishText('Verder', 'Continue')
                        : signedIn
                        ? webfishText(
                            'Toevoegen aan mijn account',
                            'Add to my account',
                          )
                        : signInFirst
                        ? webfishText('Naar inloggen', 'Go to sign in')
                        : webfishText(
                            'Wachtwoord opslaan en naar de chat',
                            'Save password and go to the chat',
                          ),
                  ),
          ),
        ],
      ),
    );
  }
}
