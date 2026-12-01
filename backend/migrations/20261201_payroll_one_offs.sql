CREATE TABLE app_private.payroll_one_offs (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  employee_id text NOT NULL REFERENCES public.employees(employee_id),
  payroll_month date NOT NULL CHECK (extract(day FROM payroll_month) = 1),
  component text NOT NULL CHECK (component IN ('bonus','commission','advance')),
  amount numeric(12,2) NOT NULL CHECK (amount >= 0),
  reason text NOT NULL CHECK (length(trim(reason)) BETWEEN 1 AND 400),
  status text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','applied','cancelled')),
  created_by text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  applied_at timestamptz
);
CREATE UNIQUE INDEX payroll_one_off_pending_scope
  ON app_private.payroll_one_offs(employee_id,payroll_month,component) WHERE status='pending';
REVOKE ALL ON app_private.payroll_one_offs FROM PUBLIC, anon, authenticated;
