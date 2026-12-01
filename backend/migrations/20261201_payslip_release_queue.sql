CREATE FUNCTION app_private.queue_monthly_payslip_release(
  p_month date, p_release timestamptz, p_increments jsonb, p_actor text, p_role text
) RETURNS jsonb
LANGUAGE plpgsql SET search_path = pg_catalog AS $$
DECLARE
  month_start date := date_trunc('month', p_month::timestamp)::date;
  existing jsonb;
  schedule public.payslip_release_schedules%ROWTYPE;
  pending_count integer;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM app_private.administration_settings WHERE key='payslip_publishing' AND enabled) THEN
    RAISE EXCEPTION 'Payslip publishing is disabled' USING ERRCODE = '42501';
  END IF;
  IF month_start IS NULL OR p_release IS NULL OR p_release < now() - interval '1 minute'
      OR (p_increments IS NOT NULL AND jsonb_typeof(p_increments) <> 'array') THEN
    RAISE EXCEPTION 'Choose a payroll month and a release time that has not passed' USING ERRCODE = '22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtext('kursus-payslip-release'), (month_start - DATE '2000-01-01')::integer);
  SELECT count(*) INTO pending_count FROM public.payroll p
    WHERE p.period >= month_start AND p.period < month_start + interval '1 month' AND NOT p.is_published;
  IF pending_count = 0 THEN
    RAISE EXCEPTION 'No unreleased payroll records exist for this month' USING ERRCODE = '23514';
  END IF;
  SELECT jsonb_build_object('payroll_month',s.payroll_month,'release_at',s.release_at)
    INTO existing FROM public.payslip_release_schedules s WHERE s.payroll_month=month_start;

  INSERT INTO public.payslip_release_schedules AS s
    (payroll_month,release_at,increment_employees,scheduled_by)
    VALUES (month_start,p_release,coalesce(p_increments,'[]'::jsonb),p_actor)
    ON CONFLICT (payroll_month) DO UPDATE SET release_at=excluded.release_at,
      increment_employees=CASE WHEN p_increments IS NULL
        THEN s.increment_employees ELSE excluded.increment_employees END,
      scheduled_by=excluded.scheduled_by,released_at=NULL,updated_at=now()
    RETURNING * INTO schedule;
  INSERT INTO app_private.administration_audit (username,role,operation,previous_value,new_value)
    VALUES (p_actor,p_role,'payslip_release_scheduled',existing,
      jsonb_build_object('payroll_month',month_start,'release_at',p_release,'payroll_count',pending_count));

  RETURN jsonb_build_object('schedule_id',schedule.id,'payroll_count',pending_count,
    'release_at',p_release,'released',false,'increment_count',jsonb_array_length(schedule.increment_employees));
END;
$$;
REVOKE ALL ON FUNCTION app_private.queue_monthly_payslip_release(date,timestamptz,jsonb,text,text) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.schedule_monthly_payslip_release(
  p_payroll_month date, p_release_at timestamptz, p_increment_employees jsonb DEFAULT '[]'::jsonb
) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
  claims jsonb := auth.jwt();
BEGIN
  IF public.current_app_role() IS DISTINCT FROM 'admin' OR
      coalesce(claims->'app_metadata'->>'staff_scope','') IN ('attendance','requests')
      OR coalesce(claims->'app_metadata'->>'is_reviewer','false')='true' THEN
    RAISE EXCEPTION 'Administrator access required' USING ERRCODE = '42501';
  END IF;
  RETURN app_private.queue_monthly_payslip_release(
    p_payroll_month,p_release_at,p_increment_employees,coalesce(nullif(claims->>'sub',''),'admin'),
    coalesce(claims->'app_metadata'->>'actor_role','admin'));
END;
$$;
