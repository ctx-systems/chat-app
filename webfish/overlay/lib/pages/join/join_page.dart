// SPDX-FileCopyrightText: 2026 Webfish
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:fluffychat/widgets/fluffy_chat_app.dart';
import 'package:fluffychat/widgets/layouts/login_scaffold.dart';
import 'package:fluffychat/widgets/matrix.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// An invite by code or QR code.
///
/// The QR code holds `https://<chat host>/join/<code>`. With Android App Links the phone opens
/// that address in this app, on this page, with the code filled in. The person chooses a
/// password; the chat server sets it; the app logs in with the email address and that password
/// and goes to the chats. Without a code the page asks for it ("Ik heb een code").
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

  const _Invite(this.name, this.email, this.org, this.minPassword);
}

class _JoinPageState extends State<JoinPage> {
  final _code = TextEditingController();
  final _password = TextEditingController();
  final _again = TextEditingController();

  _Invite? _invite;
  String? _error;
  bool _busy = false;
  bool _passwordSet = false;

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

  /// The bare code out of what was typed or scanned: capitals and digits only.
  static String _clean(String input) =>
      input.toUpperCase().replaceAll(RegExp('[^A-Z0-9]'), '');

  @override
  void initState() {
    super.initState();
    final code = _clean(widget.code ?? '');
    final host = widget.linkHost;
    if (host != null && host.isNotEmpty && host != _server) {
      _error = 'Deze uitnodiging is voor een andere server ($host).';
    } else if (code.isNotEmpty) {
      _code.text = code;
      WidgetsBinding.instance.addPostFrameCallback((_) => _lookUp());
    }
  }

  @override
  void dispose() {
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
    return 'Er ging iets mis (${response.statusCode}).';
  }

  Future<void> _lookUp() async {
    final code = _clean(_code.text);
    if (code.length != 10) {
      setState(() => _error = 'De code heeft 10 tekens (XXXXX-XXXXX).');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      // in a header, so the code is in no access log
      final response = await http
          .get(_api('/api/chat/invite'), headers: {'X-Invite-Token': code})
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
        ),
      );
    } catch (e) {
      setState(
        () => _error =
            'De chatserver is niet bereikbaar. Probeer het zo nog eens.',
      );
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
        () => _error =
            'Kies een wachtwoord van minstens ${invite.minPassword} tekens.',
      );
      return;
    }
    if (password != _again.text) {
      setState(() => _error = 'De twee wachtwoorden zijn niet gelijk.');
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
        () => _error =
            'Je wachtwoord is opgeslagen, maar inloggen lukte niet: ${e.errorMessage}',
      );
    } catch (e) {
      setState(
        () => _error = _passwordSet
            ? 'Je wachtwoord is opgeslagen, maar inloggen lukte niet. Probeer het opnieuw.'
            : 'De chatserver is niet bereikbaar. Probeer het zo nog eens.',
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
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
    return LoginScaffold(
      appBar: AppBar(
        leading: BackButton(
          onPressed: _busy
              ? null
              : () => context.canPop() ? context.pop() : context.go('/'),
        ),
        title: Text(
          invite == null ? 'Ik heb een code' : 'Welkom, ${invite.name}',
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          if (invite == null) ...[
            const Text(
              'Vul de code in die je hebt gekregen, of scan de QR-code met de camera van je telefoon.',
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _code,
              readOnly: _busy,
              autofocus: (widget.code ?? '').isEmpty,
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
          ] else ...[
            Text(
              'Kies een wachtwoord. Daarna log je in met ${invite.email} en dit wachtwoord.',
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
                labelText: 'Wachtwoord',
                helperText: 'Minstens ${invite.minPassword} tekens',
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
              decoration: const InputDecoration(
                labelText: 'Nog een keer',
                prefixIcon: Icon(Icons.lock_outlined),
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
                : (invite == null ? _lookUp : _choosePassword),
            child: _busy
                ? const LinearProgressIndicator()
                : Text(
                    invite == null
                        ? 'Verder'
                        : 'Wachtwoord opslaan en naar de chat',
                  ),
          ),
        ],
      ),
    );
  }
}
