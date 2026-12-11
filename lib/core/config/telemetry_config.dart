/// The usage-data configuration of a build (P1 Option A, `10_…` §1 I-2), and
/// the **exact** authorization of the endpoints that may ever receive a
/// usage-data credential (I-2 mandate §6, H1-4).
///
/// Nothing here reads a file, the network or the legacy Supabase project's
/// configuration. A build without every value, or with a value that fails
/// validation, is *unconfigured*: the usage-data gate stays closed (E-14).
/// There is no default endpoint and no placeholder that could turn sharing
/// on.
///
/// Not imported by the app in I-2: the core it configures is unreachable
/// until I-5.
library;

/// The endpoints explicitly approved to receive usage-data credentials, as
/// exact canonical strings.
///
/// **Empty.** The dedicated EU project has not been provisioned, so no
/// endpoint is approved, and every build fails closed. Adding the first
/// entry is a later, separately authorized configuration step (I-2 mandate
/// §6 H1-4); the legacy project is never approved. An endpoint, once
/// approved, stays listed after a later change of endpoint, so erasures
/// addressed to it can still be sent (`02_…` §3.6).
const approvedUsageEndpoints = <String>{};

/// The one shape a usage endpoint may have: an `https` Edge Function URL of
/// one Supabase project — `<ref>` is its 20-character lowercase reference —
/// written exactly, with no user-info, port, query, fragment, trailing
/// slash, percent-encoding, upper case or other path. Shape alone is never
/// authorization: [UsageEndpointAuthorization] decides.
final usageEndpointPattern = RegExp(
  r'^https://[a-z0-9]{20}\.supabase\.co/functions/v1/usage$',
);

/// The routes of the `usage` function this client calls (`03_…` §6.1).
enum UsageRoute {
  register('register'),
  events('events'),
  erase('erase'),
  access('access');

  const UsageRoute(this.segment);

  /// The route's last URL segment.
  final String segment;
}

/// A usage endpoint that matched [usageEndpointPattern] exactly. Its
/// [value] is the canonical string; credentials are bound to it.
final class UsageEndpoint {
  const UsageEndpoint._(this.value);

  final String value;

  /// [raw] as an endpoint, or `null` unless it is exactly canonical.
  static UsageEndpoint? parse(Object? raw) {
    if (raw is! String || !usageEndpointPattern.hasMatch(raw)) return null;
    final uri = Uri.tryParse(raw);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.userInfo.isNotEmpty ||
        uri.hasPort ||
        uri.hasQuery ||
        uri.hasFragment ||
        uri.path != '/functions/v1/usage' ||
        uri.toString() != raw) {
      return null;
    }
    return UsageEndpoint._(raw);
  }

  /// The URL of [route] under this endpoint.
  Uri routeUri(UsageRoute route) => Uri.parse('$value/${route.segment}');

  @override
  bool operator ==(Object other) =>
      other is UsageEndpoint && other.value == value;

  @override
  int get hashCode => value.hashCode;

  @override
  String toString() => 'UsageEndpoint(<redacted>)';
}

/// The exact set of endpoints that may receive credentials. Syntax is not
/// authorization: an endpoint is authorized only if it is canonical **and**
/// listed. A persisted endpoint is untrusted until it is checked here
/// (H1-4).
final class UsageEndpointAuthorization {
  UsageEndpointAuthorization(Iterable<String> approved)
    : _approved = {
        for (final raw in approved)
          if (UsageEndpoint.parse(raw) case final endpoint?) endpoint.value,
      };

  /// The production authorization: [approvedUsageEndpoints] — empty today.
  factory UsageEndpointAuthorization.production() =>
      UsageEndpointAuthorization(approvedUsageEndpoints);

  final Set<String> _approved;

  bool get isEmpty => _approved.isEmpty;

  /// [raw], if it is a canonical endpoint that is explicitly approved.
  UsageEndpoint? authorize(Object? raw) {
    final endpoint = UsageEndpoint.parse(raw);
    if (endpoint == null || !_approved.contains(endpoint.value)) return null;
    return endpoint;
  }
}

/// `THIRTY_BUILD_CHANNEL`'s two values.
enum TelemetryBuildChannel {
  closedTest('closed_test'),
  production('production');

  const TelemetryBuildChannel(this.wire);
  final String wire;

  static TelemetryBuildChannel? parse(Object? raw) {
    for (final c in values) {
      if (c.wire == raw) return c;
    }
    return null;
  }
}

/// Why a configuration value was refused. Never the value itself.
enum TelemetryConfigIssue {
  endpointMissing,
  endpointMalformed,
  endpointNotApproved,
  channelMissing,
  channelInvalid,
  policyUrlMissing,
  policyUrlInvalid,
  contactMissing,
  contactInvalid,
}

/// Markers of a value that is not real yet (`11_…` I-05).
const _placeholderMarkers = [
  'example.',
  'localhost',
  'todo',
  '[p2',
  'pending',
  'placeholder',
  'xxx',
  'changeme',
];

bool _looksPlaceholder(String value) {
  final lower = value.toLowerCase();
  return _placeholderMarkers.any(lower.contains);
}

final _emailContact = RegExp(
  r'^[A-Za-z0-9._%+-]{1,64}@[A-Za-z0-9-]{1,63}(\.[A-Za-z0-9-]{1,63})+$',
);

bool _validHttpsUrl(String raw) {
  if (raw.length > 512 || raw.trim() != raw) return false;
  final uri = Uri.tryParse(raw);
  return uri != null &&
      uri.scheme == 'https' &&
      uri.host.isNotEmpty &&
      uri.userInfo.isEmpty &&
      !uri.hasFragment &&
      !_looksPlaceholder(raw);
}

bool _validContact(String raw) {
  if (raw.length > 254 || raw.trim() != raw) return false;
  if (_looksPlaceholder(raw)) return false;
  return _emailContact.hasMatch(raw) || _validHttpsUrl(raw);
}

/// A build's validated usage-data configuration. Parsing never throws: a bad
/// value only leaves the build unconfigured, and normal use of the app is
/// untouched.
final class TelemetryConfig {
  const TelemetryConfig._({
    required this.endpoint,
    required this.channel,
    required this.privacyPolicyUrl,
    required this.privacyContact,
    required this.authorization,
    required this.issues,
  });

  /// Validates the four raw values against [authorization].
  factory TelemetryConfig.parse({
    required String url,
    required String channel,
    required String privacyPolicyUrl,
    required String privacyContact,
    required UsageEndpointAuthorization authorization,
  }) {
    final issues = <TelemetryConfigIssue>[];
    UsageEndpoint? endpoint;
    if (url.isEmpty) {
      issues.add(TelemetryConfigIssue.endpointMissing);
    } else if (UsageEndpoint.parse(url) == null) {
      issues.add(TelemetryConfigIssue.endpointMalformed);
    } else {
      endpoint = authorization.authorize(url);
      if (endpoint == null) {
        issues.add(TelemetryConfigIssue.endpointNotApproved);
      }
    }
    TelemetryBuildChannel? buildChannel;
    if (channel.isEmpty) {
      issues.add(TelemetryConfigIssue.channelMissing);
    } else {
      buildChannel = TelemetryBuildChannel.parse(channel);
      if (buildChannel == null) issues.add(TelemetryConfigIssue.channelInvalid);
    }
    String? policy;
    if (privacyPolicyUrl.isEmpty) {
      issues.add(TelemetryConfigIssue.policyUrlMissing);
    } else if (_validHttpsUrl(privacyPolicyUrl)) {
      policy = privacyPolicyUrl;
    } else {
      issues.add(TelemetryConfigIssue.policyUrlInvalid);
    }
    String? contact;
    if (privacyContact.isEmpty) {
      issues.add(TelemetryConfigIssue.contactMissing);
    } else if (_validContact(privacyContact)) {
      contact = privacyContact;
    } else {
      issues.add(TelemetryConfigIssue.contactInvalid);
    }
    return TelemetryConfig._(
      endpoint: endpoint,
      channel: buildChannel,
      privacyPolicyUrl: policy,
      privacyContact: contact,
      authorization: authorization,
      issues: List.unmodifiable(issues),
    );
  }

  /// This build's configuration, from its four `--dart-define` values
  /// (`10_…` §1) and the production authorization. With today's empty
  /// authorization it is always unconfigured.
  factory TelemetryConfig.fromEnvironment() => TelemetryConfig.parse(
    url: const String.fromEnvironment('THIRTY_TELEMETRY_URL'),
    channel: const String.fromEnvironment('THIRTY_BUILD_CHANNEL'),
    privacyPolicyUrl: const String.fromEnvironment('THIRTY_PRIVACY_POLICY_URL'),
    privacyContact: const String.fromEnvironment('THIRTY_PRIVACY_CONTACT'),
    authorization: UsageEndpointAuthorization.production(),
  );

  /// The current endpoint, only if canonical and approved.
  final UsageEndpoint? endpoint;
  final TelemetryBuildChannel? channel;
  final String? privacyPolicyUrl;
  final String? privacyContact;

  /// The exact endpoints that may receive credentials — the current one and
  /// any earlier approved one, for erasures still addressed to it.
  final UsageEndpointAuthorization authorization;
  final List<TelemetryConfigIssue> issues;

  /// Whether every value is present and valid. Only then may the gate ever
  /// open (`02_…` §4.1).
  bool get isConfigured => issues.isEmpty;
}
