import 'dart:convert';
import 'dart:io';
import 'package:cryptography/cryptography.dart';

/// Generates a persistent Ed25519 keypair for signing HotShare release manifests.
/// Private key is saved outside the repository at:
///   %USERPROFILE%\.hotshare\updater_private.key (or ~/.hotshare/updater_private.key)
Future<void> main() async {
  final home = Platform.environment['USERPROFILE'] ?? Platform.environment['HOME'] ?? '.';
  final keyDir = Directory('$home${Platform.pathSeparator}.hotshare');
  if (!keyDir.existsSync()) {
    keyDir.createSync(recursive: true);
  }

  final privFile = File('${keyDir.path}${Platform.pathSeparator}updater_private.key');
  final algo = Ed25519();

  SimpleKeyPair keyPair;
  if (privFile.existsSync()) {
    final seedB64 = privFile.readAsStringSync().trim();
    final seed = base64Decode(seedB64);
    keyPair = await algo.newKeyPairFromSeed(seed);
    stdout.writeln('Loaded existing private key from ${privFile.path}');
  } else {
    keyPair = await algo.newKeyPair();
    final seed = await keyPair.extractPrivateKeyBytes();
    privFile.writeAsStringSync(base64Encode(seed));
    stdout.writeln('Generated NEW private key at ${privFile.path}');
    stdout.writeln('KEEP THIS FILE SAFE AND NEVER COMMIT IT TO GIT.');
  }

  final pub = await keyPair.extractPublicKey();
  final pubB64 = base64Encode(pub.bytes);
  stdout.writeln('Public Key (Base64): $pubB64');
}
