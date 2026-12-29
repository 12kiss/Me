-- Les prix des abonnements restent secrets : seule l'équipe COLOMBE les lit.
-- Pour les rendre visibles : alter policy plans_read on public.school_plans using (enabled or private.is_platform_admin());
alter policy plans_read on public.school_plans using (private.is_platform_admin());
