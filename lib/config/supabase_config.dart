import 'package:supabase_flutter/supabase_flutter.dart';

const String appName = 'COLOMBE';
const String appEmoji = '🕊️';
const String defaultGroupName = 'Groupe COLOMBE';
const int maxAuthorizedMembers = 1000;

const String supabaseUrl = 'https://tcwztbxkuuogwjhtykyl.supabase.co';
const String supabasePublishableKey =
    'sb_publishable_fPweyrn6SRg3QZfvizBp_A_-vntebiJ';

SupabaseClient get supabase => Supabase.instance.client;
