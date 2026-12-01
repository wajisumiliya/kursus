import {verifyCompanyDatabase} from './company-database.js';

export async function administrationTransaction(pool, operation) {
  const client = await pool.connect();
  try {
    await client.query('BEGIN');
    await verifyCompanyDatabase(client);
    const result = await operation(client);
    await client.query('COMMIT');
    return result;
  } catch (error) {
    await client.query('ROLLBACK');
    throw error;
  } finally {
    client.release();
  }
}

export function writeAdministrationAudit(client, user, operation, {previous = null, value = null, branch = null, employee = null, reason = null} = {}) {
  return client.query(
    `INSERT INTO app_private.administration_audit
      (username, role, operation, previous_value, new_value, branch_id, employee_id, reason)
     VALUES ($1,$2,$3,$4,$5,$6,$7,$8)`,
    [user?.username ?? null, user?.role ?? null, operation, previous, value, branch, employee, reason],
  );
}

export async function portalEnabled(client, user) {
  const role = String(user.role).toLowerCase();
  if (role === 'admin' || role === 'superadmin') return true;
  if (!['branch', 'employee'].includes(role)) return false;
  const {rows} = await client.query(
    `SELECT enabled AND ($1 <> 'branch_login' OR EXISTS (
      SELECT 1 FROM public.branches WHERE lower(id) = lower($2) AND is_active
    )) AS allowed FROM app_private.administration_settings WHERE key = $1`,
    [role + '_login', user.branch_id ?? user.branchId ?? user.username],
  );
  return rows[0]?.allowed === true;
}

export async function createLoginSession(pool, user) {
  return administrationTransaction(pool, async client => {
    const {rows} = await client.query(
      `INSERT INTO app_private.login_sessions (username)
       SELECT username FROM public.app_user WHERE username=$1 AND is_active
         AND "passwordHash" IS NOT DISTINCT FROM $2 FOR UPDATE
       RETURNING id`,
      [user.username, user.passwordHash ?? null],
    );
    if (!rows.length) return null;
    await writeAdministrationAudit(client, user, 'login');
    return rows[0].id;
  });
}

export async function sessionIsActive(pool, user, sessionId) {
  if (typeof sessionId !== 'string' || !/^[0-9a-f-]{36}$/i.test(sessionId)) return false;
  const result = await pool.query(
    `SELECT 1 FROM app_private.login_sessions s JOIN public.app_user u USING (username)
     WHERE s.id=$1 AND s.username=$2 AND s.revoked_at IS NULL AND u.is_active
       AND (u.password_changed_at IS NULL OR u.password_changed_at <= s.created_at)
       AND s.created_at > now() - interval '1 day'`,
    [sessionId, user.username],
  );
  return result.rowCount > 0;
}

export const branchPermissionKeys = [
  'branch_dashboard', 'branch_attendance_view', 'branch_attendance_entry',
  'branch_attendance_edit', 'branch_attendance_submit',
  'branch_overtime_submit', 'branch_leave_apply',
  'branch_payroll_view', 'branch_payslip_access', 'branch_report_access',
  'branch_employee_view', 'branch_employee_register', 'branch_employee_edit', 'branch_roster_manage', 'branch_overtime_approve', 'branch_leave_approve',
];

export async function branchPermissions(client, user) {
  const {rows} = await client.query(
    `SELECT s.key FROM app_private.administration_settings s
     JOIN app_private.branch_administration_permissions p ON p.permission=s.key
     JOIN public.branches b ON b.id=p.branch_id
     WHERE lower(b.id)=lower($1) AND b.is_active AND s.enabled AND p.enabled`,
    [user.branchId ?? user.branch_id ?? user.username],
  );
  return new Set(rows.map(row => row.key));
}

export function branchRouteAllowed(req, permissions) {
  const route = req.method + ' ' + req.path.toLowerCase().replace(/\/$/, '');
  if (['GET /api/auth/me', 'POST /api/auth/logout', 'POST /api/auth/change-password'].includes(route)) return true;
  if (['GET /api/branches', 'GET /api/employees'].includes(route)) {
    return ['branch_dashboard','branch_attendance_view','branch_employee_view','branch_employee_edit','branch_overtime_approve','branch_leave_approve']
      .some(permission => permissions.has(permission));
  }
  if (route === 'GET /api/branch-reports/payroll') return permissions.has('branch_payroll_view');
  if (route === 'GET /api/branch-reports/payslips') return permissions.has('branch_payslip_access');
  if (route === 'GET /api/branch-reports/attendance') return permissions.has('branch_report_access');
  if (route === 'POST /api/branch-staff/registration') return permissions.has('branch_employee_register');
  if (/^PATCH \/api\/branch-staff\/[^/]+$/.test(route)) return permissions.has('branch_employee_edit');
  if (route === 'POST /api/branch-staff/overtime-requests') return permissions.has('branch_overtime_submit');
  if (route === 'POST /api/branch-staff/leave-requests') return permissions.has('branch_leave_apply');
  if (['GET /api/ot-requests', 'POST /api/ot-requests/branch-review'].includes(route)) return permissions.has('branch_overtime_approve');
  if (['GET /api/leave-requests', 'POST /api/leave-requests/review'].includes(route)) return permissions.has('branch_leave_approve');
  if (route === 'POST /api/attendance-sheet/rosters') return permissions.has('branch_roster_manage');
  if (['GET /api/attendance', 'GET /api/attendance-sheet/dependencies', 'GET /api/attendance-sheet/print-permission', 'GET /api/payroll-rules/normal-overtime'].includes(route)) {
    return permissions.has('branch_attendance_view');
  }
  if (['POST /api/attendance-sheet/save', 'POST /api/attendance-sheet/save-batch'].includes(route)) {
    return permissions.has('branch_attendance_entry') || permissions.has('branch_attendance_edit');
  }
  return route === 'POST /api/attendance-sheet/submit' && permissions.has('branch_attendance_submit');
}

export async function submitAttendance(client, user, {employeeId, branch, start, end}) {
  const updates = await client.query(
    `UPDATE public.attendance a
     SET is_submitted=true, submitted_at=now(), submitted_by=$5, approval_status='pending'
     FROM public.employees e WHERE a.employee_id=$1 AND a.employee_id=e.employee_id
       AND lower(e.branch_id)=lower($2) AND lower(a.branch_id)=lower($2)
       AND a.attendance_date >= $3::date AND a.attendance_date < $4::date
       AND coalesce(a.is_submitted,false)=false
     RETURNING a.id`,
    [employeeId, branch, start, end, user.username],
  );
  if (updates.rowCount) await writeAdministrationAudit(client, user, 'attendance_submit', {
    branch, employee: employeeId, value: {start, end, status: 'pending', rows: updates.rowCount},
  });
  return updates.rowCount;
}

export async function adminOperationalScope(client, username) {
  const {rows} = await client.query(
    'SELECT branch_ids, permissions FROM app_private.admin_operational_scope WHERE username=$1',
    [username],
  );
  return rows[0] ?? null;
}

export function adminScopedRouteAllowed(req) {
  const path = req.path.toLowerCase().replace(/\/$/, '');
  const method = req.method;
  const {permissions, branch_ids: branches} = req.adminScope;
  if (method === 'GET' && ['/api/auth/me', '/api/administration/capabilities', '/api/administration/settings', '/api/administration/payroll-policy'].includes(path)) return true;
  if (method === 'POST' && ['/api/auth/logout', '/api/auth/change-password', '/api/administration/payroll-policy'].includes(path)) return true;
  if (method === 'PATCH' && path === '/api/administration/settings') return true;
  if (path === '/api/administration/branches' && permissions.includes('branch_management')) {
    return method === 'GET' || (method === 'POST' && branches === null);
  }
  if (path.startsWith('/api/administration/branches/') && permissions.includes('branch_management')) {
    return method === 'PATCH' || method === 'POST';
  }
  if (permissions.includes('attendance_review') &&
      (path === '/api/administration/attendance-review' || path.startsWith('/api/administration/attendance-review/'))) {
    return method === 'GET' || method === 'PATCH';
  }
  if (permissions.includes('payroll_review') &&
      (path === '/api/administration/payroll-review' || path.startsWith('/api/administration/payroll-review/'))) {
    return method === 'GET' || method === 'PATCH';
  }
  return false;
}

export const employeePermissionKeys = [
  'employee_profile_view', 'employee_profile_edit', 'employee_attendance_view',
  'employee_roster_view', 'employee_payslip_view', 'employee_payslip_download',
  'employee_leave_apply', 'employee_overtime_apply', 'employee_notifications',
];

export async function employeePermissions(client) {
  const {rows} = await client.query(
    'SELECT key FROM app_private.administration_settings WHERE enabled AND key=ANY($1)',
    [employeePermissionKeys],
  );
  return new Set(rows.map(row => row.key));
}

export function employeeRouteAllowed(req, permissions) {
  const path = req.path.toLowerCase().replace(/\/$/, '');
  const method = req.method;
  const reading = method === 'GET' || method === 'HEAD';
  const has = key => permissions.has('employee_' + key);
  if (reading && ['/api/auth/me', '/api/employees'].includes(path)) return true;
  if (method === 'POST' && ['/api/auth/logout', '/api/auth/change-password'].includes(path)) return true;
  if (path === '/api/employee-self-service/contact' && method === 'PATCH') return has('profile_edit');
  if (path === '/api/employee-self-service/payslip-download' && reading) return has('payslip_view') && has('payslip_download');
  if (reading && /^\/api\/(employees\/[^/]+|data\/employees|employee-photos\/[^/]+)$/.test(path)) return has('profile_view');
  if (reading && ['/api/attendance', '/api/attendance/employee-month', '/api/data/attendance', '/api/attendance-sheet/print-permission', '/api/payroll-rules/normal-overtime'].includes(path)) return has('attendance_view');
  if (reading && path === '/api/attendance-sheet/dependencies') return has('attendance_view') && has('roster_view');
  if (reading && ['/api/data/daily_rosters', '/api/data/monthly_rosters'].includes(path)) return has('roster_view');
  if (reading && (['/api/data/payroll', '/api/ea-forms'].includes(path) ||
      /^\/api\/employees\/[^/]+\/payroll(\/[^/]+\/[^/]+)?$/.test(path))) return has('payslip_view');
  if ((reading || method === 'POST') && path === '/api/data/leave_requests') return has('leave_apply');
  if (reading && path === '/api/leave-requests') return has('leave_apply');
  if ((reading || method === 'POST') && path === '/api/data/overtime_requests') return has('overtime_apply');
  if (reading && path === '/api/ot-requests') return has('overtime_apply');
  if (reading && ['/api/data/app_notifications','/api/data/notification_reads','/api/notifications/status'].includes(path)) return has('notifications');
  if (method === 'POST' && ['/api/data/notification_reads','/api/data/rpc/register_notification_device'].includes(path)) return has('notifications');
  return false;
}


export const operationalModuleKeys = [
  'attendance_entry_enabled', 'attendance_editing_enabled',
  'roster_maintenance_enabled', 'attendance_printing_enabled',
  'salary_settings_maintenance_enabled', 'salary_reports_enabled', 'bank_salary_export_enabled',
];

export async function operationalRouteEnabled(client, req) {
  const path = req.path.toLowerCase().replace(/\/$/, '');
  const reading = ['GET', 'HEAD', 'OPTIONS'].includes(req.method);
  let key;
  if (['/api/attendance-sheet/print-context','/api/attendance-sheet/print-batch',
       '/api/attendance-sheet/print-permission'].includes(path)) key = 'attendance_printing_enabled';
  if (!reading && ['/api/attendance-sheet/rosters','/api/data/monthly_rosters','/api/data/daily_rosters'].includes(path)) {
    key = 'roster_maintenance_enabled';
  }
  if (!reading && path === '/api/data/employee_salary_defaults') key = 'salary_settings_maintenance_enabled';
  if (path === '/api/reports/salary' || path.startsWith('/api/reports/salary/')) key = 'salary_reports_enabled';
  if (path === '/api/admin/bank-export-permission') key = 'bank_salary_export_enabled';
  if (!key) return true;
  const {rows} = await client.query('SELECT enabled FROM app_private.administration_settings WHERE key=$1', [key]);
  return rows[0]?.enabled === true;
}
