import 'dart:convert';
import 'dart:io';
import 'package:cryptography/cryptography.dart';

/// Signs a version.json (or version-beta.json) manifest file using the local
/// Ed25519 private key in ~/.hotshare/updater_private.key.
///
/// Usage: dart run scripts/sign_manifest.dart <path-to-version.json>
Future<void> main(List<String> args) async {
  if (args.isEmpty) {
    stderr.writeln('Usage: dart run scripts/sign_manifest.dart <manifest_path>');
    exit(1);
  }

  final manifestFile = File(args.first);
  if (!manifestFile.existsSync()) {
    stderr.writeln('Manifest file not found: ${manifestFile.path}');
    exit(1);
  }

  final home = Platform.environment['USERPROFILE'] ?? Platform.environment['HOME'] ?? '.';
  final privFile = File('$home${Platform.pathSeparator}.hotshare${Platform.pathSeparator}updater_private.key');
  if (!privFile.existsSync()) {
    stderr.writeln('Private key not found at ${privFile.path}. Run: dart run scripts/keygen.dart');
    exit(1);
  }

  final seed = base64Decode(privFile.readAsStringSync().trim());
  final algo = Ed25519();
  final keyPair = await algo.newKeyPairFromSeed(seed);

  final payloadBytes = manifestFile.readAsBytesSync();
  final signature = await algo.sign(payloadBytes, keyPair: keyPair);

  final sigFile = File('${manifestFile.path}.sig');
  sigFile.writeAsStringSync(base64Encode(signature.bytes));
  stdout.writeln('Signed ${manifestFile.path} -> ${sigFile.path}');
}
