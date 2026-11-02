-- M2.1: provenance for pinned songs.
--
-- A pin is either typed by hand or picked from iTunes search. Only the title,
-- the artist and Apple's track id are kept — no artwork, no preview URL, no
-- other Apple content. The placeholder cover is ours (cover-art.tsx), keyed by
-- slot, so nothing here needs an image reference.

alter table public.pinned_songs
  add column if not exists source text not null default 'manual',
  add column if not exists source_id text;

alter table public.pinned_songs
  add constraint pinned_songs_source
    check (source in ('manual', 'itunes'));

-- The two columns have to agree, so they are checked together rather than
-- separately. A manual pin carries no id at all; an iTunes pin must carry
-- Apple's numeric trackId and nothing else. The 1..40 bound used to live in a
-- char_length check — it is folded into the regex here, so there is still
-- exactly one place that decides what a valid source_id is.
--
-- NULL source_id reads as NULL in the regex, which fails the check, so an
-- itunes pin without an id is rejected too.
alter table public.pinned_songs
  add constraint pinned_songs_source_consistent check (
    (source = 'manual' and source_id is null)
    or (source = 'itunes' and source_id ~ '^[0-9]{1,40}$')
  );

comment on column public.pinned_songs.source is
  'manual = typed by the person, itunes = picked from Apple search results.';
comment on column public.pinned_songs.source_id is
  'Apple trackId for itunes pins, NULL for manual ones.';

-- Extend the explicit column grants from 0006. Still no table-wide privilege.
grant insert (user_id, position, title, artist, source, source_id)
  on public.pinned_songs to authenticated;

grant update (position, title, artist, source, source_id)
  on public.pinned_songs to authenticated;
