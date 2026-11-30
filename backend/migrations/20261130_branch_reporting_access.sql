INSERT INTO app_private.administration_settings (key, enabled)
VALUES ('branch_payroll_view',false), ('branch_payslip_access',false), ('branch_report_access',false)
ON CONFLICT DO NOTHING;
