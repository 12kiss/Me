-- Deux tables internes, déjà fermées à tous, reçoivent aussi la sécurité par ligne.
alter table private.colombe_platform_admins enable row level security;
alter table private.colombe_school_audit enable row level security;
