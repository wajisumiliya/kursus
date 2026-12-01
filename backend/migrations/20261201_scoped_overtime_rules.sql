CREATE TABLE app_private.overtime_rate_versions (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  employee_id text REFERENCES public.employees(employee_id),
  effective_month date NOT NULL CHECK (extract(day FROM effective_month) = 1),
  multiplier numeric(4,2) CHECK (multiplier BETWEEN 1.50 AND 5.00),
  reason text NOT NULL CHECK (length(trim(reason)) BETWEEN 1 AND 400),
  created_by text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX overtime_rate_versions_scope
  ON app_private.overtime_rate_versions (employee_id, effective_month DESC, id DESC);
REVOKE ALL ON app_private.overtime_rate_versions FROM PUBLIC, anon, authenticated;

CREATE FUNCTION app_private.effective_overtime_rate(pay_period date, for_employee text)
RETURNS numeric LANGUAGE sql STABLE SET search_path = pg_catalog AS $$
  SELECT coalesce(
    (SELECT multiplier FROM app_private.overtime_rate_versions
     WHERE employee_id=for_employee AND effective_month <= pay_period
     ORDER BY effective_month DESC, id DESC LIMIT 1),
    (SELECT multiplier FROM app_private.overtime_rate_versions
     WHERE employee_id IS NULL AND effective_month <= pay_period
     ORDER BY effective_month DESC, id DESC LIMIT 1),
    app_private.normal_overtime_rate(pay_period)
  );
$$;
REVOKE ALL ON FUNCTION app_private.effective_overtime_rate(date,text) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION app_private.check_overtime_rate_snapshot() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
BEGIN
  IF TG_OP = 'UPDATE' THEN
    IF NEW.overtime_multiplier_applied IS NOT DISTINCT FROM OLD.overtime_multiplier_applied
       AND NEW.period = OLD.period AND NEW.employee_id = OLD.employee_id AND NEW.overtime = OLD.overtime THEN
      RETURN NEW;
    END IF;
    IF OLD.overtime_multiplier_applied IS NOT NULL AND NEW.overtime_multiplier_applied IS NULL THEN
      RAISE EXCEPTION 'Recorded overtime multiplier must be retained' USING ERRCODE = '23514';
    END IF;
  END IF;
  IF NEW.overtime_multiplier_applied IS NOT NULL AND
     NEW.overtime_multiplier_applied <> app_private.effective_overtime_rate(NEW.period, NEW.employee_id) THEN
    RAISE EXCEPTION 'Payroll overtime rule has changed. Reload and recalculate.' USING ERRCODE = '23514';
  END IF;
  RETURN NEW;
END;
$$;
DROP TRIGGER check_overtime_rate_snapshot ON public.payroll;
CREATE TRIGGER check_overtime_rate_snapshot
BEFORE INSERT OR UPDATE OF employee_id, overtime_multiplier_applied, period, overtime ON public.payroll
FOR EACH ROW EXECUTE FUNCTION app_private.check_overtime_rate_snapshot();
