# KURSUS payroll owner guide

Sign in with your own Super Admin account. The **System Dashboard** opens the main tasks. Start with **Run monthly payroll** and choose the month.

## Transfer owner access

1. Open **Owner Access** and choose **Invite Super Admin**. Enter the client’s name, username, and email. Choose a temporary password with at least 16 characters and confirm the invitation using your current password.
2. Share the temporary password through your company’s approved secure channel. The client signs in on the normal login page within 24 hours and chooses their own password.
3. The client confirms they can reach the Super Admin dashboard and run the staging checklist. If the invitation expired before they signed in, choose **Renew invitation**.
4. The client can then open **Owner Access** and disable the outgoing account. KURSUS revokes that account’s active sessions.

## Run a payroll month

1. **Check attendance.** Confirm working days, unpaid leave, public holidays, and the approved overtime record. Resolve pending attendance with the branch or administrator.
2. **Check employee rules.** Search by employee name or ID and select the payroll month. Compare the employee’s rates and allowances with the terms your team approved.
3. **Generate draft payroll.** Select the branches or employees to process and generate their drafts for the month shown. Check the employee list and amounts before continuing.
4. **Apply one-off items.** Schedule a bonus, commission, or salary advance deduction for one employee and month. Apply it to the draft, check contributions, tax, and net pay in the payroll editor, and record the review.
5. **Approve payroll.** Resolve outstanding items and check the amounts before approving. Use a reason when reopening an approved draft.
6. **Schedule payslip release.** Set a date and time in Malaysia. Refresh the month to see released payslips and any records held for approval or one-off review.

## Make changes without code

| What you need | Where to go |
| --- | --- |
| Change normal overtime pay starting next month | **Overtime Rules**. Choose **Company default** or **One employee**, select the first affected month, preview the change, and enter a reason. |
| Remove an employee overtime exception | **Overtime Rules**. Choose the employee and **Use the company rate**, then schedule when that should start. |
| Change a monthly allowance | **Recurring Allowances**. Select attendance, service, diligence, or meal allowance. Set an amount for the company or an employee. RM0 sets the amount to zero. Use the default switch to restore the applicable default. |
| Correct a single draft amount | **Correct a payroll payment** on the dashboard. Choose the employee and payroll month. Use **One-off Payroll Items** for a bonus, commission, or salary advance deduction that needs a separate review record. |
| Give an administrator or branch access | **Admin User Management** or **Branch Management**. Check **Login and Access Control** when an allowed branch operation is still unavailable. Global settings take priority. |
| Find who changed a setting | **System Audit Logs**. Check the operation, actor, old and new values, and the recorded reason. |

Company rules apply to employees who use the default. Employee exceptions take priority until the employee is returned to the default. Future changes apply when draft payroll is generated or recalculated for the affected period. Released payslips retain their recorded amounts.

## Practice before handover

- Use a synthetic employee in staging. Confirm the owner can sign in and find **Run monthly payroll**.
- Schedule a future overtime change for one employee. Check that another employee keeps the company rate.
- Schedule a recurring allowance. Check the effective month and confirm that attendance eligibility still applies to attendance allowance.
- Generate a draft, apply a test one-off item, and check that it requires review. Record the review, approve the draft, and schedule release.
- Confirm the expected payslip appears after release for the test employee. Confirm a held test payslip stays unavailable.
- Confirm the owner can locate the changes in **System Audit Logs** and can access the deployment and recovery instructions.

## Responsibilities and limits

Use company-approved payroll terms and verify statutory contributions, tax, and deductions with the payroll team before approving payroll. Statutory tables and some calculation formulas are code-managed. For example, the current public holiday rules and net-pay rounding are not editable from the client dashboard.

The release operator uses [DEPLOYMENT.md](DEPLOYMENT.md) for migrations, rollout, and recovery. Keep owner credentials and recovery information in the company’s approved secure channel.
