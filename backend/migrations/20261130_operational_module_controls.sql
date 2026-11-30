INSERT INTO app_private.administration_settings (key, enabled)
VALUES ('attendance_entry_enabled',true), ('attendance_editing_enabled',true),
       ('roster_maintenance_enabled',true), ('attendance_printing_enabled',true)
ON CONFLICT DO NOTHING;

CREATE FUNCTION app_private.enforce_operational_write_controls() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
  setting_key text;
  workflow_columns text[] := ARRAY['approval_status','is_submitted','submitted_by','submitted_at','updated_at'];
BEGIN
  IF TG_TABLE_NAME IN ('daily_rosters','monthly_rosters') THEN
    setting_key := 'roster_maintenance_enabled';
  ELSIF TG_OP = 'INSERT' THEN
    setting_key := 'attendance_entry_enabled';
  ELSE
    IF TG_OP = 'UPDATE' AND (to_jsonb(OLD) - workflow_columns) = (to_jsonb(NEW) - workflow_columns) THEN
      RETURN NEW;
    END IF;
    setting_key := 'attendance_editing_enabled';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM app_private.administration_settings WHERE key=setting_key AND enabled) THEN
    RAISE EXCEPTION 'Operation disabled in KURSUS module controls' USING ERRCODE = '42501';
  END IF;
  IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
  RETURN NEW;
END;
$$;
CREATE TRIGGER enforce_operational_insert_controls AFTER INSERT ON public.attendance
FOR EACH ROW EXECUTE FUNCTION app_private.enforce_operational_write_controls();
CREATE TRIGGER enforce_operational_write_controls BEFORE UPDATE OR DELETE ON public.attendance
FOR EACH ROW EXECUTE FUNCTION app_private.enforce_operational_write_controls();
CREATE TRIGGER enforce_operational_write_controls BEFORE INSERT OR UPDATE OR DELETE ON public.daily_rosters
FOR EACH ROW EXECUTE FUNCTION app_private.enforce_operational_write_controls();
CREATE TRIGGER enforce_operational_write_controls BEFORE INSERT OR UPDATE OR DELETE ON public.monthly_rosters
FOR EACH ROW EXECUTE FUNCTION app_private.enforce_operational_write_controls();
