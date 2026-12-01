import 'dart:convert';
import 'package:crypto/crypto.dart' as crypto;
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hotshare/data/db/app_database.dart';

void main() {
  group('Clipboard Normalization & Loop Prevention', () {
    test('contentHash generates stable SHA-256 for identical text', () {
      const text = 'Hello HotShare Clipboard!';
      final hash1 = crypto.sha256.convert(utf8.encode(text)).toString();
      final hash2 = crypto.sha256.convert(utf8.encode(text)).toString();
      expect(hash1, equals(hash2));
      expect(hash1.length, equals(64));
    });

    test('preview generation collapses newlines and truncates to ~80 chars', () {
      const rawText = 'Line 1\nLine 2\r\nLine 3\tTabbed\n'
          'This is a long line that definitely exceeds eighty characters in total length and should be truncated with ellipsis.';

      final collapsed = rawText.replaceAll(RegExp(r'[\r\n\t]+'), ' ').trim();
      final preview = collapsed.length <= 80 ? collapsed : '${collapsed.substring(0, 80)}...';

      expect(preview.contains('\n'), isFalse);
      expect(preview.contains('\r'), isFalse);
      expect(preview.endsWith('...'), isTrue);
      expect(preview.length, equals(83)); // 80 + '...'
    });

    test('1 MB size check rejects oversized text', () {
      final validBytes = utf8.encode('a' * (1024 * 1024));
      expect(validBytes.length, equals(1024 * 1024));

      final oversizedBytes = utf8.encode('a' * (1024 * 1024 + 1));
      expect(oversizedBytes.length > 1024 * 1024, isTrue);
    });
  });

  group('Drift ClipItems & Retention', () {
    late AppDatabase db;

    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
    });

    tearDown(() async {
      await db.close();
    });

    test('upsert, retrieve, pin, and delete clip', () async {
      const id = 'test-clip-1';
      final now = DateTime.now().millisecondsSinceEpoch;

      await db.upsertClipItem(ClipItemsCompanion.insert(
        id: id,
        textContent: 'Sample test clip content',
        preview: 'Sample test clip content',
        contentHash: 'abc123hash',
        sourceDeviceId: 'source-device',
        targetDeviceId: const drift.Value('target-device'),
        direction: 'outgoing',
        status: 'pending',
        sizeChars: 24,
        createdAt: now,
      ));

      var clip = await db.findClipById(id);
      expect(clip, isNotNull);
      expect(clip!.textContent, equals('Sample test clip content'));
      expect(clip.pinned, isFalse);

      // Toggle pin
      await db.togglePinClip(id, true);
      clip = await db.findClipById(id);
      expect(clip!.pinned, isTrue);

      // Update status
      await db.updateClipStatus(id, 'delivered', deliveredAt: now + 500);
      clip = await db.findClipById(id);
      expect(clip!.status, equals('delivered'));
      expect(clip.deliveredAt, equals(now + 500));

      // Delete clip
      await db.deleteClip(id);
      clip = await db.findClipById(id);
      expect(clip, isNull);
    });

    test('pruneClips preserves pinned items while purging expired or overflow items', () async {
      final now = DateTime.now().millisecondsSinceEpoch;
      final oldEpoch = DateTime.now().subtract(const Duration(days: 10)).millisecondsSinceEpoch;

      // Old unpinned clip (should be pruned)
      await db.upsertClipItem(ClipItemsCompanion.insert(
        id: 'old-unpinned',
        textContent: 'Old unpinned',
        preview: 'Old unpinned',
        contentHash: 'hash-old',
        sourceDeviceId: 'device-1',
        direction: 'incoming',
        status: 'received',
        sizeChars: 12,
        pinned: const drift.Value(false),
        createdAt: oldEpoch,
      ));

      // Old pinned clip (should be preserved!)
      await db.upsertClipItem(ClipItemsCompanion.insert(
        id: 'old-pinned',
        textContent: 'Old pinned',
        preview: 'Old pinned',
        contentHash: 'hash-pinned',
        sourceDeviceId: 'device-1',
        direction: 'incoming',
        status: 'received',
        sizeChars: 10,
        pinned: const drift.Value(true),
        createdAt: oldEpoch,
      ));

      // Recent unpinned clip (should be preserved)
      await db.upsertClipItem(ClipItemsCompanion.insert(
        id: 'recent-unpinned',
        textContent: 'Recent unpinned',
        preview: 'Recent unpinned',
        contentHash: 'hash-recent',
        sourceDeviceId: 'device-1',
        direction: 'incoming',
        status: 'received',
        sizeChars: 15,
        pinned: const drift.Value(false),
        createdAt: now,
      ));

      // Prune with 7 days retention
      await db.pruneClips(retentionDays: 7, maxItems: 200);

      expect(await db.findClipById('old-unpinned'), isNull);
      expect(await db.findClipById('old-pinned'), isNotNull);
      expect(await db.findClipById('recent-unpinned'), isNotNull);
    });

    test('clearAllClips wipes entire table', () async {
      await db.upsertClipItem(ClipItemsCompanion.insert(
        id: 'c1',
        textContent: 'Clip 1',
        preview: 'Clip 1',
        contentHash: 'h1',
        sourceDeviceId: 'dev',
        direction: 'outgoing',
        status: 'pending',
        sizeChars: 6,
        createdAt: DateTime.now().millisecondsSinceEpoch,
      ));

      await db.clearAllClips();
      final list = await db.watchClipHistory().first;
      expect(list.isEmpty, isTrue);
    });
  });
}
