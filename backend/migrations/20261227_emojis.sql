-- COLOMBE : réagir avec n'importe quel emoji, et rien d'autre qu'un emoji.
do $do$
declare c text;
begin
  select conname into strict c from pg_constraint where conrelid = 'public.message_reactions'::regclass and contype = 'c';
  execute format('alter table public.message_reactions drop constraint %I', c);
  alter table public.message_reactions add constraint message_reactions_emoji_check check (
    char_length(emoji) <= 12 and octet_length(emoji) <= 48 and
    emoji ~ '^([0-9#*]\uFE0F?\u20E3|[\u00A9\u00AE\u200D\u203C\u2049\u2122\u2139\u2190-\u21FF\u2300-\u23FF\u2460-\u24FF\u25A0-\u27BF\u2900-\u297F\u2B00-\u2BFF\u3030\u303D\u3297\u3299\uFE0F\U0001F000-\U0001FAFF\U000E0020-\U000E007F]+)$'
    and emoji ~ '[^\u200D\uFE0F\U000E0020-\U000E007F]'
  );
end $do$;
