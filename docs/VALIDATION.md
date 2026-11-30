# Preparation validation — 2026-11-14

- PostgreSQL 17: new NEW COMPANY database initialized twice, without importing records.
- Database markers reject unmarked or other-company databases.
- 245 backend tests passed, with no skipped tests; the additional full startup/login test also passed.
- 358 Flutter tests passed, including company-neutral export and no inherited ID overrides.
- Actual administrator login and authenticated empty employee, branch and payroll queries passed.
- Unauthenticated data access was rejected.
- Flutter analysis: no errors; inherited warnings and informational lints remain.
- Flutter Web SDK download was denied by the environment network policy. Release web compilation has not been verified here. GitHub Actions includes that build check.

The source checkout is unchanged. No source-company production service, database,
Git history, existing built website, account, employee or payroll records were
copied or modified. The license attribution is retained.
