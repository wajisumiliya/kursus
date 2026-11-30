CREATE OR REPLACE FUNCTION app_private.record_administration_transfer() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public AS $$
BEGIN
  INSERT INTO app_private.administration_audit
    (username, role, operation, previous_value, new_value, branch_id, employee_id, reason)
    VALUES (NEW.transferred_by,
      coalesce(auth.jwt()->'app_metadata'->>'actor_role', nullif(public.current_app_role(), ''), 'system'),
      'employee_transfer',
      jsonb_build_object('branch_id', NEW.from_branch_id),
      jsonb_build_object('branch_id', NEW.to_branch_id, 'effective_date', NEW.effective_date),
      NEW.to_branch_id, NEW.employee_id, NEW.reason);

  -- An existing explicit report assignment takes precedence. Capture the
  -- previous branch for historical periods when the report would otherwise
  -- fall back to the employee's new branch after the transfer.
  INSERT INTO app_private.salary_report_branch_assignments
    (employee_id, period, branch_id, assigned_by)
    SELECT DISTINCT ON (date_trunc('month', p.period))
      p.employee_id, date_trunc('month', p.period)::date, b.id, NEW.transferred_by
    FROM public.payroll p
    JOIN public.employees e ON e.employee_id=p.employee_id
    JOIN public.branches b ON b.id=coalesce(nullif(to_jsonb(p)->>'payroll_branch_id',''),
      nullif(to_jsonb(p)->>'branch_id',''), nullif(e.payroll_branch_id,''), NEW.from_branch_id)
    WHERE p.employee_id=NEW.employee_id AND (
      p.period < date_trunc('month', NEW.effective_date)::date OR p.is_published OR
      coalesce((to_jsonb(p)->>'is_paid')::boolean, (to_jsonb(p)->>'isPaid')::boolean, false) OR
      coalesce((to_jsonb(p)->>'is_finalized')::boolean, false) OR
      to_jsonb(p)->>'finalized_at' IS NOT NULL OR
      lower(coalesce(to_jsonb(p)->>'status','')) IN ('paid','finalized','finalised','locked')
    )
    ORDER BY date_trunc('month', p.period), p.period DESC, p.id
    ON CONFLICT (employee_id, period) DO NOTHING;

  RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION app_private.record_direct_employee_branch_update() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public AS $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM public.staff_transfer_history
    WHERE employee_id=NEW.employee_id AND from_branch_id=OLD.branch_id AND to_branch_id=NEW.branch_id
      AND transferred_at >= transaction_timestamp()
  ) THEN
    INSERT INTO public.staff_transfer_history
      (employee_id,employee_name,from_branch_id,to_branch_id,effective_date,reason,transferred_by)
    VALUES (
      NEW.employee_id, NEW.name, OLD.branch_id, NEW.branch_id,
      (now() AT TIME ZONE 'Asia/Kuala_Lumpur')::date,
      'Branch updated in employee record', coalesce(auth.jwt()->>'sub', 'system')
    );
  END IF;
  RETURN NULL;
END;
$$;

-- The transfer RPC records its explicit effective date and reason in the same
-- transaction. Deferring this check permits that row to be written first.
CREATE CONSTRAINT TRIGGER record_direct_employee_branch_update
AFTER UPDATE ON public.employees DEFERRABLE INITIALLY DEFERRED
FOR EACH ROW WHEN (OLD.branch_id IS DISTINCT FROM NEW.branch_id)
EXECUTE FUNCTION app_private.record_direct_employee_branch_update();
