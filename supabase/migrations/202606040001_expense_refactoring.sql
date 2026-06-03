-- Migration to add missing settlement_status and new usage_type columns to expenses table
ALTER TABLE public.expenses ADD COLUMN IF NOT EXISTS settlement_status text NOT NULL DEFAULT 'unsplit';
ALTER TABLE public.expenses ADD COLUMN IF NOT EXISTS usage_type text NOT NULL DEFAULT 'shared';
