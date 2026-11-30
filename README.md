# KURSUS Payroll — Fresh Company Installation

This independent copy preserves the payroll application's features while using
placeholder branding and a new company database identity.

## Mandatory before use
1. Provision a NEW empty Neon PostgreSQL database. Never connect to AL BAIK.
2. Set unique DATABASE_URL, JWT_SECRET, ADMIN_EMAIL, ADMIN_PASSWORD on the new Render API.
3. Run `npm ci --prefix backend` and `npm --prefix backend run db:init`.
4. Deploy using render.yaml and set the frontend API_BASE_URL to the NEW API address.
5. Configure company name, registration, address, contact information, branches,
   approved payroll policies, and replacement logos prior to live usage.
6. Confirm no old company branding or business-specific rules remain.
7. Run `npm --prefix backend test`, `flutter test`, and `flutter analyze`.

No real employee/payroll records are imported by this repository bootstrap.
Keep this payroll repository PRIVATE if it will contain proprietary material.
Firebase remains disabled until a new-company Firebase project is configured.
