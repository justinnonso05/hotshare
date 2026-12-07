import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

part 'app_database.g.dart';

class Devices extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get platform => text()();
  BlobColumn get publicKey => blob()();
  DateTimeColumn get pairedAt => dateTime()();
  DateTimeColumn get lastSeenAt => dateTime().nullable()();
  TextColumn get lastKnownHost => text().nullable()();
  BoolColumn get autoAccept => boolean().withDefault(const Constant(true))();
  BoolColumn get revoked => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

class Transfers extends Table {
  TextColumn get id => text()();
  TextColumn get peerId => text()();
  TextColumn get direction => text()(); // 'in' or 'out'
  TextColumn get name => text()();
  IntColumn get size => integer()();
  TextColumn get mime => text().nullable()();
  TextColumn get kind => text()(); // 'image', 'video', 'audio', 'document', 'archive', 'other'
  TextColumn get status => text()(); // 'queued', 'transferring', 'done', 'failed', 'cancelled', 'declined'
  IntColumn get bytesDone => integer()();
  TextColumn get localPath => text().nullable()();
  TextColumn get thumbPath => text().nullable()();
  TextColumn get sha256 => text().nullable()();
  DateTimeColumn get startedAt => dateTime()();
  DateTimeColumn get finishedAt => dateTime().nullable()();
  IntColumn get avgBytesPerSec => integer().nullable()();
  TextColumn get error => text().nullable()();
  TextColumn get batchId => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

class ClipItems extends Table {
  TextColumn get id => text()();
  TextColumn get textContent => text().named('text')();
  TextColumn get preview => text()();
  TextColumn get contentHash => text()();
  TextColumn get sourceDeviceId => text()();
  TextColumn get targetDeviceId => text().nullable()();
  TextColumn get direction => text()(); // 'outgoing' or 'incoming'
  TextColumn get status => text()(); // 'pending', 'sent', 'delivered', 'failed'
  IntColumn get sizeChars => integer()();
  BoolColumn get pinned => boolean().withDefault(const Constant(false))();
  BoolColumn get sensitive => boolean().withDefault(const Constant(false))();
  IntColumn get createdAt => integer()(); // epoch ms
  IntColumn get deliveredAt => integer().nullable()(); // epoch ms

  @override
  Set<Column> get primaryKey => {id};
}

@DriftDatabase(tables: [Devices, Transfers, ClipItems])
class AppDatabase extends _$AppDatabase {
  static AppDatabase? _instance;

  factory AppDatabase([QueryExecutor? executor]) {
    if (executor != null) return AppDatabase._internal(executor);
    return _instance ??= AppDatabase._internal(_openConnection());
  }

  AppDatabase._internal(super.executor);

  @override
  Future<void> close() {
    if (identical(this, _instance)) {
      _instance = null;
    }
    return super.close();
  }

  @override
  int get schemaVersion => 3;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) async {
          await m.createAll();
          await customStatement('CREATE INDEX IF NOT EXISTS clip_items_created_at ON clip_items (created_at);');
          await customStatement('CREATE INDEX IF NOT EXISTS clip_items_content_hash ON clip_items (content_hash);');
        },
        onUpgrade: (m, from, to) async {
          if (from < 2) {
            await m.createTable(transfers);
          }
          if (from < 3) {
            await m.createTable(clipItems);
            await customStatement('CREATE INDEX IF NOT EXISTS clip_items_created_at ON clip_items (created_at);');
            await customStatement('CREATE INDEX IF NOT EXISTS clip_items_content_hash ON clip_items (content_hash);');
          }
        },
      );

  static QueryExecutor _openConnection() {
    return driftDatabase(name: 'hotshare_db');
  }

  // Device Queries
  Stream<List<Device>> watchActiveDevices() {
    return (select(devices)..where((tbl) => tbl.revoked.equals(false))).watch();
  }

  Future<Device?> findDeviceById(String id) {
    return (select(devices)..where((tbl) => tbl.id.equals(id))).getSingleOrNull();
  }

  Future<void> upsertDevice(DevicesCompanion device) {
    return into(devices).insertOnConflictUpdate(device);
  }

  Future<void> updateLastSeen(String id, String host) {
    return (update(devices)..where((tbl) => tbl.id.equals(id))).write(
      DevicesCompanion(
        lastSeenAt: Value(DateTime.now()),
        lastKnownHost: Value(host),
      ),
    );
  }

  Future<void> updateDeviceName(String id, String name) {
    return (update(devices)..where((tbl) => tbl.id.equals(id))).write(
      DevicesCompanion(
        name: Value(name),
      ),
    );
  }

  Future<void> revokeDevice(String id) {
    return (update(devices)..where((tbl) => tbl.id.equals(id))).write(
      const DevicesCompanion(
        revoked: Value(true),
      ),
    );
  }

  // Transfer Queries
  Stream<List<Transfer>> watchTransferHistory() {
    return (select(transfers)
          ..orderBy([(t) => OrderingTerm.desc(t.startedAt)]))
        .watch();
  }

  Future<void> insertTransfer(TransfersCompanion transfer) {
    return into(transfers).insertOnConflictUpdate(transfer);
  }

  Future<void> updateTransferProgress(String id, int bytesDone, int avgSpeed) {
    return (update(transfers)..where((tbl) => tbl.id.equals(id))).write(
      TransfersCompanion(
        bytesDone: Value(bytesDone),
        avgBytesPerSec: Value(avgSpeed),
      ),
    );
  }

  Future<void> completeTransfer(
    String id, {
    required String status,
    String? localPath,
    String? error,
    int? avgSpeed,
  }) {
    return (update(transfers)..where((tbl) => tbl.id.equals(id))).write(
      TransfersCompanion(
        status: Value(status),
        localPath: Value(localPath),
        error: Value(error),
        finishedAt: Value(DateTime.now()),
        avgBytesPerSec: Value(avgSpeed),
      ),
    );
  }

  Future<int> purgeOldTransfers(DateTime cutoff) {
    return (delete(transfers)..where((tbl) => tbl.startedAt.isSmallerThanValue(cutoff))).go();
  }

  Future<int> deleteTransfer(String id) {
    return (delete(transfers)..where((tbl) => tbl.id.equals(id))).go();
  }

  Future<int> clearAllTransfers() {
    return delete(transfers).go();
  }

  // Clip Queries
  Stream<List<ClipItem>> watchClipHistory() {
    return (select(clipItems)
          ..orderBy([
            (c) => OrderingTerm.desc(c.pinned),
            (c) => OrderingTerm.desc(c.createdAt),
          ]))
        .watch();
  }

  Future<ClipItem?> findClipById(String id) {
    return (select(clipItems)..where((tbl) => tbl.id.equals(id))).getSingleOrNull();
  }

  Future<ClipItem?> findRecentClipByHash(String hash, int minCreatedAt) {
    return (select(clipItems)
          ..where((tbl) => tbl.contentHash.equals(hash) & tbl.createdAt.isBiggerOrEqualValue(minCreatedAt))
          ..orderBy([(c) => OrderingTerm.desc(c.createdAt)])
          ..limit(1))
        .getSingleOrNull();
  }

  Future<List<ClipItem>> getPendingClips({int limit = 20}) {
    return (select(clipItems)
          ..where((tbl) => tbl.status.equals('pending') & tbl.direction.equals('outgoing'))
          ..orderBy([(c) => OrderingTerm.asc(c.createdAt)])
          ..limit(limit))
        .get();
  }

  Future<void> upsertClipItem(ClipItemsCompanion item) {
    return into(clipItems).insertOnConflictUpdate(item);
  }

  Future<void> updateClipStatus(String id, String status, {int? deliveredAt}) {
    return (update(clipItems)..where((tbl) => tbl.id.equals(id))).write(
      ClipItemsCompanion(
        status: Value(status),
        deliveredAt: deliveredAt != null ? Value(deliveredAt) : const Value.absent(),
      ),
    );
  }

  Future<void> updateClipTimestamp(String id, int newCreatedAt) {
    return (update(clipItems)..where((tbl) => tbl.id.equals(id))).write(
      ClipItemsCompanion(
        createdAt: Value(newCreatedAt),
      ),
    );
  }

  Future<void> togglePinClip(String id, bool pinned) {
    return (update(clipItems)..where((tbl) => tbl.id.equals(id))).write(
      ClipItemsCompanion(
        pinned: Value(pinned),
      ),
    );
  }

  Future<int> deleteClip(String id) {
    return (delete(clipItems)..where((tbl) => tbl.id.equals(id))).go();
  }

  Future<void> pruneClips({required int retentionDays, required int maxItems}) async {
    // 1. Time-based retention pruning (unpinned only)
    // retentionDays: -1 = forever, 0 = don't keep, > 0 = days
    if (retentionDays == 0) {
      // Don't keep unpinned clips
      await (delete(clipItems)..where((tbl) => tbl.pinned.equals(false))).go();
    } else if (retentionDays > 0) {
      final cutoff = DateTime.now().subtract(Duration(days: retentionDays)).millisecondsSinceEpoch;
      await (delete(clipItems)
            ..where((tbl) => tbl.pinned.equals(false) & tbl.createdAt.isSmallerThanValue(cutoff)))
          .go();
    }

    // 2. Count-based pruning (unpinned only)
    if (maxItems > 0) {
      final unpinnedClips = await (select(clipItems)
            ..where((tbl) => tbl.pinned.equals(false))
            ..orderBy([(c) => OrderingTerm.desc(c.createdAt)]))
          .get();

      if (unpinnedClips.length > maxItems) {
        final toDelete = unpinnedClips.sublist(maxItems);
        final idsToDelete = toDelete.map((c) => c.id).toList();
        await (delete(clipItems)..where((tbl) => tbl.id.isIn(idsToDelete))).go();
      }
    }
  }

  Future<int> clearAllClips() {
    return delete(clipItems).go();
  }
}
