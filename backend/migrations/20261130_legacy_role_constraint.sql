-- Some imported installations retained the original role check under a
-- different name. Drop only the known legacy role allowlist, not other checks.
DO $$
DECLARE
  legacy record;
BEGIN
  FOR legacy IN
    SELECT c.conname
    FROM pg_constraint c
    JOIN pg_attribute a ON a.attrelid = c.conrelid AND a.attname = 'role'
    WHERE c.conrelid = 'public.app_user'::regclass
      AND c.contype = 'c'
      AND c.conkey = ARRAY[a.attnum]
      AND pg_get_expr(c.conbin, c.conrelid) =
        '(role = ANY (ARRAY[''admin''::text, ''branch''::text, ''employee''::text]))'
  LOOP
    EXECUTE format('ALTER TABLE public.app_user DROP CONSTRAINT %I', legacy.conname);
  END LOOP;
END;
$$;
