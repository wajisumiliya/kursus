import 'dotenv/config';
import pg from 'pg';
import { readFile } from 'node:fs/promises';
import { logDevelopmentDatabaseError } from '../src/database-diagnostics.js';
import { ensureApplicationSchema } from '../src/application-schema.js';
import { COMPANY_SLUG, CompanyDatabaseError, verifyCompanyDatabase } from '../src/company-database.js';

async function initializeCompanyDatabase(pool) {
  let client;
  let rollbackError;
  try {
    client = await pool.connect();
    await client.query('BEGIN');
    await client.query("SELECT pg_advisory_xact_lock(hashtext('albaik-company-initialization'))");
    const existing = await client.query("SELECT to_regclass('public.company_installation') AS marker");
    if (existing.rows[0].marker) {
      await verifyCompanyDatabase(client);
      console.log('Refreshing this company installation; existing records are preserved.');
    } else {
      const existingObjects = await client.query(`
        SELECT 1
        FROM pg_class AS relations
        JOIN pg_namespace AS namespaces ON namespaces.oid = relations.relnamespace
        WHERE namespaces.nspname NOT IN ('information_schema')
          AND left(namespaces.nspname, 3) <> 'pg_'
          AND NOT EXISTS (
            SELECT 1 FROM pg_depend AS dependency
            WHERE dependency.classid = 'pg_class'::regclass
              AND dependency.objid = relations.oid
              AND dependency.deptype = 'e'
          )
        LIMIT 1
      `);
      if (existingObjects.rowCount) {
        throw new CompanyDatabaseError('Refusing to initialize a database with existing relations and no NEW COMPANY marker.');
      }
      await client.query(await readFile(new URL('../schema/base.sql', import.meta.url), 'utf8'));
      await client.query('CREATE TABLE public.company_installation (company_slug text PRIMARY KEY, company_name text NOT NULL, created_at timestamptz NOT NULL DEFAULT now())');
      await client.query('INSERT INTO public.company_installation (company_slug, company_name) VALUES ($1, $2)', [COMPANY_SLUG, 'NEW COMPANY']);
    }
    await client.query('COMMIT');
  } catch (error) {
    if (!(error instanceof CompanyDatabaseError)) {
      logDevelopmentDatabaseError('initialize company schema', error);
    }
    if (client) {
      try {
        await client.query('ROLLBACK');
      } catch (rollbackFailure) {
        rollbackError = rollbackFailure;
        logDevelopmentDatabaseError('roll back company schema', rollbackFailure);
      }
    }
    throw error;
  } finally {
    client?.release(rollbackError);
  }
}

if (!process.env.DATABASE_URL) {
  console.error('DATABASE_URL must point to a dedicated NEW COMPANY database.');
  process.exit(1);
}

const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, connectionTimeoutMillis: 10000 });
try {
  await initializeCompanyDatabase(pool);
  await ensureApplicationSchema(pool);
  console.log('NEW COMPANY database initialized.');
} catch (error) {
  if (error instanceof CompanyDatabaseError) {
    console.error(error.message);
  } else {
    console.error('NEW COMPANY database initialization failed. Check connection, database ownership, and migration permissions.');
  }
  process.exitCode = 1;
} finally {
  await pool.end();
}
