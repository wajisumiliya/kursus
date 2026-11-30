INSERT INTO app_private.administration_settings (key, enabled)
VALUES ('branch_employee_register', false), ('branch_employee_edit', false)
ON CONFLICT DO NOTHING;
