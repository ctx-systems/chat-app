import 'package:fluffychat/widgets/avatar.dart';
import 'package:fluffychat/widgets/matrix.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:url_launcher/url_launcher_string.dart';

import '../pages/join/join_page.dart';

/// A company someone was invited by, as their chats describe it.
///
/// The chat server writes the state event [CompanyCard.profileEvent] into
/// every chat of a company: `id`, `name`, `about`, `logo` (mxc), `website`,
/// the `client`'s name and sometimes a `subject`.
/// Chats with the same `id` are one company. People of different chats share
/// no room, so the company is never a room of its own for a client.
class Company {
  final String id, name, about, website;
  final Uri? logo;

  /// For a chat's title (lib/utils/webfish_title.dart): the client this chat
  /// is with, and what the chat is about when the company gave it a subject.
  final String client, subject;
  const Company(
    this.id,
    this.name,
    this.about,
    this.website,
    this.logo, {
    this.client = '',
    this.subject = '',
  });

  static Company? of(Room room) {
    final content = room.getState(CompanyCard.profileEvent)?.content;
    final id = content?.tryGet<String>('id') ?? '';
    if (content == null || id.isEmpty) return null;
    String field(String key) => content.tryGet<String>(key)?.trim() ?? '';
    final logo = Uri.tryParse(field('logo'));
    return Company(
      id,
      field('name'),
      field('about'),
      field('website'),
      logo != null && logo.isScheme('mxc') ? logo : null,
      client: field('client'),
      subject: field('subject'),
    );
  }
}

/// The companies above the chats.
///
/// - in no company: nothing
/// - in one: a small bar with its logo, name and text; all chats below
/// - in several: a grid to choose from and nothing else; a chosen company
///   shows its bar and only its own chats, with a way back to the grid
class CompanyCard extends StatelessWidget {
  /// The chosen company's id (the chat list's "active space"), or null.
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

  /// What is chosen for the chats that belong to no company.
  static const String others = '-';

  /// Joining one more company with its code or QR code: the invite screen, signed in.
  static String get addLabel =>
      webfishText('Bedrijf toevoegen', 'Add a company');

  static Iterable<Room> _chats(Client client) => client.rooms.where(
    (room) => !room.isSpace && room.membership == Membership.join,
  );

  static List<Company> companies(Client client) {
    final byId = <String, Company>{};
    for (final room in _chats(client)) {
      final company = Company.of(room);
      if (company != null) byId.putIfAbsent(company.id, () => company);
    }
    return byId.values.toList()..sort((a, b) => a.name.compareTo(b.name));
  }

  /// Whether the grid is on screen: several companies and none chosen.
  static bool onGrid(Client client, String? chosen) =>
      companies(client).length > 1 && chosen == null;

  /// Whether a room belongs in the chat list right now. A search looks in
  /// every chat, whatever is chosen: from the grid nothing is chosen yet.
  static bool shows(
    Room room,
    Client client,
    String? chosen, {
    bool searching = false,
  }) {
    if (room.isSpace) return false; // a company is never a row
    if (searching) return true;
    if (companies(client).length < 2) return true;
    if (chosen == null) return false; // the grid: choose first
    final id = Company.of(room)?.id;
    return chosen == others ? id == null : id == chosen;
  }

  static int _unread(Client client, String? companyId) =>
      _chats(client)
          .where((room) => Company.of(room)?.id == companyId)
          .fold(0, (sum, room) => sum + room.notificationCount);

  @override
  Widget build(BuildContext context) {
    final client = Matrix.of(context).client;
    final all = CompanyCard.companies(client);
    if (all.isEmpty) return const _AddRow();
    if (all.length == 1) return _Bar(all.single, canAdd: true);

    final chosen = this.chosen;
    if (chosen != null) {
      final company = all.where((c) => c.id == chosen).firstOrNull;
      return _Bar(company, onBack: onBack);
    }

    final hasOthers = _chats(client).any((room) => Company.of(room) == null);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      child: GridView.extent(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        maxCrossAxisExtent: 120,
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
        children: [
          for (final c in all)
            _Tile(
              onTap: () => onChoose(c.id),
              unread: CompanyCard._unread(client, c.id),
              label: c.name,
              child: Avatar(mxContent: c.logo, name: c.name, size: 44),
            ),
          if (hasOthers)
            _Tile(
              onTap: () => onChoose(CompanyCard.others),
              unread: CompanyCard._unread(client, null),
              label: webfishText('Andere chats', 'Other chats'),
              child: const CircleAvatar(
                radius: 22,
                child: Icon(Icons.forum_outlined, size: 22),
              ),
            ),
          _Tile(
            onTap: () => context.go('/join'),
            label: CompanyCard.addLabel,
            child: const CircleAvatar(
              radius: 22,
              child: Icon(Icons.add_outlined, size: 22),
            ),
          ),
        ],
      ),
    );
  }
}

/// One line of company: logo, name, a line or two of its text, its website.
/// With [onBack]: the way back to the grid in front. Without a company: the
/// chats that belong to none.
class _Bar extends StatelessWidget {
  final Company? company;
  final VoidCallback? onBack;

  /// With one company there is no grid: the button to add another is on its bar.
  final bool canAdd;
  const _Bar(this.company, {this.onBack, this.canAdd = false});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final company = this.company;
    final onBack = this.onBack;
    final name = company?.name ?? webfishText('Andere chats', 'Other chats');
    final about = company?.about ?? '';
    final website = Uri.tryParse(company?.website ?? '');
    final hasWebsite =
        website != null &&
        (website.isScheme('https') || website.isScheme('http'));

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
      child: Material(
        color: theme.colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: EdgeInsets.fromLTRB(onBack == null ? 12 : 0, 8, 4, 8),
          child: Row(
            children: [
              if (onBack != null)
                IconButton(
                  tooltip: webfishText('Alle bedrijven', 'All companies'),
                  onPressed: onBack,
                  icon: const Icon(Icons.arrow_back_outlined),
                ),
              if (company != null) ...[
                Avatar(mxContent: company.logo, name: name, size: 36),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      name,
                      style: theme.textTheme.titleMedium,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (about.isNotEmpty)
                      Text(
                        about,
                        style: theme.textTheme.bodySmall,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                  ],
                ),
              ),
              if (hasWebsite)
                IconButton(
                  tooltip: website.host.replaceFirst(RegExp(r'^www\.'), ''),
                  onPressed: () => launchUrlString(website.toString()),
                  icon: const Icon(Icons.language_outlined),
                )
              else if (!canAdd)
                const SizedBox(width: 8),
              if (canAdd)
                IconButton(
                  tooltip: CompanyCard.addLabel,
                  onPressed: () => context.go('/join'),
                  icon: const Icon(Icons.add_business_outlined),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// No company yet (or no longer): only the way to add one.
class _AddRow extends StatelessWidget {
  const _AddRow();

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
      child: TextButton.icon(
        onPressed: () => context.go('/join'),
        icon: const Icon(Icons.add_business_outlined),
        label: Text(CompanyCard.addLabel),
      ),
    ),
  );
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
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.hardEdge,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Badge(
                isLabelVisible: unread > 0,
                label: Text('$unread'),
                child: child,
              ),
              const SizedBox(height: 6),
              Text(
                label,
                style: theme.textTheme.labelMedium,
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
