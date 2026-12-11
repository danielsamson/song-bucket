-- Song Bucket database setup. Paste the whole file into the Supabase SQL Editor and press Run.
-- The tables are closed to the public key; the app can only use the functions below,
-- and apart from creating a bucket, each one needs the bucket's invite code. Safe to run again.

create table if not exists public.buckets (
  code text primary key,
  created_at timestamptz not null default now()
);

alter table public.buckets add column if not exists
  name text not null default 'Bucket' check (char_length(name) between 1 and 30);

-- Set once a song has been added, so buckets that were never used can be cleared out.
alter table public.buckets add column if not exists used boolean not null default false;
update public.buckets b set used = true
where not used and exists (select 1 from public.songs s where s.code = b.code);

create table if not exists public.songs (
  code     text not null references public.buckets on delete cascade,
  service  text not null,
  track_id text not null,
  country  text check (country ~ '^[a-z]{2}$'),
  title    text not null check (char_length(title) between 1 and 300),
  artist   text not null check (char_length(artist) <= 300),
  seconds  int,
  artwork  text check (artwork ~ '^https://' and char_length(artwork) <= 600),
  added_by text not null check (char_length(added_by) between 1 and 60),
  added_at timestamptz not null default now(),
  primary key (code, service, track_id)
);

-- Rules for what a song may be. Redone on every run so new services can be added.
alter table public.songs drop constraint if exists songs_service_check;
alter table public.songs drop constraint if exists songs_track_id_check;
alter table public.songs drop constraint if exists songs_service_ok;
alter table public.songs drop constraint if exists songs_track_id_ok;
alter table public.songs add constraint songs_service_ok check (service in
  ('spotify', 'appleMusic', 'youtube', 'deezer', 'tidal', 'soundcloud', 'mixcloud', 'nts'));
alter table public.songs add constraint songs_track_id_ok check (
  case when service in ('soundcloud', 'mixcloud', 'nts')
       then track_id ~ '^[A-Za-z0-9_.%-]{1,150}/[A-Za-z0-9_.%-]{1,150}$'
       when service = 'youtube' then track_id ~ '^[A-Za-z0-9_-]{11}$'
       when service in ('appleMusic', 'deezer', 'tidal') then track_id ~ '^[0-9]{1,20}$'
       else track_id ~ '^[A-Za-z0-9]{1,40}$' end);

alter table public.songs add column if not exists note text check (char_length(note) <= 80);

-- One reaction per person (really: per device) per song. Removed with the song.
create table if not exists public.reactions (
  code text not null,
  service text not null,
  track_id text not null,
  device text not null check (device ~ '^[A-Za-z0-9-]{8,64}$'),
  name text not null check (char_length(name) between 1 and 60),
  emoji text not null check (emoji in ('❤️', '🔥', '🙌', '😂', '🎧')),
  created_at timestamptz not null default now(),
  primary key (code, service, track_id, device),
  foreign key (code, service, track_id) references public.songs on delete cascade
);
alter table public.reactions enable row level security;
revoke all on public.reactions from anon, authenticated;

-- Who is listening to what right now. One row per person per bucket, replaced as the song changes,
-- gone when they stop, and never kept as history.
create table if not exists public.listening (
  code text not null references public.buckets on delete cascade,
  device text not null check (device ~ '^[A-Za-z0-9-]{8,64}$'),
  name text not null check (char_length(name) between 1 and 60),
  service text not null check (service in ('spotify', 'appleMusic')),
  track_id text check (track_id is null or case when service = 'spotify' then track_id ~ '^[A-Za-z0-9]{1,40}$'
                                              else track_id ~ '^[0-9]{1,20}$' end),
  title text not null check (char_length(title) between 1 and 300),
  artist text not null check (char_length(artist) <= 300),
  artwork text check (artwork is null or (artwork ~ '^https://' and char_length(artwork) <= 600)),
  updated_at timestamptz not null default now(),
  primary key (code, device)
);
alter table public.listening enable row level security;
revoke all on public.listening from anon, authenticated;

-- Facts about the app itself, such as the newest release. Written by the release script, never by the app.
create table if not exists public.app_info (key text primary key, value text not null);
alter table public.app_info enable row level security;
revoke all on public.app_info from anon, authenticated;

alter table public.buckets enable row level security;
alter table public.songs enable row level security;
revoke all on public.buckets, public.songs from anon, authenticated;

drop function if exists public.create_bucket();

-- Invite codes read like "sleepy-mango-disco-otter-4821": about 170 billion combinations.
create or replace function public.create_bucket(p_name text default null) returns text
language plpgsql security definer set search_path = '' as $$
declare
  moods text[] := string_to_array('sleepy wobbly fuzzy cosmic funky velvet sunny groovy dizzy mellow sparkly sneaky jolly fizzy dreamy plucky zesty bouncy snazzy breezy cheeky dapper glowing hazy jazzy lucky mighty nimble peppy quirky rowdy shiny silky smoky snug spicy squishy swanky tipsy toasty wavy wiggly zippy bubbly chirpy comfy crispy curly dandy feisty frosty giddy gleeful golden humble lanky loopy merry misty nifty perky rosy witty nutty', ' ');
  snacks text[] := string_to_array('mango waffle noodle pickle biscuit peach crumpet dumpling pretzel muffin papaya toffee nacho kiwi bagel churro mochi olive pancake cherry sorbet taco lychee custard fudge ginger honey jelly lemon melon nougat popcorn radish samosa truffle walnut yogurt apricot brownie caramel donut falafel guava hummus kimchi lasagne marzipan nectar oatcake paprika quince raisin scone tofu turnip vanilla wasabi cocoa fig gnocchi pesto ramen sushi crouton', ' ');
  sounds text[] := string_to_array('disco techno banjo reggae boogie samba bongo ukulele polka salsa tango bebop swing chorus tempo vinyl cassette kazoo maracas cowbell synth fiddle trumpet tuba oboe cello harp drum gong sitar flute bassline riff encore remix ballad anthem jingle lullaby mixtape stereo treble octave rhythm melody chord opera blues funk soul house dub ska garage ambient grunge gospel calypso mambo rumba zouk waltz yodel lofi', ' ');
  animals text[] := string_to_array('otter badger llama panda gecko walrus ferret puffin sloth moose alpaca beaver wombat lemur toucan penguin hedgehog narwhal octopus raccoon axolotl bison camel dingo donkey falcon gibbon heron ibex jaguar koala lobster manatee newt ocelot parrot quokka rabbit salmon tapir urchin vulture weasel yak zebra magpie meerkat mole marmot orca pigeon seal shrimp stoat squid tortoise turtle viper whale wolf wren ant bat gerbil', ' ');
  r int[];
  c text;
begin
  -- The app is public, so limit what a stranger can create.
  perform pg_advisory_xact_lock(727274);
  delete from public.buckets where not used and created_at < now() - interval '7 days';
  if (select count(*) from public.buckets where created_at > now() - interval '1 day') >= 20 then
    raise exception 'Too many new buckets today. Try again tomorrow.';
  end if;
  if (select count(*) from public.buckets) >= 500 then
    raise exception 'No room for new buckets right now.';
  end if;
  loop
    -- Five random numbers, each from a fresh cryptographically random UUID.
    r := array(select ('x' || substr(replace(gen_random_uuid()::text, '-', ''), 1, 6))::bit(24)::int
               from generate_series(1, 5));
    c := concat_ws('-', moods[1 + r[1] % 64], snacks[1 + r[2] % 64], sounds[1 + r[3] % 64],
                   animals[1 + r[4] % 64], lpad((r[5] % 10000)::text, 4, '0'));
    insert into public.buckets (code, name)
    values (c, coalesce(nullif(btrim(left(btrim(p_name), 30)), ''), 'Bucket'))
    on conflict (code) do nothing;
    if found then return c; end if;
  end loop;
end $$;

create or replace function public.bucket_name(p_code text) returns text
language plpgsql security definer set search_path = '' as $$
declare n text;
begin
  select name into n from public.buckets where code = p_code;
  if n is null then raise exception 'No bucket has that invite code.'; end if;
  return n;
end $$;

create or replace function public.rename_bucket(p_code text, p_name text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  update public.buckets
  set name = coalesce(nullif(btrim(left(btrim(p_name), 30)), ''), name)
  where code = p_code;
  if not found then raise exception 'No bucket has that invite code.'; end if;
end $$;

create or replace function public.list_songs(p_code text) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  if not exists (select 1 from public.buckets where code = p_code) then
    raise exception 'No bucket has that invite code.';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'service', service, 'trackID', track_id, 'country', country, 'title', title,
      'artist', artist, 'seconds', seconds, 'artwork', artwork, 'addedBy', added_by,
      'addedAt', extract(epoch from added_at)) order by added_at desc)
    from public.songs
    where code = p_code and added_at > now() - interval '7 days'
      and service in ('spotify', 'appleMusic')
  ), '[]'::jsonb);
end $$;

-- Older copies of the app only understand Spotify and Apple Music, so they keep using
-- list_songs. This version asks for everything.
create or replace function public.list_songs_v2(p_code text) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  if not exists (select 1 from public.buckets where code = p_code) then
    raise exception 'No bucket has that invite code.';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'service', s.service, 'trackID', s.track_id, 'country', s.country, 'title', s.title,
      'artist', s.artist, 'seconds', s.seconds, 'artwork', s.artwork, 'addedBy', s.added_by,
      'note', s.note, 'addedAt', extract(epoch from s.added_at),
      'reactions', coalesce((select jsonb_agg(jsonb_build_object('emoji', r.emoji, 'name', r.name, 'device', r.device) order by r.created_at)
                             from public.reactions r
                             where r.code = s.code and r.service = s.service and r.track_id = s.track_id), '[]'::jsonb))
      order by s.added_at desc)
    from public.songs s
    where s.code = p_code and s.added_at > now() - interval '7 days'
  ), '[]'::jsonb);
end $$;

-- Same as add_song, plus an optional short note. Older apps keep using add_song.
create or replace function public.add_song_v2(
  p_code text, p_service text, p_track_id text, p_title text, p_artist text, p_added_by text,
  p_country text default null, p_seconds int default null, p_artwork text default null, p_note text default null
) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not exists (select 1 from public.buckets where code = p_code) then
    raise exception 'No bucket has that invite code.';
  end if;
  delete from public.songs where added_at <= now() - interval '7 days';
  if (select count(*) from public.songs where code = p_code) >= 200 then
    raise exception 'This bucket is full.';
  end if;
  if p_artwork is not null and p_artwork !~ '^https://([a-z0-9-]+\.)*(mzstatic\.com|scdn\.co|spotifycdn\.com|ytimg\.com|dzcdn\.net|tidal\.com|sndcdn\.com|mixcloud\.com|ntslive\.co\.uk)/' then
    p_artwork := null;
  end if;
  p_note := nullif(btrim(left(p_note, 80)), '');
  update public.buckets set used = true where code = p_code and not used;
  insert into public.songs (code, service, track_id, country, title, artist, seconds, artwork, added_by, note)
  values (p_code, p_service, p_track_id, p_country, p_title, p_artist, p_seconds, p_artwork, p_added_by, p_note)
  on conflict (code, service, track_id) do update
    set added_at = now(), added_by = excluded.added_by, note = excluded.note;
end $$;

create or replace function public.add_song(
  p_code text, p_service text, p_track_id text, p_title text, p_artist text, p_added_by text,
  p_country text default null, p_seconds int default null, p_artwork text default null
) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not exists (select 1 from public.buckets where code = p_code) then
    raise exception 'No bucket has that invite code.';
  end if;
  -- Expired songs are deleted here, so nothing piles up and no scheduled job is needed.
  delete from public.songs where added_at <= now() - interval '7 days';
  if (select count(*) from public.songs where code = p_code) >= 200 then
    raise exception 'This bucket is full.';
  end if;
  if p_artwork is not null and p_artwork !~ '^https://([a-z0-9-]+\.)*(mzstatic\.com|scdn\.co|spotifycdn\.com|ytimg\.com|dzcdn\.net|tidal\.com|sndcdn\.com|mixcloud\.com|ntslive\.co\.uk)/' then
    p_artwork := null;
  end if;
  update public.buckets set used = true where code = p_code and not used;
  insert into public.songs (code, service, track_id, country, title, artist, seconds, artwork, added_by)
  values (p_code, p_service, p_track_id, p_country, p_title, p_artist, p_seconds, p_artwork, p_added_by)
  on conflict (code, service, track_id) do update
    set added_at = now(), added_by = excluded.added_by;
end $$;

create or replace function public.react(
  p_code text, p_service text, p_track_id text, p_device text, p_name text, p_emoji text
) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not exists (select 1 from public.buckets where code = p_code) then
    raise exception 'No bucket has that invite code.';
  end if;
  if p_emoji is null or p_emoji = '' then
    delete from public.reactions
    where code = p_code and service = p_service and track_id = p_track_id and device = p_device;
    return;
  end if;
  if not exists (select 1 from public.songs where code = p_code and service = p_service and track_id = p_track_id) then
    raise exception 'That song is gone.';
  end if;
  if (select count(*) from public.reactions where code = p_code and service = p_service and track_id = p_track_id) >= 50
     and not exists (select 1 from public.reactions where code = p_code and service = p_service and track_id = p_track_id and device = p_device) then
    raise exception 'That song has plenty of reactions already.';
  end if;
  insert into public.reactions (code, service, track_id, device, name, emoji)
  values (p_code, p_service, p_track_id, p_device, p_name, p_emoji)
  on conflict (code, service, track_id, device) do update
    set emoji = excluded.emoji, name = excluded.name, created_at = now();
end $$;

create or replace function public.set_listening(
  p_code text, p_device text, p_name text, p_service text, p_title text, p_artist text,
  p_track_id text default null, p_artwork text default null
) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not exists (select 1 from public.buckets where code = p_code) then
    raise exception 'No bucket has that invite code.';
  end if;
  -- Tidies itself: anything nobody has refreshed for an hour is gone.
  delete from public.listening where updated_at < now() - interval '1 hour';
  if (select count(*) from public.listening where code = p_code) >= 30
     and not exists (select 1 from public.listening where code = p_code and device = p_device) then
    raise exception 'Too many people are sharing in this bucket.';
  end if;
  if p_artwork is not null and p_artwork !~ '^https://([a-z0-9-]+\.)*(mzstatic\.com|scdn\.co|spotifycdn\.com|ytimg\.com|dzcdn\.net|tidal\.com|sndcdn\.com|mixcloud\.com|ntslive\.co\.uk)/' then
    p_artwork := null;
  end if;
  insert into public.listening (code, device, name, service, track_id, title, artist, artwork)
  values (p_code, p_device, p_name, p_service, p_track_id, p_title, p_artist, p_artwork)
  on conflict (code, device) do update
    set name = excluded.name, service = excluded.service, track_id = excluded.track_id,
        title = excluded.title, artist = excluded.artist, artwork = excluded.artwork, updated_at = now();
end $$;

create or replace function public.stop_listening(p_code text, p_device text) returns void
language sql security definer set search_path = '' as $$
  delete from public.listening where code = p_code and device = p_device;
$$;

create or replace function public.list_listening(p_code text) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  if not exists (select 1 from public.buckets where code = p_code) then
    raise exception 'No bucket has that invite code.';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object('device', device, 'name', name, 'service', service, 'trackID', track_id,
      'title', title, 'artist', artist, 'artwork', artwork, 'updatedAt', extract(epoch from updated_at))
      order by updated_at desc)
    from public.listening
    where code = p_code and updated_at > now() - interval '3 minutes'
  ), '[]'::jsonb);
end $$;

create or replace function public.latest_version() returns text
language sql security definer set search_path = '' stable as $$
  select value from public.app_info where key = 'latest_version';
$$;

create or replace function public.remove_song(p_code text, p_service text, p_track_id text) returns void
language sql security definer set search_path = '' as $$
  delete from public.songs where code = p_code and service = p_service and track_id = p_track_id;
$$;

revoke all on function public.create_bucket(text), public.bucket_name(text), public.rename_bucket(text, text), public.list_songs(text), public.list_songs_v2(text),
  public.add_song(text, text, text, text, text, text, text, int, text),
  public.add_song_v2(text, text, text, text, text, text, text, int, text, text),
  public.remove_song(text, text, text), public.latest_version(), public.react(text, text, text, text, text, text),
  public.set_listening(text, text, text, text, text, text, text, text), public.stop_listening(text, text), public.list_listening(text) from public;
grant execute on function public.create_bucket(text), public.bucket_name(text), public.rename_bucket(text, text), public.list_songs(text), public.list_songs_v2(text),
  public.add_song(text, text, text, text, text, text, text, int, text),
  public.add_song_v2(text, text, text, text, text, text, text, int, text, text),
  public.remove_song(text, text, text), public.latest_version(), public.react(text, text, text, text, text, text),
  public.set_listening(text, text, text, text, text, text, text, text), public.stop_listening(text, text), public.list_listening(text) to anon;
