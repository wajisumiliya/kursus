export class CompanyDatabaseError extends Error {}

export const COMPANY_SLUG = 'kursus-new-company';
export async function verifyCompanyDatabase(pool) {
  const marker = await pool.query("SELECT to_regclass('public.company_installation') AS marker");
  if (!marker.rows[0].marker) throw new CompanyDatabaseError('Initialize an empty NEW COMPANY database with npm run db:init before starting.');
  const result = await pool.query('SELECT company_slug FROM public.company_installation');
  if (result.rows.length !== 1 || result.rows[0].company_slug !== COMPANY_SLUG) {
    throw new CompanyDatabaseError('This database is not registered to NEW COMPANY.');
  }
}
