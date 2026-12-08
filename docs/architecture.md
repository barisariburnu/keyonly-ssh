# Architecture

PowerShell and Bash CLIs share one strict configuration contract and one set of remote Linux scripts. Transport adapters pin the ED25519 host key, isolate OpenSSH configuration, and disable multiplexing. Workflows transmit privileged helpers directly to a shell started by sudo with a clean environment. Remote helpers validate the configuration, redact reports through the client, and delay retention until success.

The remote audit discovers Ubuntu/Rocky, service, binary, include layout, syntax and effective authentication. It requires manual review when sshd parses a `Match` block. The user-level installer preserves options on an already authorized key. Privileged apply snapshots the main config and regular drop-ins into a manifest, arms a rollback timer, atomically installs the managed drop-in, checks syntax and effective values, and reloads the service. A root-owned lock coordinates staged changes and restoration.

After reload, the client opens a fresh key session and confirms that the server offers only `publickey`. Successful probes commit the transaction and cancel the timer. Failed probes cause the client to request an immediate rollback, and loss of access leaves the timer to perform recovery. Reporting and optional backup retention follow confirmation.

Tests are layered: dependency-free parser/transport/workflow units, remote failure injection and destructive guards, CLI/doc parity, repository hygiene, and disposable Ubuntu/Rocky integration using real sshd.
