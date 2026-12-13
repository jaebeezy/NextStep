-- delete_account: lets a signed-in user delete their own account from the
-- app (App Store guideline 5.1.1(v)). Everything they own goes with it.
--
--   * Applications are deleted first. application.company_id is ON DELETE
--     RESTRICT, so letting the auth.users cascade reach company before
--     application could fail.
--   * Deleting the auth.users row then cascades to every other table
--     (profile, company, document, contact, ...), all ON DELETE CASCADE.
--   * Security definer, so it can reach auth.users; it only ever touches
--     the caller's own id from auth.uid().
-- The caller's access token stays valid until it expires, but there is no
-- user or data left behind it; the app signs out right after.

create or replace function public.delete_account()
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user uuid := auth.uid();
begin
  if v_user is null then
    raise exception 'not signed in' using errcode = '42501';
  end if;

  delete from public.application where user_id = v_user;
  delete from auth.users where id = v_user;
end;
$$;

revoke execute on function public.delete_account() from public, anon;
grant execute on function public.delete_account() to authenticated;
