import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' show Variable;
import '../storage/sqlite/ventio_drift_database.dart';
import '../storage/sqlite/sqlite_migration_manager.dart';
import 'app_logging_service.dart';

class SqlEditorResult {
  const SqlEditorResult({
    required this.statement,
    required this.isQuery,
    required this.rows,
    required this.message,
    this.affectedTables = const <String>{},
    this.affectedScalarKeys = const <String>{},
  });

  final String statement;
  final bool isQuery;
  final List<Map<String, Object?>> rows;
  final String message;
  /// Verified SQLite write targets (including trigger and cascade targets).
  final Set<String> affectedTables;
  /// Scalar values changed relative to the durable preimage.
  final Set<String> affectedScalarKeys;
}

/// Immutable actor/target metadata captured by the authorized editor before
/// executing a guarded write. Do not look up mutable UI state after commit.
class SqlEditorAuditContext {
  const SqlEditorAuditContext({
    required this.entityId,
    required this.userId,
    required this.userName,
    required this.storeId,
    required this.branchId,
    required this.deviceId,
  });

  final String entityId;
  final String userId;
  final String userName;
  final String storeId;
  final String branchId;
  final String deviceId;
}

class DatabaseSqlEditorService {
  DatabaseSqlEditorService._();

  static const int defaultLimit = 200;
  static const int maxResultRows = 500;

  static const List<String> blockedKeywords = <String>[
    'drop',
    'alter',
    'attach',
    'detach',
    'vacuum',
    'reindex',
    'pragma writable_schema',
    'pragma journal_mode',
    'pragma synchronous',
  ];

  static bool get isAvailable => SqliteMigrationManager.database != null;

  static List<String> splitStatements(String script) {
    final statements = <String>[];
    final buffer = StringBuffer();
    var inSingleQuote = false;
    var inDoubleQuote = false;
    var inLineComment = false;
    var inBlockComment = false;

    for (var i = 0; i < script.length; i++) {
      final char = script[i];
      final next = i + 1 < script.length ? script[i + 1] : '';

      if (inLineComment) {
        buffer.write(char);
        if (char == '\n') inLineComment = false;
        continue;
      }
      if (inBlockComment) {
        buffer.write(char);
        if (char == '*' && next == '/') {
          buffer.write(next);
          i++;
          inBlockComment = false;
        }
        continue;
      }

      if (!inSingleQuote && !inDoubleQuote && char == '-' && next == '-') {
        buffer.write(char);
        buffer.write(next);
        i++;
        inLineComment = true;
        continue;
      }
      if (!inSingleQuote && !inDoubleQuote && char == '/' && next == '*') {
        buffer.write(char);
        buffer.write(next);
        i++;
        inBlockComment = true;
        continue;
      }

      if (char == "'" && !inDoubleQuote) {
        buffer.write(char);
        if (inSingleQuote && next == "'") {
          buffer.write(next);
          i++;
        } else {
          inSingleQuote = !inSingleQuote;
        }
        continue;
      }
      if (char == '"' && !inSingleQuote) {
        buffer.write(char);
        inDoubleQuote = !inDoubleQuote;
        continue;
      }

      if (char == ';' && !inSingleQuote && !inDoubleQuote) {
        final statement = buffer.toString().trim();
        if (statement.isNotEmpty) statements.add(statement);
        buffer.clear();
        continue;
      }
      buffer.write(char);
    }

    final tail = buffer.toString().trim();
    if (tail.isNotEmpty) statements.add(tail);
    return statements;
  }

  static String? validateStatement(String statement,
      {required bool allowWrites}) {
    final normalized = _normalizedSql(statement);
    if (normalized.isEmpty) return 'SQL statement is empty.';

    for (final keyword in blockedKeywords) {
      if (_containsKeyword(normalized, keyword)) {
        return 'Blocked command: $keyword';
      }
    }

    if (statement.toLowerCase().contains(_receipts)) return 'Protected SQL receipt storage.';
    final first = normalized.split(' ').first;
    final readOnly = _isReadOnlyFirstKeyword(first);
    if (!allowWrites && !readOnly) {
      return 'Write statements require Execute mode.';
    }

    const allowedWrites = <String>{'insert', 'update', 'delete', 'replace'};
    if (!readOnly && RegExp(r'\baudit_logs\b').hasMatch(normalized)) {
      return 'audit_logs is append-only and cannot be modified from the SQL editor.';
    }
    if (!readOnly && !allowedWrites.contains(first)) {
      return 'Only SELECT, WITH, EXPLAIN, INSERT, UPDATE, DELETE, and REPLACE are allowed.';
    }

    return null;
  }

  static String _digest(String value) => sha256.convert(utf8.encode(value)).toString();

  static String newIntent() {
    final random = Random.secure();
    return base64Url.encode(List<int>.generate(24, (_) => random.nextInt(256)));
  }

  static const _receipts = 'sql_editor_receipts_v1';

  static Future<String?> latestIntent(String script, String scope) async {
    final db = SqliteMigrationManager.database!;
    final exists = await db.customSelect(
        "SELECT 1 FROM main.sqlite_master WHERE type='table' AND name='$_receipts'").get();
    if (exists.isEmpty) return null;
    final row = await db.customSelect(
        'SELECT intent FROM main.$_receipts WHERE scope=? AND script=? ORDER BY rowid DESC LIMIT 1',
        variables: [Variable<String>(_digest(scope)), Variable<String>(_digest(script))]).getSingleOrNull();
    return row?.read<String>('intent');
  }

  // Resolve SQLite's actual write cursors, including index-only changes,
  // cascading foreign keys and trigger subprograms. Reject unknown targets.
  static Future<String> _preimage(VentioDriftDatabase db, List<String> sql) async {
    final roots = <int>{};
    for (final statement in sql) {
      if (_normalizedSql(statement).startsWith('explain ')) continue;
      final plan = await db.customSelect('EXPLAIN $statement').get();
      for (final step in plan) {
        final op = step.read<String>('opcode');
        if (const {'VUpdate','VCreate','VDestroy','ParseSchema','Destroy','CreateBtree','SetCookie','SqlExec'}.contains(op)) {
          throw StateError('Unsupported SQL editor operation: $op');
        }
        if (op == 'OpenWrite' || op == 'Clear') {
          final open = op == 'OpenWrite';
          if (step.read<int>(open ? 'p3' : 'p2') != 0 ||
              (open && (step.read<int>('p5') & 16) != 0)) {
            throw StateError('Cannot verify this write target.');
          }
          roots.add(step.read<int>(open ? 'p2' : 'p1'));
        }
      }
    }
    if (roots.isEmpty) throw StateError('No verifiable write target.');
    final names = <String>{};
    for (final root in roots) {
      final row = await db.customSelect(
          "SELECT tbl_name FROM main.sqlite_master WHERE rootpage=? AND type IN ('table','index')",
          variables: [Variable<int>(root)]).getSingle();
      final name = row.read<String>('tbl_name');
      if (name.toLowerCase() == _receipts || name.toLowerCase() == 'audit_logs') {
        throw StateError('Protected SQL target.');
      }
      names.add(name);
    }
    final image = <String, dynamic>{};
    for (final name in names) {
      final quoted = name.replaceAll('"', '""');
      final schema = await db.customSelect(
          "SELECT sql FROM main.sqlite_master WHERE type='table' AND name=?",
          variables: [Variable<String>(name)]).getSingle();
      final rows = await db.customSelect('SELECT * FROM main."$quoted"').get();
      image[name] = {
        'schema': schema.read<String>('sql'),
        'rows': rows.map((row) => row.data.map((k, v) => MapEntry(k,
            v is Uint8List ? {'blob': base64Encode(v)} : v))).toList(),
      };
    }
    return jsonEncode(image);
  }

  // The receipt already contains the verified write targets. Compare the
  // scalar preimages with current rows while still inside the transaction.
  // On replay this also permits refreshing after a lost post-commit response.
  static Future<Set<String>> _changedScalarKeys(
      VentioDriftDatabase db, Map<String, dynamic> image) async {
    final changed = <String>{};
    for (final table in const ['settings', 'local_key_values', 'migration_meta']) {
      final entry = image[table];
      if (entry is! Map) continue;
      final before = <String, Object?>{
        for (final row in entry['rows'] as List)
          if (row is Map && row['key'] is String)
            row['key'] as String: row['value'],
      };
      final after = <String, Object?>{
        for (final row in await db.customSelect(
            'SELECT key, value FROM main.$table').get())
          row.read<String>('key'): row.data['value'],
      };
      for (final key in {...before.keys, ...after.keys}) {
        if (table == 'migration_meta' && key != 'sync_sequence_v1') continue;
        if (before.containsKey(key) != after.containsKey(key) ||
            before[key] != after[key]) {
          changed.add(key);
        }
      }
    }
    return changed;
  }

  static Future<List<SqlEditorResult>> runScript(String script,
      {required bool allowWrites, String? intent, String? scope,
       String? expectedPrevious, bool Function()? authorized,
       SqlEditorAuditContext? auditContext}) async {
    final db = SqliteMigrationManager.database;
    if (db == null) {
      throw StateError('SQLite database is not available.');
    }

    final statements = splitStatements(script);
    if (statements.isEmpty) {
      throw ArgumentError('SQL statement is empty.');
    }

    for (final statement in statements) {
      final error = validateStatement(statement, allowWrites: allowWrites);
      if (error != null) throw ArgumentError(error);
    }
    final guarded = intent != null || scope != null || auditContext != null;
    if (guarded && (!allowWrites || intent == null || intent.trim().isEmpty ||
        scope == null || scope.trim().isEmpty || auditContext == null ||
        authorized == null)) {
      throw ArgumentError('Invalid SQL write intent.');
    }
    final results = <SqlEditorResult>[];
    Map<String, dynamic>? writeImage;
    Set<String> affectedScalarKeys = const <String>{};
    await db.transaction(() async {
      void checkScope() {
        if (!identical(db, SqliteMigrationManager.database) ||
            (authorized != null && !authorized())) {
          throw StateError('Database permission or scope changed.');
        }
      }
      checkScope();
      if (guarded) {
        await db.customStatement('CREATE TABLE IF NOT EXISTS main.$_receipts ('
            'intent TEXT PRIMARY KEY, scope TEXT NOT NULL, script TEXT NOT NULL, '
            'image TEXT NOT NULL, checksum TEXT NOT NULL)');
        final existing = await db.customSelect(
            'SELECT * FROM main.$_receipts WHERE intent=?',
            variables: [Variable<String>(intent!)]).getSingleOrNull();
        final owner = _digest(scope!);
        final hash = _digest(script);
        if (existing != null) {
          if (existing.read<String>('scope') != owner ||
              existing.read<String>('script') != hash ||
              _digest(existing.read<String>('image')) != existing.read<String>('checksum')) {
            throw StateError('SQL intent conflict or damaged receipt.');
          }
          final linkedAudit = await db.customSelect(
              "SELECT id FROM audit_logs WHERE entity_type='database' "
              "AND action='sql_write' AND details=?",
              variables: [Variable<String>(_auditDetails(intent!, statements.length))]).get();
          if (linkedAudit.length > 1) {
            throw StateError('Duplicate SQL write audit records.');
          }
          // Receipts from the pre-atomic-audit implementation may have no
          // linked audit event. Never invent past events or replay their writes.
          writeImage = Map<String, dynamic>.from(
              jsonDecode(existing.read<String>('image')) as Map);
          affectedScalarKeys = await _changedScalarKeys(db, writeImage!);
          checkScope();
          results.add(SqlEditorResult(statement: script, isQuery: false,
              rows: const [], message: linkedAudit.isEmpty
                  ? 'Already committed. No changes repeated. Linked audit event unavailable; review historical receipt.'
                  : 'Already committed. No changes repeated.'));
          return;
        }
        if (await latestIntent(script, scope!) != expectedPrevious) {
          throw StateError('A matching write committed. Review before repeating.');
        }
        final image = await _preimage(db, statements);
        writeImage = Map<String, dynamic>.from(jsonDecode(image) as Map);
        final checksum = _digest(image);
        await db.customStatement('INSERT INTO main.$_receipts '
            '(intent,scope,script,image,checksum) VALUES (?,?,?,?,?)',
            [intent, owner, hash, image, checksum]);
        final saved = await db.customSelect(
            'SELECT image,checksum FROM main.$_receipts WHERE intent=?',
            variables: [Variable<String>(intent!)]).getSingle();
        if (saved.read<String>('image') != image ||
            saved.read<String>('checksum') != checksum) {
          throw StateError('Pre-write image verification failed.');
        }
      }
      for (final statement in statements) {
        final validationError =
            validateStatement(statement, allowWrites: allowWrites);
        if (validationError != null) throw ArgumentError(validationError);
        final isQuery = isQueryStatement(statement);
        if (isQuery) {
          if (_normalizedSql(statement).startsWith('with ')) {
            final plan = await db.customSelect('EXPLAIN $statement').get();
            if (plan.any((row) => row.read<String>('opcode') == 'Transaction' &&
                row.read<int>('p2') != 0)) {
              throw ArgumentError('Use an explicit write statement for changes.');
            }
          }
          final rows =
              await db.customSelect(_withPreviewLimit(statement)).get();
          results.add(SqlEditorResult(
            statement: statement,
            isQuery: true,
            rows: rows
                .map((row) => Map<String, Object?>.from(row.data))
                .toList(growable: false),
            message: '${rows.length} row(s)',
          ));
        } else {
          checkScope();
          await db.customStatement(statement);
          results.add(SqlEditorResult(
            statement: statement,
            isQuery: false,
            rows: const <Map<String, Object?>>[],
            message: 'Statement executed successfully.',
          ));
        }
      }
      checkScope();
      if (guarded) {
        final actor = auditContext!;
        // The same SQLite transaction owns both the receipt and the audit
        // chain append. A failure here also rolls back every SQL mutation.
        // Replay exits before this append, so lost responses cannot duplicate it.
        await AuditLogger.record(
          entityType: 'database',
          entityId: actor.entityId,
          action: 'sql_write',
          summary: 'Database maintenance mutation',
          details: _auditDetails(intent!, statements.length),
          userId: actor.userId,
          userName: actor.userName,
          storeId: actor.storeId,
          branchId: actor.branchId,
          sessionId: actor.deviceId,
          traceId: actor.deviceId,
          deviceId: actor.deviceId,
          sourceModule: 'database',
          isImportant: true,
          transactionDatabase: db,
        );
        affectedScalarKeys = await _changedScalarKeys(db, writeImage!);
        checkScope();
      }
    });
    if (writeImage == null) return results;
    final tables = Set<String>.unmodifiable(writeImage!.keys);
    final scalarKeys = Set<String>.unmodifiable(affectedScalarKeys);
    return results.map((result) => SqlEditorResult(
      statement: result.statement,
      isQuery: result.isQuery,
      rows: result.rows,
      message: result.message,
      affectedTables: tables,
      affectedScalarKeys: scalarKeys,
    )).toList(growable: false);
  }

  static String _auditDetails(String intent, int statementCount) =>
      'operationId=$intent;statementCount=$statementCount';

  static bool isQueryStatement(String statement) {
    final first = _normalizedSql(statement).split(' ').first;
    return _isReadOnlyFirstKeyword(first);
  }

  static bool _isReadOnlyFirstKeyword(String first) =>
      first == 'select' || first == 'with' || first == 'explain';

  static String _withPreviewLimit(String statement) {
    final normalized = _normalizedSql(statement);
    if (RegExp(r'\blimit\s+\d+', caseSensitive: false).hasMatch(normalized)) {
      return statement;
    }
    if (normalized.startsWith('explain')) return statement;
    return '$statement LIMIT $defaultLimit';
  }

  static String _normalizedSql(String sql) => sql
      .replaceAll(RegExp(r'/\*.*?\*/', dotAll: true), ' ')
      .split('\n')
      .where((line) => !line.trimLeft().startsWith('--'))
      .join(' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim()
      .toLowerCase();

  static bool _containsKeyword(String normalizedSql, String keyword) {
    if (keyword.contains(' ')) return normalizedSql.contains(keyword);
    return RegExp(r'(^|\s)' + RegExp.escape(keyword) + r'(\s|$|\()')
        .hasMatch(normalizedSql);
  }
}
