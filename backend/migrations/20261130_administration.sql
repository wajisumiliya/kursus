ALTER TABLE public.app_user DROP CONSTRAINT IF EXISTS app_user_role_check;
ALTER TABLE public.app_user ADD CONSTRAINT app_user_role_check
  CHECK (role IN ('superadmin', 'admin', 'branch', 'employee'));
ALTER TABLE public.branches ADD COLUMN IF NOT EXISTS email text NOT NULL DEFAULT '';

CREATE TABLE IF NOT EXISTS app_private.administration_settings (
  key text PRIMARY KEY,
  enabled boolean NOT NULL,
  updated_at timestamptz NOT NULL DEFAULT now()
);
INSERT INTO app_private.administration_settings (key, enabled)
VALUES ('branch_login', false), ('employee_login', false)
ON CONFLICT DO NOTHING;

CREATE TABLE IF NOT EXISTS app_private.login_sessions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  username text NOT NULL REFERENCES public.app_user(username),
  created_at timestamptz NOT NULL DEFAULT now(),
  revoked_at timestamptz
);
CREATE INDEX IF NOT EXISTS login_sessions_username_idx
  ON app_private.login_sessions(username);

CREATE TABLE IF NOT EXISTS app_private.administration_audit (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  username text,
  role text,
  operation text NOT NULL,
  previous_value jsonb,
  new_value jsonb,
  branch_id text,
  employee_id text,
  reason text,
  created_at timestamptz NOT NULL DEFAULT now()
);
REVOKE ALL ON app_private.administration_settings, app_private.login_sessions,
  app_private.administration_audit FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION app_private.protect_last_superadmin() RETURNS trigger
LANGUAGE plpgsql SET search_path = pg_catalog, public AS $$
BEGIN
  IF OLD.role = 'superadmin' AND OLD.is_active THEN
    IF TG_OP = 'DELETE' OR NEW.role IS DISTINCT FROM 'superadmin' OR NEW.is_active IS DISTINCT FROM true THEN
      PERFORM pg_advisory_xact_lock(hashtext('kursus-superadmin-accounts'));
      IF NOT EXISTS (
        SELECT 1 FROM public.app_user
        WHERE role = 'superadmin' AND is_active AND username <> OLD.username
      ) THEN
        RAISE EXCEPTION 'The last active Super Admin cannot be removed' USING ERRCODE = '23514';
      END IF;
    END IF;
  END IF;
  IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
  RETURN NEW;
END;
$$;
DROP TRIGGER IF EXISTS protect_last_superadmin ON public.app_user;
CREATE TRIGGER protect_last_superadmin BEFORE UPDATE OR DELETE ON public.app_user
FOR EACH ROW EXECUTE FUNCTION app_private.protect_last_superadmin();

ALTER TABLE public.attendance ADD COLUMN IF NOT EXISTS approval_status text
  CHECK (approval_status IN ('pending', 'approved', 'rejected', 'returned'));
INSERT INTO app_private.administration_settings (key, enabled)
VALUES ('branch_dashboard', false), ('branch_attendance_view', false),
       ('branch_attendance_entry', false), ('branch_attendance_edit', false),
       ('branch_attendance_submit', false), ('attendance_lock_after_approval', true)
ON CONFLICT DO NOTHING;

CREATE TABLE IF NOT EXISTS app_private.branch_administration_permissions (
  branch_id text NOT NULL REFERENCES public.branches(id),
  permission text NOT NULL REFERENCES app_private.administration_settings(key),
  enabled boolean NOT NULL DEFAULT false,
  PRIMARY KEY (branch_id, permission)
);
REVOKE ALL ON app_private.branch_administration_permissions FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION app_private.protect_approved_attendance() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public AS $$
BEGIN
  IF OLD.approval_status = 'approved'
      AND current_setting('kursus.attendance_review', true) IS DISTINCT FROM 'on'
      AND EXISTS (SELECT 1 FROM app_private.administration_settings
                  WHERE key='attendance_lock_after_approval' AND enabled) THEN
    RAISE EXCEPTION 'Approved attendance must be reopened before editing' USING ERRCODE = '23514';
  END IF;
  IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
  RETURN NEW;
END;
$$;
DROP TRIGGER IF EXISTS protect_approved_attendance ON public.attendance;
CREATE TRIGGER protect_approved_attendance BEFORE UPDATE OR DELETE ON public.attendance
FOR EACH ROW EXECUTE FUNCTION app_private.protect_approved_attendance();

CREATE OR REPLACE FUNCTION app_private.record_administration_transfer() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public AS $$
BEGIN
  INSERT INTO app_private.administration_audit
    (username, role, operation, previous_value, new_value, branch_id, employee_id, reason)
    VALUES (NEW.transferred_by, public.current_app_role(), 'employee_transfer',
      jsonb_build_object('branch_id', NEW.from_branch_id),
      jsonb_build_object('branch_id', NEW.to_branch_id, 'effective_date', NEW.effective_date),
      NEW.to_branch_id, NEW.employee_id, NEW.reason);
  RETURN NEW;
END;
$$;
DROP TRIGGER IF EXISTS record_administration_transfer ON public.staff_transfer_history;
CREATE TRIGGER record_administration_transfer AFTER INSERT ON public.staff_transfer_history
FOR EACH ROW EXECUTE FUNCTION app_private.record_administration_transfer();

CREATE OR REPLACE FUNCTION app_private.validate_transfer_branch() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public AS $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.branches WHERE id=NEW.to_branch_id AND is_active FOR SHARE) THEN
    RAISE EXCEPTION 'Choose an active destination branch' USING ERRCODE = '23514';
  END IF;
  IF NEW.effective_date > (now() AT TIME ZONE 'Asia/Kuala_Lumpur')::date THEN
    RAISE EXCEPTION 'Apply a future transfer on its effective date' USING ERRCODE = '23514';
  END IF;
  RETURN NEW;
END;
$$;
DROP TRIGGER IF EXISTS validate_transfer_branch ON public.staff_transfer_history;
CREATE TRIGGER validate_transfer_branch BEFORE INSERT ON public.staff_transfer_history
FOR EACH ROW EXECUTE FUNCTION app_private.validate_transfer_branch();
