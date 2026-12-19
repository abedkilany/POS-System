import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/database_sql_editor_service.dart';
import 'package:ventio/core/services/sql_result_export_service.dart';

import 'helpers/dart_library_source.dart';

String _library(String path) => readDartLibrarySource(path);

String _method(String source, String declarationPrefix) =>
    extractDartMethodSource(source, declarationPrefix);

void main() {
  test(
    'database tools enforce access and route table, structure, data, and SQL views',
    () {
      final page = _library('lib/features/database/database_page.dart');
      final build = _method(page, 'Widget build(BuildContext context)');
      final sidebar = _method(
        page,
        'Widget _buildSidebar(List<String> keys)',
      );

      expect(build, contains('canManageDatabase'));
      expect(build, contains('AppPermission.databaseView'));
      expect(build, contains('_buildLockedView()'));
      expect(build, contains("_selectedMode == 'structure'"));
      expect(build, contains("_selectedMode == 'sql'"));
      expect(build, contains('_buildStructureView('));
      expect(build, contains('_buildSqlEditorView()'));
      expect(build, contains('_buildDataView('));
      expect(sidebar, contains('_selectedKey = key'));
      expect(sidebar, contains('_tableQuery = value'));
      expect(sidebar, contains('_selectedRowIndexes.clear()'));
      expect(sidebar, contains('_page = 0'));
    },
  );

  test(
    'database table browser reloads keys and exposes typed structure and paginated rows',
    () {
      final page = _library('lib/features/database/database_page.dart');
      final reload = _method(page, 'Future<void> _reload()');
      final structure = _method(
        page,
        'Widget _buildStructureView(',
      );
      final data = _method(
        page,
        'Widget _buildDataView(',
      );

      expect(reload, contains('LocalDatabaseService.adminEntries()'));
      expect(reload, contains('..sort()'));
      expect(reload, contains('_selectedKey = keys.isEmpty ?'));
      expect(reload, contains('_selectedRowIndexes.clear()'));
      expect(structure, contains('DataColumn(label: Text(_t(\'column\')))'));
      expect(structure, contains('DataColumn(label: Text(_t(\'type\')))'));
      expect(structure, contains('raw_characters_count'));
      expect(data, contains('DataTable('));
      expect(data, contains('onSelectAll:'));
      expect(data, contains('visibleRows'));
    },
  );

  test(
    'read-only SQL results export only nonempty query rows as JSON CSV or XLSX',
    () {
      final page = _library('lib/features/database/database_page.dart');
      final latest = page.substring(page.indexOf('int? _latestExportableSqlResultIndex'));
      final exportButton = _method(
        page,
        'Widget _buildSqlExportButton(',
      );
      final export = _method(page, 'Future<void> _exportSqlRows(');

      expect(latest, contains('result.isQuery && result.rows.isNotEmpty'));
      expect(exportButton, contains("_exportSqlRows(rows, 'json')"));
      expect(exportButton, contains("_exportSqlRows(rows, 'csv')"));
      expect(exportButton, contains("_exportSqlRows(rows, 'xlsx')"));
      expect(export, contains('SqlResultExportService.exportRows('));
      expect(export, contains('sql_result_exported_as'));
      expect(export, contains('catch (error)'));
      expect(
        SqlResultExportService.orderedColumns([
          <String, Object?>{'z': 1, 'a': 2},
          <String, Object?>{'m': 3, 'a': 4},
        ]),
        ['a', 'm', 'z'],
      );
    },
  );

  test(
    'database cell edit applies type coercion and writes only after save through guarded storage',
    () {
      final page = _library('lib/features/database/database_page.dart');
      final edit = _method(page, 'Future<void> _openCellEditor(');
      final writeRow = _method(page, 'Future<void> _writeRow(');
      final writeKey = _method(page, 'Future<void> _writeSelectedKey(');

      expect(edit, contains('if (saved != true) return;'));
      expect(edit, contains('_coerceValue(controller.text, row[column])'));
      expect(edit, contains('await _writeRow(rowIndex, updated)'));
      expect(writeRow, contains('canManageDatabase'));
      expect(writeRow, contains('list[rowIndex] = row'));
      expect(writeRow, contains('await _writeSelectedKey(jsonEncode(list))'));
      expect(writeKey, contains('_ensureDatabaseMutationAuthorization()'));
      expect(writeKey, contains("_auditDatabaseMutation('raw_write'"));
      expect(writeKey, contains('refreshAfterDatabaseChange(changedKey)'));
    },
  );

  test(
    'selected database row deletion requires confirmation and preserves unselected records',
    () {
      final page = _library('lib/features/database/database_page.dart');
      final remove = _method(page, 'void _deleteSelectedRows(');
      final writeKey = _method(page, 'Future<void> _writeSelectedKey(');

      expect(remove, contains('canManageDatabase'));
      expect(remove, contains("decoded is! List"));
      expect(remove, contains('delete_selected_records_question'));
      expect(remove, contains('if (!confirmed) return;'));
      expect(remove, contains('if (!_selectedRowIndexes.contains(i)) updated.add(decoded[i])'));
      expect(remove, contains('await _writeSelectedKey(jsonEncode(updated))'));
      expect(writeKey, contains('_ensureDatabaseMutationAuthorization()'));
    },
  );

  test(
    'read-only SQL mode classifies SELECT WITH and EXPLAIN and rejects write statements',
    () {
      final page = _library('lib/features/database/database_page.dart');
      final sqlView = _method(page, 'Widget _buildSqlEditorView()');
      final run = _method(page, 'Future<void> _runSqlEditor()');

      expect(sqlView, contains('selected: canWrite && _sqlAllowWrites'));
      expect(sqlView, contains('onSelected: _sqlRunning || !canWrite'));
      expect(sqlView, contains('_t(\'run_query\')'));
      expect(run, contains('DatabaseSqlEditorService.isQueryStatement'));
      expect(run, contains('if (!_sqlAllowWrites)'));
      expect(run, contains('sql_script_contains_writes'));
      expect(
        DatabaseSqlEditorService.validateStatement(
          'SELECT id FROM products',
          allowWrites: false,
        ),
        isNull,
      );
      expect(
        DatabaseSqlEditorService.isQueryStatement(
          'WITH selected AS (SELECT 1) SELECT * FROM selected',
        ),
        isTrue,
      );
      expect(
        DatabaseSqlEditorService.isQueryStatement('EXPLAIN SELECT 1'),
        isTrue,
      );
      expect(
        DatabaseSqlEditorService.validateStatement(
          'UPDATE products SET name = \'Changed\'',
          allowWrites: false,
        ),
        contains('Execute mode'),
      );
    },
  );

  test(
    'SQL write mode requires admin access re-authentication and an explicit final confirmation',
    () {
      final page = _library('lib/features/database/database_page.dart');
      final run = _method(page, 'Future<void> _runSqlEditor()');
      final confirm = _method(page, 'Future<bool?> _confirmSqlExecution(');
      final service = readDartFileSource(
          'lib/core/services/database_sql_editor_service.dart');

      expect(run, contains('if (!_sqlAllowWrites)'));
      expect(run, contains('_ensureDatabaseMutationAuthorization()'));
      expect(run, contains('_confirmSqlExecution(statements.length)'));
      expect(run, contains('if (confirmed != true) return;'));
      expect(run, contains('DatabaseSqlEditorService.runScript('));
      expect(run, contains('_auditDatabaseMutation('));
      expect(run, contains("'sql_write',"));
      expect(run, contains('finally'));
      expect(run, contains('_sqlRunning = false'));
      expect(confirm, contains('execute_sql_changes_desc'));
      expect(service, contains('await db.transaction(() async'));
      expect(service, contains('validateStatement(statement, allowWrites: allowWrites)'));
      expect(
        DatabaseSqlEditorService.validateStatement(
          'DROP TABLE products',
          allowWrites: true,
        ),
        contains('Blocked command'),
      );
      expect(
        DatabaseSqlEditorService.validateStatement(
          'UPDATE audit_logs SET message = \'x\'',
          allowWrites: true,
        ),
        contains('append-only'),
      );
    },
  );

  test(
    'database record addition derives editable columns and uses guarded row storage',
    () {
      final page = _library('lib/features/database/database_page.dart');
      final addOrEdit = _method(page, 'Future<void> _openRowEditor(');
      final writeRow = _method(page, 'Future<void> _writeRow(');

      expect(addOrEdit, contains('canManageDatabase'));
      expect(addOrEdit, contains('final isNew = row == null'));
      expect(addOrEdit, contains("column == 'id'"));
      expect(addOrEdit, contains("DateTime.now().microsecondsSinceEpoch.toString()"));
      expect(addOrEdit, contains("!column.startsWith('_db_')"));
      expect(addOrEdit, contains('if (saved != true) return;'));
      expect(addOrEdit, contains('_coerceValue('));
      expect(addOrEdit, contains('await _writeRow('));
      expect(writeRow, contains('canManageDatabase'));
      expect(writeRow, contains('await _writeSelectedKey('));
    },
  );

  test(
    'raw database JSON editing rejects malformed JSON and authorizes mutation before writing',
    () {
      final page = _library('lib/features/database/database_page.dart');
      final rawEdit = _method(page, 'Future<void> _openRawEditor(');
      final writeKey = _method(page, 'Future<void> _writeSelectedKey(');

      expect(rawEdit, contains('canManageDatabase'));
      expect(rawEdit, contains('if (saved != true) return;'));
      expect(rawEdit, contains('jsonDecode(rawText)'));
      expect(rawEdit, contains("_t('invalid_json')"));
      expect(rawEdit, contains('await _writeSelectedKey(controller.text)'));
      expect(writeKey, contains('_ensureDatabaseMutationAuthorization()'));
      expect(writeKey, contains('LocalDatabaseService.setString(changedKey, value)'));
      expect(writeKey, contains('_auditDatabaseMutation('));
    },
  );

  test(
    'deleting a database key requires permission confirmation and mutation authorization',
    () {
      final page = _library('lib/features/database/database_page.dart');
      final remove = _method(page, 'Future<void> _confirmDeleteKey(');

      expect(remove, contains('canManageDatabase'));
      expect(remove, contains("_t('delete_database_key')"));
      expect(remove, contains('if (confirmed != true) return;'));
      expect(remove, contains('_ensureDatabaseMutationAuthorization()'));
      expect(remove, contains('LocalDatabaseService.deleteString(changedKey)'));
      expect(remove, contains("_auditDatabaseMutation('delete_key'"));
      expect(remove, contains('refreshAfterDatabaseChange(changedKey)'));
      expect(remove, contains('await _reload()'));
    },
  );

  test(
    'SQL statement splitting keeps quoted semicolons inside one statement',
    () {
      expect(
        DatabaseSqlEditorService.splitStatements(
          "SELECT 'a;b'; SELECT \"c;d\";",
        ),
        ["SELECT 'a;b'", 'SELECT "c;d"'],
      );
    },
  );

  test(
    'SQL validation blocks destructive commands and writes to append-only audit rows',
    () {
      expect(
        DatabaseSqlEditorService.validateStatement(
          'DROP TABLE products',
          allowWrites: true,
        ),
        contains('Blocked command'),
      );
      expect(
        DatabaseSqlEditorService.validateStatement(
          'CREATE TABLE test_rows(id INTEGER)',
          allowWrites: true,
        ),
        contains('Only SELECT'),
      );
      expect(
        DatabaseSqlEditorService.validateStatement(
          'UPDATE audit_logs SET message = \'changed\'',
          allowWrites: true,
        ),
        contains('append-only'),
      );
      expect(
        DatabaseSqlEditorService.validateStatement(
          'UPDATE products SET name = \'changed\'',
          allowWrites: true,
        ),
        isNull,
      );
    },
  );
}
