import 'package:fluffychat/pages/join/join_page.dart';
import 'package:fluffychat/widgets/avatar.dart';
import 'package:fluffychat/widgets/matrix.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:url_launcher/url_launcher_string.dart';

/// The companies someone was invited by, above their chats.
///
/// A company is a space the chat server makes: its name, picture and topic
/// are the company's name, logo and free text; phone, email and website are
/// in the state event [CompanyCard.profileEvent]. The chats of the company
/// are the space's children.
///
/// - in no company: nothing
/// - in one: its card, and all chats below
/// - in several: a grid to choose from; a chosen company shows its card and
///   only its own chats, with a way back to the grid
class CompanyCard extends StatelessWidget {
  /// The chosen company (the chat list's active space), or null.
  final String? chosen;
  final void Function(String companyId) onChoose;
  final VoidCallback onBack;

  // Not const where it is used: it reads the rooms, so it must be built again when they change.
  const CompanyCard({
    required this.chosen,
    required this.onChoose,
    required this.onBack,
    super.key,
  });

  static const String profileEvent = 'systems.ctx.company';

  static List<Room> companies(Client client) => client.rooms
      .where((room) => room.isSpace && room.membership == Membership.join)
      .toList();

  static bool _has(Room company, Room room) =>
      company.spaceChildren.any((child) => child.roomId == room.id);

  /// Whether a room belongs in the chat list right now.
  static bool shows(Room room, Client client, String? chosen) {
    if (room.isSpace) return false; // a company is the card, never a row
    final all = companies(client);
    if (all.length < 2) return true;
    final company = all.where((c) => c.id == chosen).firstOrNull;
    // on the grid: only the chats that belong to no company
    if (company == null) return !all.any((c) => _has(c, room));
    return _has(company, room);
  }

  /// Whether the grid is on screen: several companies and none chosen.
  static bool onGrid(Client client, String? chosen) {
    final all = companies(client);
    return all.length > 1 && !all.any((c) => c.id == chosen);
  }

  static int _unread(Room company, Client client) => client.rooms
      .where((room) => !room.isSpace && _has(company, room))
      .fold(0, (sum, room) => sum + room.notificationCount);

  @override
  Widget build(BuildContext context) {
    final client = Matrix.of(context).client;
    final all = CompanyCard.companies(client);
    if (all.isEmpty) return const SizedBox.shrink();
    if (all.length == 1) return _Company(all.single);

    final company = all.where((c) => c.id == chosen).firstOrNull;
    if (company != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 4),
            child: TextButton.icon(
              onPressed: onBack,
              icon: const Icon(Icons.arrow_back_outlined),
              label: Text(webfishText('Alle bedrijven', 'All companies')),
            ),
          ),
          _Company(company),
        ],
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      child: GridView.extent(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        maxCrossAxisExtent: 180,
        mainAxisSpacing: 12,
        crossAxisSpacing: 12,
        children: [
          for (final c in all)
            _Tile(
              onTap: () => onChoose(c.id),
              unread: CompanyCard._unread(c, client),
              label: c.getLocalizedDisplayname(),
              child: Avatar(
                mxContent: c.avatar,
                name: c.getLocalizedDisplayname(),
                size: 64,
              ),
            ),
          _Tile(
            // Until the server can add a company to an existing account, this is the
            // same code screen as for a new person.
            onTap: () => context.push('/join'),
            label: webfishText('Bedrijf toevoegen', 'Add a company'),
            child: const CircleAvatar(
              radius: 32,
              child: Icon(Icons.add_outlined, size: 32),
            ),
          ),
        ],
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  final VoidCallback onTap;
  final String label;
  final Widget child;
  final int unread;
  const _Tile({
    required this.onTap,
    required this.label,
    required this.child,
    this.unread = 0,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.hardEdge,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Badge(
                isLabelVisible: unread > 0,
                label: Text('$unread'),
                child: child,
              ),
              const SizedBox(height: 12),
              Text(
                label,
                style: theme.textTheme.titleMedium,
                maxLines: 2,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Company extends StatelessWidget {
  final Room company;
  const _Company(this.company);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final name = company.getLocalizedDisplayname();
    final about = company.topic.trim();
    final profile = company.getState(CompanyCard.profileEvent)?.content;
    String field(String key) => profile?.tryGet<String>(key)?.trim() ?? '';
    final phone = field('phone');
    final email = field('email');
    final website = field('website');
    final web = Uri.tryParse(website);
    final isWeb = web != null && (web.isScheme('https') || web.isScheme('http'));

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      child: Material(
        color: theme.colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Avatar(mxContent: company.avatar, name: name, size: 56),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Text(
                      name,
                      style: theme.textTheme.titleLarge,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              if (about.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(about, style: theme.textTheme.bodyMedium),
              ],
              if (phone.isNotEmpty || email.isNotEmpty || isWeb) ...[
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    if (phone.isNotEmpty)
                      _Contact(
                        Icons.call_outlined,
                        phone,
                        'tel:${phone.replaceAll(RegExp(r'[^0-9+]'), '')}',
                      ),
                    if (email.isNotEmpty)
                      _Contact(Icons.mail_outlined, email, 'mailto:$email'),
                    if (isWeb)
                      _Contact(
                        Icons.language_outlined,
                        web.host.replaceFirst(RegExp(r'^www\.'), ''),
                        website,
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _Contact extends StatelessWidget {
  final IconData icon;
  final String label;
  final String url;
  const _Contact(this.icon, this.label, this.url);

  @override
  Widget build(BuildContext context) => ActionChip(
    avatar: Icon(icon, size: 18),
    label: Text(label),
    onPressed: () => launchUrlString(url),
  );
}
