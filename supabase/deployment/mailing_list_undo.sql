-- Takes back 20261227200000_deleted_accounts_leave_mailing_list.sql. Contacts
-- already anonymized stay so. Their addresses could only be looked up in the
-- sign-in log (auth.audit_log_entries), one by one.
BEGIN;
SET LOCAL lock_timeout = '3s';
DROP TRIGGER deleted_account_leaves_mailing_list ON auth.users;
DROP FUNCTION private.deleted_account_leaves_mailing_list();
DROP FUNCTION private.forget_email_contact(text);
COMMIT;
