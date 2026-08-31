# Architecture

PowerShell and Bash CLIs share one strict configuration contract and one set of remote Linux scripts. Local parsers reject unsafe dotenv data. Transport adapters pin the ED25519 host key and construct argument arrays with an isolated `known_hosts`. Workflow adapters upload randomized scripts, retain native sudo/passphrase prompts, order safety gates, redact reports, and delay retention until success.

The remote audit discovers Ubuntu/Rocky, service, binary, include layout, syntax and effective auth. The user-level installer updates only that user's `authorized_keys`. Privileged apply snapshots the main config and regular drop-ins into a manifest, atomically installs the managed drop-in, checks syntax/effective values, reloads, and restores the previous managed file on failure. Verify is read-only. Rollback validates identity, hashes, paths and symlinks before atomic restoration. Backup management validates every candidate before explicit deletion.

The harden lifecycle is: host pin → key preflight → optional key bootstrap → audit → preflight → backup/apply → new key process → password-disabled probe → server verify → local report → optional confirmed retention. Exit at any failed arrow; never continue to deletion. Extension points are additional target discovery adapters and client shells, provided they preserve the schema, exit codes, managed-file ownership, and tests.

Tests are layered: dependency-free parser/transport/workflow units, remote failure injection and destructive guards, CLI/doc parity, repository hygiene, and disposable Ubuntu/Rocky integration using real sshd.
