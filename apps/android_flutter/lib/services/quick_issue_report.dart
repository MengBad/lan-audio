enum QuickIssueCode {
  discovery('DISCOVERY'),
  connection('CONNECTION'),
  audio('AUDIO'),
  startup('STARTUP'),
  other('OTHER');

  const QuickIssueCode(this.id);
  final String id;
}

/// Only these reviewed fields go into the URL. Free-form details are entered
/// by the user on GitHub, not retained in app state or URL history.
class QuickIssueReport {
  QuickIssueReport({
    required String appVersion,
    required String osVersion,
    required this.code,
  }) : appVersion = _appPattern.hasMatch(appVersion) ? appVersion : 'Unknown',
       osVersion = _osPattern.hasMatch(osVersion) ? osVersion : 'Android';

  static const side = 'Android receiver';
  static final _appPattern = RegExp(
    r'^v?[0-9]{1,4}\.[0-9]{1,4}\.[0-9]{1,4}(?:-rc\.[0-9]{1,4})?$',
  );
  static final _osPattern = RegExp(
    r'^Android(?: [0-9]{1,3}(?:\.[0-9]{1,3}){0,2} \(API [0-9]{1,3}\)| API [0-9]{1,3})$',
  );

  final String appVersion;
  final String osVersion;
  final QuickIssueCode code;

  Uri get uri => Uri.https('github.com', '/MengBad/lan-audio/issues/new', {
    'template': 'quick-report.yml',
    'title': '[Android receiver] ${code.id}',
    'receiver-sender': side,
    'app-version': appVersion,
    'os-version': osVersion,
    'error-code': code.id,
  });
}
