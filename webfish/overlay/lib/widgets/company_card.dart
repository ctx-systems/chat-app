import 'package:fluffychat/widgets/avatar.dart';
import 'package:fluffychat/widgets/matrix.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:url_launcher/url_launcher_string.dart';

/// The companies someone was invited by, above their chats.
///
/// A company is a space the chat server makes: its name, picture and topic
/// are the company's name, logo and free text; phone, email and website are
/// in the state event [CompanyCard.profileEvent]. The chats of the company
/// are the space's children. Shows nothing for someone who is in no space.
class CompanyCard extends StatelessWidget {
  // Not const where it is used: it reads the rooms, so it must be built again when they change.
  const CompanyCard({super.key});

  static const String profileEvent = 'systems.ctx.company';

  static List<Room> companies(Client client) => client.rooms
      .where((room) => room.isSpace && room.membership == Membership.join)
      .toList();

  @override
  Widget build(BuildContext context) {
    final companies = CompanyCard.companies(Matrix.of(context).client);
    if (companies.isEmpty) return const SizedBox.shrink();
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [for (final company in companies) _Company(company)],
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
