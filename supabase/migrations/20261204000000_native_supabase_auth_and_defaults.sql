-- ==============================================================================
-- Migration: Native Supabase Auth Profile Trigger & Simplified Budget Defaults
-- Aligns Postgres schema cleanly with direct Supabase Auth (Google OAuth,
-- Email+Password, Magic Link/OTP) alongside existing Clerk JWT compatibility.
-- ==============================================================================

-- 1. Track preferred login method & ensure profiles auto-provision on auth.users signup
ALTER TABLE public.profiles
  ADD COLUMN IF NOT EXISTS last_auth_method TEXT;

CREATE OR REPLACE FUNCTION public.handle_new_auth_user()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
BEGIN
  INSERT INTO public.profiles (id, email, name, image_url)
  VALUES (
    NEW.id::text,
    COALESCE(NEW.email, ''),
    COALESCE(
      NULLIF(NEW.raw_user_meta_data ->> 'full_name', ''),
      NULLIF(NEW.raw_user_meta_data ->> 'name', ''),
      split_part(COALESCE(NEW.email, ''), '@', 1)
    ),
    NULLIF(NEW.raw_user_meta_data ->> 'avatar_url', '')
  )
  ON CONFLICT (id) DO UPDATE
  SET email = EXCLUDED.email,
      name = COALESCE(NULLIF(EXCLUDED.name, ''), public.profiles.name),
      image_url = COALESCE(EXCLUDED.image_url, public.profiles.image_url),
      updated_at = NOW();

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS on_auth_user_created ON auth.users;
CREATE TRIGGER on_auth_user_created
  AFTER INSERT ON auth.users
  FOR EACH ROW
  EXECUTE FUNCTION public.handle_new_auth_user();

-- 2. Default month_date on budgets so simple monthly/category budget inserts never fail NOT NULL
ALTER TABLE public.budgets
  ALTER COLUMN month_date SET DEFAULT date_trunc('month', CURRENT_DATE)::date;
