import bcrypt from 'bcrypt';
import {adminOperationalScope, adminScopedRouteAllowed, administrationTransaction, branchPermissionKeys, branchPermissions, employeePermissionKeys, operationalModuleKeys, writeAdministrationAudit} from './administration.js';

const accountFields = 'username, email, display_name, is_active';
const accessSettings = new Set(['branch_login', 'employee_login', 'attendance_lock_after_approval', ...branchPermissionKeys, ...employeePermissionKeys]);
const payrollSettings = new Set(['payroll_generation', 'payslip_publishing', 'payroll_require_approval', 'payroll_lock_after_approval']);
const allowanceComponents = ['elaun_kedatangan', 'elaun_perkhidmatan', 'elaun_kerajinan', 'elaun_makanan'];
const settingGroups = new Map([['access', accessSettings], ['payroll', payrollSettings], ['modules', new Set(operationalModuleKeys)]]);
const delegations = ['access_settings', 'payroll_controls'];
const adminOperations = ['branch_management', 'attendance_review', 'payroll_review'];

class AdministrationError extends Error {
  constructor(status, message) {
    super(message);
    this.status = status;
  }
}

export function registerAdministrationRoutes(app, pool, authenticate, ownerChangeLimiter) {
  function superadmin(req, res, next) {
    if (req.user.role !== 'superadmin') return res.status(403).json({message: 'Super Admin access required.'});
    next();
  }

  const run = handler => async (req, res) => {
    try {
      res.set('Cache-Control', 'no-store');
      const result = await handler(req);
      res.json(result);
    } catch (error) {
      if (error instanceof AdministrationError) return res.status(error.status).json({message: error.message});
      if (error.code === '23505') return res.status(409).json({message: 'That record already exists.'});
      console.error('Administration request failed.', error.code ?? error.name);
      res.status(500).json({message: 'Administration request failed.'});
    }
  };

  function mutate(req, handler) {
    return administrationTransaction(pool, async client => {
      const actor = await client.query(
        `SELECT 1 FROM public.app_user u JOIN app_private.login_sessions s USING (username)
         WHERE u.username=$1 AND u.is_active AND s.id=$2 AND s.revoked_at IS NULL
           AND u.role=$3 AND (u.password_changed_at IS NULL OR u.password_changed_at <= s.created_at)
         FOR UPDATE OF u, s`,
        [req.user.username, req.auth.sid, req.user.role],
      );
      if (!actor.rowCount) throw new AdministrationError(401, 'The session has ended.');
      if (req.user.role === 'admin') {
        req.adminScope = await adminOperationalScope(client, req.user.username);
        if (req.adminScope && !adminScopedRouteAllowed(req)) {
          throw new AdministrationError(403, 'This operation is outside your assigned permissions.');
        }
      }
      return handler(client);
    });
  }

  app.post('/api/auth/logout', authenticate, run(req => mutate(req, async client => {
    await client.query('UPDATE app_private.login_sessions SET revoked_at=now() WHERE id=$1', [req.auth.sid]);
    await writeAdministrationAudit(client, req.user, 'logout');
    return {ok: true};
  })));

  async function mayConfigure(client, req, group) {
    if (req.user.role === 'superadmin') return;
    if (group !== 'modules' && req.user.role === 'admin' && !req.auth.app_metadata?.staff_scope && !req.auth.app_metadata?.is_reviewer) {
      const permission = group === 'access' ? 'access_settings' : 'payroll_controls';
      const result = await client.query(
        'SELECT 1 FROM app_private.administration_delegations WHERE username=$1 AND permission=$2',
        [req.user.username, permission],
      );
      if (result.rowCount) return;
    }
    throw new AdministrationError(403, 'Configuration access required.');
  }

  function employeeOnly(req, res, next) {
    if (req.user.role !== 'employee') return res.status(403).json({message: 'Employee access required.'});
    next();
  }

  app.get('/api/employee-self-service/payslip-download', authenticate, employeeOnly, run(async () => ({ok: true})));

  app.patch('/api/employee-self-service/contact', authenticate, employeeOnly, run(req => {
    const {phone, address} = req.body ?? {};
    if (typeof phone !== 'string' || phone.length > 40 || typeof address !== 'string' || address.length > 300) {
      throw new AdministrationError(400, 'Enter a phone number and address within the allowed lengths.');
    }
    return mutate(req, async client => {
      const employee = req.user.employeeId ?? req.user.employee_id;
      const {rows: [previous]} = await client.query(
        'SELECT phone,address FROM public.employees WHERE employee_id=$1 FOR UPDATE', [employee],
      );
      if (!previous) throw new AdministrationError(404, 'Employee record not found.');
      const {rows: [value]} = await client.query(
        'UPDATE public.employees SET phone=$2,address=$3,updated_at=now() WHERE employee_id=$1 RETURNING phone,address',
        [employee, phone.trim(), address.trim()],
      );
      await writeAdministrationAudit(client, req.user, 'employee_contact_update', {employee});
      return {ok: true, contact: value};
    });
  }));

  async function branchStaffMutation(req, permission, handler) {
    if (req.user.role !== 'branch') throw new AdministrationError(403, 'Branch access required.');
    return mutate(req, async client => {
      const permissions = await branchPermissions(client, req.user);
      if (!permissions.has(permission)) throw new AdministrationError(403, 'Branch permission required.');
      const {rows} = await client.query(
        'SELECT id FROM public.branches WHERE lower(id)=lower($1) AND is_active FOR SHARE',
        [req.user.branchId ?? req.user.branch_id ?? req.user.username],
      );
      if (rows.length !== 1) throw new AdministrationError(403, 'Active branch required.');
      return handler(client, rows[0].id);
    });
  }

  function staffText(body, key, limit, required = false) {
    const value = body[key] ?? '';
    if (typeof value !== 'string' || value.trim().length > limit || (required && !value.trim())) {
      throw new AdministrationError(400, 'Invalid ' + key.replaceAll('_', ' ') + '.');
    }
    return value.trim();
  }

  app.post('/api/branch-staff/registration', authenticate, run(req => {
    const body = req.body ?? {};
    const name = staffText(body, 'name', 150, true);
    const department = staffText(body, 'department', 100, true);
    const designation = staffText(body, 'designation', 100);
    const joiningDate = staffText(body, 'joining_date', 10);
    const parsedDate = new Date(joiningDate);
    if (joiningDate && (!/^\d{4}-\d{2}-\d{2}$/.test(joiningDate) ||
        !Number.isFinite(parsedDate.valueOf()) || parsedDate.toISOString().slice(0, 10) !== joiningDate)) {
      throw new AdministrationError(400, 'Invalid joining date.');
    }
    const contact = ['email','new_ic_no','bank_code','bank_account','phone','address']
      .map(key => staffText(body, key, key === 'address' ? 300 : 150));
    return branchStaffMutation(req, 'branch_employee_register', async (client, branch) => {
      const {rows: [value]} = await client.query(
        `INSERT INTO public.employee_requests
          (branch_id,name,department,designation,joining_date,email,new_ic_no,bank_code,bank_account,phone,address)
         VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11) RETURNING id,status`,
        [branch, name, department, designation, joiningDate || null, ...contact],
      );
      await writeAdministrationAudit(client, req.user, 'branch_employee_registration_request', {branch, value});
      return {ok: true, request: value};
    });
  }));

  app.patch('/api/branch-staff/:employeeId', authenticate, run(req => {
    const body = req.body ?? {};
    if (Object.keys(body).some(key => !['department','designation'].includes(key))) {
      throw new AdministrationError(400, 'Branch editing supports department and designation only.');
    }
    const department = staffText(body, 'department', 100, true);
    const designation = staffText(body, 'designation', 100);
    return branchStaffMutation(req, 'branch_employee_edit', async (client, branch) => {
      const employee = req.params.employeeId;
      const {rows: [previous]} = await client.query(
        'SELECT department,designation FROM public.employees WHERE employee_id=$1 AND branch_id=$2 FOR UPDATE',
        [employee, branch],
      );
      if (!previous) throw new AdministrationError(404, 'Employee record not found.');
      const {rows: [value]} = await client.query(
        `UPDATE public.employees SET department=$3,designation=$4,updated_at=now()
         WHERE employee_id=$1 AND branch_id=$2 RETURNING department,designation`,
        [employee, branch, department, designation],
      );
      await writeAdministrationAudit(client, req.user, 'branch_employee_update', {branch, employee, previous, value});
      return {ok: true, employee: value};
    });
  }));

  function requestDate(body, key) {
    const value = staffText(body, key, 10, true);
    const date = new Date(value);
    if (!/^\d{4}-\d{2}-\d{2}$/.test(value) || !Number.isFinite(date.valueOf()) ||
        date.toISOString().slice(0, 10) !== value) {
      throw new AdministrationError(400, 'Invalid date.');
    }
    return date;
  }

  function requestTime(body, key) {
    const value = staffText(body, key, 5, true);
    if (!/^([01][0-9]|2[0-3]):[0-5][0-9]$/.test(value)) {
      throw new AdministrationError(400, 'Use HH:MM for overtime times.');
    }
    const [hour, minute] = value.split(':').map(Number);
    return {value, minutes: hour * 60 + minute};
  }

  async function requestEmployee(client, id, branch) {
    const {rows} = await client.query(
      `SELECT employee_id,name,department,designation FROM public.employees
       WHERE employee_id=$1 AND branch_id=$2 AND is_active FOR SHARE`,
      [id, branch],
    );
    if (!rows.length) throw new AdministrationError(404, 'Active branch employee not found.');
    return rows[0];
  }

  app.post('/api/branch-staff/overtime-requests', authenticate, run(req => {
    const body = req.body ?? {};
    const employeeId = staffText(body, 'employee_id', 100, true);
    const date = requestDate(body, 'overtime_date').toISOString().slice(0, 10);
    const start = requestTime(body, 'overtime_start');
    const end = requestTime(body, 'overtime_end');
    const duration = (end.minutes - start.minutes + 1440) % 1440;
    if (!duration) throw new AdministrationError(400, 'Overtime start and end times must differ.');
    const reason = staffText(body, 'reason', 2000, true);
    return branchStaffMutation(req, 'branch_overtime_submit', async (client, branch) => {
      const employee = await requestEmployee(client, employeeId, branch);
      const {rows: [value]} = await client.query(
        `INSERT INTO public.overtime_requests
          (employee_id,employee_name,branch_id,department,overtime_date,overtime_start,overtime_end,requested_minutes,reason)
         VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9)
         ON CONFLICT (employee_id,branch_id,overtime_date) DO NOTHING
         RETURNING id,status,requested_minutes`,
        [employeeId, employee.name, branch, employee.department, date, start.value, end.value, duration, reason],
      );
      if (!value) throw new AdministrationError(409, 'An overtime request already exists for this employee and date.');
      await writeAdministrationAudit(client, req.user, 'branch_overtime_submit', {branch, employee: employeeId, value});
      return {ok: true, request: value};
    });
  }));

  app.post('/api/branch-staff/leave-requests', authenticate, run(req => {
    const body = req.body ?? {};
    const employeeId = staffText(body, 'employee_id', 100, true);
    const type = staffText(body, 'leave_type', 40, true);
    if (!['Unpaid Leave','Emergency Leave','Replacement Leave'].includes(type)) {
      throw new AdministrationError(400, 'Choose a supported leave type.');
    }
    const start = requestDate(body, 'start_date');
    const end = requestDate(body, 'end_date');
    const totalDays = (end - start) / 86400000 + 1;
    if (totalDays < 1) throw new AdministrationError(400, 'Leave end date must follow the start date.');
    const reason = staffText(body, 'reason', 2000, true);
    return branchStaffMutation(req, 'branch_leave_apply', async (client, branch) => {
      const employee = await requestEmployee(client, employeeId, branch);
      const {rows: [value]} = await client.query(
        `INSERT INTO public.leave_requests
          (employee_id,employee_name,branch_id,department,designation,leave_type,start_date,end_date,total_days,reason)
         VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10) RETURNING id,status,total_days`,
        [employeeId, employee.name, branch, employee.department, employee.designation, type,
          start.toISOString().slice(0, 10), end.toISOString().slice(0, 10), totalDays, reason],
      );
      await writeAdministrationAudit(client, req.user, 'branch_leave_submit', {branch, employee: employeeId, value});
      return {ok: true, request: value};
    });
  }));

  function branchReportContext(req) {
    if (req.user.role !== 'branch') throw new AdministrationError(403, 'Branch access required.');
    const month = req.query.month;
    if (typeof month !== 'string' || !/^20\d{2}-(0[1-9]|1[0-2])$/.test(month)) {
      throw new AdministrationError(400, 'Choose a report month.');
    }
    const branch = req.user.branchId ?? req.user.branch_id ?? req.user.username;
    return [branch, month + '-01'];
  }

  async function branchPayroll(req, publishedOnly) {
    const [branch, month] = branchReportContext(req);
    const {rows} = await pool.query(
      `SELECT p.id,p.employee_id, to_char(p.period,'YYYY-MM-DD') AS period,
         p.basic_salary,p.fw_salary,p.overtime,p.epf_employee,p.socso_employee,p.eis_employee,
         p.pcb,p.zakat,p.unpaid_deduction,p.late_deduction,
         (p.is_published AND (p.release_at IS NULL OR p.release_at <= now())) AS is_available
       FROM public.payroll p
       JOIN app_private.salary_report_branch_assignments a
         ON a.employee_id=p.employee_id AND a.period=$2::date
       WHERE lower(a.branch_id)=lower($1)
         AND p.period >= $2::date AND p.period < $2::date + interval '1 month'
         AND (NOT $3::boolean OR (p.is_published AND (p.release_at IS NULL OR p.release_at <= now())))
       ORDER BY p.employee_id,p.period,p.id`,
      [branch, month, publishedOnly],
    );
    return {rows};
  }

  app.get('/api/branch-reports/payroll', authenticate, run(req => branchPayroll(req, false)));
  app.get('/api/branch-reports/payslips', authenticate, run(req => branchPayroll(req, true)));
  app.get('/api/branch-reports/attendance', authenticate, run(async req => {
    const {rows} = await pool.query(
      `SELECT employee_id,status,count(*)::int AS days,
         count(*) FILTER (WHERE approval_status='approved')::int AS approved_days
       FROM public.attendance
       WHERE lower(branch_id)=lower($1) AND attendance_date >= $2::date
         AND attendance_date < $2::date + interval '1 month'
       GROUP BY employee_id,status ORDER BY employee_id,status`,
      branchReportContext(req),
    );
    return {rows};
  }));

  app.get('/api/attendance-sheet/print-permission', authenticate, run(async () => ({ok: true})));

  app.get('/api/administration/capabilities', authenticate, run(async req => {
    if (req.user.role === 'superadmin') return {delegations};
    if (req.user.role !== 'admin' || req.auth.app_metadata?.staff_scope || req.auth.app_metadata?.is_reviewer) return {delegations: []};
    const {rows} = await pool.query('SELECT permission FROM app_private.administration_delegations WHERE username=$1', [req.user.username]);
    return {delegations: rows.map(row => row.permission)};
  }));

  app.get('/api/administration/settings', authenticate, run(async req => {
    const group = req.query.group ?? 'access';
    const keys = settingGroups.get(group);
    if (!keys) throw new AdministrationError(400, 'Unknown settings group.');
    await mayConfigure(pool, req, group);
    const {rows} = await pool.query(
      'SELECT key, enabled, updated_at FROM app_private.administration_settings WHERE key=ANY($1) ORDER BY key',
      [[...keys]],
    );
    return {settings: rows};
  }));

  app.patch('/api/administration/settings', authenticate, run(req => {
    const group = req.query.group ?? 'access';
    const keys = settingGroups.get(group);
    const changes = Object.entries(req.body?.settings ?? {});
    if (!keys || !changes.length || changes.some(([key, value]) => !keys.has(key) || typeof value !== 'boolean')) {
      throw new AdministrationError(400, 'Provide valid settings.');
    }
    changes.sort(([left], [right]) => left.localeCompare(right));
    return mutate(req, async client => {
      await mayConfigure(client, req, group);
      for (const [key, enabled] of changes) {
        const previous = await client.query('SELECT enabled FROM app_private.administration_settings WHERE key=$1 FOR UPDATE', [key]);
        if (previous.rows[0].enabled === enabled) continue;
        await client.query('UPDATE app_private.administration_settings SET enabled=$2, updated_at=now() WHERE key=$1', [key, enabled]);
        await writeAdministrationAudit(client, req.user, 'setting_change', {
          previous: {key, enabled: previous.rows[0].enabled}, value: {key, enabled},
        });
      }
      return {ok: true};
    });
  }));

  const ownerPath = '/api/administration/owners';

  async function verifyOwnerPassword(client, req) {
    const password = req.body?.current_password;
    const {rows: [account]} = await client.query(
      'SELECT "passwordHash" AS hash FROM public.app_user WHERE username=$1', [req.user.username],
    );
    if (typeof password !== 'string' || !password || Buffer.byteLength(password) > 72 ||
        !account?.hash || !await bcrypt.compare(password, account.hash)) {
      throw new AdministrationError(403, 'Your current password is incorrect.');
    }
  }

  app.get(ownerPath, authenticate, superadmin, run(async req => {
    const {rows} = await pool.query(
      `SELECT a.username,a.email,a.display_name,a.is_active,a.must_change_password,a.temporary_password_expires_at,
         (SELECT max(created_at) FROM app_private.login_sessions s WHERE s.username=a.username) AS last_login
       FROM public.app_user a WHERE a.role='superadmin' ORDER BY a.is_active DESC,a.username`,
    );
    return {owners: rows, current_owner: req.user.username};
  }));

  app.post(ownerPath, authenticate, superadmin, ownerChangeLimiter, run(req => {
    const username = String(req.body?.username ?? '').trim().toLowerCase();
    if (!/^[a-z][a-z0-9_.-]{3,39}$/.test(username) || ['admin','adminloc','adminfrn','abrequests','account'].includes(username)) {
      throw new AdministrationError(400, 'Enter a valid, unreserved owner username.');
    }
    return mutate(req, async client => {
      await verifyOwnerPassword(client, req);
      const details = await readAccountDetails(req, true);
      await client.query("SELECT pg_advisory_xact_lock(hashtext('kursus-superadmin-accounts'))");
      const duplicate = await client.query(
        'SELECT 1 FROM public.app_user WHERE lower(username)=ANY($1) OR lower(email)=ANY($1) OR lower(employee_id)=ANY($1)',
        [[username, details.email]],
      );
      if (duplicate.rowCount) throw new AdministrationError(409, 'That login is already registered.');
      const {rows: [owner]} = await client.query(
        `INSERT INTO public.app_user
          (username,email,display_name,role,"passwordHash",is_active,first_login,must_change_password,password_changed_at,temporary_password_expires_at)
         VALUES ($1,$2,$3,'superadmin',$4,true,true,true,now(),now()+interval '24 hours') RETURNING ${accountFields}`,
        [username, details.email, details.name, details.hash],
      );
      await writeAdministrationAudit(client, req.user, 'owner_invited', {value: owner});
      return {owner};
    });
  }));

  app.patch(ownerPath + '/:username', authenticate, superadmin, ownerChangeLimiter, run(req => {
    const username = req.params.username;
    const active = req.body?.is_active;
    if (typeof active !== 'boolean') throw new AdministrationError(400, 'Choose an account status.');
    if (username === req.user.username) {
      throw new AdministrationError(409, 'Sign in as another Super Admin before disabling this account.');
    }
    return mutate(req, async client => {
      await verifyOwnerPassword(client, req);
      await client.query("SELECT pg_advisory_xact_lock(hashtext('kursus-superadmin-accounts'))");
      const {rows: [previous]} = await client.query(
        `SELECT ${accountFields} FROM public.app_user WHERE username=$1 AND role='superadmin' FOR UPDATE`, [username],
      );
      if (!previous) throw new AdministrationError(404, 'Owner account not found.');
      const {rows: [owner]} = await client.query(
        `UPDATE public.app_user SET is_active=$2, updated_at=now() WHERE username=$1 RETURNING ${accountFields}`, [username, active],
      );
      if (!active) await revokeSessions(client, username);
      await writeAdministrationAudit(client, req.user, 'owner_access_changed', {previous, value: owner});
      return {owner};
    });
  }));

  app.post(ownerPath + '/:username/renew', authenticate, superadmin, ownerChangeLimiter, run(req => {
    const password = req.body?.password;
    if (typeof password !== 'string' || password.length < 16 || Buffer.byteLength(password) > 72) {
      throw new AdministrationError(400, 'Enter a temporary password of at least 16 characters and at most 72 bytes.');
    }
    return mutate(req, async client => {
      await verifyOwnerPassword(client, req);
      const hash = await bcrypt.hash(password, 12);
      const {rows: [owner]} = await client.query(
        `UPDATE public.app_user SET "passwordHash"=$2,password_changed_at=now(),
          temporary_password_expires_at=now()+interval '24 hours',updated_at=now()
         WHERE username=$1 AND role='superadmin' AND is_active AND must_change_password RETURNING ${accountFields}`,
        [req.params.username, hash],
      );
      if (!owner) throw new AdministrationError(409, 'Only active, unclaimed owner invitations can be renewed.');
      await writeAdministrationAudit(client, req.user, 'owner_invitation_renewed', {value: owner});
      return {owner};
    });
  }));

  app.get('/api/administration/admins', authenticate, superadmin, run(async () => {
    const {rows} = await pool.query(
      `SELECT a.username, a.email, a.display_name, a.is_active,
        (SELECT max(created_at) FROM app_private.login_sessions s WHERE s.username=a.username) AS last_login,
        ARRAY(SELECT permission FROM app_private.administration_delegations d WHERE d.username=a.username ORDER BY permission) AS delegations,
        CASE WHEN scope.username IS NULL THEN NULL ELSE
          jsonb_build_object('branch_ids', scope.branch_ids, 'permissions', scope.permissions) END AS operational_scope
       FROM public.app_user a LEFT JOIN app_private.admin_operational_scope scope USING (username) WHERE a.role='admin' ORDER BY a.username`,
    );
    return {admins: rows};
  }));

  app.post('/api/administration/admins', authenticate, superadmin, run(async req => {
    const username = String(req.body?.username ?? '').trim().toLowerCase();
    if (!/^[a-z][a-z0-9_.-]{3,39}$/.test(username) || ['adminloc','adminfrn','abrequests','account'].includes(username)) {
      throw new AdministrationError(400, 'Enter a valid, unreserved username.');
    }
    const details = await readAccountDetails(req, true);
    return mutate(req, async client => {
      await client.query("SELECT pg_advisory_xact_lock(hashtext('kursus-superadmin-accounts'))");
      const duplicate = await client.query(
        'SELECT 1 FROM public.app_user WHERE lower(username)=ANY($1) OR lower(email)=ANY($1) OR lower(employee_id)=ANY($1)',
        [[username, details.email]],
      );
      if (duplicate.rowCount) throw new AdministrationError(409, 'That login is already registered.');
      const {rows} = await client.query(
        `INSERT INTO public.app_user
          (username,email,display_name,role,"passwordHash",is_active,first_login,must_change_password,password_changed_at)
         VALUES ($1,$2,$3,'admin',$4,$5,true,true,now()) RETURNING ${accountFields}`,
        [username, details.email, details.name, details.hash, details.active],
      );
      await writeAdministrationAudit(client, req.user, 'admin_create', {value: rows[0]});
      return {admin: rows[0]};
    });
  }));

  app.patch('/api/administration/admins/:username', authenticate, superadmin, run(async req => {
    const details = await readAccountDetails(req, false);
    return mutate(req, async client => {
      await client.query("SELECT pg_advisory_xact_lock(hashtext('kursus-superadmin-accounts'))");
      const username = req.params.username;
      const previous = await client.query(`SELECT ${accountFields} FROM public.app_user WHERE username=$1 AND role='admin' FOR UPDATE`, [username]);
      if (!previous.rowCount) throw new AdministrationError(404, 'Admin account not found.');
      const duplicate = await client.query(
        'SELECT 1 FROM public.app_user WHERE username<>$1 AND (lower(email)=$2 OR lower(username)=$2 OR lower(employee_id)=$2)',
        [username, details.email],
      );
      if (duplicate.rowCount) throw new AdministrationError(409, 'That email is already registered.');
      const {rows} = await client.query(
        `UPDATE public.app_user SET email=$2, display_name=$3, is_active=$4,
          "passwordHash"=coalesce($5,"passwordHash"), updated_at=now(),
          must_change_password=CASE WHEN $5 IS NULL THEN must_change_password ELSE true END,
          password_changed_at=CASE WHEN $5 IS NULL THEN password_changed_at ELSE now() END
         WHERE username=$1 RETURNING ${accountFields}`,
        [username, details.email, details.name, details.active, details.hash],
      );
      if (details.hash || !details.active) await revokeSessions(client, username);
      await writeAdministrationAudit(client, req.user, details.hash ? 'admin_password_reset' : 'admin_update',
        {previous: previous.rows[0], value: rows[0]});
      return {admin: rows[0]};
    });
  }));

  app.patch('/api/administration/admins/:username/scope', authenticate, superadmin, run(req => {
    const scope = req.body?.scope;
    if (scope !== null && (
      !scope || !Array.isArray(scope.permissions) || scope.permissions.some(permission => !adminOperations.includes(permission)) ||
      (scope.branch_ids !== null && (!Array.isArray(scope.branch_ids) || scope.branch_ids.some(id => typeof id !== 'string' || !id)))
    )) throw new AdministrationError(400, 'Choose valid branch and operational permissions.');
    return mutate(req, async client => {
      const username = req.params.username;
      if (!(await client.query("SELECT 1 FROM public.app_user WHERE username=$1 AND role='admin' FOR UPDATE", [username])).rowCount) {
        throw new AdministrationError(404, 'Admin account not found.');
      }
      const previous = await adminOperationalScope(client, username);
      let value = null;
      if (scope === null) {
        await client.query('DELETE FROM app_private.admin_operational_scope WHERE username=$1', [username]);
      } else {
        const branches = scope.branch_ids === null ? null : [...new Set(scope.branch_ids)].sort();
        const permissions = [...new Set(scope.permissions)].sort();
        if (branches && (await client.query('SELECT id FROM public.branches WHERE id=ANY($1)', [branches])).rowCount !== branches.length) {
          throw new AdministrationError(400, 'An assigned branch could not be found.');
        }
        await client.query(
          `INSERT INTO app_private.admin_operational_scope (username,branch_ids,permissions) VALUES ($1,$2,$3)
           ON CONFLICT (username) DO UPDATE SET branch_ids=excluded.branch_ids,permissions=excluded.permissions`,
          [username, branches, permissions],
        );
        value = {branch_ids: branches, permissions};
      }
      await writeAdministrationAudit(client, req.user, 'admin_operational_scope_change', {
        previous: {username, scope: previous}, value: {username, scope: value},
      });
      return {ok: true};
    });
  }));

  app.patch('/api/administration/admins/:username/delegations', authenticate, superadmin, run(req => {
    const requested = req.body?.delegations;
    if (!Array.isArray(requested) || requested.some(permission => !delegations.includes(permission))) {
      throw new AdministrationError(400, 'Invalid configuration delegation.');
    }
    const permissions = [...new Set(requested)].sort();
    return mutate(req, async client => {
      const username = req.params.username;
      const account = await client.query("SELECT 1 FROM public.app_user WHERE username=$1 AND role='admin' FOR UPDATE", [username]);
      if (!account.rowCount) throw new AdministrationError(404, 'Admin account not found.');
      const {rows} = await client.query('SELECT permission FROM app_private.administration_delegations WHERE username=$1 ORDER BY permission', [username]);
      await client.query('DELETE FROM app_private.administration_delegations WHERE username=$1', [username]);
      await client.query(
        'INSERT INTO app_private.administration_delegations (username, permission) SELECT $1, unnest($2::text[])',
        [username, permissions],
      );
      await writeAdministrationAudit(client, req.user, 'admin_delegation_change', {
        previous: {username, permissions: rows.map(row => row.permission)}, value: {username, permissions},
      });
      return {ok: true};
    });
  }));

  app.post('/api/administration/admins/:username/revoke', authenticate, superadmin, run(req =>
    mutate(req, async client => {
      const {rows} = await client.query("SELECT username FROM public.app_user WHERE username=$1 AND role='admin' FOR UPDATE", [req.params.username]);
      if (!rows.length) throw new AdministrationError(404, 'Admin account not found.');
      await revokeSessions(client, rows[0].username);
      await writeAdministrationAudit(client, req.user, 'admin_sessions_revoked', {value: rows[0]});
      return {ok: true};
    }),
  ));

  function manageBranches(req, res, next) {
    if (req.user.role !== 'superadmin' &&
        (req.user.role !== 'admin' || req.auth.app_metadata?.staff_scope || req.auth.app_metadata?.is_reviewer)) {
      return res.status(403).json({message: 'Branch management access required.'});
    }
    next();
  }

  function requireAssignedBranch(req, branch) {
    const scope = req.adminScope?.branch_ids;
    if (scope && !scope.includes(branch)) throw new AdministrationError(403, 'Branch access denied.');
  }

  const branchFields = 'id, name, location, address, phone, email, is_active';

  app.get('/api/administration/branches', authenticate, manageBranches, run(async req => {
    const {rows} = await pool.query(
      `SELECT b.id, b.name, b.location, b.address, b.phone, b.email, b.is_active,
        (SELECT count(*)::int FROM public.employees e WHERE e.branch_id=b.id AND e.is_active) AS employee_count,
        (SELECT username FROM public.app_user u WHERE u.branch_id=b.id AND u.role='branch' ORDER BY username LIMIT 1) AS login
       FROM public.branches b WHERE ($1::text[] IS NULL OR b.id=ANY($1)) ORDER BY b.name, b.id`,
      [req.adminScope?.branch_ids ?? null],
    );
    return {branches: rows};
  }));

  app.post('/api/administration/branches', authenticate, manageBranches, run(req => {
    const id = String(req.body?.id ?? '').trim().toUpperCase();
    if (!/^[A-Z0-9][A-Z0-9_-]{0,39}$/.test(id)) throw new AdministrationError(400, 'Enter a unique branch code.');
    const details = readBranchDetails(req);
    return mutate(req, async client => {
      await client.query("SELECT pg_advisory_xact_lock(hashtext('kursus-branch-codes'))");
      if ((await client.query('SELECT 1 FROM public.branches WHERE lower(id)=lower($1)', [id])).rowCount) {
        throw new AdministrationError(409, 'That branch code already exists.');
      }
      const {rows} = await client.query(
        `INSERT INTO public.branches (id,name,location,address,phone,email,is_active)
         VALUES ($1,$2,$3,$4,$5,$6,$7) RETURNING ${branchFields}`,
        [id, ...details],
      );
      await writeAdministrationAudit(client, req.user, 'branch_create', {branch: id, value: rows[0]});
      return {branch: rows[0]};
    });
  }));

  app.patch('/api/administration/branches/:id', authenticate, manageBranches, run(req => {
    const details = readBranchDetails(req);
    return mutate(req, async client => {
      const id = req.params.id;
      requireAssignedBranch(req, id);
      const previous = await client.query(`SELECT ${branchFields} FROM public.branches WHERE id=$1 FOR UPDATE`, [id]);
      if (!previous.rowCount) throw new AdministrationError(404, 'Branch not found.');
      const {rows} = await client.query(
        `UPDATE public.branches SET name=$2, location=$3, address=$4, phone=$5, email=$6,
          is_active=$7, updated_at=now() WHERE id=$1 RETURNING ${branchFields}`,
        [id, ...details],
      );
      if (!rows[0].is_active) await client.query(
        `UPDATE app_private.login_sessions s SET revoked_at=now()
         FROM public.app_user u WHERE s.username=u.username AND u.role='branch'
           AND lower(u.branch_id)=lower($1) AND s.revoked_at IS NULL`,
        [id],
      );
      await writeAdministrationAudit(client, req.user, 'branch_update', {branch: id, previous: previous.rows[0], value: rows[0]});
      return {branch: rows[0]};
    });
  }));

  app.post('/api/administration/branches/:id/login', authenticate, manageBranches, run(async req => {
    const username = String(req.body?.username ?? '').trim().toLowerCase();
    const password = req.body?.password;
    if (!/^[a-z][a-z0-9_.-]{3,39}$/.test(username) ||
        ['adminloc','adminfrn','abrequests','account'].includes(username) ||
        typeof password !== 'string' || password.length < 16 || Buffer.byteLength(password) > 72) {
      throw new AdministrationError(400, 'Enter a valid username and a password of at least 16 characters and at most 72 bytes.');
    }
    const hash = await bcrypt.hash(password, 12);
    return mutate(req, async client => {
      await client.query("SELECT pg_advisory_xact_lock(hashtext('kursus-superadmin-accounts'))");
      const id = req.params.id;
      requireAssignedBranch(req, id);
      const branch = await client.query('SELECT name FROM public.branches WHERE id=$1 FOR UPDATE', [id]);
      if (!branch.rowCount) throw new AdministrationError(404, 'Branch not found.');
      const existing = await client.query(
        'SELECT username, role, branch_id FROM public.app_user WHERE lower(username)=$1 OR lower(email)=$1 OR lower(employee_id)=$1 FOR UPDATE', [username],
      );
      if (existing.rows.length > 1 || existing.rows.some(row => row.role !== 'branch' || row.branch_id !== id)) {
        throw new AdministrationError(409, 'That login is already registered.');
      }
      if (existing.rowCount) {
        await client.query(
          'UPDATE public.app_user SET "passwordHash"=$2, password_changed_at=now(), updated_at=now() WHERE username=$1',
          [existing.rows[0].username, hash],
        );
        await revokeSessions(client, existing.rows[0].username);
      } else {
        await client.query(
          `INSERT INTO public.app_user (username, role, branch_id, display_name, "passwordHash", first_login, password_changed_at)
           VALUES ($1,'branch',$2,$3,$4,false,now())`,
          [username, id, branch.rows[0].name, hash],
        );
      }
      await writeAdministrationAudit(client, req.user, 'branch_login_updated', {branch: id, value: {username}});
      return {ok: true};
    });
  }));

  app.get('/api/administration/branches/:id/permissions', authenticate, superadmin, run(async req => {
    const {rows} = await pool.query(
      'SELECT permission, enabled FROM app_private.branch_administration_permissions WHERE branch_id=$1',
      [req.params.id],
    );
    return {permissions: Object.fromEntries(rows.map(row => [row.permission, row.enabled]))};
  }));

  app.patch('/api/administration/branches/:id/permissions', authenticate, superadmin, run(req => {
    const changes = Object.entries(req.body?.permissions ?? {});
    if (!changes.length || changes.some(([key, value]) => !branchPermissionKeys.includes(key) || typeof value !== 'boolean')) {
      throw new AdministrationError(400, 'Provide valid branch permissions.');
    }
    return mutate(req, async client => {
      const branch = req.params.id;
      const locked = await client.query('SELECT id FROM public.branches WHERE id=$1 FOR UPDATE', [branch]);
      if (!locked.rowCount) throw new AdministrationError(404, 'Branch not found.');
      for (const [key, enabled] of changes) {
        const prior = await client.query(
          'SELECT enabled FROM app_private.branch_administration_permissions WHERE branch_id=$1 AND permission=$2',
          [branch, key],
        );
        if ((prior.rows[0]?.enabled ?? false) === enabled) continue;
        await client.query(
          `INSERT INTO app_private.branch_administration_permissions (branch_id, permission, enabled) VALUES ($1,$2,$3)
           ON CONFLICT (branch_id, permission) DO UPDATE SET enabled=excluded.enabled`,
          [branch, key, enabled],
        );
        await writeAdministrationAudit(client, req.user, 'branch_permission_change', {
          branch, previous: {key, enabled: !enabled}, value: {key, enabled},
        });
      }
      return {ok: true};
    });
  }));

  app.get('/api/administration/attendance-review', authenticate, manageBranches, run(async req => {
    const month = req.query.month;
    if (month !== undefined && !validMonth(month)) throw new AdministrationError(400, 'Choose a payroll month.');
    const {rows} = await pool.query(
      `SELECT a.id, a.employee_id, e.name, a.branch_id, a.attendance_date, a.status,
         a.approval_status, a.submitted_by
       FROM public.attendance a LEFT JOIN public.employees e USING (employee_id)
       WHERE a.approval_status IN ('pending','approved') AND ($1::text[] IS NULL OR a.branch_id=ANY($1))
         AND ($2::date IS NULL OR (a.attendance_date >= $2::date
           AND a.attendance_date < $2::date + interval '1 month'))
       ORDER BY (a.approval_status='pending') DESC, a.attendance_date DESC, a.id LIMIT 200`,
      [req.adminScope?.branch_ids ?? null, month === undefined ? null : month + '-01'],
    );
    return {attendance: rows};
  }));

  app.patch('/api/administration/attendance-review/:id', authenticate, manageBranches, run(req => {
    const nextStatus = new Map([['approve','approved'], ['reject','rejected'], ['return','returned'], ['reopen','returned']]).get(req.body?.decision);
    const reason = String(req.body?.reason ?? '').trim();
    if (!nextStatus || reason.length > 400 || (req.body.decision !== 'approve' && !reason)) {
      throw new AdministrationError(400, 'Choose a decision and provide a reason for rejection, correction or reopening.');
    }
    return mutate(req, async client => {
      const id = req.params.id;
      const {rows} = await client.query(
        'SELECT employee_id, branch_id, approval_status FROM public.attendance WHERE id=$1 FOR UPDATE', [id],
      );
      if (!rows.length) throw new AdministrationError(404, 'Attendance row not found.');
      const prior = rows[0];
      requireAssignedBranch(req, prior.branch_id);
      const expected = req.body.decision === 'reopen' ? 'approved' : 'pending';
      if (prior.approval_status !== expected) throw new AdministrationError(409, 'The attendance status has changed.');
      await client.query("SELECT set_config('kursus.attendance_review','on',true)");
      await client.query(
        "UPDATE public.attendance SET approval_status=$2, is_submitted=($2='approved'), updated_at=now() WHERE id=$1",
        [id, nextStatus],
      );
      await writeAdministrationAudit(client, req.user, 'attendance_' + req.body.decision, {
        branch: prior.branch_id, employee: prior.employee_id,
        previous: {id, status: prior.approval_status}, value: {id, status: nextStatus}, reason: reason || null,
      });
      return {ok: true};
    });
  }));

  app.get('/api/payroll-rules/normal-overtime', authenticate, run(async req => {
    const month = req.query.month;
    if (typeof month !== 'string' || !/^20\d{2}-(0[1-9]|1[0-2])$/.test(month)) {
      throw new AdministrationError(400, 'Choose a payroll month.');
    }
    const rawIds = req.query.employee_id;
    const ids = rawIds == null ? [] : Array.isArray(rawIds) ? [...new Set(rawIds)] : [rawIds];
    if (ids.length > 100 || ids.some(id => typeof id !== 'string' || !id || id.length > 100)) {
      throw new AdministrationError(400, 'Choose at most 100 valid employees.');
    }
    const branch = req.user.role === 'branch' ? req.user.branchId : null;
    const self = req.user.role === 'employee' ? (req.user.employeeId ?? req.user.employee_id) : null;
    if ((req.user.role === 'branch' && !branch) || (req.user.role === 'employee' && !self)) {
      throw new AdministrationError(403, 'Employee scope required.');
    }
    const {rows: [rule]} = await pool.query(
      'SELECT app_private.effective_overtime_rate($1::date,NULL) AS multiplier, t.* FROM app_private.payroll_thresholds($1::date) t',
      [month + '-01'],
    );
    const response = {
      multiplier: Number(rule.multiplier),
      overtime_payout_cutoff: Number(rule.overtime_payout_cutoff),
      shortage_waiver_threshold: Number(rule.shortage_waiver_threshold),
    };
    if (ids.length) {
      const {rows} = await pool.query(
        `SELECT employee_id,app_private.effective_overtime_rate($1::date,employee_id) AS multiplier
         FROM public.employees WHERE employee_id=ANY($2::text[])
           AND ($3::text IS NULL OR lower(branch_id)=lower($3)) AND ($4::text IS NULL OR employee_id=$4)`,
        [month + '-01', ids, branch, self],
      );
      if (rows.length !== ids.length) throw new AdministrationError(404, 'An employee is unavailable in your scope.');
      response.employee_multipliers = Object.fromEntries(rows.map(row => [row.employee_id, Number(row.multiplier)]));
      if (['superadmin','admin'].includes(req.user.role) && !req.auth.app_metadata?.is_reviewer &&
          !['requests','attendance'].includes(req.auth.app_metadata?.staff_scope)) {
        const {rows: allowances} = await pool.query(
          `SELECT staff.employee_id, component,
             app_private.effective_allowance_override($1::date, staff.employee_id, component) AS amount,
             to_jsonb(d)->>component AS salary_default
           FROM unnest($2::text[]) AS staff(employee_id)
           CROSS JOIN unnest($3::text[]) AS codes(component)
           LEFT JOIN public.employee_salary_defaults d ON d.employee_id=staff.employee_id`,
          [month + '-01', ids, allowanceComponents],
        );
        response.employee_allowances = Object.fromEntries(ids.map(id => [id, {}]));
        response.employee_default_allowances = Object.fromEntries(ids.map(id => [id, {}]));
        for (const row of allowances) {
          if (row.amount !== null) response.employee_allowances[row.employee_id][row.component] = Number(row.amount);
          if (row.salary_default !== null) {
            response.employee_default_allowances[row.employee_id][row.component] = Number(row.salary_default);
          }
        }
      }
    }
    return response;
  }));

  app.get('/api/administration/overtime-rules', authenticate, run(async req => {
    await mayConfigure(pool, req, 'payroll');
    const [employees, versions] = await Promise.all([
      pool.query('SELECT employee_id,name,branch_id FROM public.employees WHERE is_active ORDER BY name,employee_id'),
      pool.query(`SELECT v.id,v.employee_id,e.name AS employee_name,v.effective_month::text,
         v.multiplier,v.reason,v.created_by,v.created_at
         FROM app_private.overtime_rate_versions v LEFT JOIN public.employees e USING (employee_id)
         ORDER BY v.effective_month DESC,v.id DESC LIMIT 100`),
    ]);
    return {employees: employees.rows, versions: versions.rows};
  }));

  app.post('/api/administration/overtime-rules', authenticate, run(req => {
    const {employee_id: id, effective_month: month, multiplier, reason: rawReason} = req.body ?? {};
    const reason = typeof rawReason === 'string' ? rawReason.trim() : '';
    if ((id !== null && (typeof id !== 'string' || !id || id.length > 100)) ||
        typeof month !== 'string' || !/^20\d{2}-(0[1-9]|1[0-2])$/.test(month) ||
        (multiplier !== null && (typeof multiplier !== 'number' ||
          !Number.isFinite(multiplier) || multiplier < 1.5 || multiplier > 5)) ||
        !reason || reason.length > 400) {
      throw new AdministrationError(400, 'Choose a scope, a future month, and a multiplier from 1.50 to 5.00 or the default rate. Enter a reason.');
    }
    return mutate(req, async client => {
      await mayConfigure(client, req, 'payroll');
      await client.query("SELECT pg_advisory_xact_lock(hashtext('kursus-payroll-policy'))");
      const effective = month + '-01';
      const {rows: [check]} = await client.query(
        `SELECT $1::date > date_trunc('month', now() AT TIME ZONE 'Asia/Kuala_Lumpur')::date AS future,
          ($2::text IS NULL OR EXISTS (SELECT 1 FROM public.employees WHERE employee_id=$2 AND is_active)) AS found,
          app_private.effective_overtime_rate($1,$2) AS prior_rate`, [effective, id],
      );
      if (!check.future) throw new AdministrationError(400, 'Choose a future payroll month.');
      if (!check.found) throw new AdministrationError(404, 'Active employee not found.');
      const {rows: [value]} = await client.query(
        `INSERT INTO app_private.overtime_rate_versions (employee_id,effective_month,multiplier,reason,created_by)
         VALUES ($1,$2,$3,$4,$5) RETURNING id,employee_id,effective_month::text,multiplier,reason`,
        [id, effective, multiplier, reason, req.user.username],
      );
      await writeAdministrationAudit(client, req.user, 'overtime_rule_scheduled', {
        employee: id, previous: {multiplier: check.prior_rate}, value, reason,
      });
      return {version: value};
    });
  }));

  app.get('/api/administration/recurring-allowances', authenticate, run(async req => {
    await mayConfigure(pool, req, 'payroll');
    const [employees, versions] = await Promise.all([
      pool.query('SELECT employee_id,name,branch_id FROM public.employees WHERE is_active ORDER BY name,employee_id'),
      pool.query(`SELECT v.id,v.employee_id,e.name AS employee_name,v.component,v.effective_month::text,
         v.amount,v.reason,v.created_by FROM app_private.recurring_allowance_versions v
         LEFT JOIN public.employees e USING (employee_id)
         ORDER BY v.effective_month DESC,v.id DESC LIMIT 100`),
    ]);
    return {employees: employees.rows, versions: versions.rows};
  }));

  app.post('/api/administration/recurring-allowances', authenticate, run(req => {
    const {employee_id: id, effective_month: month, component, amount, reason: rawReason} = req.body ?? {};
    const reason = typeof rawReason === 'string' ? rawReason.trim() : '';
    if ((id !== null && (typeof id !== 'string' || !id || id.length > 100)) ||
        typeof month !== 'string' || !/^20\d{2}-(0[1-9]|1[0-2])$/.test(month) ||
        !allowanceComponents.includes(component) ||
        (amount !== null && (typeof amount !== 'number' || !Number.isFinite(amount) || amount < 0 || amount > 9999999999.99)) ||
        !reason || reason.length > 400) {
      throw new AdministrationError(400, 'Choose a scope, future month, allowance, amount or default, and enter a reason.');
    }
    return mutate(req, async client => {
      await mayConfigure(client, req, 'payroll');
      await client.query("SELECT pg_advisory_xact_lock(hashtext('kursus-payroll-policy'))");
      const effective = month + '-01';
      const {rows: [check]} = await client.query(
        `SELECT $1::date > date_trunc('month',now() AT TIME ZONE 'Asia/Kuala_Lumpur')::date AS future,
          ($2::text IS NULL OR EXISTS (SELECT 1 FROM public.employees WHERE employee_id=$2 AND is_active)) AS found,
          app_private.effective_allowance_override($1,$2,$3) AS prior_amount,
          (SELECT enabled FROM app_private.administration_settings WHERE key='salary_settings_maintenance_enabled') AS enabled`,
        [effective, id, component],
      );
      if (!check.enabled) throw new AdministrationError(403, 'Salary settings maintenance is disabled.');
      if (!check.future) throw new AdministrationError(400, 'Choose a future payroll month.');
      if (!check.found) throw new AdministrationError(404, 'Active employee not found.');
      const {rows: [value]} = await client.query(
        `INSERT INTO app_private.recurring_allowance_versions (employee_id,effective_month,component,amount,reason,created_by)
         VALUES ($1,$2,$3,$4,$5,$6) RETURNING id,employee_id,effective_month::text,component,amount,reason`,
        [id, effective, component, amount, reason, req.user.username],
      );
      await writeAdministrationAudit(client, req.user, 'recurring_allowance_scheduled', {
        employee: id, previous: {component, amount: check.prior_amount}, value, reason,
      });
      return {version: value};
    });
  }));

  const oneOffComponents = new Set(['bonus', 'commission', 'advance']);
  const oneOffs = '/api/administration/payroll-one-offs';

  app.get(oneOffs, authenticate, run(async req => {
    await mayConfigure(pool, req, 'payroll');
    const [employees, items] = await Promise.all([
      pool.query('SELECT employee_id,name,branch_id FROM public.employees WHERE is_active ORDER BY name,employee_id'),
      pool.query(`SELECT q.id,q.employee_id,e.name AS employee_name,q.payroll_month::text,
          q.component,q.amount,q.reason,q.status,q.created_by,q.applied_at,
          (SELECT CASE WHEN p.is_published THEN 'released'
                       WHEN app_private.payroll_one_offs_ready(p) THEN 'checked'
                       ELSE 'review_required' END
           FROM public.payroll p WHERE p.employee_id=q.employee_id
             AND p.period >= q.payroll_month AND p.period < q.payroll_month + interval '1 month'
           LIMIT 1) AS payroll_review
        FROM app_private.payroll_one_offs q JOIN public.employees e USING (employee_id)
        ORDER BY (q.status='pending') DESC,q.created_at DESC,q.id LIMIT 100`),
    ]);
    return {employees: employees.rows, items: items.rows};
  }));

  app.post(oneOffs, authenticate, run(req => {
    const {employee_id: id, month, component, amount} = req.body ?? {};
    const reason = typeof req.body?.reason === 'string' ? req.body.reason.trim() : '';
    if (typeof id !== 'string' || !id || id.length > 100 ||
        typeof month !== 'string' || !/^20\d{2}-(0[1-9]|1[0-2])$/.test(month) ||
        !oneOffComponents.has(component) || typeof amount !== 'number' ||
        !Number.isFinite(amount) || amount < 0 || amount > 9999999999.99 ||
        !reason || reason.length > 400) {
      throw new AdministrationError(400, 'Choose an employee, month, payroll item and amount, and enter a reason.');
    }
    return mutate(req, async client => {
      await mayConfigure(client, req, 'payroll');
      const {rows: [employee]} = await client.query(
        'SELECT branch_id FROM public.employees WHERE employee_id=$1 AND is_active', [id],
      );
      if (!employee) throw new AdministrationError(404, 'Active employee not found.');
      const {rows: [item]} = await client.query(
        `INSERT INTO app_private.payroll_one_offs (employee_id,payroll_month,component,amount,reason,created_by)
         VALUES ($1,$2,$3,$4,$5,$6)
         ON CONFLICT (employee_id,payroll_month,component) WHERE status='pending' DO NOTHING
         RETURNING id,employee_id,payroll_month,component,amount,reason,status`,
        [id, month + '-01', component, amount, reason, req.user.username],
      );
      if (!item) throw new AdministrationError(409, 'An item is already pending for this employee, month and component.');
      await writeAdministrationAudit(client, req.user, 'payroll_one_off_scheduled', {employee: id, branch: employee.branch_id, value: item, reason});
      return {item};
    });
  }));

  app.post(oneOffs + '/:id/decision', authenticate, run(req => {
    const {decision, reviewed} = req.body ?? {};
    const id = req.params.id;
    if (!/^[a-f0-9-]{36}$/i.test(id) || !['apply','cancel'].includes(decision) ||
        (decision === 'apply' && reviewed !== true)) {
      throw new AdministrationError(400, 'Confirm the review before applying an item.');
    }
    return mutate(req, async client => {
      await mayConfigure(client, req, 'payroll');
      const {rows: [item]} = await client.query(
        `SELECT q.*,q.payroll_month::text AS month,e.branch_id
         FROM app_private.payroll_one_offs q JOIN public.employees e USING (employee_id)
         WHERE q.id=$1 FOR UPDATE OF q`, [id],
      );
      if (!item || item.status !== 'pending') throw new AdministrationError(409, 'This payroll item is no longer pending.');
      let previous = null;
      if (decision === 'apply') {
        const {rows: drafts} = await client.query(
          `SELECT p.id,p.is_published,to_jsonb(p) AS record, a.status AS approval
           FROM public.payroll p LEFT JOIN app_private.payroll_approvals a ON a.payroll_id=p.id
           WHERE p.employee_id=$1 AND p.period >= $2::date AND p.period < $2::date + interval '1 month'
           FOR UPDATE OF p`, [item.employee_id, item.month],
        );
        if (drafts.length !== 1) throw new AdministrationError(409, 'Generate or identify one payroll draft for this employee and month first.');
        const draft = drafts[0];
        const row = draft.record;
        if (draft.is_published || draft.approval === 'approved' || row.is_paid || row.isPaid ||
            row.is_finalized || row.finalized_at || ['paid','finalized','finalised','locked'].includes(String(row.status ?? '').toLowerCase())) {
          throw new AdministrationError(409, 'This payroll is approved or finalized. Use payroll review or the payroll correction workflow.');
        }
        if (!oneOffComponents.has(item.component)) throw new AdministrationError(400, 'Unknown payroll component.');
        previous = {component: item.component, amount: row[item.component]};
        await client.query(`UPDATE public.payroll SET ${item.component}=$2,updated_at=now() WHERE id=$1`, [draft.id, item.amount]);
        await client.query('DELETE FROM app_private.payroll_one_off_reviews WHERE payroll_id=$1', [draft.id]);
      }
      const status = decision === 'apply' ? 'applied' : 'cancelled';
      await client.query(
        "UPDATE app_private.payroll_one_offs SET status=$2,applied_at=CASE WHEN $2='applied' THEN now() END WHERE id=$1",
        [id, status],
      );
      await writeAdministrationAudit(client, req.user, 'payroll_one_off_' + status, {
        employee: item.employee_id, branch: item.branch_id, previous,
        value: {id, status, component: item.component, amount: item.amount}, reason: item.reason,
      });
      return {ok: true, status};
    });
  }));

  app.post(oneOffs + '/:id/review', authenticate, run(req => {
    const id = req.params.id;
    const reason = typeof req.body?.reason === 'string' ? req.body.reason.trim() : '';
    if (!/^[a-f0-9-]{36}$/i.test(id) || !reason || reason.length > 400) {
      throw new AdministrationError(400, 'Enter a review note.');
    }
    return mutate(req, async client => {
      await mayConfigure(client, req, 'payroll');
      const {rows: [item]} = await client.query(
        `SELECT employee_id,payroll_month::text FROM app_private.payroll_one_offs WHERE id=$1 AND status='applied' FOR UPDATE`, [id],
      );
      if (!item) throw new AdministrationError(409, 'Apply the payroll item before reviewing it.');
      const {rows: drafts} = await client.query(
        `SELECT p.id,p.is_published,app_private.payroll_approval_snapshot(p) AS snapshot
         FROM public.payroll p
         WHERE p.employee_id=$1 AND p.period >= $2::date AND p.period < $2::date + interval '1 month'
         FOR UPDATE`, [item.employee_id, item.payroll_month],
      );
      if (drafts.length !== 1 || drafts[0].is_published) {
        throw new AdministrationError(409, 'The review requires one unreleased payroll record for this employee and month.');
      }
      const pending = await client.query(
        "SELECT 1 FROM app_private.payroll_one_offs WHERE employee_id=$1 AND payroll_month=$2 AND status='pending' LIMIT 1",
        [item.employee_id, item.payroll_month],
      );
      if (pending.rowCount) throw new AdministrationError(409, 'Apply or cancel the remaining pending items first.');
      const draft = drafts[0];
      await client.query(
        `INSERT INTO app_private.payroll_one_off_reviews (payroll_id,snapshot,reviewed_by,reason)
         VALUES ($1,$2,$3,$4) ON CONFLICT (payroll_id) DO UPDATE SET snapshot=excluded.snapshot,
           reviewed_by=excluded.reviewed_by,reason=excluded.reason,reviewed_at=now()`,
        [draft.id, draft.snapshot, req.user.username, reason],
      );
      await writeAdministrationAudit(client, req.user, 'payroll_one_off_review_recorded', {
        employee: item.employee_id, value: {payroll_id: draft.id}, reason,
      });
      return {ok: true};
    });
  }));

  const releasePath = '/api/administration/payslip-release';
  const validMonth = month => typeof month === 'string' && /^20\d{2}-(0[1-9]|1[0-2])$/.test(month);

  app.get(releasePath, authenticate, run(async req => {
    await mayConfigure(pool, req, 'payroll');
    const month = req.query.month;
    if (!validMonth(month)) throw new AdministrationError(400, 'Choose a payroll month.');
    const {rows: [result]} = await pool.query(
      `WITH state AS (
        SELECT CASE
          WHEN p.is_published AND (p.release_at IS NULL OR p.release_at <= now()) THEN 'released'
          WHEN p.is_published THEN 'scheduled_legacy'
          WHEN NOT app_private.payroll_one_offs_ready(p) THEN 'one_off_review'
          WHEN (SELECT require_approval FROM app_private.payroll_policy_for_period(p.period))
            AND NOT EXISTS (
              SELECT 1 FROM app_private.payroll_approvals a WHERE a.payroll_id=p.id
                AND a.status='approved' AND a.snapshot=app_private.payroll_approval_snapshot(p)
            ) THEN 'approval'
          ELSE 'ready' END AS status
        FROM public.payroll p WHERE p.period >= $1::date AND p.period < $1::date + interval '1 month'
      )
      SELECT
        (SELECT jsonb_build_object('release_at',release_at,'released_at',released_at,'scheduled_by',scheduled_by)
         FROM public.payslip_release_schedules WHERE payroll_month=$1) AS schedule,
        (SELECT enabled FROM app_private.administration_settings WHERE key='payslip_publishing') AS enabled,
        count(*)::int AS total,
        (count(*) FILTER (WHERE status='released'))::int AS released,
        (count(*) FILTER (WHERE status='scheduled_legacy'))::int AS scheduled_legacy,
        (count(*) FILTER (WHERE status='approval'))::int AS approval,
        (count(*) FILTER (WHERE status='one_off_review'))::int AS one_off_review,
        (count(*) FILTER (WHERE status='ready'))::int AS ready
      FROM state`, [month + '-01'],
    );
    return result;
  }));

  app.post(releasePath, authenticate, run(req => {
    const {month, release_at: release} = req.body ?? {};
    if (!validMonth(month) || typeof release !== 'string' ||
        !/T.*(?:Z|[+-]\d{2}:\d{2})$/.test(release) || !Number.isFinite(Date.parse(release))) {
      throw new AdministrationError(400, 'Choose a payroll month and a valid release time.');
    }
    return mutate(req, async client => {
      await mayConfigure(client, req, 'payroll');
      try {
        const {rows: [data]} = await client.query(
          "SELECT app_private.queue_monthly_payslip_release($1,$2,NULL,$3,$4) AS schedule",
          [month + '-01', release, req.user.username, req.user.role],
        );
        return data.schedule;
      } catch (error) {
        if (['22023','23514','42501'].includes(error.code)) {
          throw new AdministrationError(error.code === '42501' ? 403 : error.code === '22023' ? 400 : 409, error.message);
        }
        throw error;
      }
    });
  }));

  app.get('/api/administration/payroll-policy', authenticate, run(async req => {
    await mayConfigure(pool, req, 'payroll');
    const {rows} = await pool.query(
      `SELECT id, effective_month::text, require_approval, lock_after_approval, normal_overtime_multiplier, overtime_payout_cutoff, shortage_waiver_threshold, reason, created_by, created_at
       FROM app_private.payroll_policy_versions ORDER BY effective_month DESC, id DESC LIMIT 100`,
    );
    return {versions: rows};
  }));

  app.post('/api/administration/payroll-policy', authenticate, run(req => {
    const {effective_month: month, require_approval: requireApproval, lock_after_approval: lockAfterApproval} = req.body ?? {};
    const reason = String(req.body?.reason ?? '').trim();
    if (typeof month !== 'string' || !/^20\d{2}-(0[1-9]|1[0-2])$/.test(month) ||
        typeof requireApproval !== 'boolean' || typeof lockAfterApproval !== 'boolean' || !reason || reason.length > 400) {
      throw new AdministrationError(400, 'Choose an effective month, approval and locking policy, and provide a reason.');
    }
    const requestedRate = req.body?.normal_overtime_multiplier;
    if (requestedRate !== undefined && (typeof requestedRate !== 'number' ||
        !Number.isFinite(requestedRate) || requestedRate < 1.5 || requestedRate > 5)) {
      throw new AdministrationError(400, 'Choose a normal overtime multiplier between 1.50 and 5.00.');
    }
    const cutoff = req.body?.overtime_payout_cutoff;
    const waiver = req.body?.shortage_waiver_threshold;
    const validAmount = (amount, min, max) => amount === undefined ||
      (typeof amount === 'number' && Number.isFinite(amount) && amount >= min && amount <= max);
    if (!validAmount(cutoff, 0, 5) || !validAmount(waiver, 10, 99999999.99)) {
      throw new AdministrationError(400, 'Overtime cutoff must be RM0–RM5 and the short-hours waiver must be at least RM10.');
    }
    return mutate(req, async client => {
      await mayConfigure(client, req, 'payroll');
      await client.query("SELECT pg_advisory_xact_lock(hashtext('kursus-payroll-policy'))");
      const effective = month + '-01';
      const {rows: windows} = await client.query(
        "SELECT $1::date > date_trunc('month', now() AT TIME ZONE 'Asia/Kuala_Lumpur')::date AS allowed",
        [effective],
      );
      if (!windows[0].allowed) throw new AdministrationError(400, 'Choose a future payroll month.');
      const {rows: previous} = await client.query('SELECT p.*,t.*,app_private.normal_overtime_rate($1) AS normal_overtime_multiplier FROM app_private.payroll_policy_for_period($1) p CROSS JOIN app_private.payroll_thresholds($1) t', [effective]);
      const {rows} = await client.query(
        `INSERT INTO app_private.payroll_policy_versions (effective_month,require_approval,lock_after_approval,reason,created_by,normal_overtime_multiplier,overtime_payout_cutoff,shortage_waiver_threshold)
         VALUES ($1,$2,$3,$4,$5,$6,$7,$8) RETURNING id,effective_month::text,require_approval,lock_after_approval,normal_overtime_multiplier,overtime_payout_cutoff,shortage_waiver_threshold,reason,created_by,created_at`,
        [effective, requireApproval, lockAfterApproval, reason, req.user.username, requestedRate ?? previous[0].normal_overtime_multiplier,
          cutoff ?? previous[0].overtime_payout_cutoff, waiver ?? previous[0].shortage_waiver_threshold],
      );
      await writeAdministrationAudit(client, req.user, 'payroll_policy_scheduled', {previous: previous[0], value: rows[0], reason});
      return {version: rows[0]};
    });
  }));

  app.get('/api/administration/payroll-review', authenticate, manageBranches, run(async req => {
    const period = String(req.query.period ?? '');
    if (!/^20\d{2}-(0[1-9]|1[0-2])$/.test(period)) throw new AdministrationError(400, 'Choose a payroll month.');
    const branch = String(req.query.branch ?? '').trim();
    const {rows} = await pool.query(
      `SELECT p.id, p.employee_id, e.name, coalesce(assignment.branch_id,e.branch_id) AS branch_id, p.period::text, p.is_published,
         CASE WHEN a.status='approved' AND a.snapshot=app_private.payroll_approval_snapshot(p)
           THEN 'approved' ELSE 'pending' END AS status,
         a.reviewed_at
       FROM public.payroll p
       LEFT JOIN public.employees e USING (employee_id)
       LEFT JOIN app_private.salary_report_branch_assignments assignment ON assignment.employee_id=p.employee_id AND assignment.period=date_trunc('month',p.period)::date
       LEFT JOIN app_private.payroll_approvals a ON a.payroll_id=p.id
       WHERE p.period >= $1::date AND p.period < ($1::date + interval '1 month')
         AND ($2='' OR e.branch_id=$2) AND ($3::text[] IS NULL OR assignment.branch_id=ANY($3))
       ORDER BY e.name, p.employee_id, p.period, p.id`,
      [period + '-01', branch, req.adminScope?.branch_ids ?? null],
    );
    return {payroll: rows};
  }));

  app.patch('/api/administration/payroll-review/:id', authenticate, manageBranches, run(req => {
    const {decision, reason: rawReason} = req.body ?? {};
    const reason = String(rawReason ?? '').trim();
    if (!['approve','reopen'].includes(decision) || reason.length > 400 || (decision === 'reopen' && !reason)) {
      throw new AdministrationError(400, 'Choose a payroll decision. Reopening requires a reason.');
    }
    return mutate(req, async client => {
      const id = req.params.id;
      const {rows} = await client.query(
        `SELECT p.employee_id, p.period::text, p.is_published, to_jsonb(p) AS record,
           app_private.payroll_approval_snapshot(p) AS snapshot,
           app_private.payroll_one_offs_ready(p) AS one_offs_ready,
           (SELECT branch_id FROM public.employees WHERE employee_id=p.employee_id) AS branch_id,
           (SELECT a.branch_id FROM app_private.salary_report_branch_assignments a
            WHERE a.employee_id=p.employee_id AND a.period=date_trunc('month',p.period)::date) AS assigned_branch_id
         FROM public.payroll p WHERE p.id=$1 FOR UPDATE`,
        [id],
      );
      const payroll = rows[0];
      if (!payroll) throw new AdministrationError(404, 'Payroll record not found.');
      requireAssignedBranch(req, payroll.assigned_branch_id);
      const row = payroll.record;
      if (payroll.is_published || row.is_paid === true || row.isPaid === true || row.is_finalized === true ||
          row.finalized_at || ['paid','finalized','finalised','locked'].includes(String(row.status ?? '').toLowerCase())) {
        throw new AdministrationError(409, 'Finalized or published payroll is protected.');
      }
      if (decision === 'approve' && !payroll.one_offs_ready) {
        throw new AdministrationError(409, 'Apply or cancel pending one-off items and record the draft review before approval.');
      }
      const previous = await client.query('SELECT status FROM app_private.payroll_approvals WHERE payroll_id=$1', [id]);
      if (decision === 'reopen' && previous.rows[0]?.status !== 'approved') {
        throw new AdministrationError(409, 'Only approved payroll can be reopened.');
      }
      const status = decision === 'approve' ? 'approved' : 'reopened';
      await client.query(
        `INSERT INTO app_private.payroll_approvals (payroll_id,status,snapshot,reviewed_by) VALUES ($1,$2,$3,$4)
         ON CONFLICT (payroll_id) DO UPDATE SET status=excluded.status,snapshot=excluded.snapshot,
           reviewed_by=excluded.reviewed_by,reviewed_at=now()`,
        [id, status, payroll.snapshot, req.user.username],
      );
      await writeAdministrationAudit(client, req.user, 'payroll_' + decision, {
        branch: payroll.branch_id, employee: payroll.employee_id,
        previous: {id, period: payroll.period, status: previous.rows[0]?.status ?? 'pending'},
        value: {id, period: payroll.period, status}, reason: reason || null,
      });
      return {ok: true};
    });
  }));

  app.get('/api/administration/audit', authenticate, superadmin, run(async () => {
    const {rows} = await pool.query('SELECT * FROM app_private.administration_audit ORDER BY id DESC LIMIT 100');
    return {events: rows};
  }));

  app.get('/api/administration/health', authenticate, superadmin, run(async () => {
    const {rows} = await pool.query('SELECT current_timestamp AS checked_at');
    return {database: 'connected', checked_at: rows[0].checked_at};
  }));
}

function revokeSessions(client, username) {
  return client.query('UPDATE app_private.login_sessions SET revoked_at=now() WHERE username=$1 AND revoked_at IS NULL', [username]);
}

async function readAccountDetails(req, requiredPassword) {
  const {display_name, email: rawEmail, is_active: active, password} = req.body ?? {};
  const name = String(display_name ?? '').trim();
  const email = String(rawEmail ?? '').trim().toLowerCase();
  if (!name || name.length > 120 || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email) || email.length > 254 || typeof active !== 'boolean') {
    throw new AdministrationError(400, 'Enter a valid name, email and account status.');
  }
  let hash = null;
  if (password !== undefined || requiredPassword) {
    if (typeof password !== 'string' || password.length < 16 || Buffer.byteLength(password) > 72) {
      throw new AdministrationError(400, 'Enter a temporary password of at least 16 characters and at most 72 bytes.');
    }
    hash = await bcrypt.hash(password, 12);
  }
  return {name, email, active, hash};
}


function readBranchDetails(req) {
  const {name, location, address, phone, email, is_active: active} = req.body ?? {};
  const fields = [name, location, address, phone, email].map(value => String(value ?? '').trim());
  if (!fields[0] || fields.some(value => value.length > 250) ||
      (fields[4] && !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(fields[4])) || typeof active !== 'boolean') {
    throw new AdministrationError(400, 'Enter a branch name, valid contact details and status.');
  }
  return [...fields, active];
}
