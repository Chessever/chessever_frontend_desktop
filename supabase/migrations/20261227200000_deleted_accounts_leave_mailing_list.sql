-- Deleting an account also takes the person off the mailing list, which has no
-- link to auth.users. No keys, no provider calls. Undo:
-- ../deployment/mailing_list_undo.sql. Earlier deletions:
-- ../deployment/mailing_list_backlog.sql.
BEGIN;
SET LOCAL lock_timeout = '3s';

-- Past deliveries point at the contact row, so the row stays and the person
-- goes. Somebody who said no, bounced or complained keeps the address and that
-- answer: without it, signing up again would subscribe them again.
-- Returns how many subscribed contacts were taken off.
CREATE FUNCTION private.forget_email_contact(p_email text)
RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE taken integer;
BEGIN
  IF to_regclass('admin_portal.email_contacts') IS NULL THEN RETURN 0; END IF;
  UPDATE admin_portal.email_contacts SET name = ''
    WHERE email = p_email AND (suppressed OR NOT marketing_opt_in);
  UPDATE admin_portal.email_contacts SET
      email = 'deleted-' || id || '@deleted.invalid', name = '',
      marketing_opt_in = false, suppressed = true, suppression_reason = 'account_deleted',
      consent_source = 'account deleted', consent_at = NULL,
      email_choice = NULL, email_choice_at = NULL, email_choice_source = NULL
    WHERE email = p_email AND marketing_opt_in AND NOT suppressed;
  GET DIAGNOSTICS taken = ROW_COUNT;
  RETURN taken;
END;
$$;

CREATE FUNCTION private.deleted_account_leaves_mailing_list()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE address text := lower(btrim(OLD.email));
BEGIN
  IF coalesce(address, '') = '' OR EXISTS (
    SELECT 1 FROM auth.users u WHERE lower(u.email) = address
  ) THEN RETURN NULL; END IF;
  PERFORM private.forget_email_contact(address);
  RETURN NULL;
EXCEPTION
  -- The list belongs to another repo. If its shape changes, people must still
  -- be able to delete their account; the backlog script finds who was missed.
  WHEN undefined_table OR undefined_column OR check_violation OR not_null_violation THEN
    RAISE WARNING 'mailing list not cleaned after an account deletion: %', SQLSTATE;
    RETURN NULL;
END;
$$;
REVOKE ALL ON FUNCTION private.forget_email_contact(text), private.deleted_account_leaves_mailing_list()
  FROM PUBLIC, anon, authenticated, service_role;

CREATE TRIGGER deleted_account_leaves_mailing_list AFTER DELETE ON auth.users
  FOR EACH ROW EXECUTE FUNCTION private.deleted_account_leaves_mailing_list();
COMMIT;
