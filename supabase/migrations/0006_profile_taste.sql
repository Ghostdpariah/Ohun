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

alter table public.profiles
  add constraint profiles_genres_max
    check (coalesce(array_length(genres, 1), 0) <= 7);

alter table public.profiles
  add constraint profiles_genres_known
    check (
      genres <@ array[
        'Afrobeats', 'Amapiano', 'Hip-hop', 'R&B', 'Gospel', 'Highlife', 'Alté'
      ]::text[]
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

-- Length is already constrained in 0001; this adds the character rule.
alter table public.profiles
  add constraint profiles_display_name_no_control
    check (display_name !~ '[[:cntrl:]]');

-- ---------------------------------------------------------------------------
-- pinned_songs
-- ---------------------------------------------------------------------------
create table if not exists public.pinned_songs (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles (id) on delete cascade,
  position smallint not null,
  title text not null,
  artist text not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint pinned_songs_position check (position between 1 and 3),
  constraint pinned_songs_title_length check (char_length(title) between 1 and 80),
  constraint pinned_songs_artist_length check (char_length(artist) between 1 and 80),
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
-- ---------------------------------------------------------------------------
revoke all on table public.pinned_songs from anon;
revoke all on table public.pinned_songs from authenticated;

grant select, insert, update, delete on public.pinned_songs to authenticated;

-- Extend the profile column grants from 0001. is_admin, invited_by and id stay
-- ungranted, so they remain unwritable even though the RLS policy would allow
-- the row itself to be updated.
grant update (display_name, genres, intents, photo_visibility)
  on public.profiles to authenticated;
