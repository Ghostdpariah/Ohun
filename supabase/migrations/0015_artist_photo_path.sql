-- M3c: reading an artist's photo path.
--
-- Found while wiring /artists/[id]: the artist page needs profiles.photo_path
-- for somebody else, and profiles_select_own (0001) lets a member read only
-- their own row. Without a reader the page can show an artist's name and tracks
-- but never their picture.
--
-- Why not widen the policy. A SELECT policy on profiles for "any artist's row"
-- would expose display_name, genres, intents and photo_visibility along with
-- the path. The artist page needs exactly one column, so it gets exactly one
-- column, behind the same permission that governs the object itself.
--
-- can_view_avatar() is the gate, so this cannot become a way around it: the
-- function returns the path only where the caller could already read the file.
-- That also means M4's matched-pair rule, when it lands in can_view_avatar(),
-- applies here for free.
--
-- On exposing the path: it is a storage key, not a credential. Reading the
-- object still goes through the storage SELECT policy, which is the real
-- control. The app never puts this value in a client payload — it is called
-- from a server component, which immediately exchanges it for a signed URL.

create or replace function public.artist_photo_path(p_artist_id uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select p.photo_path
    from public.profiles p
   where p.id = p_artist_id
     and public.can_view_avatar(p_artist_id);
$$;

comment on function public.artist_photo_path(uuid) is
  'The avatar storage path for p_artist_id, or null when can_view_avatar() refuses. One column, so profiles RLS does not need widening.';

revoke all on function public.artist_photo_path(uuid) from public;
revoke all on function public.artist_photo_path(uuid) from anon;
grant execute on function public.artist_photo_path(uuid) to authenticated;
