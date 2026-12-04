import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// A2-07 — founder decision 2026-12-04, Option A: Android's own backup and
/// transfer facilities carry none of THIRTY's local data off the device
/// (cloud backup and restore, device-to-device transfer, cross-platform
/// transfer), Free or Premium alike.
///
/// These guards pin the repository configuration only. They do not prove
/// what a signed release does on a device; that is verified separately
/// (tracker release gate, A2-07).
void main() {
  const main = 'android/app/src/main';
  const manifestPath = '$main/AndroidManifest.xml';
  const rulesPath = '$main/res/xml/data_extraction_rules.xml';
  const legacyPath = '$main/res/xml/backup_rules.xml';

  /// Every storage domain Android's backup rules recognise
  /// (android.app.backup.FullBackup, API 36.1; the Auto Backup guide).
  const allDomains = {
    'root',
    'file',
    'database',
    'sharedpref',
    'external',
    'device_root',
    'device_file',
    'device_database',
    'device_sharedpref',
  };

  String read(String path) => File(path).readAsStringSync();
  String stripComments(String xml) =>
      xml.replaceAll(RegExp(r'<!--.*?-->', dotAll: true), '');

  /// The opening `<application ...>` tag of the main manifest.
  String applicationTag() {
    final tags = RegExp(
      r'<application\b[^>]*>',
    ).allMatches(stripComments(read(manifestPath))).toList();
    expect(tags, hasLength(1));
    return tags.single.group(0)!;
  }

  String? attribute(String tag, String name) =>
      RegExp('$name="([^"]*)"').firstMatch(tag)?.group(1);

  /// The element names directly inside [section] (self-closing children).
  List<String> childTags(String section) => [
    for (final m in RegExp(r'<([a-zA-Z-]+)\b[^>]*/>').allMatches(section))
      m.group(0)!,
  ];

  /// Asserts that [body] holds exactly one whole-domain `<exclude>` per
  /// storage domain, and nothing else.
  void expectExcludesEveryDomain(String body, String where) {
    final children = childTags(body);
    expect(
      children.every((c) => c.startsWith('<exclude ')),
      isTrue,
      reason: '$where: only <exclude> elements are allowed: $children',
    );
    final domains = <String>[];
    for (final c in children) {
      expect(attribute(c, 'path'), '.', reason: '$where: $c');
      expect(
        RegExp(r'\b[a-zA-Z:]+="').allMatches(c).length,
        2,
        reason: '$where: domain and path only: $c',
      );
      domains.add(attribute(c, 'domain')!);
    }
    expect(domains.toSet(), allDomains, reason: where);
    expect(domains, hasLength(allDomains.length), reason: where);
  }

  /// The body of the single `<name ...>...</name>` element in [xml].
  String section(String xml, String name) {
    final matches = RegExp(
      '<$name\\b([^>]*)>(.*?)</$name>',
      dotAll: true,
    ).allMatches(xml).toList();
    expect(matches, hasLength(1), reason: '<$name> must appear exactly once');
    return matches.single.group(2)!;
  }

  test('1. android:allowBackup stays false', () {
    expect(attribute(applicationTag(), 'android:allowBackup'), 'false');
  });

  test('2. the manifest references the data-extraction rules resource, '
      'which exists', () {
    expect(
      attribute(applicationTag(), 'android:dataExtractionRules'),
      '@xml/data_extraction_rules',
    );
    expect(File(rulesPath).existsSync(), isTrue);
    final rules = stripComments(read(rulesPath));
    expect(
      RegExp(r'^\s*(<\?xml[^>]*\?>)?\s*<data-extraction-rules>').hasMatch(rules),
      isTrue,
      reason: 'root element must be <data-extraction-rules>',
    );
  });

  test('3. both Android 12+ sections exist, each exactly once', () {
    final rules = stripComments(read(rulesPath));
    section(rules, 'cloud-backup');
    section(rules, 'device-transfer');
  });

  test('4. every storage domain is excluded whole from cloud backup, '
      'device-to-device transfer and cross-platform transfer', () {
    final rules = stripComments(read(rulesPath));
    expectExcludesEveryDomain(section(rules, 'cloud-backup'), 'cloud-backup');
    expectExcludesEveryDomain(
      section(rules, 'device-transfer'),
      'device-transfer',
    );
    expectExcludesEveryDomain(
      section(rules, 'cross-platform-transfer'),
      'cross-platform-transfer',
    );
    final crossPlatform = RegExp(
      r'<cross-platform-transfer\b([^>]*)>',
    ).firstMatch(rules)!.group(1)!;
    expect(crossPlatform.trim(), 'platform="ios"');
    // The sections carry no transport conditions.
    expect(rules, isNot(contains('disableIfNoEncryptionCapabilities')));
    // No other top-level section and nothing outside the three sections.
    final outside = rules
        .replaceAll(
          RegExp(
            r'<(cloud-backup|device-transfer|cross-platform-transfer)\b.*?</\1>',
            dotAll: true,
          ),
          '',
        )
        .replaceAll(RegExp(r'<\?xml[^>]*\?>'), '')
        .replaceAll(RegExp(r'</?data-extraction-rules>'), '')
        .trim();
    expect(outside, isEmpty);
  });

  test('5. the legacy (Android 11 and earlier) rules are referenced and '
      'exclude every domain', () {
    expect(
      attribute(applicationTag(), 'android:fullBackupContent'),
      '@xml/backup_rules',
    );
    final legacy = stripComments(read(legacyPath));
    expectExcludesEveryDomain(
      section(legacy, 'full-backup-content'),
      'full-backup-content',
    );
  });

  test('6. no include rule, platform match or transport flag anywhere', () {
    for (final path in [rulesPath, legacyPath]) {
      final xml = stripComments(read(path));
      expect(xml, isNot(contains('<include')), reason: path);
      expect(xml, isNot(contains('platform-specific-params')), reason: path);
      expect(xml, isNot(contains('bundleId')), reason: path);
      expect(xml, isNot(contains('teamId')), reason: path);
      expect(xml, isNot(contains('requireFlags')), reason: path);
      expect(xml, isNot(contains('requiredFlags')), reason: path);
    }
    // Only these two backup rule files exist.
    final xmlDir = Directory('$main/res/xml');
    expect(
      xmlDir
          .listSync()
          .map((e) => e.path.replaceAll(r'\', '/').split('/').last)
          .toSet(),
      {'data_extraction_rules.xml', 'backup_rules.xml'},
    );
  });

  test('6b. no backup agent or other platform backup hook is declared', () {
    final tag = applicationTag();
    expect(attribute(tag, 'android:backupAgent'), isNull);
    expect(attribute(tag, 'android:fullBackupOnly'), isNull);
    expect(attribute(tag, 'android:restoreAnyVersion'), isNull);
    expect(attribute(tag, 'android:backupInForeground'), isNull);
    for (final f in Directory('$main/kotlin').listSync(recursive: true)) {
      if (f is! File) continue;
      final src = f.readAsStringSync();
      expect(src, isNot(contains('BackupAgent')), reason: f.path);
      expect(src, isNot(contains('BackupManager')), reason: f.path);
    }
  });

  test('6c. the manifest no longer claims allowBackup=false alone stops '
      'device-to-device transfer', () {
    final manifest = read(manifestPath);
    expect(
      manifest,
      isNot(contains('also disables Android 12\'s separate device-to-device')),
    );
    expect(manifest, isNot(contains('no XML backup/data-extraction rules')));
  });

  test('7. debug and profile manifests cannot weaken the main '
      'configuration when merged', () {
    // Only the main, debug and profile source sets exist; there is no
    // release-only overlay.
    final sourceSets =
        Directory('android/app/src')
            .listSync()
            .whereType<Directory>()
            .map((d) => d.path.replaceAll(r'\', '/').split('/').last)
            .toSet();
    expect(sourceSets, {'main', 'debug', 'profile'});
    for (final variant in ['debug', 'profile']) {
      final dir = 'android/app/src/$variant';
      final manifest = stripComments(read('$dir/AndroidManifest.xml'));
      expect(manifest, isNot(contains('<application')), reason: variant);
      expect(manifest, isNot(contains('tools:')), reason: variant);
      expect(manifest, isNot(contains('Backup')), reason: variant);
      expect(manifest, isNot(contains('dataExtraction')), reason: variant);
      // No variant resource overlay that could replace the rule files.
      expect(Directory('$dir/res').existsSync(), isFalse, reason: variant);
    }
    // The main manifest itself asks the merger to drop nothing.
    expect(stripComments(read(manifestPath)), isNot(contains('tools:')));
    // Gradle does not redirect source sets or resources.
    final gradle = read('android/app/build.gradle.kts');
    expect(gradle, isNot(contains('sourceSets')));
    expect(gradle, isNot(contains('manifestPlaceholders')));
    expect(gradle, isNot(contains('res.srcDirs')));
  });

  test('8. the configuration adds no permission', () {
    Set<String> permissions(String path) => {
      for (final m in RegExp(
        r'<uses-permission\b[^>]*android:name="([^"]+)"',
      ).allMatches(stripComments(read(path))))
        m.group(1)!,
    };
    expect(permissions(manifestPath), {
      'com.android.vending.BILLING',
      'android.permission.POST_NOTIFICATIONS',
      'android.permission.VIBRATE',
      'android.permission.RECEIVE_BOOT_COMPLETED',
      'android.permission.SCHEDULE_EXACT_ALARM',
      'android.permission.FOREGROUND_SERVICE',
      'android.permission.FOREGROUND_SERVICE_MEDIA_PLAYBACK',
      'android.permission.WAKE_LOCK',
    });
    for (final variant in ['debug', 'profile']) {
      expect(
        permissions('android/app/src/$variant/AndroidManifest.xml'),
        {'android.permission.INTERNET'},
        reason: variant,
      );
    }
    for (final path in [rulesPath, legacyPath]) {
      expect(read(path), isNot(contains('permission')), reason: path);
    }
  });
}
