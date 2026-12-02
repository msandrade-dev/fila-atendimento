import 'package:url_launcher/url_launcher.dart';

abstract interface class MeetingLinkLauncher {
  Future<bool> open(Uri uri);
}

class UrlLauncherMeetingLinkLauncher implements MeetingLinkLauncher {
  @override
  Future<bool> open(Uri uri) {
    return launchUrl(uri, mode: LaunchMode.externalApplication);
  }
}
