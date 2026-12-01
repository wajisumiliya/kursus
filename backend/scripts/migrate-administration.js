import 'dotenv/config';
import {readFile} from 'node:fs/promises';
import pg from 'pg';
import {verifyCompanyDatabase} from '../src/company-database.js';

if (!process.env.DATABASE_URL) throw new Error('Set DATABASE_URL to the dedicated KURSUS database.');
const pool = new pg.Pool({connectionString: process.env.DATABASE_URL});
try {
  const client = await pool.connect();
  try {
    await client.query('BEGIN');
    await client.query("SELECT pg_advisory_xact_lock(hashtext('albaik-application-schema'))");
    await verifyCompanyDatabase(client);
    const migrations = [
      '20261130_administration',
      '20261130_administration_payroll',
      '20261130_payroll_approvals',
      '20261130_payroll_policy_versions',
      '20261130_admin_operational_scope',
      '20261130_branch_transfer_history',
      '20261130_payslip_release_controls',
      '20261130_superadmin_concurrency',
      '20261130_employee_portal_access',
      '20261130_branch_portal_access',
      '20261130_branch_staff_access',
      '20261130_branch_request_access',
      '20261130_branch_reporting_access',
      '20261130_operational_module_controls',
      '20261130_overtime_multiplier',
      '20261130_legacy_role_constraint',
      '20261130_salary_module_controls',
      '20261201_payroll_thresholds',
      '20261201_scoped_overtime_rules',
      '20261201_recurring_allowances',
      '20261201_payroll_one_offs',
      '20261201_payroll_one_off_review',
      '20261201_payslip_release_queue',
    ];
    for (const migration of migrations) {
      const version = migration + '_v1';
      const applied = await client.query('SELECT 1 FROM app_private.schema_migrations WHERE version=$1', [version]);
      if (!applied.rowCount) {
        await client.query(await readFile(new URL('../migrations/' + migration + '.sql', import.meta.url), 'utf8'));
        await client.query('INSERT INTO app_private.schema_migrations(version) VALUES ($1)', [version]);
      }
    }
    await client.query('COMMIT');
    console.log('KURSUS administration schema is current.');
  } catch (error) {
    await client.query('ROLLBACK');
    throw error;
  } finally {
    client.release();
  }
} catch (error) {
  console.error('KURSUS administration migration failed.', error.code ?? error.name);
  process.exitCode = 1;
} finally {
  await pool.end();
}
