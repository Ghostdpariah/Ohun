-- M2: taste profile and pinned songs.
--
-- Genres and intents are text[] rather than join tables: they are fixed,
-- small vocabularies that are always read with the profile and never queried
-- across users in this milestone. The check constraints below are the
-- authority — the app's lists mirror them, not the other way round.
--
-- Pinned songs are free text (title + artist). No external music API in M2.

-- ---------------------------------------------------------------------------
-- profiles: new taste columns
-- ---------------------------------------------------------------------------
alter table public.profiles
  add column if not exists genres text[] not null default '{}',
  add column if not exists intents text[] not null default '{}',
  add column if not exists photo_visibility text not null default 'matches';

-- Cardinality bounds the number of picks; array_ndims keeps the value 1-D so a
-- nested array cannot smuggle in more entries than the bound suggests.
-- array_ndims('{}') is NULL, hence the explicit empty-array branch.
alter table public.profiles
  add constraint profiles_genres_max
    check (
      cardinality(genres) <= 7
      and (cardinality(genres) = 0 or array_ndims(genres) = 1)
    );

alter table public.profiles
  add constraint profiles_genres_known
    check (
      genres <@ array[
        'Afrobeats', 'Amapiano', 'Hip-hop', 'R&B', 'Gospel', 'Highlife', 'Alté'
      ]::text[]
    );

alter table public.profiles
  add constraint profiles_intents_max
    check (
      cardinality(intents) <= 4
      and (cardinality(intents) = 0 or array_ndims(intents) = 1)
    );

alter table public.profiles
  add constraint profiles_intents_known
    check (
      intents <@ array[
        'friends', 'jam_partners', 'events', 'open_to_more'
      ]::text[]
    );

alter table public.profiles
  add constraint profiles_photo_visibility
    check (photo_visibility in ('matches', 'everyone'));

-- Length (1..40) is already enforced by profiles_display_name_length in 0001.
-- This adds the two character rules on top of it.
alter table public.profiles
  add constraint profiles_display_name_no_control
    check (display_name !~ '[[:cntrl:]]');

alter table public.profiles
  add constraint profiles_display_name_not_blank
    check (btrim(display_name) <> '');

-- ---------------------------------------------------------------------------
-- pinned_songs
--
-- No updated_at: nothing reads it, and replace is a plain overwrite.
-- ---------------------------------------------------------------------------
create table if not exists public.pinned_songs (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles (id) on delete cascade,
  position smallint not null,
  title text not null,
  artist text not null,
  created_at timestamptz not null default now(),
  constraint pinned_songs_position check (position between 1 and 3),
  constraint pinned_songs_title_length check (char_length(title) between 1 and 80),
  constraint pinned_songs_artist_length check (char_length(artist) between 1 and 80),
  constraint pinned_songs_title_not_blank check (btrim(title) <> ''),
  constraint pinned_songs_artist_not_blank check (btrim(artist) <> ''),
  constraint pinned_songs_title_no_control check (title !~ '[[:cntrl:]]'),
  constraint pinned_songs_artist_no_control check (artist !~ '[[:cntrl:]]'),
  constraint pinned_songs_user_position unique (user_id, position)
);

comment on table public.pinned_songs is
  'Up to three free-text songs per member. Owned rows only, gated on is_member().';

create index if not exists pinned_songs_user_idx on public.pinned_songs (user_id);

-- ---------------------------------------------------------------------------
-- Row Level Security. Every policy gates on public.is_member() first, then on
-- ownership.
-- ---------------------------------------------------------------------------
alter table public.pinned_songs enable row level security;

drop policy if exists pinned_songs_select_own on public.pinned_songs;
create policy pinned_songs_select_own
  on public.pinned_songs
  for select
  to authenticated
  using (public.is_member() and user_id = (select auth.uid()));

drop policy if exists pinned_songs_insert_own on public.pinned_songs;
create policy pinned_songs_insert_own
  on public.pinned_songs
  for insert
  to authenticated
  with check (public.is_member() and user_id = (select auth.uid()));

drop policy if exists pinned_songs_update_own on public.pinned_songs;
create policy pinned_songs_update_own
  on public.pinned_songs
  for update
  to authenticated
  using (public.is_member() and user_id = (select auth.uid()))
  with check (public.is_member() and user_id = (select auth.uid()));

drop policy if exists pinned_songs_delete_own on public.pinned_songs;
create policy pinned_songs_delete_own
  on public.pinned_songs
  for delete
  to authenticated
  using (public.is_member() and user_id = (select auth.uid()));

-- ---------------------------------------------------------------------------
-- Grants
--
-- Supabase's defaults grant ALL on new tables, so strip first, then grant by
-- column. No table-wide privilege is ever handed out: user_id can be set on
-- insert but never changed afterwards, and id/created_at stay server-owned.
-- ---------------------------------------------------------------------------
revoke all on table public.pinned_songs from anon;
revoke all on table public.pinned_songs from authenticated;

grant select, delete on public.pinned_songs to authenticated;
grant insert (user_id, position, title, artist) on public.pinned_songs to authenticated;
grant update (position, title, artist) on public.pinned_songs to authenticated;

-- Extend the profile column grants from 0001. is_admin, invited_by, id and
-- display_name_set stay ungranted, so they remain unwritable even though the
-- RLS policy would allow the row itself to be updated.
grant update (display_name, genres, intents, photo_visibility)
  on public.profiles to authenticated;

-- photo_url is closed until uploads exist. M3 re-grants it together with a
-- check that the value is a path inside our own storage bucket — an arbitrary
-- URL here would let someone point every viewer at a third-party image (and
-- its tracking).
revoke update (photo_url) on public.profiles from authenticated;
