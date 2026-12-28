-- Les morceaux d'un seul dépôt : GitHub calcule leurs vecteurs, sans jamais recevoir les documents de la direction.
create function public.colombe_rag_pending_of(p_repo text, p_limit integer) returns table (id bigint, hash text, content text)
language sql volatile security definer set search_path = '' as $$
  select c.id, c.hash, c.title || E'\n' || c.body from private.rag_chunks c join private.rag_files f on f.id = c.file_id
  where c.embedding is null and f.repo = p_repo and p_repo <> 'documents' order by c.id limit least(greatest(p_limit, 1), 40)
$$;
revoke all on function public.colombe_rag_pending_of(text, integer) from public, anon, authenticated;
grant execute on function public.colombe_rag_pending_of(text, integer) to service_role;
