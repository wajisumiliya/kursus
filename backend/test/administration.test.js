import test from 'node:test';
import assert from 'node:assert/strict';
import {spawn, execFile} from 'node:child_process';
import {once} from 'node:events';
import {randomBytes} from 'node:crypto';
import {promisify} from 'node:util';
import {fileURLToPath} from 'node:url';
import pg from 'pg';
import bcrypt from 'bcrypt';
import {dropFixtureDatabase} from './fixtures/database-cleanup.js';

const execute = promisify(execFile);
const cwd = fileURLToPath(new URL('../', import.meta.url));
const fixtureUrl = process.env.BOOTSTRAP_TEST_DATABASE_URL;

test('KURSUS administration migrates safely and enforces live account, branch, attendance and payroll controls', {
  skip: !fixtureUrl,
  timeout: 45000,
}, async () => {
  const url = new URL(fixtureUrl);
  assert.ok(['localhost', '127.0.0.1'].includes(url.hostname));
  assert.equal(url.pathname, '/albaik_bootstrap_test');
  const bootstrap = new pg.Pool({connectionString: url.toString()});
  const fixture = 'albaik_kursus_administration_' + randomBytes(6).toString('hex') + '_test';
  await bootstrap.query('CREATE DATABASE ' + fixture);
  url.pathname = '/' + fixture;
  const pool = new pg.Pool({connectionString: url.toString()});
  const password = () => randomBytes(24).toString('hex');
  const rootPassword = password();
  const adminPassword = password();
  const newAdminPassword = password();
  const branchPassword = password();
  const employeePassword = password();
  const env = {
    ...process.env,
    NODE_ENV: 'development',
    DATABASE_URL: url.toString(),
    JWT_SECRET: password(),
    ADMIN_EMAIL: 'admin@example.test',
    ADMIN_PASSWORD: adminPassword,
    PORT: '0',
  };
  let server;
  try {
    const run = script => execute(process.execPath, [script], {cwd, env});
    await run('scripts/init-clean-database.js');
    await pool.query('ALTER TABLE public.app_user RENAME CONSTRAINT app_user_role_check TO imported_role_allowlist');
    await pool.query("ALTER TABLE public.app_user ADD CONSTRAINT nonempty_role CHECK (length(role) > 0)");
    await pool.query(`
      INSERT INTO public.branches (id,name) VALUES ('SP','Sungai Petani'),('OLD','Prior branch');
      INSERT INTO public.employees (employee_id,name,branch_id) VALUES
        ('TEST001','Fixture employee','SP'),('TEST002','Outside employee','OLD'),
        ('TEST003','Second release fixture employee','OLD');
      INSERT INTO public.employee_salary_defaults (employee_id) VALUES ('TEST001');
      INSERT INTO public.payroll (id,employee_id,period,basic_salary,is_published)
        VALUES ('protected-november','TEST001','2026-11-01',2500,true);
      INSERT INTO public.attendance (id,employee_id,branch_id,attendance_date,status)
        VALUES ('previous-assignment','TEST001','OLD','2026-11-02','Present');
      UPDATE public.company_installation SET company_slug='unrelated-company';
    `);
    await assert.rejects(run('scripts/migrate-administration.js'));
    assert.equal((await pool.query("SELECT to_regclass('app_private.login_sessions') AS sessions")).rows[0].sessions, null);
    await pool.query("UPDATE public.company_installation SET company_slug='kursus-new-company'");
    const preserve = async () => (await pool.query(`
      SELECT (SELECT to_jsonb(p) - 'overtime_multiplier_applied' FROM public.payroll p WHERE id='protected-november') AS payroll,
        (SELECT to_jsonb(s) FROM public.employee_salary_defaults s WHERE employee_id='TEST001') AS salary,
        (SELECT to_jsonb(b) FROM public.branches b WHERE id='SP') AS original_branch,
        (SELECT to_jsonb(a) FROM public.attendance a WHERE id='previous-assignment') - 'approval_status' AS historical_attendance
    `)).rows[0];
    const previous = await (async () => {
      const result = await pool.query(`
        SELECT (SELECT to_jsonb(p) - 'overtime_multiplier_applied' FROM public.payroll p WHERE id='protected-november') AS payroll,
          (SELECT to_jsonb(s) FROM public.employee_salary_defaults s WHERE employee_id='TEST001') AS salary,
          (SELECT to_jsonb(b) FROM public.branches b WHERE id='SP') AS original_branch,
          (SELECT to_jsonb(a) FROM public.attendance a WHERE id='previous-assignment') AS historical_attendance
      `);
      return result.rows[0];
    })();
    await Promise.all([run('scripts/migrate-administration.js'), run('scripts/migrate-administration.js')]);
    assert.deepEqual(await preserve(), {...previous, original_branch: {...previous.original_branch, email: ''}});
    const {rows: constraints} = await pool.query(
      "SELECT conname FROM pg_constraint WHERE conrelid='public.app_user'::regclass",
    );
    assert.ok(constraints.some(row => row.conname === 'nonempty_role'));
    assert.ok(!constraints.some(row => row.conname === 'imported_role_allowlist'));
    const [rootHash, employeeHash] = await Promise.all([bcrypt.hash(rootPassword, 4), bcrypt.hash(employeePassword, 4)]);
    await pool.query(`
      INSERT INTO public.app_user (username,role,employee_id,"passwordHash",first_login)
      VALUES ('fixture.owner','superadmin',NULL,$1,false),('fixture.employee','employee','TEST001',$2,false)
    `, [rootHash, employeeHash]);
    await assert.rejects(pool.query("UPDATE public.app_user SET is_active=false WHERE username='fixture.owner'"), {code: '23514'});
    await assert.rejects(pool.query("DELETE FROM public.app_user WHERE username='fixture.owner'"), {code: '23514'});

    await pool.query(
      'INSERT INTO public.app_user (username,role) VALUES ($1,$2)',
      ['fixture.concurrent.owner', 'superadmin'],
    );
    const first = await pool.connect();
    const second = await pool.connect();
    try {
      await first.query('BEGIN ISOLATION LEVEL REPEATABLE READ');
      await second.query('BEGIN ISOLATION LEVEL REPEATABLE READ');
      await second.query('SELECT 1 FROM public.app_user');
      await first.query("UPDATE public.app_user SET is_active=false WHERE username='fixture.concurrent.owner'");
      await first.query('COMMIT');
      await assert.rejects(
        second.query("UPDATE public.app_user SET is_active=false WHERE username='fixture.owner'"),
        {code: '40001'},
      );
    } finally {
      await first.query('ROLLBACK');
      await second.query('ROLLBACK');
      first.release();
      second.release();
    }

    server = spawn(process.execPath, ['src/server.js'], {cwd, env, stdio: ['ignore', 'pipe', 'pipe']});
    let output = '';
    server.stderr.on('data', chunk => { output += chunk; });
    server.stdout.on('data', chunk => { output += chunk; });
    let port;
    for (let attempt = 0; attempt < 80 && port == null && server.exitCode == null; attempt++) {
      await new Promise(resolve => setTimeout(resolve, 100));
      const match = output.match(/PORT:\s*(\d+)/);
      if (match) port = Number(match[1]);
    }
    assert.ok(port, 'API failed to start: ' + output);
    async function request(path, {token, method = 'GET', body, status = 200} = {}) {
      const response = await fetch('http://127.0.0.1:' + port + path, {
        method,
        headers: {
          ...(token && {Authorization: 'Bearer ' + token}),
          ...(body && {'Content-Type': 'application/json'}),
        },
        body: body ? JSON.stringify(body) : undefined,
      });
      const result = await response.json();
      assert.equal(response.status, status, method + ' ' + path + ' ' + JSON.stringify(response.status === status ? '' : result.message));
      return result;
    }
    const login = (username, password, status) => request('/api/auth/login', {method: 'POST', body: {username,password}, status});
    const patch = (path, token, body, status) => request(path, {method: 'PATCH', token, body, status});
    const post = (path, token, body, status) => request(path, {method: 'POST', token, body, status});
    const base = '/api/administration';
    const rootLogin = await login('fixture.owner', rootPassword);
    assert.equal(rootLogin.user.role, 'superadmin');
    const root = rootLogin.accessToken;
    const adminLogin = await login('ADMIN', adminPassword);
    assert.equal(adminLogin.user.role, 'admin');
    const admin = adminLogin.accessToken;
    await request(base + '/admins', {status: 401});
    await request(base + '/admins', {token: admin, status: 403});
    await request(base + '/settings', {token: admin, status: 403});
    await login('fixture.employee', employeePassword, 401);
    await post(base + '/admins', root, {
      username: 'fixture.admin', display_name: 'Fixture admin', email: 'fixture.admin@example.test',
      is_active: true, password: newAdminPassword, role: 'superadmin',
    });
    const firstLogin = await login('fixture.admin', newAdminPassword);
    assert.equal(firstLogin.accessToken, undefined);
    assert.equal(firstLogin.user.role, 'admin');
    assert.ok(firstLogin.verificationId);
    const adminPath = base + '/admins/fixture.admin';
    const resetPassword = password();
    await patch(adminPath, root, {
      display_name: 'Edited administrator', email: 'fixture.admin@example.test',
      is_active: true, password: resetPassword,
    });
    await post('/api/auth/set-password', null, {verificationId: firstLogin.verificationId, newPassword: password()}, 403);
    const resetLogin = await login('fixture.admin', resetPassword);
    const newAdmin = (await post('/api/auth/set-password', null, {
      verificationId: resetLogin.verificationId, newPassword: password(),
    })).accessToken;
    await patch(adminPath + '/delegations', newAdmin, {delegations: ['access_settings']}, 403);
    await patch(adminPath + '/delegations', root, {delegations: ['access_settings']});
    assert.deepEqual((await request(base + '/capabilities', {token: newAdmin})).delegations, ['access_settings']);
    await request(base + '/settings', {token: newAdmin});
    await request(base + '/settings?group=payroll', {token: newAdmin, status: 403});
    await patch(adminPath + '/delegations', root, {delegations: []});
    await request(base + '/settings', {token: newAdmin, status: 403});
    await post(adminPath + '/revoke', root);
    await request('/api/auth/me', {token: newAdmin, status: 401});

    const branchDetails = {id: 'NEW', name: 'New branch', email: 'branch@example.test', is_active: true};
    await post(base + '/branches', admin, branchDetails);
    await post(base + '/branches', admin, {...branchDetails, id: 'new'}, 409);
    const branchData = await request('/api/branches', {token: admin});
    assert.ok(branchData.branches.some(branch => branch.id === 'NEW'));
    await post(base + '/branches/SP/login', admin, {username: 'fixture.branch', password: branchPassword});
    await login('fixture.branch', branchPassword, 401);
    await patch(base + '/settings', root, {settings: {branch_login: true, employee_login: true}});
    const employee = (await login('fixture.employee', employeePassword)).accessToken;
    await request('/api/employees/TEST001', {token: employee, status: 403});
    assert.equal((await request('/api/employees', {token: employee})).employees[0].address, undefined);
    await patch(base + '/settings', root, {settings: {employee_profile_view: true, employee_profile_edit: true}});
    await request('/api/employees/TEST001', {token: employee});
    await request('/api/employees/TEST002', {token: employee, status: 403});
    await patch('/api/employee-self-service/contact', employee, {phone: '', address: ''});
    await patch(base + '/settings', root, {settings: {employee_profile_view: false, employee_profile_edit: false}});
    await request('/api/employees/TEST001', {token: employee, status: 403});
    await patch('/api/employee-self-service/contact', employee, {phone: '', address: ''}, 403);
    await request('/api/employee-self-service/payslip-download', {token: employee, status: 403});
    await request(base + '/branches', {token: employee, status: 403});
    const branch = (await login('fixture.branch', branchPassword)).accessToken;
    const sheet = {employee_id: 'TEST001', attendance_date: '2026-11-03', status: 'Present'};
    await post('/api/attendance-sheet/save', branch, {attendance: sheet}, 403);
    const registration = {name: 'Fixture new hire', department: 'Operations', branch_id: 'OLD', status: 'APPROVED'};
    await post('/api/branch-staff/registration', branch, registration, 403);
    const staffing = {branch_employee_register: true, branch_employee_edit: true};
    await patch(base + '/settings', root, {settings: staffing});
    await post('/api/branch-staff/registration', branch, registration, 403);
    await patch(base + '/branches/SP/permissions', root, {permissions: staffing});
    const requested = (await post('/api/branch-staff/registration', branch, registration)).request;
    assert.deepEqual((await pool.query('SELECT branch_id,status FROM public.employee_requests WHERE id=$1', [requested.id])).rows[0],
      {branch_id: 'SP', status: 'PENDING'});
    await patch('/api/branch-staff/TEST002', branch, {department: 'Operations'}, 404);
    await patch('/api/branch-staff/TEST001', branch, {department: 'Operations', bank_account: 'blocked'}, 400);
    await patch('/api/branch-staff/TEST001', branch, {department: 'Operations', designation: 'Assistant'});
    await patch(base + '/settings', root, {settings: {branch_employee_edit: false}});
    await patch('/api/branch-staff/TEST001', branch, {department: 'Operations'}, 403);
    const overtime = {employee_id: 'TEST001', overtime_date: '2026-11-04', overtime_start: '23:30',
      overtime_end: '00:30', reason: 'Fixture overtime', status: 'approved', requested_minutes: 900};
    const leave = {employee_id: 'TEST001', leave_type: 'Unpaid Leave', start_date: '2026-11-05',
      end_date: '2026-11-06', reason: 'Fixture leave', status: 'approved', total_days: 8};
    await post('/api/branch-staff/overtime-requests', branch, overtime, 403);
    const submissions = {branch_overtime_submit: true, branch_leave_apply: true};
    await patch(base + '/settings', root, {settings: submissions});
    await post('/api/branch-staff/leave-requests', branch, leave, 403);
    await patch(base + '/branches/SP/permissions', root, {permissions: submissions});
    await post('/api/branch-staff/overtime-requests', branch, {...overtime, employee_id: 'TEST002'}, 404);
    const submittedOt = (await post('/api/branch-staff/overtime-requests', branch, overtime)).request;
    assert.equal(submittedOt.status, 'pending_branch');
    assert.equal(submittedOt.requested_minutes, 60);
    await post('/api/branch-staff/overtime-requests', branch, overtime, 409);
    const submittedLeave = (await post('/api/branch-staff/leave-requests', branch, leave)).request;
    assert.equal(submittedLeave.status, 'pending_branch');
    assert.equal(submittedLeave.total_days, 2);
    await patch(base + '/settings', root, {settings: {branch_leave_apply: false}});
    await post('/api/branch-staff/leave-requests', branch, leave, 403);
    await request('/api/ot-requests', {token: branch, status: 403});
    await request('/api/leave-requests', {token: branch, status: 403});
    const roster = {rosters: [{employee_id: 'TEST002', roster_date: '2026-11-03', assignment_type: 'OFF'}]};
    await post('/api/attendance-sheet/rosters', branch, roster, 403);
    const reviewPermissions = {branch_overtime_approve: true, branch_leave_approve: true, branch_roster_manage: true};
    await patch(base + '/branches/SP/permissions', root, {permissions: reviewPermissions});
    await request('/api/ot-requests', {token: branch, status: 403});
    await patch(base + '/settings', root, {settings: reviewPermissions});
    await request('/api/ot-requests', {token: branch});
    await request('/api/leave-requests', {token: branch});
    await post('/api/attendance-sheet/rosters', branch, roster, 403);
    await patch(base + '/settings', root, {settings: {branch_overtime_approve: false}});
    await request('/api/ot-requests', {token: branch, status: 403});
    const permissions = {
      branch_dashboard: true, branch_attendance_view: true, branch_attendance_entry: true,
      branch_attendance_edit: true, branch_attendance_submit: true,
    };
    await patch(base + '/branches/SP/permissions', root, {permissions});
    await post('/api/attendance-sheet/save', branch, {attendance: sheet}, 403);
    await patch(base + '/settings', root, {settings: permissions});
    assert.deepEqual((await request('/api/employees', {token: branch})).employees.map(x => x.employee_id), ['TEST001']);
    await request('/api/attendance?branch_id=OLD', {token: branch, status: 403});
    await post('/api/attendance-sheet/save', branch, {attendance: {...sheet, employee_id: 'TEST002'}}, 403);
    const row = (await post('/api/attendance-sheet/save', branch, {attendance: sheet})).attendance;
    assert.equal(row.branch_id, 'SP');
    const submission = {employee_id: 'TEST001', start: '2026-11-01', end: '2026-12-01'};
    assert.equal((await post('/api/attendance-sheet/submit', branch, submission)).updated, 1);
    const attendanceReview = base + '/attendance-review';
    await request(attendanceReview + '?month=invalid', {token: admin, status: 400});
    assert.ok((await request(attendanceReview + '?month=2026-11', {token: admin})).attendance.some(entry => entry.id === row.id));
    assert.ok(!(await request(attendanceReview + '?month=2026-10', {token: admin})).attendance.some(entry => entry.id === row.id));
    const review = base + '/attendance-review/' + row.id;
    await patch(review, admin, {decision: 'approve'});
    await post('/api/attendance-sheet/save', admin, {attendance: sheet}, 409);
    await patch(review, admin, {decision: 'reopen'}, 400);
    await patch(review, admin, {decision: 'reopen', reason: 'Correct fixture times'});
    await post('/api/attendance-sheet/save', branch, {attendance: sheet});
    await post('/api/attendance-sheet/submit', admin, submission);
    await patch(review, root, {decision: 'return', reason: 'Review fixture times'});
    await patch(base + '/settings', root, {settings: {branch_attendance_edit: false}});
    await post('/api/attendance-sheet/save', branch, {attendance: sheet}, 403);

    await patch(base + '/branches/NEW', admin, {...branchDetails, is_active: false});
    assert.ok(!(await request('/api/branches', {token: admin})).branches.some(x => x.id === 'NEW'));
    await patch(base + '/branches/NEW', admin, branchDetails);
    await post('/api/data/rpc/transfer_staff', root, {
      p_employee_id: 'TEST001', p_to_branch_id: 'NEW', p_effective_date: '2026-11-27', p_reason: 'Fixture transfer',
    });
    assert.equal((await pool.query("SELECT branch_id FROM public.employees WHERE employee_id='TEST001'")).rows[0].branch_id, 'NEW');
    const {rows: history} = await pool.query("SELECT from_branch_id,to_branch_id,effective_date::text FROM public.staff_transfer_history WHERE employee_id='TEST001'");
    assert.deepEqual(history, [{from_branch_id: 'SP', to_branch_id: 'NEW', effective_date: '2026-11-27'}]);
    assert.equal((await pool.query("SELECT branch_id FROM app_private.salary_report_branch_assignments WHERE employee_id='TEST001' AND period='2026-11-01'")).rows[0].branch_id, 'SP');
    assert.equal((await request('/api/employees', {token: branch})).employees.length, 0);
    const reportPath = '/api/branch-reports/';
    await request(reportPath + 'payroll?month=2026-11', {token: branch, status: 403});
    const reports = {branch_payroll_view: true, branch_payslip_access: true, branch_report_access: true};
    await patch(base + '/settings', root, {settings: reports});
    await request(reportPath + 'payslips?month=2026-11', {token: branch, status: 403});
    await patch(base + '/branches/SP/permissions', root, {permissions: reports});
    const oldPayslips = (await request(reportPath + 'payslips?month=2026-11&branch=NEW', {token: branch})).rows;
    assert.deepEqual(oldPayslips.map(row => row.id), ['protected-november']);
    assert.equal(oldPayslips[0].bank_account, undefined);
    await post(base + '/branches/NEW/login', admin, {username: 'fixture.new.branch', password: branchPassword});
    await patch(base + '/branches/NEW/permissions', root, {permissions: reports});
    const newBranch = (await login('fixture.new.branch', branchPassword)).accessToken;
    assert.deepEqual((await request(reportPath + 'payslips?month=2026-11&branch=SP', {token: newBranch})).rows, []);
    const attendanceReport = (await request(reportPath + 'attendance?month=2026-11', {token: branch})).rows;
    assert.ok(attendanceReport.some(row => row.employee_id === 'TEST001'));
    await patch(base + '/settings', root, {settings: {branch_payslip_access: false}});
    await request(reportPath + 'payslips?month=2026-11', {token: branch, status: 403});
    const modulePath = base + '/settings?group=modules';
    await request(modulePath, {token: admin, status: 403});
    await patch(modulePath, root, {settings: {attendance_printing_enabled: false, roster_maintenance_enabled: false,
      attendance_entry_enabled: false, attendance_editing_enabled: false}});
    await request('/api/attendance-sheet/print-permission', {token: admin, status: 403});
    await post('/api/attendance-sheet/rosters', admin, {rosters: []}, 403);
    await assert.rejects(pool.query("INSERT INTO public.attendance (employee_id,branch_id,attendance_date) VALUES ('TEST003','OLD','2026-11-15')"), {code: '42501'});
    await assert.rejects(pool.query("UPDATE public.attendance SET status='Absent' WHERE id='previous-assignment'"), {code: '42501'});
    await patch(modulePath, root, {settings: {attendance_editing_enabled: true, attendance_printing_enabled: true}});
    await pool.query("INSERT INTO public.attendance (employee_id,branch_id,attendance_date,status) VALUES ('TEST001','OLD','2026-11-02','Present') ON CONFLICT (employee_id,attendance_date) DO UPDATE SET status=excluded.status");
    await patch(modulePath, root, {settings: {salary_settings_maintenance_enabled: false,
      salary_reports_enabled: false, bank_salary_export_enabled: false}});
    await request('/api/reports/salary', {token: admin, status: 403});
    await request('/api/reports/salary/branch-assignments', {token: admin, status: 403});
    await request('/api/admin/bank-export-permission', {token: admin, status: 403});
    await request('/api/data/employee_salary_defaults', {token: admin});
    await patch('/api/data/employee_salary_defaults?employee_id=eq.TEST001', admin, {basic_salary: 3200}, 403);
    await assert.rejects(pool.query("UPDATE public.employee_salary_defaults SET inc_details='manual' WHERE employee_id='TEST001'"), {code: '42501'});
    await patch(modulePath, root, {settings: {bank_salary_export_enabled: true}});
    await request('/api/admin/bank-export-permission', {token: admin});
    await request('/api/attendance-sheet/print-permission', {token: admin});
    await patch(base + '/settings', root, {settings: {branch_login: false, employee_login: false}});
    await request('/api/auth/me', {token: employee, status: 403});
    await request('/api/auth/me', {token: branch, status: 403});

    const pay = {employee_id: 'TEST002', period: '2026-12-01', basic_salary: 2500};
    await patch(base + '/settings?group=payroll', root, {settings: {payroll_generation: false}});
    await post('/api/data/payroll', admin, pay, 403);
    await patch(base + '/settings?group=payroll', root, {settings: {payroll_generation: true, payslip_publishing: false}});
    await post('/api/data/payroll', admin, {...pay, is_published: true}, 403);
    await assert.rejects(pool.query("INSERT INTO public.payroll (employee_id,period,is_published) VALUES ('TEST002','2026-12-01',true)"), {code: '42501'});
    await patch(base + '/settings?group=payroll', root, {settings: {payslip_publishing: true}});
    await pool.query("INSERT INTO public.payroll (employee_id,period,is_published) VALUES ('TEST002','2026-12-01',true)");
    await patch(base + '/settings?group=payroll', root, {settings: {payroll_require_approval: true}});
    const november = (await request(base + '/payroll-review?period=2026-11', {token: root})).payroll;
    assert.ok(november.some(item => item.id === 'protected-november' && item.is_published));
    await patch(base + '/payroll-review/protected-november', admin, {decision: 'reopen', reason: 'No historical changes'}, 409);
    const {rows: pending} = await pool.query(
      "INSERT INTO public.payroll (employee_id,period,basic_salary) VALUES ('TEST002','2027-01-01',2500) RETURNING id",
    );
    const draftId = pending[0].id;
    const draft = base + '/payroll-review/' + draftId;
    await assert.rejects(pool.query('UPDATE public.payroll SET is_published=true WHERE id=$1', [draftId]), {code: '23514'});
    await patch(draft, admin, {decision: 'approve'});
    await assert.rejects(pool.query('UPDATE public.payroll SET basic_salary=2600 WHERE id=$1', [draftId]), {code: '23514'});
    await patch(draft, root, {decision: 'reopen', reason: 'Correct fixture amount'});
    await pool.query('UPDATE public.payroll SET basic_salary=2600 WHERE id=$1', [draftId]);
    await patch(draft, root, {decision: 'approve'});
    await pool.query('UPDATE public.payroll SET is_published=true WHERE id=$1', [draftId]);
    const {rows: scheduled} = await pool.query(
      `INSERT INTO public.payroll (employee_id,period,basic_salary) VALUES
        ('TEST002','2027-02-01',2900), ('TEST003','2027-02-01',2900) RETURNING id,employee_id`,
    );
    const accepted = scheduled.find(row => row.employee_id === 'TEST002').id;
    const waiting = scheduled.find(row => row.employee_id === 'TEST003').id;
    await patch(base + '/payroll-review/' + accepted, root, {decision: 'approve'});
    const {rows: [schedule]} = await pool.query(
      `INSERT INTO public.payslip_release_schedules (payroll_month, release_at, scheduled_by)
       VALUES ('2027-02-01', now()-interval '5 minutes', 'fixture.owner') RETURNING id`,
    );
    await pool.query('SELECT public.release_due_payslips($1)', [schedule.id]);
    const scheduledState = async () => (await pool.query(
      "SELECT employee_id,is_published FROM public.payroll WHERE period='2027-02-01' ORDER BY employee_id",
    )).rows.map(row => row.is_published);
    assert.deepEqual(await scheduledState(), [true, false]);
    assert.equal((await pool.query('SELECT released_at FROM public.payslip_release_schedules WHERE id=$1', [schedule.id])).rows[0].released_at, null);
    await patch(base + '/payroll-review/' + waiting, admin, {decision: 'approve'});
    await pool.query('SELECT public.release_due_payslips($1)', [schedule.id]);
    assert.deepEqual(await scheduledState(), [true, true]);
    assert.ok((await pool.query('SELECT released_at FROM public.payslip_release_schedules WHERE id=$1', [schedule.id])).rows[0].released_at);
    const {rows: [dates]} = await pool.query(`
      SELECT to_char(now() AT TIME ZONE 'Asia/Kuala_Lumpur','YYYY-MM') AS current_month,
        to_char((now() AT TIME ZONE 'Asia/Kuala_Lumpur') + interval '3 months','YYYY-MM') AS future
    `);
    const policy = {effective_month: dates.future, require_approval: true, lock_after_approval: true, reason: 'Annual review'};
    await post(base + '/payroll-policy', admin, policy, 403);
    await post(base + '/payroll-policy', root, {...policy, effective_month: dates.current_month}, 400);
    await patch(base + '/settings?group=payroll', root, {settings: {payroll_require_approval: false}});
    await post(base + '/payroll-policy', root, {...policy, normal_overtime_multiplier: 1.25}, 400);
    await post(base + '/payroll-policy', root, {...policy, overtime_payout_cutoff: 6}, 400);
    await post(base + '/payroll-policy', root, {...policy, shortage_waiver_threshold: 9}, 400);
    await post(base + '/payroll-policy', root, {...policy, normal_overtime_multiplier: 1.75,
      overtime_payout_cutoff: 2.5, shortage_waiver_threshold: 15});
    const getRules = month => request('/api/payroll-rules/normal-overtime?month=' + month, {token: admin});
    assert.deepEqual(await getRules(dates.current_month),
      {multiplier: 1.5, overtime_payout_cutoff: 5, shortage_waiver_threshold: 10});
    assert.deepEqual(await getRules(dates.future),
      {multiplier: 1.75, overtime_payout_cutoff: 2.5, shortage_waiver_threshold: 15});
    assert.equal((await request('/api/payroll-rules/normal-overtime?month=' + dates.future, {token: admin})).multiplier, 1.75);
    assert.equal((await request('/api/payroll-rules/normal-overtime?month=' + dates.current_month, {token: admin})).multiplier, 1.5);
    await assert.rejects(pool.query(
      "INSERT INTO public.payroll (employee_id,period,overtime_multiplier_applied) VALUES ('TEST001',$1,1.5)",
      [dates.future + '-01'],
    ), /overtime rule has changed/);
    await pool.query("INSERT INTO public.payroll (employee_id,period,overtime_multiplier_applied) VALUES ('TEST001',$1,1.75)", [dates.future + '-01']);
    await post(base + '/payroll-policy', root, policy);

    const versions = (await request(base + '/payroll-policy', {token: root})).versions;
    assert.equal(Number(versions[0].overtime_payout_cutoff), 2.5);
    assert.equal(Number(versions[0].shortage_waiver_threshold), 15);
    assert.equal(versions[0].effective_month, dates.future + '-01');
    await assert.rejects(
      pool.query("UPDATE public.payroll SET is_published=true WHERE employee_id='TEST001' AND period=$1", [dates.future + '-01']),
      {code: '23514'},
    );
    const overtimeRulesPath = base + '/overtime-rules';
    const companyRule = {employee_id: null, effective_month: dates.future, multiplier: 2, reason: 'Company adjustment'};
    const employeeRule = {...companyRule, employee_id: 'TEST001', multiplier: 2.5, reason: 'Employee exception'};
    await post(overtimeRulesPath, admin, companyRule, 403);
    await post(overtimeRulesPath, root, {...companyRule, effective_month: dates.current_month}, 400);
    await post(overtimeRulesPath, root, companyRule);
    await post(overtimeRulesPath, root, employeeRule);
    const resolved = await request('/api/payroll-rules/normal-overtime?month=' + dates.future +
      '&employee_id=TEST001&employee_id=TEST002', {token: admin});
    assert.equal(resolved.multiplier, 2);
    assert.deepEqual(resolved.employee_multipliers, {TEST001: 2.5, TEST002: 2});
    const ruleHistory = await request(overtimeRulesPath, {token: root});
    assert.equal(ruleHistory.versions.length, 2);
    assert.ok(ruleHistory.employees.some(item => item.employee_id === 'TEST001'));
    await assert.rejects(pool.query("UPDATE public.payroll SET overtime_multiplier_applied=2 WHERE employee_id='TEST001' AND period=$1",
      [dates.future + '-01']), /overtime rule has changed/);
    await pool.query("UPDATE public.payroll SET overtime_multiplier_applied=2.5 WHERE employee_id='TEST001' AND period=$1", [dates.future + '-01']);
    await post(overtimeRulesPath, root, {...employeeRule, multiplier: null, reason: 'Return to company rate'});
    assert.deepEqual((await request('/api/payroll-rules/normal-overtime?month=' + dates.future +
      '&employee_id=TEST001', {token: admin})).employee_multipliers, {TEST001: 2});
    assert.equal((await getRules(dates.current_month)).multiplier, 1.5);
    const allowancesPath = base + '/recurring-allowances';
    const companyAllowance = {employee_id: null, effective_month: dates.future, component: 'elaun_makanan',
      amount: 100, reason: 'Company meal allowance'};
    await post(allowancesPath, admin, companyAllowance, 403);
    await post(allowancesPath, root, companyAllowance, 403);
    await patch(modulePath, root, {settings: {salary_settings_maintenance_enabled: true}});
    await post(allowancesPath, root, {...companyAllowance, component: 'epf_employee'}, 400);
    await post(allowancesPath, root, {...companyAllowance, effective_month: dates.current_month}, 400);
    await post(allowancesPath, root, companyAllowance);
    const employeeAllowance = {...companyAllowance, employee_id: 'TEST001', amount: 0, reason: 'Employee exception'};
    await post(allowancesPath, root, employeeAllowance);
    const allowanceRules = month => request('/api/payroll-rules/normal-overtime?month=' + month +
      '&employee_id=TEST001&employee_id=TEST002', {token: admin});
    assert.ok(Object.hasOwn((await allowanceRules(dates.current_month)).employee_default_allowances.TEST001, 'elaun_makanan'));
    assert.deepEqual((await allowanceRules(dates.current_month)).employee_allowances, {TEST001: {}, TEST002: {}});
    assert.deepEqual((await allowanceRules(dates.future)).employee_allowances,
      {TEST001: {elaun_makanan: 0}, TEST002: {elaun_makanan: 100}});
    await post(allowancesPath, root, {...employeeAllowance, amount: null, reason: 'Apply company meal allowance'});
    assert.deepEqual((await allowanceRules(dates.future)).employee_allowances,
      {TEST001: {elaun_makanan: 100}, TEST002: {elaun_makanan: 100}});
    await post(allowancesPath, root, {...companyAllowance, amount: null, reason: 'Restore salary defaults'});
    assert.deepEqual((await allowanceRules(dates.future)).employee_allowances, {TEST001: {}, TEST002: {}});
    assert.equal((await request(allowancesPath, {token: root})).versions.length, 4);
    const itemsPath = base + '/payroll-one-offs';
    const bonus = {employee_id: 'TEST001', month: dates.future, component: 'bonus', amount: 140.5, reason: 'Approved bonus'};
    await post(itemsPath, admin, bonus, 403);
    const item = (await post(itemsPath, root, bonus)).item;
    await post(itemsPath, root, bonus, 409);
    assert.equal((await pool.query("SELECT bonus FROM public.payroll WHERE employee_id='TEST001' AND period=$1",
      [dates.future + '-01'])).rows[0].bonus, null);
    await post(itemsPath + '/' + item.id + '/decision', root, {decision: 'apply'}, 400);
    await post(itemsPath + '/' + item.id + '/decision', root, {decision: 'apply', reviewed: true});
    assert.equal(Number((await pool.query("SELECT bonus FROM public.payroll WHERE employee_id='TEST001' AND period=$1",
      [dates.future + '-01'])).rows[0].bonus), 140.5);
    await post(itemsPath + '/' + item.id + '/decision', root, {decision: 'apply', reviewed: true}, 409);
    const draftWithOneOff = (await pool.query(
      "SELECT id FROM public.payroll WHERE employee_id='TEST001' AND period=$1", [dates.future + '-01'],
    )).rows[0].id;
    const reviewPath = base + '/payroll-review/' + draftWithOneOff;
    await patch(reviewPath, admin, {decision: 'approve'}, 409);
    await assert.rejects(pool.query('UPDATE public.payroll SET is_published=true WHERE id=$1', [draftWithOneOff]), {code: '23514'});
    await post(itemsPath + '/' + item.id + '/review', root, {reason: 'Checked deductions and tax'});
    const readiness = async () => (await pool.query(
      'SELECT app_private.payroll_one_offs_ready(p) AS ready FROM public.payroll p WHERE id=$1', [draftWithOneOff],
    )).rows[0].ready;
    assert.equal(await readiness(), true);
    await pool.query('UPDATE public.payroll SET pcb=pcb+1 WHERE id=$1', [draftWithOneOff]);
    assert.equal(await readiness(), false);
    await patch(reviewPath, admin, {decision: 'approve'}, 409);
    await post(itemsPath + '/' + item.id + '/review', root, {reason: 'Checked revised tax'});
    await patch(reviewPath, admin, {decision: 'approve'});
    const pendingCommission = (await post(itemsPath, root, {...bonus, component: 'commission'})).item;
    const releasePath = base + '/payslip-release';
    const releaseAt = new Date(Date.now() + 5 * 60 * 1000).toISOString();
    await request(releasePath + '?month=' + dates.future, {token: admin, status: 403});
    const releaseOverview = await request(releasePath + '?month=' + dates.future, {token: root});
    assert.ok(releaseOverview.one_off_review >= 1);
    const oneOffSchedule = await post(releasePath, root, {month: dates.future, release_at: releaseAt});
    assert.equal(oneOffSchedule.released, false);
    const legacyQueue = await post('/api/data/rpc/schedule_monthly_payslip_release', admin, {
      p_payroll_month: dates.future + '-01', p_release_at: releaseAt, p_increment_employees: [],
    });
    assert.equal(legacyQueue.schedule_id, oneOffSchedule.schedule_id);
    assert.equal((await pool.query('SELECT is_published FROM public.payroll WHERE id=$1', [draftWithOneOff])).rows[0].is_published, false);
    await pool.query("UPDATE public.payslip_release_schedules SET release_at=now()-interval '5 minutes' WHERE id=$1",
      [oneOffSchedule.schedule_id]);
    await pool.query('SELECT public.release_due_payslips($1)', [oneOffSchedule.schedule_id]);
    const isReleased = async () => (await pool.query(
      'SELECT is_published FROM public.payroll WHERE id=$1', [draftWithOneOff],
    )).rows[0].is_published;
    assert.equal(await isReleased(), false);
    await post(itemsPath + '/' + pendingCommission.id + '/decision', root, {decision: 'cancel'});
    await pool.query('SELECT public.release_due_payslips($1)', [oneOffSchedule.schedule_id]);
    assert.equal(await isReleased(), true);
    const archived = (await post(itemsPath, root, {...bonus, month: '2026-11'})).item;
    await post(itemsPath + '/' + archived.id + '/decision', root, {decision: 'apply', reviewed: true}, 409);
    await post(itemsPath + '/' + archived.id + '/decision', root, {decision: 'cancel'});
    assert.deepEqual(new Set((await request(itemsPath, {token: root})).items.map(item => item.status)),
      new Set(['applied', 'cancelled']));
    const recentEvents = (await request(base + '/audit', {token: root})).events;
    assert.ok(recentEvents.some(event => event.operation === 'overtime_rule_scheduled'));
    const {rows: events} = await pool.query('SELECT operation, previous_value, new_value FROM app_private.administration_audit');
    for (const operation of ['login_failed', 'admin_delegation_change', 'attendance_submit', 'attendance_approve',
      'attendance_reopen', 'branch_update', 'employee_transfer', 'payroll_create', 'payslip_publish', 'payroll_approve', 'payroll_reopen', 'payroll_policy_scheduled', 'overtime_rule_scheduled', 'recurring_allowance_scheduled', 'payroll_one_off_applied', 'payroll_one_off_review_recorded', 'payslip_release_scheduled']) {
      assert.ok(events.some(event => event.operation === operation), 'Missing audit: ' + operation);
    }
    assert.ok(!JSON.stringify(events).includes(resetPassword));
    assert.deepEqual(await preserve(), {...previous, original_branch: {...previous.original_branch, email: ''}});
    await patch(base + '/admins/' + encodeURIComponent(adminLogin.user.username) + '/scope', root, {
      scope: {branch_ids: ['SP'], permissions: ['branch_management','payroll_review']},
    });
    assert.deepEqual((await request('/api/auth/me', {token: admin})).user.adminScope.branch_ids, ['SP']);
    assert.deepEqual((await request(base + '/branches', {token: admin})).branches.map(item => item.id), ['SP']);
    await patch(base + '/branches/NEW', admin, branchDetails, 403);
    await post(base + '/branches', admin, {...branchDetails, id: 'OUTSIDE'}, 403);
    await request('/api/data/employees', {token: admin, status: 403});
    await request(base + '/attendance-review', {token: admin, status: 403});
    const scopedPayroll = (await request(base + '/payroll-review?period=2026-11', {token: admin})).payroll;
    assert.deepEqual(scopedPayroll.map(row => [row.id, row.branch_id]), [['protected-november','SP']]);
    await patch(base + '/admins/' + encodeURIComponent(adminLogin.user.username) + '/scope', root, {scope: null});
    assert.equal((await request('/api/auth/me', {token: admin})).user.adminScope, null);
    const ownerAccess = base + '/owners';
    const temporary = password();
    const renewed = password();
    const clientPassword = password();
    const invite = {username: 'client.owner', display_name: 'Client Owner', email: 'client-owner@example.test',
      password: temporary, current_password: rootPassword, is_active: true};
    await request(ownerAccess, {token: admin, status: 403});
    await post(ownerAccess, admin, invite, 403);
    await post(ownerAccess, root, {...invite, current_password: 'incorrect'}, 403);
    await post(ownerAccess, root, invite);
    await pool.query("UPDATE public.app_user SET temporary_password_expires_at=now()-interval '1 hour' WHERE username='client.owner'");
    await login('client.owner', temporary, 401);
    await post(ownerAccess + '/client.owner/renew', root, {password: renewed, current_password: rootPassword});
    await login('client.owner', temporary, 401);
    const invitation = await login('client.owner', renewed);
    assert.equal(invitation.accessToken, undefined);
    assert.equal(invitation.requiresPasswordChange, true);
    await post('/api/auth/set-password', null, {verificationId: invitation.verificationId, newPassword: 'short-within'}, 400);
    const clientOwner = await post('/api/auth/set-password', null, {verificationId: invitation.verificationId, newPassword: clientPassword});
    assert.equal(clientOwner.user.role, 'superadmin');
    assert.ok(clientOwner.accessToken);
    const owners = await request(ownerAccess, {token: clientOwner.accessToken});
    assert.equal(owners.current_owner, 'client.owner');
    assert.equal(owners.owners.find(owner => owner.username === 'client.owner').temporary_password_expires_at, null);
    assert.equal(JSON.stringify(owners).includes(renewed), false);
    await patch(ownerAccess + '/client.owner', clientOwner.accessToken, {is_active: false, current_password: clientPassword}, 409);
    await patch(ownerAccess + '/fixture.owner', clientOwner.accessToken, {is_active: false, current_password: clientPassword});
    await request('/api/auth/me', {token: root, status: 403});
    await request('/api/auth/me', {token: clientOwner.accessToken});
    await post('/api/auth/logout', admin);
    await request('/api/auth/me', {token: admin, status: 401});
  } finally {
    if (server && server.exitCode == null && server.signalCode == null) {
      server.kill();
      await once(server, 'exit');
    }
    await pool.end();
    await dropFixtureDatabase(bootstrap, fixture);
    await bootstrap.end();
  }
});
