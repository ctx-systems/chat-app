import 'package:fluffychat/widgets/company_card.dart';
import 'package:matrix/matrix.dart';

/// A chat's title, which depends on who looks at it.
///
/// A chat of a company (it carries the company's details, see [Company]):
/// - its subject, when the company gave it one ("Website", "Webshop");
/// - otherwise the company's name for someone of the client, and the
///   client's name for the company's staff. Staff are the people in the
///   company's own room (the space with the company's id); a client never is.
///
/// Any other chat keeps its own name. webfish/apply.sh puts this in place of
/// every `getLocalizedDisplayname` call in the app.
extension WebfishTitle on Room {
  String webfishTitle([
    MatrixLocalizations i18n = const MatrixDefaultLocalizations(),
  ]) {
    final company = Company.of(this);
    if (company == null) return getLocalizedDisplayname(i18n);
    if (company.subject.isNotEmpty) return company.subject;
    final staff = client.getRoomById(company.id)?.membership == Membership.join;
    final title = staff ? company.client : company.name;
    return title.isNotEmpty ? title : getLocalizedDisplayname(i18n);
  }
}
