// SPDX-FileCopyrightText: 2026 Webfish
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:flutter/widgets.dart';

/// Replaces FluffyChat's update notifier (webfish/apply.sh copies this file over upstream's).
///
/// Upstream shows a "version installed, thanks to your support" dialog with a donation link and its
/// changelog after every update, and on Windows checks FluffyChat's releases for a newer installer.
/// Neither belongs in this app: an update comes from the app store, and its notes are ours.
/// The methods stay, doing nothing, so that the chat list's calls to them still compile.
abstract class UpdateNotifier {
  static Future<void> showUpdateAvailableBanner(BuildContext context) async {}

  static Future<void> showUpdateDialog(BuildContext context) async {}
}
