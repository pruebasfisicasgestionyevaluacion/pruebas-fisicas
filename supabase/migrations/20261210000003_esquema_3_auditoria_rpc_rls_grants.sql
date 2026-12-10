-- ============ AUDITORÍA (servidor; los clientes no pueden escribirla) ============
create function app_private.auditar() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  v_pk text := tg_argv[0]; v_ent text := tg_argv[1];
  v_old jsonb; v_new jsonb; v_a jsonb; v_n jsonb; v_op text; v_reg text; v_rol text; v_us text; k text;
begin
  if current_setting('pf.interno', true) = 'on' then return null; end if;
  if tg_op = 'UPDATE' and pg_trigger_depth() > 1 then return null; end if;          -- renombrados en cascada (la app no los registra)
  if tg_table_name = 'usuario' and pg_trigger_depth() > 1 then return null; end if; -- la app no registra fichas de usuario borradas en cascada
  if tg_op <> 'INSERT' then v_old := to_jsonb(old) - 'auth_uid'; end if;
  if tg_op <> 'DELETE' then v_new := to_jsonb(new) - 'auth_uid'; end if;
  if tg_op = 'INSERT' then
    v_op := 'Creación'; v_n := v_new; v_reg := '#' || (v_new ->> v_pk);
  elsif tg_op = 'DELETE' then
    v_op := 'Eliminación'; v_a := v_old; v_reg := '#' || (v_old ->> v_pk);
  else
    v_op := 'Modificación'; v_a := '{}'; v_n := '{}';
    for k in select jsonb_object_keys(v_new) loop
      if (v_old -> k) is distinct from (v_new -> k) then
        v_a := v_a || jsonb_build_object(k, v_old -> k);
        v_n := v_n || jsonb_build_object(k, v_new -> k);
      end if;
    end loop;
    v_a := nullif(v_a, '{}'); v_n := nullif(v_n, '{}');
    v_reg := case when v_old ->> v_pk = v_new ->> v_pk then '#' || (v_new ->> v_pk)
                  else '#' || (v_old ->> v_pk) || ' → ' || (v_new ->> v_pk) end;
  end if;
  v_rol := app_private.rol_actual();
  select u.nombre into v_us from public.usuario u where u.auth_uid = auth.uid();
  insert into public.auditoria (auth_uid, usuario, rol, operacion, entidad, registro, valores_anteriores, valores_nuevos)
  values (auth.uid(),
          coalesce(v_us, case when v_rol = 'sistema' then 'Sistema (SQL)' else 'Desconocido' end),
          case v_rol when 'alumno' then 'Alumno' when 'personal' then 'Técnico deportivo'
                     when 'admin' then 'Administrador' when 'sistema' then 'Sistema' else 'Desconocido' end,
          v_op, v_ent, v_reg, v_a, v_n);
  return null;
end $$;

do $$
declare r record;
begin
  for r in select * from (values ('alumno','id_alumno','Alumno'),('test','id_test','Test'),('intento','id_intento','Intento'),
                                  ('lesion','id_lesion','Lesión'),('baremo','id_baremo','Baremo'),('tramo_base','id_tramo','Tramo'),
                                  ('resultado','id_resultado','Resultado'),('usuario','id_usuario','Usuario')) v(t, pk, ent)
  loop
    execute format('create trigger z_auditar after insert or update or delete on public.%I for each row execute function app_private.auditar(%L, %L)', r.t, r.pk, r.ent);
  end loop;
end $$;

-- ============ RPC ============
-- Guarda intento + lesiones asociadas en una sola transacción (equivale a sv() de intentos). Se aplica RLS (invoker).
create function public.guardar_intento(p_id bigint, p_datos jsonb, p_lesiones bigint[])
returns jsonb language plpgsql security invoker set search_path = '' as $$
declare r public.intento;
begin
  if p_id is null then
    insert into public.intento (id_alumno, id_test, fecha_realizacion, peso_registrado, altura_registrada, estado, observaciones)
    values ((p_datos->>'id_alumno')::bigint, (p_datos->>'id_test')::bigint, (p_datos->>'fecha_realizacion')::date,
            (p_datos->>'peso_registrado')::numeric, (p_datos->>'altura_registrada')::numeric,
            p_datos->>'estado', p_datos->>'observaciones')
    returning * into r;
  else
    update public.intento set
      id_intento        = coalesce((p_datos->>'id_intento')::bigint, id_intento),
      id_alumno         = (p_datos->>'id_alumno')::bigint,
      id_test           = (p_datos->>'id_test')::bigint,
      fecha_realizacion = (p_datos->>'fecha_realizacion')::date,
      peso_registrado   = (p_datos->>'peso_registrado')::numeric,
      altura_registrada = (p_datos->>'altura_registrada')::numeric,
      estado            = p_datos->>'estado',
      observaciones     = p_datos->>'observaciones'
    where id_intento = p_id
    returning * into r;
    if not found then raise exception using message = 'El registro ya no existe o no tienes permiso para modificarlo.', errcode = 'P0001'; end if;
  end if;
  delete from public.se_asocia_a where id_intento = r.id_intento and not (id_lesion = any (coalesce(p_lesiones, '{}')));
  insert into public.se_asocia_a (id_intento, id_lesion)
    select r.id_intento, l from unnest(coalesce(p_lesiones, '{}')) l on conflict do nothing;
  return to_jsonb(r);
end $$;

create function public.modo_demo() returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce((select valor = 'true' from app_private.configuracion where clave = 'modo_demo'), false)
$$;

-- Restablecer datos de ejemplo: solo admin autenticado (rol leído en servidor), solo en modo demostración,
-- con la palabra RESTABLECER. No toca auth.users (las cuentas se conservan), no borra la auditoría (añade
-- un registro) y no borra fichas de usuario: las de técnicos y administradores se conservan tal cual. Las fichas
-- de rol Alumno vinculadas a alumnos borrados desaparecen por la FK y se recrean las 3 de demostración, que
-- vuelven a vincularse por correo. Los contadores de intento se reinician porque se recargan los intentos de
-- ejemplo (igual que en la app). Las secuencias no retroceden.
create function public.restablecer_datos_demo(p_confirmacion text) returns void
language plpgsql security definer set search_path = '' as $$
declare v_us text;
begin
  if app_private.rol_actual() is distinct from 'admin' then
    raise exception using message = 'Solo el administrador puede restablecer los datos de ejemplo.', errcode = '42501';
  end if;
  if not public.modo_demo() then
    perform app_private.error('El restablecimiento está deshabilitado: la base de datos no está en modo demostración.');
  end if;
  if p_confirmacion is distinct from 'RESTABLECER' then
    perform app_private.error('Confirmación incorrecta: escribe RESTABLECER para autorizar la operación.');
  end if;
  select nombre into v_us from public.usuario where auth_uid = auth.uid();
  perform set_config('pf.interno', 'on', true);
  delete from public.se_asocia_a; delete from public.resultado; delete from public.tramo_base;
  delete from public.baremo;      delete from public.intento;   delete from public.lesion;
  delete from public.test;        delete from public.alumno;    -- sus fichas de rol Alumno caen por la FK
  delete from app_private.contador_intento;
  perform app_private.cargar_datos_demo();          -- definida en el bloque B
  perform set_config('pf.interno', 'off', true);
  insert into public.auditoria (auth_uid, usuario, rol, operacion, entidad, registro, valores_anteriores, valores_nuevos)
  values (auth.uid(), coalesce(v_us, 'Desconocido'), 'Administrador', 'Restablecimiento', 'Datos de ejemplo', '—', null, null);
end $$;

-- ============ RLS ============
alter table public.alumno      enable row level security;
alter table public.test        enable row level security;
alter table public.intento     enable row level security;
alter table public.lesion      enable row level security;
alter table public.baremo      enable row level security;
alter table public.tramo_base  enable row level security;
alter table public.resultado   enable row level security;
alter table public.se_asocia_a enable row level security;
alter table public.usuario     enable row level security;
alter table public.auditoria   enable row level security;
alter table app_private.contador_intento enable row level security;
alter table app_private.configuracion    enable row level security;

-- alumno
create policy alumno_sel on public.alumno for select to authenticated
  using ((select app_private.es_personal()) or id_alumno = (select app_private.alumno_actual()));
create policy alumno_ins on public.alumno for insert to authenticated with check ((select app_private.es_personal()));
create policy alumno_upd on public.alumno for update to authenticated using ((select app_private.es_personal())) with check ((select app_private.es_personal()));
create policy alumno_del on public.alumno for delete to authenticated using ((select app_private.es_personal()));
-- test (lo ven todos los usuarios con ficha)
create policy test_sel on public.test for select to authenticated using ((select app_private.rol_actual()) is not null);
create policy test_ins on public.test for insert to authenticated with check ((select app_private.es_personal()));
create policy test_upd on public.test for update to authenticated using ((select app_private.es_personal())) with check ((select app_private.es_personal()));
create policy test_del on public.test for delete to authenticated using ((select app_private.es_personal()));
-- intento
create policy intento_sel on public.intento for select to authenticated
  using ((select app_private.es_personal()) or id_alumno = (select app_private.alumno_actual()));
create policy intento_ins on public.intento for insert to authenticated with check ((select app_private.es_personal()));
create policy intento_upd on public.intento for update to authenticated using ((select app_private.es_personal())) with check ((select app_private.es_personal()));
create policy intento_del on public.intento for delete to authenticated using ((select app_private.es_personal()));
-- lesion (el alumno comunica y edita las suyas, salvo si están Recuperadas; no borra)
create policy lesion_sel on public.lesion for select to authenticated
  using ((select app_private.es_personal()) or id_alumno = (select app_private.alumno_actual()));
create policy lesion_ins on public.lesion for insert to authenticated
  with check ((select app_private.es_personal()) or id_alumno = (select app_private.alumno_actual()));
create policy lesion_upd on public.lesion for update to authenticated
  using ((select app_private.es_personal()) or (id_alumno = (select app_private.alumno_actual()) and estado <> 'Recuperada'))
  with check ((select app_private.es_personal()) or id_alumno = (select app_private.alumno_actual()));
create policy lesion_del on public.lesion for delete to authenticated using ((select app_private.es_personal()));
-- se_asocia_a
create policy asocia_sel on public.se_asocia_a for select to authenticated
  using ((select app_private.es_personal()) or exists (select 1 from public.intento i
         where i.id_intento = se_asocia_a.id_intento and i.id_alumno = (select app_private.alumno_actual())));
create policy asocia_ins on public.se_asocia_a for insert to authenticated with check ((select app_private.es_personal()));
create policy asocia_upd on public.se_asocia_a for update to authenticated using ((select app_private.es_personal())) with check ((select app_private.es_personal()));
create policy asocia_del on public.se_asocia_a for delete to authenticated using ((select app_private.es_personal()));
-- baremo (el alumno solo lee los que usan sus resultados, necesarios para mostrar nombre y versión)
create policy baremo_sel on public.baremo for select to authenticated
  using ((select app_private.es_personal()) or exists (select 1 from public.resultado r join public.intento i on i.id_intento = r.id_intento
         where r.id_baremo = baremo.id_baremo and i.id_alumno = (select app_private.alumno_actual())));
create policy baremo_ins on public.baremo for insert to authenticated with check ((select app_private.es_personal()));
create policy baremo_upd on public.baremo for update to authenticated using ((select app_private.es_personal())) with check ((select app_private.es_personal()));
create policy baremo_del on public.baremo for delete to authenticated using ((select app_private.es_personal()));
-- tramo_base
create policy tramo_sel on public.tramo_base for select to authenticated using ((select app_private.es_personal()));
create policy tramo_ins on public.tramo_base for insert to authenticated with check ((select app_private.es_personal()));
create policy tramo_upd on public.tramo_base for update to authenticated using ((select app_private.es_personal())) with check ((select app_private.es_personal()));
create policy tramo_del on public.tramo_base for delete to authenticated using ((select app_private.es_personal()));
-- resultado
create policy resultado_sel on public.resultado for select to authenticated
  using ((select app_private.es_personal()) or exists (select 1 from public.intento i
         where i.id_intento = resultado.id_intento and i.id_alumno = (select app_private.alumno_actual())));
create policy resultado_ins on public.resultado for insert to authenticated with check ((select app_private.es_personal()));
create policy resultado_upd on public.resultado for update to authenticated using ((select app_private.es_personal())) with check ((select app_private.es_personal()));
create policy resultado_del on public.resultado for delete to authenticated using ((select app_private.es_personal()));
-- usuario (cada uno lee su ficha; solo admin gestiona)
create policy usuario_sel on public.usuario for select to authenticated
  using ((select app_private.es_admin()) or auth_uid = (select auth.uid()));
create policy usuario_ins on public.usuario for insert to authenticated with check ((select app_private.es_admin()));
create policy usuario_upd on public.usuario for update to authenticated using ((select app_private.es_admin())) with check ((select app_private.es_admin()));
create policy usuario_del on public.usuario for delete to authenticated using ((select app_private.es_admin()));
-- auditoria (solo lectura para admin; sin políticas de escritura)
create policy auditoria_sel on public.auditoria for select to authenticated using ((select app_private.es_admin()));

-- ============ GRANT mínimos explícitos ============
revoke all on all tables in schema public from anon, authenticated, public;      -- incluye TRUNCATE (salta RLS)
revoke all on all tables in schema app_private from anon, authenticated, public;
grant select, insert, update, delete on public.alumno, public.test, public.intento, public.lesion, public.baremo,
  public.tramo_base, public.resultado, public.se_asocia_a, public.usuario to authenticated;
grant select on public.auditoria to authenticated;

-- Solo funciones propias (no se tocan objetos preexistentes de Supabase en public).
revoke all on function public.guardar_intento(bigint, jsonb, bigint[]), public.modo_demo(),
  public.restablecer_datos_demo(text) from public, anon, authenticated;
revoke all on all functions in schema app_private from public, anon, authenticated;
grant execute on function public.guardar_intento(bigint, jsonb, bigint[]) to authenticated;
grant execute on function public.modo_demo() to authenticated;
grant execute on function public.restablecer_datos_demo(text) to authenticated;
grant execute on function app_private.rol_actual(), app_private.alumno_actual(),
  app_private.es_admin(), app_private.es_personal() to authenticated;
