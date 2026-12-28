import 'package:supabase_flutter/supabase_flutter.dart';

const String appName = 'COLOMBE';
const String appEmoji = '🕊️';
const String defaultGroupName = 'Groupe COLOMBE';
const int maxAuthorizedMembers = 2000000;

const String supabaseUrl = String.fromEnvironment(
  'SUPABASE_URL',
  defaultValue: 'https://tcwztbxkuuogwjhtykyl.supabase.co',
);
const String supabasePublishableKey = String.fromEnvironment(
  'SUPABASE_PUBLISHABLE_KEY',
  defaultValue: 'sb_publishable_fPweyrn6SRg3QZfvizBp_A_-vntebiJ',
);

SupabaseClient get supabase => Supabase.instance.client;
