import 'dart:convert';
import 'package:cryptography/cryptography.dart';

import 'updater_config.dart';

class PlatformUpdateAsset {
  final String url;
  final String sha256;
  final int size;

  const PlatformUpdateAsset({
    required this.url,
    required this.sha256,
    required this.size,
  });

  factory PlatformUpdateAsset.fromJson(Map<String, dynamic> json) {
    return PlatformUpdateAsset(
      url: (json['url'] as String?) ?? '',
      sha256: ((json['sha256'] as String?) ?? '').toLowerCase().trim(),
      size: (json['size'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toJson() => {
        'url': url,
        'sha256': sha256,
        'size': size,
      };
}

class UpdateManifest {
  final String version;
  final int build;
  final String minSupported;
  final String releasedAt;
  final List<String> notes;
  final PlatformUpdateAsset? android;
  final PlatformUpdateAsset? windows;

  const UpdateManifest({
    required this.version,
    required this.build,
    required this.minSupported,
    required this.releasedAt,
    required this.notes,
    this.android,
    this.windows,
  });

  factory UpdateManifest.fromJson(Map<String, dynamic> json) {
    return UpdateManifest(
      version: (json['version'] as String?) ?? '0.0.0',
      build: (json['build'] as num?)?.toInt() ?? 0,
      minSupported: (json['minSupported'] as String?) ?? '0.0.0',
      releasedAt: (json['releasedAt'] as String?) ?? '',
      notes: (json['notes'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      android: json['android'] is Map<String, dynamic>
          ? PlatformUpdateAsset.fromJson(json['android'] as Map<String, dynamic>)
          : null,
      windows: json['windows'] is Map<String, dynamic>
          ? PlatformUpdateAsset.fromJson(json['windows'] as Map<String, dynamic>)
          : null,
    );
  }

  bool isNewerThan(int installedBuild) => build > installedBuild;

  /// Returns true if [installedVersion] is strictly below [minSupported].
  bool isMandatoryFor(String installedVersion) {
    return _compareSemVer(installedVersion, minSupported) < 0;
  }

  static int _compareSemVer(String a, String b) {
    final pa = a.split('+').first.split('.').map((s) => int.tryParse(s) ?? 0).toList();
    final pb = b.split('+').first.split('.').map((s) => int.tryParse(s) ?? 0).toList();
    final len = pa.length > pb.length ? pa.length : pb.length;
    for (int i = 0; i < len; i++) {
      final va = i < pa.length ? pa[i] : 0;
      final vb = i < pb.length ? pb[i] : 0;
      if (va != vb) return va.compareTo(vb);
    }
    return 0;
  }

  /// Verifies the Ed25519 signature over raw [manifestBytes].
  static Future<bool> verifySignature({
    required List<int> manifestBytes,
    required String signatureBase64,
    String? publicKeyBase64,
  }) async {
    try {
      final pubBytes = base64Decode(
        (publicKeyBase64 ?? UpdaterConfig.ed25519PublicKeyBase64).trim(),
      );
      final sigBytes = base64Decode(signatureBase64.trim());
      if (pubBytes.length != 32 || sigBytes.length != 64) {
        return false;
      }

      final algo = Ed25519();
      final publicKey = SimplePublicKey(pubBytes, type: KeyPairType.ed25519);
      return await algo.verify(
        manifestBytes,
        signature: Signature(sigBytes, publicKey: publicKey),
      );
    } catch (_) {
      return false;
    }
  }
}
