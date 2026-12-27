-- L'IA du projet : le code des dépôts GitHub et les documents de la direction, découpés,
-- transformés en vecteurs, et retrouvés par le sens et par les mots. Rien n'est ouvert aux
-- comptes : seule la direction COLOMBE, avec la double vérification, voit l'état ; la
-- lecture et l'écriture passent par la fonction colombe-projet.
create schema if not exists extensions;
create extension if not exists vector with schema extensions;

create table private.rag_repos (
  repo text primary key check (repo ~ '^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$'),
  branch text not null default 'main'
);
insert into private.rag_repos(repo) values ('12kiss/Me');

create table private.rag_files (
  id bigint generated always as identity primary key,
  -- « documents » pour ce que la direction ajoute, sinon le nom du dépôt.
  repo text not null,
  path text not null check (length(path) between 1 and 400),
  language text not null check (length(language) between 1 and 40),
  hash text not null check (length(hash) between 8 and 64),
  commit_sha text not null default '',
  updated_at timestamptz not null default now(),
  unique (repo, path)
);

-- Les mots pour la recherche : sans accents, et nomDeFonction devient « nom De Fonction ».
create function private.rag_plain(p text) returns text language sql immutable parallel safe set search_path = '' as $$
  select translate(regexp_replace(regexp_replace(coalesce(p, ''), '([a-z0-9])([A-Z])', '\1 \2', 'g'), '[^[:alnum:]]+', ' ', 'g'),
    'àâäáãåçéèêëíìîïñóòôöõúùûüýÿœÀÂÄÁÃÅÇÉÈÊËÍÌÎÏÑÓÒÔÖÕÚÙÛÜÝ', 'aaaaaaceeeeiiiinooooouuuuyyoAAAAAACEEEEIIIINOOOOOUUUUY')
$$;
create function private.rag_words(p_title text, p_body text) returns tsvector language sql immutable parallel safe set search_path = '' as $$
  select setweight(to_tsvector('pg_catalog.french', private.rag_plain(p_title)), 'A')
      || setweight(to_tsvector('pg_catalog.simple', regexp_replace(coalesce(p_title, ''), '[^[:alnum:]_]+', ' ', 'g')), 'A')
      || setweight(to_tsvector('pg_catalog.french', left(private.rag_plain(p_body), 20000)), 'C')
      || setweight(to_tsvector('pg_catalog.simple', regexp_replace(left(coalesce(p_body, ''), 20000), '[^[:alnum:]_]+', ' ', 'g')), 'D')
$$;

create table private.rag_chunks (
  id bigint generated always as identity primary key,
  file_id bigint not null references private.rag_files(id) on delete cascade,
  part integer not null,
  start_line integer not null check (start_line >= 1),
  end_line integer not null check (end_line >= start_line),
  title text not null check (length(title) <= 500),
  body text not null check (length(body) between 1 and 6000),
  hash text generated always as (md5(title || E'\n' || body)) stored,
  words tsvector generated always as (private.rag_words(title, body)) stored,
  embedding extensions.halfvec(384),
  unique (file_id, part)
);
-- Recherche par le sens (HNSW) et par les mots (GIN).
create index rag_chunks_sens on private.rag_chunks using hnsw (embedding extensions.halfvec_cosine_ops) with (m = 16, ef_construction = 64);
create index rag_chunks_mots on private.rag_chunks using gin (words);
create index rag_chunks_attente on private.rag_chunks (id) where embedding is null;
alter table private.rag_repos enable row level security;
alter table private.rag_files enable row level security;
alter table private.rag_chunks enable row level security;
revoke all on private.rag_repos, private.rag_files, private.rag_chunks from public, anon, authenticated;

create function public.colombe_rag_known(p_repo text, p_branch text) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if not exists (select 1 from private.rag_repos where repo = p_repo and 'refs/heads/' || branch = p_branch) then return null; end if;
  return (select coalesce(jsonb_object_agg(path, hash), '{}') from private.rag_files where repo = p_repo);
end $$;

-- Remplace un fichier. Un morceau inchangé garde son vecteur : on ne le recalcule pas.
create function public.colombe_rag_put(p_repo text, p_path text, p_language text, p_hash text, p_commit text, p_chunks jsonb) returns bigint
language plpgsql security definer set search_path = '' as $$
declare v_file bigint; v_old jsonb;
begin
  if jsonb_typeof(p_chunks) <> 'array' or jsonb_array_length(p_chunks) not between 1 and 1500 then raise exception 'rag_chunks' using errcode = '22023'; end if;
  if p_repo = 'documents' then
    perform pg_advisory_xact_lock(hashtext('rag_documents'));
    if (select count(*) from private.rag_files where repo = 'documents' and path <> p_path) >= 100 then raise exception 'rag_documents_full' using errcode = '22023'; end if;
  elsif not exists (select 1 from private.rag_repos where repo = p_repo) then raise exception 'rag_repo' using errcode = '42501'; end if;
  insert into private.rag_files as f (repo, path, language, hash, commit_sha) values (p_repo, p_path, p_language, p_hash, coalesce(p_commit, ''))
    on conflict (repo, path) do update set language = excluded.language, hash = excluded.hash, commit_sha = excluded.commit_sha, updated_at = now()
    returning id into v_file;
  select coalesce(jsonb_object_agg(hash, embedding::text), '{}') into v_old from private.rag_chunks where file_id = v_file and embedding is not null;
  delete from private.rag_chunks where file_id = v_file;
  insert into private.rag_chunks(file_id, part, start_line, end_line, title, body, embedding)
    select v_file, x.part, (x.c->>'start')::integer, (x.c->>'end')::integer, left(x.c->>'title', 500), x.c->>'body',
      (v_old->>md5(left(x.c->>'title', 500) || E'\n' || (x.c->>'body')))::extensions.halfvec(384)
    from jsonb_array_elements(p_chunks) with ordinality as x(c, part);
  return v_file;
end $$;

create function public.colombe_rag_pending(p_limit integer) returns table (id bigint, hash text, content text)
language sql volatile security definer set search_path = '' as $$
  -- Au hasard parmi les premiers : deux appels en même temps ne font pas le même travail.
  select w.id, w.hash, w.title || E'\n' || w.body
  from (select c.id, c.hash, c.title, c.body from private.rag_chunks c where c.embedding is null order by c.id limit 200) w
  order by random() limit least(greatest(p_limit, 1), 20)
$$;

create function public.colombe_rag_vectors(p_rows jsonb) returns integer
language plpgsql security definer set search_path = '' as $$
begin
  update private.rag_chunks c set embedding = (x->>'v')::extensions.halfvec(384)
    from jsonb_array_elements(p_rows) x where c.id = (x->>'id')::bigint and c.hash = x->>'hash';
  return (select count(*) from private.rag_chunks where embedding is null);
end $$;

-- Oublie les fichiers disparus du dépôt. Une liste vide ou presque vide est refusée : c'est une erreur.
create function public.colombe_rag_keep(p_repo text, p_paths text[], p_commit text) returns integer
language plpgsql security definer set search_path = '' as $$
declare v integer;
begin
  if p_repo = 'documents' then raise exception 'rag_repo' using errcode = '42501'; end if;
  if coalesce(cardinality(p_paths), 0) * 2 < (select count(*) from private.rag_files where repo = p_repo) then raise exception 'rag_too_few' using errcode = '22023'; end if;
  delete from private.rag_files where repo = p_repo and path <> all(p_paths);
  get diagnostics v = row_count;
  update private.rag_files set commit_sha = p_commit where repo = p_repo;
  return v;
end $$;

-- Les deux recherches, puis un seul classement : ce qui est bien placé dans les deux passe devant.
create function public.colombe_rag_search(p_text text, p_vector text, p_limit integer default 12)
returns table (repo text, path text, language text, commit_sha text, start_line integer, end_line integer, title text, body text, score double precision)
language plpgsql volatile security definer set search_path = '' as $$
declare v extensions.halfvec(384) := p_vector::extensions.halfvec(384); v_query tsquery;
begin
  select to_tsquery('pg_catalog.simple', string_agg(quote_literal(l), ' | ')) into v_query
    from (select unnest(tsvector_to_array(private.rag_words(p_text, ''))) l) x where length(l) between 2 and 60
      -- Les petits mots (« le », « de ») sont partout : ils ne disent rien.
      and pg_catalog.ts_lexize('pg_catalog.french_stem', l) is distinct from '{}'::text[];
  perform set_config('hnsw.ef_search', '80', true);
  return query
  with sens as (select s.id, row_number() over (order by s.d) n from (
      select c.id, c.embedding operator(extensions.<=>) v d from private.rag_chunks c where c.embedding is not null order by c.embedding operator(extensions.<=>) v limit 40) s),
  mots as (select m.id, row_number() over (order by m.r desc, m.id) n from (
      select c.id, ts_rank_cd('{0.1,0.4,0.6,1.0}', c.words, v_query, 1) r from private.rag_chunks c where v_query is not null and c.words @@ v_query order by 2 desc, c.id limit 40) m),
  fini as (select coalesce(s.id, m.id) id, coalesce(1.0 / (50 + s.n), 0) + coalesce(1.0 / (50 + m.n), 0) p from sens s full join mots m on m.id = s.id)
  select f.repo, f.path, f.language, f.commit_sha, c.start_line, c.end_line, c.title, c.body, fini.p::double precision
  from fini join private.rag_chunks c on c.id = fini.id join private.rag_files f on f.id = c.file_id
  order by fini.p desc, c.id limit least(greatest(p_limit, 1), 30);
end $$;

-- Pour la direction : ce que l'IA connaît.
create function public.colombe_rag_status() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.is_platform_admin() then raise exception 'Forbidden' using errcode = '42501'; end if;
  return jsonb_build_object(
    'files', (select count(*) from private.rag_files where repo <> 'documents'),
    'chunks', (select count(*) from private.rag_chunks),
    'pending', (select count(*) from private.rag_chunks where embedding is null),
    'repos', (select coalesce(jsonb_agg(jsonb_build_object('repo', r.repo, 'commit', (select left(max(f.commit_sha), 7) from private.rag_files f where f.repo = r.repo),
      'at', (select max(f.updated_at) from private.rag_files f where f.repo = r.repo)) order by r.repo), '[]') from private.rag_repos r),
    'languages', (select coalesce(jsonb_agg(jsonb_build_object('name', l.language, 'files', l.n) order by l.n desc, l.language), '[]')
      from (select language, count(*) n from private.rag_files where repo <> 'documents' group by language) l),
    'documents', (select coalesce(jsonb_agg(jsonb_build_object('id', f.id, 'name', f.path, 'at', f.updated_at) order by f.updated_at desc), '[]') from private.rag_files f where f.repo = 'documents'));
end $$;
create function public.colombe_rag_document_remove(p_id bigint) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not private.is_platform_admin() then raise exception 'Forbidden' using errcode = '42501'; end if;
  delete from private.rag_files where id = p_id and repo = 'documents';
end $$;

do $do$
declare f regprocedure;
begin
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace in ('public'::regnamespace, 'private'::regnamespace) and (p.proname like 'colombe_rag%' or p.proname like 'rag\_%') loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
    if f::text like '%colombe_rag_status%' or f::text like '%colombe_rag_document_remove%' then execute format('grant execute on function %s to authenticated', f);
    elsif f::text like '%colombe_rag%' then execute format('grant execute on function %s to service_role', f); end if;
  end loop;
end $do$;
