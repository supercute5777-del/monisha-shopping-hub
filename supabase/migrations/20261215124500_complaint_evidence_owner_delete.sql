-- Allow authenticated users to delete only their own complaint-evidence objects.
-- Used to clean up files when multi-photo uploads or complaint RPCs fail.
drop policy if exists complaint_evidence_owner_delete on storage.objects;
create policy complaint_evidence_owner_delete
on storage.objects for delete to authenticated
using (bucket_id = 'complaint-evidence' and (storage.foldername(name))[1] = auth.uid()::text);
