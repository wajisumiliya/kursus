CREATE TABLE app_private.payroll_one_off_reviews (
  payroll_id text PRIMARY KEY REFERENCES public.payroll(id) ON DELETE CASCADE,
  snapshot jsonb NOT NULL,
  reviewed_by text NOT NULL,
  reviewed_at timestamptz NOT NULL DEFAULT now(),
  reason text NOT NULL CHECK (length(trim(reason)) BETWEEN 1 AND 400)
);
CREATE INDEX payroll_one_offs_review_scope
  ON app_private.payroll_one_offs(employee_id,payroll_month,status);
REVOKE ALL ON app_private.payroll_one_off_reviews FROM PUBLIC, anon, authenticated;

CREATE FUNCTION app_private.payroll_one_offs_ready(row_data public.payroll)
RETURNS boolean LANGUAGE sql STABLE SET search_path = pg_catalog AS $$
  SELECT NOT EXISTS (
    SELECT 1 FROM app_private.payroll_one_offs q
    WHERE q.employee_id=row_data.employee_id
      AND q.payroll_month=date_trunc('month',row_data.period::timestamp)::date
      AND (
        q.status='pending' OR (q.status='applied' AND NOT EXISTS (
          SELECT 1 FROM app_private.payroll_one_off_reviews r
          WHERE r.payroll_id=row_data.id AND r.snapshot=app_private.payroll_approval_snapshot(row_data)
        ))
      )
  );
$$;
REVOKE ALL ON FUNCTION app_private.payroll_one_offs_ready(public.payroll) FROM PUBLIC, anon, authenticated;

CREATE FUNCTION app_private.require_one_off_review_for_release()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
BEGIN
  IF NEW.is_published AND (TG_OP='INSERT' OR NOT OLD.is_published)
      AND NOT app_private.payroll_one_offs_ready(NEW) THEN
    RAISE EXCEPTION 'Review outstanding one-off payroll items before releasing the payslip' USING ERRCODE = '23514';
  END IF;
  RETURN NEW;
END;
$$;
CREATE TRIGGER require_one_off_review_for_release
BEFORE INSERT OR UPDATE OF is_published ON public.payroll
FOR EACH ROW EXECUTE FUNCTION app_private.require_one_off_review_for_release();

create or replace function public.release_due_payslips(
  p_schedule_id uuid default null
)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  schedule_row public.payslip_release_schedules%rowtype;
  payslip_body text;
  increment_body text;
  inserted_count integer := 0;
  affected_count integer := 0;
begin
  IF NOT EXISTS (
    SELECT 1 FROM app_private.administration_settings WHERE key='payslip_publishing' AND enabled
  ) THEN
    RETURN 0;
  END IF;
  for schedule_row in
    select s.*
    from public.payslip_release_schedules s
    where s.released_at is null
      and s.release_at <= now()
      and (p_schedule_id is null or s.id = p_schedule_id)
    order by s.release_at
    for update skip locked
  loop
    update public.payroll p
    set
      is_published = true,
      release_at = schedule_row.release_at,
      published_at = coalesce(p.published_at, now()),
      published_by = coalesce(p.published_by, schedule_row.scheduled_by),
      updated_at = now()
    where date_trunc('month', p.period::timestamp)::date =
      schedule_row.payroll_month
      and not p.is_published
      and app_private.payroll_one_offs_ready(p)
      and (
        not (select require_approval from app_private.payroll_policy_for_period(p.period))
        or exists (
          select 1 from app_private.payroll_approvals a
          where a.payroll_id=p.id and a.status='approved'
            and a.snapshot=app_private.payroll_approval_snapshot(p)
        )
      );

    payslip_body := format(
      'Your %s payslip is ready to view.',
      to_char(schedule_row.payroll_month, 'FMMonth YYYY')
    );

    insert into public.app_notifications (
      title,
      body,
      notification_type,
      audience,
      branch_id,
      employee_id
    )
    select distinct
      'New Payslip Available',
      payslip_body,
      'payslip',
      'employee',
      null,
      trim(p.employee_id::text)
    from public.payroll p
    where date_trunc('month', p.period::timestamp)::date =
        schedule_row.payroll_month
      and p.is_published = true
      and p.release_at <= now()
      and nullif(trim(p.employee_id::text), '') is not null
      and not exists (
        select 1
        from public.app_notifications n
        where n.audience = 'employee'
          and n.notification_type = 'payslip'
          and n.employee_id = trim(p.employee_id::text)
          and n.body = payslip_body
      );

    get diagnostics affected_count = row_count;
    inserted_count := inserted_count + affected_count;

    insert into public.app_notifications (
      title,
      body,
      notification_type,
      audience,
      branch_id,
      employee_id
    )
    select distinct
      'Salary Increment Confirmed',
      format(
        'Your RM %s salary increment is reflected in your %s payslip.',
        to_char(increment.increment_amount, 'FM999999990.00'),
        to_char(schedule_row.payroll_month, 'FMMonth YYYY')
      ),
      'increment',
      'employee',
      null,
      trim(increment.employee_id)
    from jsonb_to_recordset(schedule_row.increment_employees) as increment(
      employee_id text,
      increment_amount numeric
    )
    where nullif(trim(increment.employee_id), '') is not null
      and increment.increment_amount between 50 and 1000
      and mod(increment.increment_amount, 50) = 0
      and exists (
        select 1
        from public.payroll p
        where date_trunc('month', p.period::timestamp)::date =
            schedule_row.payroll_month
          and trim(p.employee_id::text) = trim(increment.employee_id)
          and p.is_published = true
          and p.release_at <= now()
      )
      and not exists (
        select 1
        from public.app_notifications n
        where n.audience = 'employee'
          and n.notification_type = 'increment'
          and n.employee_id = trim(increment.employee_id)
          and n.body = format(
            'Your RM %s salary increment is reflected in your %s payslip.',
            to_char(increment.increment_amount, 'FM999999990.00'),
            to_char(schedule_row.payroll_month, 'FMMonth YYYY')
          )
      );

    get diagnostics affected_count = row_count;
    inserted_count := inserted_count + affected_count;

    update public.payslip_release_schedules
    set released_at = now(), updated_at = now()
    where id = schedule_row.id
      and not exists (
        select 1 from public.payroll p
        where date_trunc('month', p.period::timestamp)::date=schedule_row.payroll_month
          and not p.is_published
      );
  end loop;

  return inserted_count;
end;
$$;
