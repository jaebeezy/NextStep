-- =============================================================================
-- NextStep: edit an application after it was logged
--   update_application(): the iOS "Edit Application" form in one call and one
--   transaction. It takes the same arguments as log_application and replaces
--   every editable field, so leaving an optional field out clears it.
--   * Company: found case-insensitively or created, as in log_application.
--     The old company row is kept (other applications may use it).
--   * Applied date: moves the 'applied' event, so status, applied_on and every
--     metric follow. It can't move past the first later step on the timeline,
--     which would reorder the history.
-- =============================================================================

create or replace function public.update_application(
  p_id              uuid,
  p_company_name    text,
  p_role_title      text,
  p_applied_at      timestamptz,
  p_level           text    default null,
  p_location        text    default null,
  p_work_mode       text    default null,
  p_salary_min      integer default null,
  p_salary_max      integer default null,
  p_salary_currency text    default 'USD',
  p_salary_period   text    default 'year',
  p_job_url         text    default null,
  p_source          text    default null,
  p_notes           text    default null
)
returns void
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_user        uuid := auth.uid();
  v_company_id  uuid;
  v_first_other timestamptz;
  v_applied_id  uuid;
begin
  if v_user is null then
    raise exception 'not signed in';
  end if;

  -- RLS hides other users' rows, so this also rejects them.
  if not exists (select 1 from public.application
                  where id = p_id and deleted_at is null) then
    raise exception 'application % not found', p_id;
  end if;

  select min(e.occurred_at) into v_first_other
    from public.event e
   where e.application_id = p_id
     and e.deleted_at is null
     and e.kind <> 'applied';

  if v_first_other is not null and p_applied_at > v_first_other then
    raise exception 'The applied date can''t be after the first update on the timeline (%).',
      to_char(v_first_other, 'Mon FMDD, YYYY');
  end if;

  select c.id into v_company_id
    from public.company c
   where c.user_id = v_user
     and lower(c.name) = lower(trim(p_company_name))
     and c.deleted_at is null;

  if v_company_id is null then
    insert into public.company (user_id, name)
    values (v_user, trim(p_company_name))
    returning id into v_company_id;
  end if;

  update public.application
     set company_id      = v_company_id,
         role_title      = trim(p_role_title),
         level           = p_level,
         location        = p_location,
         work_mode       = p_work_mode,
         salary_min      = p_salary_min,
         salary_max      = p_salary_max,
         salary_currency = p_salary_currency,
         salary_period   = p_salary_period,
         job_url         = p_job_url,
         source          = p_source,
         notes           = p_notes
   where id = p_id;

  select e.id into v_applied_id
    from public.event e
   where e.application_id = p_id
     and e.kind = 'applied'
     and e.deleted_at is null
   order by e.occurred_at
   limit 1;

  if v_applied_id is null then
    insert into public.event (user_id, application_id, kind, actor, occurred_at)
    values (v_user, p_id, 'applied', 'me', p_applied_at);
  else
    update public.event
       set occurred_at = p_applied_at
     where id = v_applied_id
       and occurred_at is distinct from p_applied_at;
  end if;
end;
$$;

revoke execute on function public.update_application(
  uuid, text, text, timestamptz, text, text, text, integer, integer,
  text, text, text, text, text)
  from public, anon;
grant execute on function public.update_application(
  uuid, text, text, timestamptz, text, text, text, integer, integer,
  text, text, text, text, text)
  to authenticated;
