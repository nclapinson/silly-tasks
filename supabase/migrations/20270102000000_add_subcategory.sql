-- Written by the label-duties Edge Function. Null means "not labelled yet".
alter table public.tasks add column if not exists subcategory text;
