-- YALNIZCA YEREL GELİŞTİRME İÇİNDİR (Supabase'de ÇALIŞTIRILMAZ!)
-- Ali'nin gerçek `supabase/migrations/20261203000000_init_schema.sql` ve `supabase/seed.sql`
-- dosyalarının yerel PostgreSQL'de birebir çalışabilmesi için Supabase auth/rol iskeletini kurar.

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
    CREATE ROLE anon NOLOGIN;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
    CREATE ROLE authenticated NOLOGIN;
  END IF;
END
$$;

CREATE SCHEMA IF NOT EXISTS auth;
CREATE TABLE IF NOT EXISTS auth.users (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  email TEXT UNIQUE,
  raw_user_meta_data JSONB DEFAULT '{}'::jsonb,
  created_at TIMESTAMPTZ DEFAULT NOW()
);
