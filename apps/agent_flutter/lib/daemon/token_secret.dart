/// M4 (docs/30): persistensi token opt-in via `SecretStore` (agent_security).
/// Desktop (IO) memakai implementasi nyata; web memakai stub fail-closed —
/// pola conditional import sama dengan `link_launcher`/`attachment_picker`.
library;

export 'token_secret_io.dart'
    if (dart.library.js_interop) 'token_secret_stub.dart';
