create extension if not exists pgcrypto;

create table participants (
  id uuid primary key default gen_random_uuid(),
  name text not null unique,
  token text not null unique,
  giftee_id uuid references participants(id)
);
create table wishes (
  id uuid primary key default gen_random_uuid(),
  participant_id uuid not null references participants(id) on delete cascade,
  item text not null,
  url text,
  note text,
  created_at timestamptz default now()
);
-- no policies: anon can't touch tables directly, only the functions below
alter table participants enable row level security;
alter table wishes enable row level security;

create function santa_me(t text) returns json
language plpgsql security definer set search_path = public as $$
declare me participants; g participants;
begin
  select * into me from participants where token = t and length(t) >= 16;
  if not found then raise exception 'bad link'; end if;
  select * into g from participants where id = me.giftee_id;
  return json_build_object(
    'name', me.name,
    'mine', coalesce((select json_agg(json_build_object('id', w.id, 'item', w.item, 'url', w.url, 'note', w.note) order by w.created_at)
                      from wishes w where w.participant_id = me.id), '[]'::json),
    'giftee', case when g.id is null then null else json_build_object(
      'name', g.name,
      'wishes', coalesce((select json_agg(json_build_object('id', w.id, 'item', w.item, 'url', w.url, 'note', w.note) order by w.created_at)
                          from wishes w where w.participant_id = g.id), '[]'::json)) end
  );
end $$;

create function santa_add(t text, p_item text, p_url text, p_note text) returns json
language plpgsql security definer set search_path = public as $$
declare me participants; w wishes; u text := nullif(left(trim(coalesce(p_url, '')), 500), '');
begin
  select * into me from participants where token = t and length(t) >= 16;
  if not found then raise exception 'bad link'; end if;
  if length(trim(coalesce(p_item, ''))) = 0 then raise exception 'item required'; end if;
  if u is not null and u !~* '^https?://' then u := 'https://' || u; end if;
  insert into wishes (participant_id, item, url, note)
  values (me.id, left(trim(p_item), 200), u, nullif(left(trim(coalesce(p_note, '')), 300), ''))
  returning * into w;
  return json_build_object('id', w.id, 'item', w.item, 'url', w.url, 'note', w.note);
end $$;

create function santa_del(t text, wid uuid) returns void
language plpgsql security definer set search_path = public as $$
declare me participants;
begin
  select * into me from participants where token = t and length(t) >= 16;
  if not found then raise exception 'bad link'; end if;
  delete from wishes where id = wid and participant_id = me.id;
end $$;

grant execute on function santa_me(text), santa_add(text,text,text,text), santa_del(text,uuid) to anon;
