-- Private complaint evidence storage: owner upload/read, Admin read.
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values ('complaint-evidence','complaint-evidence',false,5242880,array['image/jpeg','image/png','image/webp'])
on conflict (id) do nothing;

drop policy if exists complaint_evidence_customer_upload on storage.objects;
create policy complaint_evidence_customer_upload on storage.objects
for insert to authenticated
with check (
  bucket_id='complaint-evidence'
  and (storage.foldername(name))[1]=auth.uid()::text
);

drop policy if exists complaint_evidence_owner_or_admin_read on storage.objects;
create policy complaint_evidence_owner_or_admin_read on storage.objects
for select to authenticated
using (
  bucket_id='complaint-evidence'
  and ((storage.foldername(name))[1]=auth.uid()::text or public.is_admin())
);
