import 'dart:convert';

import 'package:crypto/crypto.dart';
import '../../app_brand.dart';

const ventioFoundationSchemaVersion = 35;

/// Signature of the inputs the foundation's accounting defaults and cost
/// normalization can alter. Excludes business-only fields such as drawer
/// balances and harmless timestamp refreshes, while retaining identities,
/// values and the schema of each affected table. Unknown schemas fail open
/// for capture (not for migration).
class FoundationRecoveryFingerprint {
  static const metaKey = 'foundation_recovery_fingerprint_v1';
  static const _queries = <String>[
    "SELECT type,name,tbl_name,sql FROM sqlite_master WHERE tbl_name IN ('product_costs','accounts','accounting_settings','payment_accounts','cash_locations','cost_centers','accounting_branches','cash_drawer_sessions') ORDER BY type,name",
    "SELECT p.* FROM product_costs p JOIN (SELECT product_id FROM product_costs WHERE deleted_at='' AND trim(product_id)<>'' GROUP BY product_id HAVING COUNT(*)>1) d ON d.product_id=p.product_id ORDER BY p.id",
    'SELECT id,name,description,is_system,is_postable,subtype,deleted_at FROM accounts ORDER BY id',
    'SELECT key,account_id,value,description FROM accounting_settings ORDER BY key',
    'SELECT id,name,notes FROM payment_accounts ORDER BY id',
    'SELECT id,account_id FROM cash_locations ORDER BY id',
    'SELECT id,name,notes FROM cost_centers ORDER BY id',
    'SELECT id,name,notes FROM accounting_branches ORDER BY id',
    "SELECT id,cash_location_id,updated_at,revision,status,opened_at,closed_at FROM cash_drawer_sessions WHERE cash_location_id='' OR updated_at='' OR (status IN ('closed','void') AND revision<2) ORDER BY id",
  ];

  static Future<String> calculate(
      Future<List<Map<String, Object?>>> Function(String) read) async {
    final parts = <Object?>['foundation-recovery-v1', AppBrand.version];
    for (final query in _queries) {
      final rows = await read(query);
      parts.add(rows.map((row) {
        final keys = row.keys.toList()..sort();
        return [for (final key in keys) [key, row[key]]];
      }).toList());
    }
    return sha256.convert(utf8.encode(jsonEncode(parts))).toString();
  }
}
