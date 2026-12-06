import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hotshare/core/storage/storage_helper.dart';
import 'package:hotshare/core/updater/update_manifest.dart';
import 'package:hotshare/core/updater/updater_config.dart';

void main() {
  group('UpdaterConfig Host Pinning', () {
    test('allows HTTPS on pinned GitHub hosts', () {
      expect(
        UpdaterConfig.isAllowedUrl(
          'https://github.com/justinnonso05/hotshare/releases/latest/download/version.json',
        ),
        isTrue,
      );
      expect(
        UpdaterConfig.isAllowedUrl(
          'https://objects.githubusercontent.com/github-production-release-asset-123/app.apk',
        ),
        isTrue,
      );
    });

    test('rejects HTTP and untrusted hosts', () {
      expect(
        UpdaterConfig.isAllowedUrl(
          'http://github.com/justinnonso05/hotshare/releases/latest/download/version.json',
        ),
        isFalse,
      );
      expect(
        UpdaterConfig.isAllowedUrl('https://evil.example.com/version.json'),
        isFalse,
      );
    });
  });

  group('UpdateManifest & Ed25519 Verification', () {
    test('verifies valid Ed25519 signature and rejects tampered manifest', () async {
      final algo = Ed25519();
      final keyPair = await algo.newKeyPair();
      final pubKey = await keyPair.extractPublicKey();
      final pubB64 = base64Encode(pubKey.bytes);

      const jsonStr =
          '{"version":"1.2.0","build":12,"minSupported":"1.0.0","releasedAt":"2026-12-06","notes":["Updater"]}';
      final bytes = utf8.encode(jsonStr);
      final sig = await algo.sign(bytes, keyPair: keyPair);
      final sigB64 = base64Encode(sig.bytes);

      expect(
        await UpdateManifest.verifySignature(
          manifestBytes: bytes,
          signatureBase64: sigB64,
          publicKeyBase64: pubB64,
        ),
        isTrue,
      );

      final tampered = utf8.encode(
        '{"version":"1.2.0","build":99,"minSupported":"1.0.0","releasedAt":"2026-12-06","notes":["Updater"]}',
      );
      expect(
        await UpdateManifest.verifySignature(
          manifestBytes: tampered,
          signatureBase64: sigB64,
          publicKeyBase64: pubB64,
        ),
        isFalse,
      );
    });

    test('compares build numbers and minSupported versions accurately', () {
      const manifest = UpdateManifest(
        version: '1.2.0',
        build: 12,
        minSupported: '1.1.0',
        releasedAt: '2026-12-06',
        notes: ['New'],
      );

      expect(manifest.isNewerThan(11), isTrue);
      expect(manifest.isNewerThan(12), isFalse);
      expect(manifest.isNewerThan(13), isFalse);

      expect(manifest.isMandatoryFor('1.0.0'), isTrue);
      expect(manifest.isMandatoryFor('1.1.0'), isFalse);
      expect(manifest.isMandatoryFor('1.2.0'), isFalse);
    });
  });

  group('Isolate expandPaths', () {
    test('expands multiple files cleanly in background isolate', () async {
      final dir = Directory.systemTemp.createTempSync('hotshare_expand_test');
      try {
        final f1 = File('${dir.path}${Platform.pathSeparator}video1.mp4')
          ..writeAsBytesSync([1, 2, 3, 4]);
        final f2 = File('${dir.path}${Platform.pathSeparator}video2.mp4')
          ..writeAsBytesSync([5, 6, 7, 8, 9]);

        final payloads = await expandPaths([f1.path, f2.path]);
        expect(payloads.length, equals(2));
        expect(payloads[0].relativePath, equals('video1.mp4'));
        expect(payloads[0].size, equals(4));
        expect(payloads[1].relativePath, equals('video2.mp4'));
        expect(payloads[1].size, equals(5));
      } finally {
        dir.deleteSync(recursive: true);
      }
    });
  });
}
