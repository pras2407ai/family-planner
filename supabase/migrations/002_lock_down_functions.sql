-- Helper functions run with elevated rights; only signed-in users may call them.
revoke execute on function public.can_see_item(uuid), public.create_family(text), public.family_peer_ids(),
  public.handle_new_user(), public.is_item_invitee(uuid), public.is_item_owner(uuid),
  public.join_family_by_code(text), public.leave_family(), public.my_family_id(),
  public.respond_family_invite(uuid, boolean) from public, anon;
revoke execute on function public.handle_new_user() from authenticated;
grant execute on function public.can_see_item(uuid), public.create_family(text), public.family_peer_ids(),
  public.is_item_invitee(uuid), public.is_item_owner(uuid), public.join_family_by_code(text),
  public.leave_family(), public.my_family_id(), public.respond_family_invite(uuid, boolean) to authenticated;
