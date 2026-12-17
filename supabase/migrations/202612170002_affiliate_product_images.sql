-- Affiliate catalogue: direct image uploads (up to five images per product)
alter table public.affiliate_products add column if not exists image_urls jsonb not null default '[]'::jsonb;
insert into storage.buckets (id,name,public,file_size_limit,allowed_mime_types)
values ('affiliate-product-images','affiliate-product-images',true,5242880,array['image/jpeg','image/png','image/webp','image/gif'])
on conflict (id) do update set public=true,file_size_limit=5242880,allowed_mime_types=array['image/jpeg','image/png','image/webp','image/gif'];
drop policy if exists affiliate_images_admin_upload on storage.objects;
create policy affiliate_images_admin_upload on storage.objects for insert to authenticated with check (bucket_id='affiliate-product-images' and public.is_admin()=true);
drop policy if exists affiliate_images_admin_update on storage.objects;
create policy affiliate_images_admin_update on storage.objects for update to authenticated using (bucket_id='affiliate-product-images' and public.is_admin()=true) with check (bucket_id='affiliate-product-images' and public.is_admin()=true);
drop policy if exists affiliate_images_admin_delete on storage.objects;
create policy affiliate_images_admin_delete on storage.objects for delete to authenticated using (bucket_id='affiliate-product-images' and public.is_admin()=true);
drop policy if exists affiliate_images_public_read on storage.objects;
create policy affiliate_images_public_read on storage.objects for select to anon,authenticated using (bucket_id='affiliate-product-images');