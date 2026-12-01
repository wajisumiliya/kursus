ALTER TABLE app_private.payroll_policy_versions
  ADD COLUMN overtime_payout_cutoff numeric(10,2) NOT NULL DEFAULT 5
    CHECK (overtime_payout_cutoff BETWEEN 0 AND 5),
  ADD COLUMN shortage_waiver_threshold numeric(10,2) NOT NULL DEFAULT 10
    CHECK (shortage_waiver_threshold >= 10);

CREATE FUNCTION app_private.payroll_thresholds(pay_period date)
RETURNS TABLE (overtime_payout_cutoff numeric, shortage_waiver_threshold numeric)
LANGUAGE sql STABLE SET search_path = pg_catalog AS $$
  SELECT coalesce(policy.overtime_payout_cutoff, 5), coalesce(policy.shortage_waiver_threshold, 10)
  FROM (VALUES (1)) AS baseline(n)
  LEFT JOIN LATERAL (
    SELECT v.overtime_payout_cutoff, v.shortage_waiver_threshold
    FROM app_private.payroll_policy_versions v
    WHERE effective_month <= pay_period
    ORDER BY effective_month DESC, id DESC LIMIT 1
  ) AS policy ON true;
$$;
REVOKE ALL ON FUNCTION app_private.payroll_thresholds(date) FROM PUBLIC, anon, authenticated;
