import 'dotenv/config';
import {createInterface} from 'node:readline/promises';
import {Writable} from 'node:stream';
import bcrypt from 'bcrypt';
import pg from 'pg';
import {administrationTransaction, writeAdministrationAudit} from '../src/administration.js';

if (!process.stdin.isTTY || !process.stdout.isTTY) throw new Error('Run this command in an interactive terminal.');
if (!process.env.DATABASE_URL) throw new Error('Set DATABASE_URL to the dedicated KURSUS database.');

let muted = false;
const output = new Writable({
  write(chunk, encoding, done) {
    if (!muted) process.stdout.write(chunk, encoding);
    done();
  },
});
const prompt = createInterface({input: process.stdin, output, terminal: true});
prompt.on('SIGINT', () => process.exit(130));
const pool = new pg.Pool({connectionString: process.env.DATABASE_URL});
try {
  const username = (await prompt.question('Super Admin username: ')).trim().toLowerCase();
  const email = (await prompt.question('Super Admin email: ')).trim().toLowerCase();
  if (['admin','adminloc','adminfrn','abrequests','account'].includes(username) ||
      !/^[a-z][a-z0-9_.-]{3,39}$/.test(username) || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) {
    throw new Error('Enter a valid username and email.');
  }
  async function passwordPrompt(label) {
    process.stdout.write(label);
    muted = true;
    try {
      return await prompt.question('');
    } finally {
      muted = false;
      process.stdout.write('\n');
    }
  }
  const password = await passwordPrompt('Super Admin password: ');
  const confirmation = await passwordPrompt('Repeat password: ');
  if (password !== confirmation || password.length < 16 || Buffer.byteLength(password) > 72) {
    throw new Error('Passwords must match and contain at least 16 characters and at most 72 bytes.');
  }
  const passwordHash = await bcrypt.hash(password, 12);
  await administrationTransaction(pool, async client => {
    await client.query("SELECT pg_advisory_xact_lock(hashtext('kursus-superadmin-accounts'))");
    if ((await client.query("SELECT 1 FROM public.app_user WHERE role='superadmin' LIMIT 1")).rowCount) {
      throw new Error('Initial Super Admin setup has already been completed.');
    }
    const duplicates = await client.query(
      'SELECT 1 FROM public.app_user WHERE lower(username)=ANY($1) OR lower(email)=ANY($1) OR lower(employee_id)=ANY($1)',
      [[username, email]],
    );
    if (duplicates.rowCount) throw new Error('That login is already registered.');
    await client.query(
      `INSERT INTO public.app_user (username, email, role, display_name, "passwordHash", first_login, password_changed_at)
       VALUES ($1, $2, 'superadmin', $1, $3, false, now())`,
      [username, email, passwordHash],
    );
    await writeAdministrationAudit(client, {username, role: 'superadmin'}, 'bootstrap_superadmin');
  });
  console.log('Initial Super Admin created.');
} catch (error) {
  if (error.code === '23514') {
    console.error('Super Admin setup failed: database check constraint ' + (error.constraint ?? '(unnamed)'));
    console.error('Apply the KURSUS administration migrations to this database before retrying.');
  } else {
    console.error(error.code ? 'Super Admin setup failed: ' + error.code : error.message);
  }
  process.exitCode = 1;
} finally {
  prompt.close();
  await pool.end();
}
