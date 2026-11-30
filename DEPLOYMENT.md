# Deploy NEW COMPANY Payroll

Use the private `wajisumiliya/albaik` repository. Provision separate NEW COMPANY Render services and a dedicated NEW COMPANY Neon project. Use an independent synthetic-data staging environment before connecting a production database.

## Prepare Neon

1. In Neon, create a project owned by NEW COMPANY and choose PostgreSQL 17. Create a dedicated database named `albaik_payroll` and use the NEW COMPANY project’s database owner for initial deployment and application migrations.
2. In **Connect**, select the correct project, branch, database, and owner role. Use the direct connection string with TLS certificate and hostname verification (`sslmode=verify-full`). Retain other Neon-recommended parameters. Store it in Render as a secret. Verify the hostname and database against the Neon console independently before the first deploy.
3. Confirm the database is empty, with no application relations. The startup command initializes the base schema, registers `kursus-new-company`, and applies recorded migrations. An unmarked database with existing relations or a conflicting company marker is rejected. The migration role needs permission to create schemas, install `pgcrypto`, and create or grant the local `authenticated`, `anon`, and `service_role` roles. Rehearse using the actual Neon owner on a disposable staging database. Keep database credentials server-side.
4. Set the Neon restore window to meet NEW COMPANY’s approved recovery objectives. Record the project and database, backup owner, restore window, and pre-deploy recovery timestamp in the private operations record.

## Configure Render

In Render, connect the NEW COMPANY GitHub repository. Apply the checked-in Blueprint from `main` after CI passes. For manual setup, create the following services with the same settings.

| Setting | Backend | Frontend |
| --- | --- | --- |
| Service name | `albaik-payroll-api` | `albaik-payroll` |
| Service type | Node Web Service | Static Site |
| Root directory | `backend` | Repository root |
| Build command | `npm ci` | `bash scripts/render-build-web.sh` |
| Start command | `npm run db:init && npm start` | Managed by Render |
| Publish directory | — | `./build/web` |
| Health check | `/health` | — |
| Routing | API endpoints | Rewrite `/*` to `/index.html` |
| Static cache header | — | `Cache-Control: no-cache, must-revalidate` on `/*` |

Use these environment variables. Configure actual Render or custom-domain HTTPS origins without a path.

| Service | Variable | Value |
| --- | --- | --- |
| Backend | `NODE_VERSION` | `22` |
| Backend | `NODE_ENV` | `production` |
| Backend | `PORT` | Render supplies this automatically |
| Backend | `DATABASE_URL` | Dedicated NEW COMPANY Neon owner connection string |
| Backend | `JWT_SECRET` | Unique generated secret, at least 32 characters. Keep it stable across deploys |
| Backend | `FRONTEND_URL` | Exact HTTPS frontend origin. Use a comma-separated list only for additional authorized frontend origins |
| Backend | `ADMIN_EMAIL`, `ADMIN_PASSWORD` | NEW COMPANY bootstrap administrator email and a unique password of at least 12 characters. Save the initial password in the company vault |
| Frontend | `NODE_VERSION` | `22` |
| Frontend | `API_BASE_URL` | Exact HTTPS origin of the NEW COMPANY API |

Keep Firebase credentials unset and Flutter's `ENABLE_FIREBASE` flag disabled. In-app notifications continue using PostgreSQL. SMTP and Resend are optional. If email is required for OTP or password recovery, configure either the SMTP settings in [backend/.env.example](backend/.env.example) or `RESEND_API_KEY` and `RESEND_FROM` for an approved sender. Confirm actual delivery in staging. Leave branch and reviewer bootstrap variables unset unless explicitly approved.

## Deploy and smoke test

1. Confirm the two assigned Render hostnames and set the environment variables above. Pause auto-deploy for initial setup if the services need to be created before their final URLs are known. Deploy the backend first.
2. From a trusted terminal, set `ALBAIK_API_ORIGIN` and `ALBAIK_WEB_ORIGIN` to the actual origins. Check the API health response and CORS preflight.

   ```bash
   curl --fail-with-body --silent --show-error "$ALBAIK_API_ORIGIN/health"
   curl -i -X OPTIONS "$ALBAIK_API_ORIGIN/api/auth/login" \
     -H "Origin: $ALBAIK_WEB_ORIGIN" \
     -H 'Access-Control-Request-Method: POST' \
     -H 'Access-Control-Request-Headers: content-type'
   ```

   Expect `database: connected` and an exact `Access-Control-Allow-Origin` match on the successful preflight. Repeat the preflight with an unrelated origin and expect HTTP 403 without an allow-origin header.
3. Deploy the static site. Inspect the index, manifest, icon, bootstrap, and app bundle responses for correct content types and revalidation headers. Refresh a frontend route. Check a fresh browser and an already-installed PWA after redeployment. Verify installation icons and app names on Android and iOS.
4. Sign in as `ADMIN` through the site and rotate the bootstrap password through the application. Recheck login after restarting the backend. Confirm a newly initialized portal has no employee, branch, or payroll records. In staging, use synthetic fixtures to complete [the deployment checklist](DEPLOYMENT_CHECKLIST.md).
5. Once staging gates pass, record the exact deploy commits, CI run, operators, backup timestamp, and smoke results. Enable production traffic only after company sign-off.

## Recover a failed database migration

Confirm the connection still points to the dedicated NEW COMPANY database. An
existing database must have the NEW COMPANY installation marker. If the schema
already contains objects and migration history is missing, retry
`npm --prefix backend run db:init` from the repository root with the corrected
release. A failed migration rolls back the application migration transaction,
including migration history written in that attempt. On a fresh installation,
the committed base schema and company marker let the next run resume.

For development troubleshooting, `NODE_ENV=development` logs the failed phase
or migration version and its SQLSTATE. Capture those two fields when reporting
a failure. Keep production in `NODE_ENV=production`. Investigate incompatible
objects or invalid stored values against an approved backup before modifying
them. Migration history is written by the runner after successful execution.

## Backup and rollback

Before every payroll-affecting release, record a Neon recovery timestamp and verify the restore window. If a logical backup is required, use PostgreSQL 17 `pg_dump --format=custom` against the verified NEW COMPANY database. Supply credentials through a secure `PGSERVICE` configuration and password store. Encrypt the dump, restrict access, record its checksum and retention date, and verify restoration with `pg_restore` against a separate test database. Handle restored payroll data as production data.

For an application regression, pause auto-deploy and use Render’s deploy history to roll back the affected service to its previous successful commit. Confirm the old version is compatible with the applied migrations. Verify health, login, and browser asset refresh. Keep the live database intact.

For a database incident, stop affected writes and restore the approved recovery point to a separate Neon branch or database. Verify the company marker, migration history, roles, and reconciled payroll records there. Have the authorized operator approve any cutover and account for writes after the recovery point before updating the backend connection. Never reset, delete, or restore over the live database during diagnosis.
