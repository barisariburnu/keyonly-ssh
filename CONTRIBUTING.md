# Contributing

Use a focused branch and conventional, reviewable commits. Support PowerShell 5.1/7 and Bash 4.4+. Run both top-level test runners and container tests before proposing a change. New behavior starts with a failing test; security changes include failure and rollback tests.

Keep English and Turkish documents structurally equivalent. Fixtures must be generated at runtime or sanitized: never commit credentials, private/public key records, `.env`, reports, host data, transcripts, or development-agent artifacts. Do not weaken host pinning, key preflight, rollback, report, or deletion gates. By contributing, you agree that your contribution is licensed under MIT.
