ALTER TABLE app_private.payroll_policy_versions
  ADD COLUMN normal_overtime_multiplier numeric(4,2) NOT NULL DEFAULT 1.50
  CHECK (normal_overtime_multiplier BETWEEN 1.50 AND 5.00);
ALTER TABLE public.payroll
  ADD COLUMN overtime_multiplier_applied numeric(4,2)
  CHECK (overtime_multiplier_applied BETWEEN 1.50 AND 5.00);

CREATE FUNCTION app_private.normal_overtime_rate(pay_period date)
RETURNS numeric LANGUAGE sql STABLE SET search_path = pg_catalog AS $$
  SELECT coalesce((
    SELECT normal_overtime_multiplier FROM app_private.payroll_policy_versions
    WHERE effective_month <= pay_period ORDER BY effective_month DESC, id DESC LIMIT 1
  ), 1.50);
$$;
REVOKE ALL ON FUNCTION app_private.normal_overtime_rate(date) FROM PUBLIC, anon, authenticated;

CREATE FUNCTION app_private.check_overtime_rate_snapshot() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
BEGIN
  IF TG_OP = 'UPDATE' THEN
    IF NEW.overtime_multiplier_applied IS NOT DISTINCT FROM OLD.overtime_multiplier_applied
       AND NEW.period = OLD.period AND NEW.overtime = OLD.overtime THEN
      RETURN NEW;
    END IF;
    IF OLD.overtime_multiplier_applied IS NOT NULL AND NEW.overtime_multiplier_applied IS NULL THEN
      RAISE EXCEPTION 'Recorded overtime multiplier must be retained' USING ERRCODE = '23514';
    END IF;
  END IF;
  IF NEW.overtime_multiplier_applied IS NOT NULL AND
     NEW.overtime_multiplier_applied <> app_private.normal_overtime_rate(NEW.period) THEN
    RAISE EXCEPTION 'Payroll overtime rule has changed. Reload and recalculate.' USING ERRCODE = '23514';
  END IF;
  RETURN NEW;
END;
$$;
CREATE TRIGGER check_overtime_rate_snapshot
BEFORE INSERT OR UPDATE OF overtime_multiplier_applied, period, overtime ON public.payroll
FOR EACH ROW EXECUTE FUNCTION app_private.check_overtime_rate_snapshot();

CREATE OR REPLACE FUNCTION app_private.payroll_approval_snapshot(row_data public.payroll)
RETURNS jsonb LANGUAGE sql STABLE SET search_path = pg_catalog AS $$
  SELECT to_jsonb(row_data) - (ARRAY['updated_at','is_published','published_at','published_by',
    'release_at','is_paid','isPaid','paid_at','paidAt','payment_reference','status'] ||
    CASE WHEN row_data.overtime_multiplier_applied IS NULL
      THEN ARRAY['overtime_multiplier_applied'] ELSE ARRAY[]::text[] END);
$$;
