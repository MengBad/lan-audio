enum QuickIssueCode {
  discovery('DISCOVERY'),
  connection('CONNECTION'),
  audio('AUDIO'),
  startup('STARTUP'),
  other('OTHER');

  const QuickIssueCode(this.id);
  final String id;
}

/// Displays app-owned metadata. The native bridge constructs the GitHub URL
/// and accepts only the selected category, never a URL or report contents.
class QuickIssueReport {
  QuickIssueReport({
    required String appVersion,
    required String osVersion,
  }) : appVersion = _appPattern.hasMatch(appVersion) ? appVersion : 'Unknown',
       osVersion = _osPattern.hasMatch(osVersion) ? osVersion : 'Android';

  static final _appPattern = RegExp(
    r'^v?[0-9]{1,4}\.[0-9]{1,4}\.[0-9]{1,4}(?:-rc\.[0-9]{1,4})?$',
  );
  static final _osPattern = RegExp(
    r'^Android(?: [0-9]{1,3}(?:\.[0-9]{1,3}){0,2} \(API [0-9]{1,3}\)| API [0-9]{1,3})$',
  );

  final String appVersion;
  final String osVersion;
}
