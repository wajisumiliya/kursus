ALTER TABLE app_private.login_sessions DROP CONSTRAINT login_sessions_username_fkey;
ALTER TABLE app_private.login_sessions ADD CONSTRAINT login_sessions_username_fkey
  FOREIGN KEY (username) REFERENCES public.app_user(username) ON DELETE CASCADE;

CREATE OR REPLACE FUNCTION app_private.revoke_changed_account_sessions() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public AS $$
BEGIN
  UPDATE app_private.login_sessions SET revoked_at=now()
    WHERE username=NEW.username AND revoked_at IS NULL;
  RETURN NEW;
END;
$$;
CREATE TRIGGER revoke_changed_account_sessions
AFTER UPDATE ON public.app_user FOR EACH ROW
WHEN (OLD."passwordHash" IS DISTINCT FROM NEW."passwordHash" OR
      OLD.role IS DISTINCT FROM NEW.role OR OLD.branch_id IS DISTINCT FROM NEW.branch_id OR
      (OLD.is_active AND NOT NEW.is_active))
EXECUTE FUNCTION app_private.revoke_changed_account_sessions();

CREATE TABLE app_private.administration_delegations (
  username text NOT NULL REFERENCES public.app_user(username) ON DELETE CASCADE,
  permission text NOT NULL CHECK (permission IN ('access_settings','payroll_controls')),
  PRIMARY KEY (username, permission)
);
REVOKE ALL ON app_private.administration_delegations FROM PUBLIC, anon, authenticated;

INSERT INTO app_private.administration_settings (key, enabled)
VALUES ('payroll_generation', true), ('payslip_publishing', true)
ON CONFLICT DO NOTHING;

CREATE OR REPLACE FUNCTION app_private.enforce_administration_payroll_settings() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public AS $$
BEGIN
  IF TG_OP = 'INSERT' AND NOT EXISTS (
    SELECT 1 FROM app_private.administration_settings WHERE key='payroll_generation' AND enabled
  ) THEN
    RAISE EXCEPTION 'Payroll generation is disabled' USING ERRCODE = '42501';
  END IF;
  IF NEW.is_published AND (TG_OP = 'INSERT' OR NOT OLD.is_published) AND NOT EXISTS (
    SELECT 1 FROM app_private.administration_settings WHERE key='payslip_publishing' AND enabled
  ) THEN
    RAISE EXCEPTION 'Payslip publishing is disabled' USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END;
$$;
CREATE TRIGGER enforce_administration_payroll_settings BEFORE INSERT OR UPDATE ON public.payroll
FOR EACH ROW EXECUTE FUNCTION app_private.enforce_administration_payroll_settings();

CREATE OR REPLACE FUNCTION app_private.record_administration_payroll() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public AS $$
DECLARE
  actor text := coalesce(auth.jwt()->>'sub', nullif(current_setting('kursus.actor', true), ''));
  actor_role text := coalesce(nullif(current_setting('kursus.actor_role', true), ''), auth.jwt()->'app_metadata'->>'actor_role', nullif(public.current_app_role(), ''));
  branch text := (SELECT branch_id FROM public.employees WHERE employee_id=NEW.employee_id);
  reference jsonb := jsonb_build_object('id', NEW.id, 'period', NEW.period);
BEGIN
  IF TG_OP = 'INSERT' THEN
    INSERT INTO app_private.administration_audit (username, role, operation, new_value, employee_id, branch_id)
    VALUES (actor, actor_role, 'payroll_create', reference, NEW.employee_id, branch);
  END IF;
  IF NEW.is_published AND (TG_OP = 'INSERT' OR NOT OLD.is_published) THEN
    INSERT INTO app_private.administration_audit (username, role, operation, previous_value, new_value, employee_id, branch_id)
    VALUES (coalesce(actor, NEW.published_by), actor_role, 'payslip_publish', jsonb_build_object('is_published', false),
      reference || jsonb_build_object('is_published', true, 'published_at', NEW.published_at), NEW.employee_id, branch);
  END IF;
  RETURN NEW;
END;
$$;
CREATE TRIGGER record_administration_payroll AFTER INSERT OR UPDATE ON public.payroll
FOR EACH ROW EXECUTE FUNCTION app_private.record_administration_payroll();
