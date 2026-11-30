INSERT INTO app_private.administration_settings (key, enabled)
VALUES ('branch_overtime_submit',false), ('branch_leave_apply',false)
ON CONFLICT DO NOTHING;
