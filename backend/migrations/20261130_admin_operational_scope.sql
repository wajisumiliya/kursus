CREATE TABLE app_private.admin_operational_scope (
  username text PRIMARY KEY REFERENCES public.app_user(username) ON DELETE CASCADE,
  branch_ids text[],
  permissions text[] NOT NULL,
  CHECK (permissions <@ ARRAY['branch_management','attendance_review','payroll_review']::text[])
);
REVOKE ALL ON app_private.admin_operational_scope FROM PUBLIC, anon, authenticated;
