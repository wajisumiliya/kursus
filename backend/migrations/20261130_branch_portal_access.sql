INSERT INTO app_private.administration_settings (key, enabled)
VALUES ('branch_employee_view',false), ('branch_roster_manage',false),
       ('branch_overtime_approve',false), ('branch_leave_approve',false)
ON CONFLICT DO NOTHING;
