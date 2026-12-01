# Deploy KURSUS Payroll

Use `wajisumiliya/kursus`, the KURSUS Render services, and the dedicated KURSUS Neon project for Hasani Management & Consultancy Sdn. Bhd. Use an independent synthetic-data staging environment before connecting a production database.

## Prepare Neon

1. Use PostgreSQL 17 in the dedicated KURSUS Neon project. Use the KURSUS database owner for initial deployment and application migrations.
2. In **Connect**, select the correct project, branch, database, and owner role. Use the direct connection string with TLS certificate and hostname verification (`sslmode=verify-full`). Retain other Neon-recommended parameters. Store it in Render as a secret. Verify the hostname and database against the Neon console independently before the first deploy.
3. For a fresh staging database, confirm it is empty before running `npm run db:init`. For existing KURSUS deployments, confirm exactly one `public.company_installation` row with `company_slug = 'kursus-new-company'`. The explicit initialization command registers an empty database and applies the base application migrations. An unmarked database with existing relations or a conflicting company marker is rejected. The migration role needs permission to create schemas, install `pgcrypto`, and create or grant the local `authenticated`, `anon`, and `service_role` roles. Rehearse using the actual Neon owner on a disposable staging database. Keep database credentials server-side.
4. Set the Neon restore window to meet NEW COMPANY’s approved recovery objectives. Record the project and database, backup owner, restore window, and pre-deploy recovery timestamp in the private operations record.

## Configure Render

In Render, connect the NEW COMPANY GitHub repository. Apply the checked-in Blueprint from `main` after CI passes. For manual setup, create the following services with the same settings.

| Setting | Backend | Frontend |
| --- | --- | --- |
| Service name | `kursus-payroll-api` | `kursus-payroll` |
| Service type | Node Web Service | Static Site |
| Root directory | `backend` | Repository root |
| Build command | `npm ci` | `bash scripts/render-build-web.sh` |
| Start command | `npm start` | Managed by Render |
| Publish directory | — | `./build/web` |
| Health check | `/health` | — |
| Routing | API endpoints | Rewrite `/*` to `/index.html` |
| Static cache header | — | `Cache-Control: no-cache, must-revalidate` on `/*` |

Portal URLs use fragments, such as `/#/admin` and `/#/superadmin`, so a browser refresh requests the static site root. The build publishes compatibility entry points for old bookmarks such as `/admin`. Those entry points load the app and update the address to the corresponding fragment URL. The Blueprint also includes a rewrite from `/*` to `/index.html` for static sites that use it.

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

## Approve and apply the administration migrations

Pause auto-deployment while preparing the release. Use your approved deployment operator and the dedicated KURSUS connection from your secret store. Review and execute the sequence on a synthetic staging database first. For a live upgrade, record the approved pre-deploy recovery timestamp and confirm the installation marker and the baseline employee, branch, salary and payslip records before applying migrations.

Run these commands from the checkout against the approved KURSUS database:

```bash
npm ci --prefix backend
npm --prefix backend run db:init
npm --prefix backend run db:migrate-administration
npm --prefix backend run admin:create-superadmin
```

The Super Admin command is interactive, masks password input and creates only the initial account. Skip it if the installation already has a Super Admin. Store initial credentials in the company vault. Use the Node API for browser data requests. Withdraw any previously configured direct Neon Data API signing keys through the KURSUS project settings as part of the approved cutover so database access follows session revocation.

API startup requires the administration schema and starts without applying production migrations. Deploy the API and frontend together. Existing sessions must sign in again after the upgrade. Test Admin and Super Admin sign-in, verify branch and employee login are disabled initially, and compare the protected records with the pre-deploy baseline before opening traffic.

For local development, use the isolated KURSUS development database and set `PORT=5102` and `FRONTEND_URL=http://127.0.0.1:8082` in the API process. Start the API with `npm --prefix backend run dev`. From the repo root, start Flutter with `npm run preview` using the SDK pinned in `.flutter-version`.

On Windows PowerShell, use the Node 22 runtime. If the checkout is on a mapped drive, start the API without the file watcher:

```powershell
$env:PORT = '5102'
$env:FRONTEND_URL = 'http://127.0.0.1:8082'
npm --prefix backend start
```

## Hand over payroll administration

Give the payroll owner the [client handover guide](CLIENT_HANDOVER.md). The **Monthly Payroll Guide** in Super Admin links to the same operating steps and shows release holds for the chosen month.

Sign in with the owner's Super Admin account and work from the dashboard tasks. Start with a synthetic employee in staging and check each change in a draft before approving payroll.

| Client task | Dashboard workflow |
| --- | --- |
| See which rules apply | **Check an employee’s payroll rules** shows the overtime rate, cutoffs, and recurring amounts for the selected employee and month. The saved payslip shows the amounts actually released. |
| Change a future overtime rate | **Change overtime rates** sets a company rate or an employee exception. Select the first affected month, preview the example, and save the reason. An individual setting takes priority until restored to the company rate. |
| Change a recurring allowance | **Change recurring allowances** sets attendance, service, diligence, or meal allowance for the company or one employee. Schedule the first affected month. Attendance rules still determine eligibility. |
| Correct a single payment | **Correct a payroll payment** opens the payroll editor. Use **Schedule a one-off payroll item** for a bonus, commission, or salary advance deduction for one month. Apply it to a draft, check amounts and contributions, and record review. |
| Release payslips | **Schedule payslip release** shows what is ready and what is held. Choose a Malaysia date and time. Eligible payslips release when due, and held payslips wait for their outstanding checks. |

Review employer and employee contributions, tax, and deductions with the payroll team. Statutory calculation tables and several other payroll formulas remain code-managed. Configuration history and user actions are available in **System Audit Logs**.

## Deploy and smoke test

1. Confirm the two assigned Render hostnames and set the environment variables above. Pause auto-deploy for initial setup if the services need to be created before their final URLs are known. Deploy the backend first.
2. From a trusted terminal, set `KURSUS_API_ORIGIN` and `KURSUS_WEB_ORIGIN` to the actual origins. Check the API health response and CORS preflight.

   ```bash
   curl --fail-with-body --silent --show-error "$KURSUS_API_ORIGIN/health"
   curl -i -X OPTIONS "$KURSUS_API_ORIGIN/api/auth/login" \
     -H "Origin: $KURSUS_WEB_ORIGIN" \
     -H 'Access-Control-Request-Method: POST' \
     -H 'Access-Control-Request-Headers: content-type'
   ```

   Expect `database: connected` and an exact `Access-Control-Allow-Origin` match on the successful preflight. Repeat the preflight with an unrelated origin and expect HTTP 403 without an allow-origin header.
3. Deploy the static site. Inspect the index, manifest, icon, bootstrap, and app bundle responses for correct content types and revalidation headers. Refresh a frontend route. Check a fresh browser and an already-installed PWA after redeployment. Verify installation icons and app names on Android and iOS.
4. Sign in as `ADMIN` through the site and rotate the bootstrap password through the application. Recheck login after restarting the backend. Confirm a newly initialized portal has no employee, branch, or payroll records. In staging, use synthetic fixtures to complete [the deployment checklist](DEPLOYMENT_CHECKLIST.md).
5. Once staging gates pass, record the exact deploy commits, CI run, operators, backup timestamp, and smoke results. Enable production traffic only after company sign-off.

## Roll back the administration release

The administration migration runner applies its changes and records their versions in a single PostgreSQL transaction. A failed attempt rolls the transaction back. Verify the target KURSUS installation and resolve the migration error before retrying.

After a successful migration, preserve the live database and audit data. Pause traffic and scheduled processing, and use a separate authorized Neon restore branch to rehearse a rollback. Compare protected payroll, attendance, salary and employee records and reconcile writes made since deployment before selecting a recovery target. Keep the upgraded database available for reconciliation. Do not route traffic to an older API unless equivalent access restrictions are in place and verified.
