CREATE TABLE app_private.payroll_policy_versions (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  effective_month date NOT NULL CHECK (extract(day FROM effective_month) = 1),
  require_approval boolean NOT NULL,
  lock_after_approval boolean NOT NULL,
  reason text NOT NULL CHECK (length(trim(reason)) BETWEEN 1 AND 400),
  created_by text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX payroll_policy_versions_effective_idx
  ON app_private.payroll_policy_versions(effective_month DESC, id DESC);
REVOKE ALL ON app_private.payroll_policy_versions FROM PUBLIC, anon, authenticated;

CREATE FUNCTION app_private.payroll_policy_for_period(pay_period date)
RETURNS TABLE (require_approval boolean, lock_after_approval boolean)
LANGUAGE sql STABLE SET search_path = pg_catalog AS $$
  SELECT
    coalesce(policy.require_approval, (SELECT enabled FROM app_private.administration_settings
      WHERE key='payroll_require_approval'), false),
    coalesce(policy.lock_after_approval, (SELECT enabled FROM app_private.administration_settings
      WHERE key='payroll_lock_after_approval'), true)
  FROM (VALUES (1)) AS singleton(n)
  LEFT JOIN LATERAL (
    SELECT v.require_approval, v.lock_after_approval
    FROM app_private.payroll_policy_versions v
    WHERE v.effective_month <= pay_period
    ORDER BY v.effective_month DESC, v.id DESC LIMIT 1
  ) policy ON true;
$$;
REVOKE ALL ON FUNCTION app_private.payroll_policy_for_period(date) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION app_private.enforce_administration_payroll_approval() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public AS $$
DECLARE
  approval app_private.payroll_approvals;
  approved_data jsonb;
  policy record;
BEGIN
  IF TG_OP <> 'INSERT' THEN
    SELECT * INTO approval FROM app_private.payroll_approvals WHERE payroll_id=OLD.id;
    IF approval.status = 'approved' THEN approved_data := approval.snapshot; END IF;
  END IF;
  IF TG_OP = 'DELETE' THEN
    IF approved_data IS NOT NULL THEN
      RAISE EXCEPTION 'Approved payroll must be reopened before any removal' USING ERRCODE = '23514';
    END IF;
    RETURN OLD;
  END IF;
  SELECT * INTO policy FROM app_private.payroll_policy_for_period(
    CASE WHEN TG_OP = 'UPDATE' THEN OLD.period ELSE NEW.period END
  );
  IF approved_data IS NOT NULL AND policy.lock_after_approval
      AND app_private.payroll_approval_snapshot(NEW) IS DISTINCT FROM approved_data THEN
    RAISE EXCEPTION 'Approved payroll must be reopened before editing' USING ERRCODE = '23514';
  END IF;
  IF NEW.is_published AND (TG_OP = 'INSERT' OR NOT OLD.is_published)
      AND (policy.require_approval OR (SELECT require_approval FROM app_private.payroll_policy_for_period(NEW.period)))
      AND (approved_data IS NULL OR app_private.payroll_approval_snapshot(NEW) IS DISTINCT FROM approved_data) THEN
    RAISE EXCEPTION 'Approve the current payroll before publishing' USING ERRCODE = '23514';
  END IF;
  RETURN NEW;
END;
$$;
