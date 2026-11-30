-- 唯讀帳號（例如作品集展示用的訪客體驗帳號）：保留 staff 的瀏覽權限，但不能做任何寫入或寄信。
-- profiles 只開放 select 給 authenticated，使用者無法自行把這個旗標關掉。
alter table public.profiles add column if not exists is_read_only boolean not null default false;

create or replace function private.is_read_only()
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce((select p.is_read_only from public.profiles p where p.user_id = (select auth.uid())), false);
$$;

create or replace function public.update_work_order(
  p_work_order_id uuid, p_status public.work_order_status, p_assignee text, p_production_notes text
)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_current public.work_orders%rowtype;
begin
  if not private.has_role(array['admin','manager','staff']::public.app_role[]) then raise exception 'forbidden'; end if;
  if private.is_read_only() then raise exception 'forbidden:read_only'; end if;
  select * into v_current from public.work_orders where id = p_work_order_id for update;
  if not found then raise exception 'not_found'; end if;
  if p_status = 'pending_confirmation' and v_current.status <> 'pending_confirmation' then raise exception 'invalid:status'; end if;
  -- 工作單由公司內部確認：從「待確認」改為其他狀態需 manager 以上。
  if v_current.status = 'pending_confirmation' and p_status <> 'pending_confirmation'
    and not private.has_role(array['admin','manager']::public.app_role[]) then raise exception 'forbidden'; end if;

  update public.work_orders set
    status = p_status,
    assignee = nullif(btrim(p_assignee), ''),
    production_notes = nullif(btrim(p_production_notes), ''),
    confirmed_by = case when v_current.status = 'pending_confirmation' and p_status <> 'pending_confirmation' then auth.uid() else confirmed_by end,
    confirmed_at = case when v_current.status = 'pending_confirmation' and p_status <> 'pending_confirmation' then now() else confirmed_at end
  where id = p_work_order_id;
end;
$$;
