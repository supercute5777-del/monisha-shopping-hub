drop policy if exists msh_stg_complaint_message_participant_read on storage.objects;
create policy msh_stg_complaint_message_participant_read on storage.objects
for select to authenticated
using (bucket_id='complaint-evidence' and public.msh_can_read_complaint_evidence(name));
drop policy if exists complaint_evidence_owner_delete on storage.objects;
create policy complaint_evidence_owner_delete on storage.objects
for delete to authenticated
using (bucket_id='complaint-evidence' and (storage.foldername(name))[1]=auth.uid()::text);
