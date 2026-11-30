-- Serialize removals even when the callers use repeatable-read snapshots.
CREATE TABLE app_private.superadmin_guard (
  singleton boolean PRIMARY KEY CHECK (singleton),
  revision bigint NOT NULL DEFAULT 0
);
INSERT INTO app_private.superadmin_guard (singleton) VALUES (true);
REVOKE ALL ON app_private.superadmin_guard FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION app_private.protect_last_superadmin() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
BEGIN
  IF OLD.role = 'superadmin' AND OLD.is_active THEN
    IF TG_OP = 'DELETE' OR NEW.role IS DISTINCT FROM 'superadmin' OR NEW.is_active IS DISTINCT FROM true THEN
      UPDATE app_private.superadmin_guard SET revision = revision + 1 WHERE singleton;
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
