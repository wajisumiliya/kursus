import assert from 'node:assert/strict';
import { execFile } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { promisify } from 'node:util';
import test from 'node:test';
import pg from 'pg';
import { ensureApplicationSchema } from '../src/application-schema.js';
import { logDevelopmentDatabaseError } from '../src/database-diagnostics.js';
import { dropFixtureDatabase } from './fixtures/database-cleanup.js';

test('database initialization diagnostics expose only phase and SQLSTATE in development', (t) => {
  const previous = process.env.NODE_ENV;
  t.after(() => {
    if (previous === undefined) delete process.env.NODE_ENV;
    else process.env.NODE_ENV = previous;
  });
  const log = t.mock.method(console, 'error', () => {});
  const error = { code: '42710', message: 'fixture secret', detail: 'fixture employee' };
  process.env.NODE_ENV = 'production';
  logDevelopmentDatabaseError('fixture migration', error);
  assert.equal(log.mock.callCount(), 0);
  process.env.NODE_ENV = 'development';
  logDevelopmentDatabaseError('fixture migration', error);
  assert.deepEqual(log.mock.calls[0].arguments, [
    'PostgreSQL initialization failed', { phase: 'fixture migration', sqlState: '42710' },
  ]);
});

test('existing objects survive missing migration entries, rollback, and replay', {
  skip: !process.env.BOOTSTRAP_TEST_DATABASE_URL,
}, async () => {
  const url = new URL(process.env.BOOTSTRAP_TEST_DATABASE_URL);
  assert.ok(['localhost', '127.0.0.1'].includes(url.hostname));
  assert.equal(url.pathname, '/albaik_bootstrap_test');
  const bootstrap = new pg.Pool({ connectionString: url.toString() });
  await bootstrap.query('CREATE DATABASE albaik_migration_replay_test');
  url.pathname = '/albaik_migration_replay_test';
  const pool = new pg.Pool({ connectionString: url.toString() });
  const initialize = () => promisify(execFile)(
    process.execPath, ['scripts/init-clean-database.js'],
    {
      cwd: fileURLToPath(new URL('../', import.meta.url)),
      env: { ...process.env, DATABASE_URL: url.toString(), NODE_ENV: 'development' },
    },
  );
  const migrations = async () => (await pool.query(
    'SELECT version, applied_at FROM app_private.schema_migrations ORDER BY version',
  )).rows;
  try {
    await initialize();
    const originalVersions = (await migrations()).map(row => row.version);
    await pool.query(`
      INSERT INTO public.branches(id, name) VALUES ('FIX', 'Migration fixture');
      INSERT INTO public.employees(employee_id, name, branch_id, bank_account, salary_transfer_method)
        VALUES ('FIX_E', 'Migration fixture', 'FIX', '000001', 'instant');
      INSERT INTO public.attendance(id, employee_id, branch_id, attendance_date, status)
        VALUES ('FIX_A', 'FIX_E', 'FIX', '2026-11-01', 'UL-UNPAID');
      INSERT INTO public.payroll(id, employee_id, period, basic_salary)
        VALUES ('FIX_P', 'FIX_E', '2026-11-01', 2500);
    `);
    const snapshot = async () => (await pool.query(`
      SELECT
        (SELECT to_jsonb(e) FROM public.employees e WHERE employee_id='FIX_E') AS employee,
        (SELECT to_jsonb(a) FROM public.attendance a WHERE id='FIX_A') AS attendance,
        (SELECT to_jsonb(p) FROM public.payroll p WHERE id='FIX_P') AS payroll,
        pg_get_functiondef('app_private.protect_locked_payroll()'::regprocedure) AS payroll_guard,
        (SELECT jsonb_object_agg(conname, pg_get_constraintdef(oid)) FROM pg_constraint
          WHERE conrelid IN ('public.employees'::regclass, 'public.attendance'::regclass,
                            'public.daily_rosters'::regclass)) AS constraints,
        (SELECT pg_get_triggerdef(oid) FROM pg_trigger WHERE tgrelid='public.employees'::regclass
          AND tgname='employees_salary_transfer_default') AS transfer_trigger
    `)).rows[0];
    const expected = await snapshot();

    // Replay only the older payroll migration while the newer entry still exists.
    await pool.query(`UPDATE app_private.schema_migrations SET version='fixture_missing_older'
      WHERE version='20261114_payroll_employer_epf_adjustments_v1'`);
    await ensureApplicationSchema(pool);
    assert.deepEqual(await snapshot(), expected);

    // Simulate a pre-existing schema with no migration ledger and a conflicting rule.
    await pool.query(`
      ALTER TABLE app_private.schema_migrations RENAME TO fixture_previous_migrations;
      ALTER TABLE public.employees DROP CONSTRAINT employees_salary_transfer_method_check;
      ALTER TABLE public.employees ADD CONSTRAINT employees_salary_transfer_method_check CHECK (true);
      UPDATE public.employees SET salary_transfer_method='invalid-fixture' WHERE employee_id='FIX_E';
    `);
    const beforeFailure = await snapshot();
    await assert.rejects(initialize(), (error) => {
      assert.equal(error.code, 1);
      assert.match(error.stderr, /20261103_employee_salary_transfer_v1/);
      assert.match(error.stderr, /23514/);
      assert.doesNotMatch(error.stderr, /invalid-fixture|FIX_E|postgresql:\/\//);
      return true;
    });
    assert.deepEqual(await snapshot(), beforeFailure);
    assert.equal((await pool.query("SELECT to_regclass('app_private.schema_migrations') AS ledger")).rows[0].ledger, null);

    await pool.query("UPDATE public.employees SET salary_transfer_method='instant' WHERE employee_id='FIX_E'");
    await initialize();
    assert.deepEqual(await snapshot(), expected);
    const restoredHistory = await migrations();
    assert.deepEqual(restoredHistory.map(row => row.version), originalVersions);
    for (let run = 0; run < 3; run++) {
      await initialize();
      assert.deepEqual(await migrations(), restoredHistory);
      assert.deepEqual(await snapshot(), expected);
    }
    await assert.rejects(
      pool.query("UPDATE public.employees SET salary_transfer_method='invalid-fixture' WHERE employee_id='FIX_E'"),
      { code: '23514' },
    );
  } finally {
    await pool.end();
    await dropFixtureDatabase(bootstrap, 'albaik_migration_replay_test');
    await bootstrap.end();
  }
});
