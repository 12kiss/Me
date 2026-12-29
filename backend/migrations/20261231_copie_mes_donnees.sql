-- La copie de mes données est complète : cotes, bulletins, assistant, agenda… Rien que l'école n'a pas encore publié, rien sur les autres.
create or replace function public.colombe_export_my_data() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v uuid := private.require_user();
begin
  return jsonb_build_object('format', 'colombe-2', 'exporte_le', now(),
    'profil', (select to_jsonb(p) from public.profiles p where id = v),
    'email', (select email from auth.users where id = v),
    'reglages', (select to_jsonb(s) - 'user_id' from private.account_state s where user_id = v),
    'conversations', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'type', c.kind, 'titre', c.title, 'depuis', m.joined_at))
      from public.conversation_members m join public.conversations c on c.id = m.conversation_id where m.user_id = v), '[]'),
    'mes_messages', coalesce((select jsonb_agg(jsonb_build_object('conversation', conversation_id, 'texte', body, 'date', created_at) order by created_at)
      from public.messages where sender_id = v and deleted_at is null), '[]'),
    'ecoles', coalesce((select jsonb_agg(jsonb_build_object('ecole', s.name, 'role', m.role, 'nom_au_registre', m.registry_name, 'matricule', m.number, 'sexe', m.sex, 'ne_le', m.born_on, 'parti_le', m.left_at)) from public.school_memberships m
      join public.schools s on s.id = m.school_id where m.user_id = v), '[]'),
    'enfants_suivis', coalesce((select jsonb_agg(jsonb_build_object('ecole', s.name, 'enfant', l.child_name, 'lien', l.relation, 'etat', l.status, 'demande_le', l.created_at))
      from public.school_parent_links l join public.schools s on s.id = l.school_id where l.parent_id = v), '[]'),
    'devoirs', coalesce((select jsonb_agg(jsonb_build_object('titre', i.title, 'reponse', b.answer, 'rendu_le', b.submitted_at, 'note', b.score, 'commentaire', b.feedback))
      from public.school_submissions b join public.school_items i on i.id = b.item_id where b.student_id = v), '[]'),
    'presences', coalesce((select jsonb_agg(jsonb_build_object('jour', day, 'statut', status, 'justification', justification)) from public.school_attendance where student_id = v), '[]'),
    'personnes_bloquees', coalesce((select jsonb_agg(p.display_name) from public.user_blocks b join public.profiles p on p.id = b.blocked_id where b.blocker_id = v), '[]')) || jsonb_build_object(
    'numero', (select phone from private.phones where user_id = v),
    'repertoire', coalesce((select jsonb_agg(jsonb_build_object('nom', name, 'numero', phone)) from private.phone_contacts where owner_id = v), '[]'),
    'assistant', coalesce((select jsonb_agg(jsonb_build_object('discussion', c.title, 'qui', m.role, 'texte', m.body, 'date', m.created_at) order by m.created_at) from public.ai_messages m join public.ai_chats c on c.id = m.chat_id where m.user_id = v), '[]'),
    'memoire_de_l_assistant', (select to_jsonb(notes) from public.ai_memory where user_id = v),
    'taches', coalesce((select jsonb_agg(jsonb_build_object('titre', title, 'details', details, 'pour_le', due_at, 'faite', done)) from public.my_tasks where user_id = v), '[]'),
    'agenda', coalesce((select jsonb_agg(jsonb_build_object('titre', title, 'description', description, 'debut', starts_at, 'fin', ends_at)) from public.school_events where user_id = v), '[]'),
    'fichiers_envoyes', coalesce((select jsonb_agg(jsonb_build_object('nom', file_name, 'octets', size_bytes, 'date', created_at)) from public.conversation_attachments where uploader_id = v), '[]'),
    'statuts', coalesce((select jsonb_agg(jsonb_build_object('type', kind, 'texte', body, 'date', created_at)) from public.statuses where user_id = v), '[]'),
    'communautes', coalesce((select jsonb_agg(jsonb_build_object('nom', c.name, 'role', m.role, 'depuis', m.joined_at)) from public.community_members m join public.communities c on c.id = m.community_id where m.user_id = v), '[]'),
    'signalements', coalesce((select jsonb_agg(jsonb_build_object('raison', reason, 'date', created_at, 'etat', status)) from public.message_reports where reporter_id = v), '[]'),
    'profil_pro', (select to_jsonb(p) - 'user_id' from public.pro_profiles p where user_id = v)) || jsonb_build_object(
    'cotes', coalesce((select jsonb_agg(jsonb_build_object('ecole', s.name, 'matiere', j.name, 'titre', a.title, 'date', a.held_on, 'etat', k.status, 'note', k.score, 'sur', a.max_points, 'commentaire', k.comment)) from public.school_marks k join public.school_assessments a on a.id = k.assessment_id and a.published join public.schools s on s.id = k.school_id join public.school_subjects j on j.id = a.subject_id where k.student_id = v), '[]'),
    'bulletins', coalesce((select jsonb_agg(jsonb_build_object('ecole', s.name, 'periode', t.name, 'total', c.total, 'sur', c.total_max, 'pourcentage', c.percent, 'place', c.rank, 'eleves', c.class_size, 'mention', c.mention, 'conduite', c.conduct, 'appreciation', c.remark, 'lignes', (select jsonb_agg(jsonb_build_object('cours', r.subject, 'professeur', r.teacher, 'total', r.total, 'sur', r.total_max, 'remarque', r.remark) order by r.position) from public.school_report_lines r where r.report_id = c.id))) from public.school_report_cards c join public.schools s on s.id = c.school_id join public.school_terms t on t.id = c.term_id where c.student_id = v and c.published), '[]'),
    'fins_d_annee', coalesce((select jsonb_agg(jsonb_build_object('ecole', s.name, 'decision', d.decision, 'mot', d.note, 'pourcentage', d.percent, 'publiee_le', d.published_at)) from public.school_decisions d join public.schools s on s.id = d.school_id where d.student_id = v and d.published_at is not null), '[]'),
    'credits', coalesce((select jsonb_agg(jsonb_build_object('cours', title, 'annee', year_name, 'credits', credits, 'note', score)) from public.school_course_results where student_id = v and published_at is not null), '[]'),
    'memoires', coalesce((select jsonb_agg(jsonb_build_object('sujet', title, 'resume', about, 'etat', state, 'defendu_le', defended_on, 'note', score)) from private.school_theses where student_id = v), '[]'),
    'paiements_scolaires', coalesce((select jsonb_agg(jsonb_build_object('frais', f.title, 'montant', p.amount, 'monnaie', f.currency, 'moyen', p.method, 'date', p.recorded_at)) from public.school_fee_payments p join public.school_fees f on f.id = p.fee_id where p.student_id = v and p.cancelled_at is null), '[]'),
    'lecons_finies', coalesce((select jsonb_agg(jsonb_build_object('lecon', l.title, 'date', g.completed_at)) from public.school_lesson_progress g join public.school_lessons l on l.id = g.lesson_id where g.student_id = v), '[]'),
    'cours_en_direct', coalesce((select jsonb_agg(jsonb_build_object('titre', x.title, 'arrivee', a.joined_at, 'secondes', a.seconds)) from public.school_live_attendance a join public.school_live_sessions x on x.id = a.session_id where a.user_id = v), '[]'),
    'mes_messages_de_classe', coalesce((select jsonb_agg(jsonb_build_object('texte', body, 'date', created_at)) from public.school_messages where sender_id = v and deleted_at is null), '[]'),
    'mes_messages_de_cours', coalesce((select jsonb_agg(jsonb_build_object('texte', body, 'date', created_at)) from public.school_course_messages where sender_id = v), '[]'),
    'mes_questions_au_forum', coalesce((select jsonb_agg(jsonb_build_object('titre', title, 'texte', body, 'date', created_at)) from private.school_questions where author_id = v and hidden_at is null), '[]'),
    'mes_reponses_au_forum', coalesce((select jsonb_agg(jsonb_build_object('texte', body, 'date', created_at)) from private.school_answers where author_id = v and hidden_at is null), '[]'));
end $$;
