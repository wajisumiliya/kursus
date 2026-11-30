# NEW COMPANY Payroll release checklist

Complete these gates on the release commit and record results in the private operations record. Use synthetic staging fixtures and keep payroll and employee data out of CI artifacts and logs.

## Build and infrastructure

- [ ] GitHub Actions pass on the release commit. Confirm backend clean install, npm audit, and PostgreSQL integration results.
- [ ] Flutter 3.44.0 resolves the frozen lockfile. Dart format, Flutter analysis, Flutter tests, and the production-script web build pass.
- [ ] Render runs two independent services using the checked-in settings. Health, HTTPS, production CORS and rate limiting work. An unlisted browser origin is rejected.
- [ ] Browser reloads, direct route requests, and app assets work on Render. Verify logo and layout on desktop, tablet and mobile, plus installed PWA name and icon on Android and iOS.
- [ ] Re-deploy over a previously cached build and confirm startup loads the new release.
- [ ] Verify the separate NEW COMPANY Neon project, TLS settings, ownership, migration permissions, tables, functions, triggers, indexes, grants, and RLS policies.
- [ ] Initialize a disposable empty database and restart or initialize twice. Verify the company marker, preserved fixture record, and working administrator login. Confirm an unmarked non-empty database and a different company marker are rejected without mutations.
- [ ] Record the restore window and recovery point. Rehearse restoring to a separate, access-controlled database and verify reconciliation.

## Payroll and access sign-off

- [ ] With synthetic records, create and edit employees and branches, verify the admin dashboard, and confirm employee portal views.
- [ ] Enter and approve attendance, monthly rosters, overtime, leave and unpaid leave. Validate attendance and overtime calculations and related reports.
- [ ] Reconcile gross/net salary, EPF/KWSP, SOCSO/PERKESO, EIS/SIP, HRDF, allowances, deductions and increment calculations against an approved NEW COMPANY example month.
- [ ] Generate and reconcile payslips, salary reports, bank salary transfers, EA forms, Excel files, and PDFs.
- [ ] Verify administrator, scoped administrator, branch and employee permissions. Test cross-branch and cross-employee denials and confirm logs exclude records, credentials and OTPs.
- [ ] Verify in-app notification delivery and audience restrictions with Firebase and email credentials unset. Verify configured email delivery separately if enabled.
- [ ] Confirm NEW COMPANY’s rules for working hours, overtime, leave, allowances, exceptions and statutory classifications before the first live payroll. Obtain approval for any subsequent formula or rate changes.
- [ ] Approve the existing logo/wordmark and publish the company privacy notice and contact information before public launch.
