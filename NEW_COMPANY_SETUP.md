# New Company Configuration Checklist

- [ ] New company legal name and business registration number
- [ ] Logo, contact details and registered address
- [ ] Approved company branches / operating units
- [ ] New dedicated Neon database (empty)
- [ ] New JWT secret and administrator credentials
- [ ] New Render API and frontend services / URLs
- [ ] Configure company branding throughout login, sidebar and printable documents
- [ ] Validate salary, overtime, statutory contributions, leave and attendance policy
- [ ] Confirm no legacy company-specific IDs or exceptions remain
- [ ] Run backend, frontend and deployment checks before live payroll

## Backend initialization
```bash
cd backend
npm ci
cp .env.example .env
# Set a NEW DATABASE_URL, JWT_SECRET, ADMIN_EMAIL, ADMIN_PASSWORD.
npm run db:init
npm test
npm start
```

The database initialization intentionally refuses existing unmarked databases.
Never use a database from the source company.
