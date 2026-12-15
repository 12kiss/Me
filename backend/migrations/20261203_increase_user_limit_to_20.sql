CREATE OR REPLACE FUNCTION private.enforce_colombe_user_limit()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  user_count integer;
BEGIN
  PERFORM pg_advisory_xact_lock(812734, 5);
  SELECT count(*) INTO user_count FROM auth.users;

  IF user_count >= 20 THEN
    RAISE EXCEPTION 'COLOMBE est limité à vingt comptes maximum.';
  END IF;

  RETURN NEW;
END;
$function$;
