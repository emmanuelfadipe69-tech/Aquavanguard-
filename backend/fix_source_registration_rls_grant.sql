revoke execute on function public.is_own_source_registration(uuid),
  public.is_own_report(uuid),
  public.is_own_observation(uuid)
  from public, anon, authenticated;

grant execute on function public.is_own_source_registration(uuid)
  to anon, authenticated;

grant execute on function public.is_own_report(uuid)
  to anon, authenticated;

grant execute on function public.is_own_observation(uuid)
  to anon, authenticated;
