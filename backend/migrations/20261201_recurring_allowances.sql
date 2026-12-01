CREATE TABLE app_private.recurring_allowance_versions (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  employee_id text REFERENCES public.employees(employee_id),
  component text NOT NULL CHECK (component IN ('elaun_kedatangan','elaun_perkhidmatan','elaun_kerajinan','elaun_makanan')),
  effective_month date NOT NULL CHECK (extract(day FROM effective_month) = 1),
  amount numeric(12,2) CHECK (amount >= 0),
  reason text NOT NULL CHECK (length(trim(reason)) BETWEEN 1 AND 400),
  created_by text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX recurring_allowance_versions_scope
  ON app_private.recurring_allowance_versions (employee_id, component, effective_month DESC, id DESC);
REVOKE ALL ON app_private.recurring_allowance_versions FROM PUBLIC, anon, authenticated;

CREATE FUNCTION app_private.effective_allowance_override(pay_month date, for_employee text, code text)
RETURNS numeric LANGUAGE sql STABLE SET search_path = pg_catalog AS $$
  SELECT coalesce(
    (SELECT amount FROM app_private.recurring_allowance_versions
     WHERE employee_id=for_employee AND component=code AND effective_month <= pay_month
     ORDER BY effective_month DESC, id DESC LIMIT 1),
    (SELECT amount FROM app_private.recurring_allowance_versions
     WHERE employee_id IS NULL AND component=code AND effective_month <= pay_month
     ORDER BY effective_month DESC, id DESC LIMIT 1)
  );
$$;
REVOKE ALL ON FUNCTION app_private.effective_allowance_override(date,text,text) FROM PUBLIC, anon, authenticated;
