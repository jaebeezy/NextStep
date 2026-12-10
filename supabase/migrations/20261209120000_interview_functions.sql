-- =============================================================================
-- NextStep: interview writes in one call and one transaction each
--   The app used to make these changes with two or three separate requests,
--   so a dropped connection could leave half a change (a round with no event,
--   or an event moved without its round). Each is now one database function.
--
--   * schedule_round(): numbers the new round after the highest live one,
--     with the application row locked so two devices can't pick the same
--     number, then adds the round and its 'round_scheduled' event.
--   * update_event(): moves a step and, for an interview, its round (and
--     changes the round's type when given). The round moves first, so the
--     status trigger on the event sees it in place.
--   * delete_event(): soft-deletes a step and its round together. The
--     'applied' step goes only with the application itself.
--
--   All three are security invoker: row-level security scopes them to the
--   caller, so another user's rows read as not found.
-- =============================================================================

create or replace function public.schedule_round(
  p_application_id uuid,
  p_type           text,
  p_scheduled_at   timestamptz
)
returns uuid
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_user     uuid := auth.uid();
  v_sequence integer;
  v_round_id uuid;
  v_event_id uuid;
begin
  if v_user is null then
    raise exception 'not signed in';
  end if;

  -- Locks the application until the transaction ends, so concurrent calls
  -- for it take turns choosing the next sequence number.
  perform 1 from public.application
   where id = p_application_id and deleted_at is null
     for update;
  if not found then
    raise exception 'application % not found', p_application_id;
  end if;

  -- After the highest live round, not the count: a deleted round's number
  -- may be lower than one still in use.
  select coalesce(max(sequence), 0) + 1 into v_sequence
    from public.round
   where application_id = p_application_id
     and deleted_at is null;

  insert into public.round (user_id, application_id, sequence, type, scheduled_at)
  values (v_user, p_application_id, v_sequence, p_type, p_scheduled_at)
  returning id into v_round_id;

  insert into public.event (user_id, application_id, round_id, kind, actor, occurred_at)
  values (v_user, p_application_id, v_round_id, 'round_scheduled', 'company', p_scheduled_at)
  returning id into v_event_id;

  return v_event_id;
end;
$$;

create or replace function public.update_event(
  p_event_id    uuid,
  p_occurred_at timestamptz,
  p_round_type  text default null
)
returns void
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_round_id uuid;
begin
  if auth.uid() is null then
    raise exception 'not signed in';
  end if;

  select e.round_id into v_round_id
    from public.event e
   where e.id = p_event_id and e.deleted_at is null;
  if not found then
    raise exception 'event % not found', p_event_id;
  end if;

  if v_round_id is not null then
    update public.round
       set scheduled_at = p_occurred_at,
           type         = coalesce(p_round_type, type)
     where id = v_round_id;
  end if;

  -- Always written, even when the date is unchanged: the update bumps the
  -- event's updated_at, so a change of round type alone still syncs, and it
  -- fires the status trigger.
  update public.event
     set occurred_at = p_occurred_at
   where id = p_event_id;
end;
$$;

create or replace function public.delete_event(p_event_id uuid)
returns void
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_kind     text;
  v_round_id uuid;
  v_now      timestamptz := now();
begin
  if auth.uid() is null then
    raise exception 'not signed in';
  end if;

  select e.kind, e.round_id into v_kind, v_round_id
    from public.event e
   where e.id = p_event_id and e.deleted_at is null;
  if not found then
    raise exception 'event % not found', p_event_id;
  end if;
  if v_kind = 'applied' then
    raise exception 'The applied step can only be removed with the application.';
  end if;

  update public.event set deleted_at = v_now where id = p_event_id;
  if v_round_id is not null then
    update public.round set deleted_at = v_now where id = v_round_id;
  end if;
end;
$$;

revoke execute on function public.schedule_round(uuid, text, timestamptz) from public, anon;
revoke execute on function public.update_event(uuid, timestamptz, text) from public, anon;
revoke execute on function public.delete_event(uuid) from public, anon;
grant execute on function public.schedule_round(uuid, text, timestamptz) to authenticated;
grant execute on function public.update_event(uuid, timestamptz, text) to authenticated;
grant execute on function public.delete_event(uuid) to authenticated;
