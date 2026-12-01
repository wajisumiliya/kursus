INSERT INTO app_private.administration_settings (key, enabled)
VALUES ('salary_settings_maintenance_enabled',true), ('salary_reports_enabled',true),
       ('bank_salary_export_enabled',true)
ON CONFLICT DO NOTHING;

CREATE FUNCTION app_private.enforce_salary_settings_maintenance() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
BEGIN
  -- The payroll increment trigger can still synchronize its derived note.
  IF TG_OP = 'UPDATE' AND pg_trigger_depth() > 1 AND
      (to_jsonb(NEW) - 'inc_details') = (to_jsonb(OLD) - 'inc_details') THEN
    RETURN NEW;
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM app_private.administration_settings
    WHERE key='salary_settings_maintenance_enabled' AND enabled
  ) THEN
    RAISE EXCEPTION 'Salary settings maintenance is disabled' USING ERRCODE = '42501';
  END IF;
  IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
  RETURN NEW;
END;
$$;
CREATE TRIGGER enforce_salary_settings_maintenance_insert AFTER INSERT ON public.employee_salary_defaults
FOR EACH ROW EXECUTE FUNCTION app_private.enforce_salary_settings_maintenance();
CREATE TRIGGER enforce_salary_settings_maintenance_change BEFORE UPDATE OR DELETE ON public.employee_salary_defaults
FOR EACH ROW EXECUTE FUNCTION app_private.enforce_salary_settings_maintenance();
