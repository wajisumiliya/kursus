INSERT INTO app_private.administration_settings (key, enabled)
VALUES ('payroll_require_approval', false), ('payroll_lock_after_approval', true)
ON CONFLICT DO NOTHING;

CREATE TABLE app_private.payroll_approvals (
  payroll_id text PRIMARY KEY REFERENCES public.payroll(id),
  status text NOT NULL CHECK (status IN ('approved','reopened')),
  snapshot jsonb NOT NULL,
  reviewed_by text NOT NULL,
  reviewed_at timestamptz NOT NULL DEFAULT now()
);
REVOKE ALL ON app_private.payroll_approvals FROM PUBLIC, anon, authenticated;

CREATE FUNCTION app_private.payroll_approval_snapshot(row_data public.payroll)
RETURNS jsonb LANGUAGE sql STABLE SET search_path = pg_catalog AS $$
  SELECT to_jsonb(row_data) - ARRAY['updated_at','is_published','published_at','published_by',
    'release_at','is_paid','isPaid','paid_at','paidAt','payment_reference','status'];
$$;
REVOKE ALL ON FUNCTION app_private.payroll_approval_snapshot(public.payroll) FROM PUBLIC, anon, authenticated;

CREATE FUNCTION app_private.enforce_administration_payroll_approval() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public AS $$
DECLARE
  approval app_private.payroll_approvals;
  approved_data jsonb;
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
  IF approved_data IS NOT NULL
      AND app_private.payroll_approval_snapshot(NEW) IS DISTINCT FROM approved_data
      AND EXISTS (SELECT 1 FROM app_private.administration_settings WHERE key='payroll_lock_after_approval' AND enabled) THEN
    RAISE EXCEPTION 'Approved payroll must be reopened before editing' USING ERRCODE = '23514';
  END IF;
  IF NEW.is_published AND (TG_OP = 'INSERT' OR NOT OLD.is_published)
      AND EXISTS (SELECT 1 FROM app_private.administration_settings WHERE key='payroll_require_approval' AND enabled)
      AND (approved_data IS NULL OR app_private.payroll_approval_snapshot(NEW) IS DISTINCT FROM approved_data) THEN
    RAISE EXCEPTION 'Approve the current payroll before publishing' USING ERRCODE = '23514';
  END IF;
  RETURN NEW;
END;
$$;
CREATE TRIGGER enforce_administration_payroll_approval BEFORE INSERT OR UPDATE OR DELETE ON public.payroll
FOR EACH ROW EXECUTE FUNCTION app_private.enforce_administration_payroll_approval();
