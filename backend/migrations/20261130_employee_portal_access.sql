INSERT INTO app_private.administration_settings (key, enabled)
VALUES ('employee_profile_view',false), ('employee_profile_edit',false),
       ('employee_attendance_view',false), ('employee_roster_view',false),
       ('employee_payslip_view',false), ('employee_payslip_download',false),
       ('employee_leave_apply',false), ('employee_overtime_apply',false),
       ('employee_notifications',false)
ON CONFLICT DO NOTHING;
