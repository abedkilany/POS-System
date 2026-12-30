// The replay and failure witnesses cover one stable command through the LAN
// reset boundary. The R17 test bodies are retained as independently readable
// scenarios and collected here for central R18 review.
import 'runtime_audit_r17_a04_w3_sys044_lan_revocation_replay_test.dart'
    as replay;
import 'runtime_audit_r17_a04_w3_sys044_lan_revocation_reset_failure_test.dart'
    as failure;

void main() {
  replay.main();
  failure.main();
}
