/// Configuration and security pins for the HotShare In-App Updater.
abstract final class UpdaterConfig {
  /// Build-time store flavor (`direct` by default, `play` for Play Store / MSIX).
  static const String storeFlavor =
      String.fromEnvironment('STORE', defaultValue: 'direct');

  static bool get isStoreBuild => storeFlavor.toLowerCase() == 'play' || storeFlavor.toLowerCase() == 'msix';

  static const String owner = 'justinnonso05';
  static const String repo = 'hotshare';

  static const String releasePageUrl =
      'https://github.com/$owner/$repo/releases/latest';

  static const String stableManifestUrl =
      'https://github.com/$owner/$repo/releases/latest/download/version.json';

  static const String betaManifestUrl =
      'https://github.com/$owner/$repo/releases/latest/download/version-beta.json';

  /// Base64-encoded Ed25519 public key used to verify version.json.sig.
  static const String ed25519PublicKeyBase64 =
      'O+4tUI7nJ2nlpiHyCtX5jy+dEhMcBB6+xVInfOapuQE=';

  /// Pinned HTTPS hosts allowed for manifest and installer downloads
  /// (GitHub Releases + official GitHub Release CDN).
  static const Set<String> pinnedHosts = {
    'github.com',
    'objects.githubusercontent.com',
    'release-assets.githubusercontent.com',
    'github-releases.githubusercontent.com',
  };

  /// Validates that [rawUrl] uses HTTPS and points only to a pinned host.
  static bool isAllowedUrl(String rawUrl) {
    final uri = Uri.tryParse(rawUrl);
    if (uri == null) return false;
    if (uri.scheme.toLowerCase() != 'https') return false;
    final host = uri.host.toLowerCase();
    return pinnedHosts.contains(host);
  }
}
