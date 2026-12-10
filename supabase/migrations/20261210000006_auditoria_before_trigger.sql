-- Corrección detectada en las pruebas: en un trigger AFTER, las acciones en cascada de las FK se ejecutan
-- con pg_trigger_depth() = 1, así que no se distinguían de la operación directa (se auditaba la ficha de
-- usuario borrada en cascada y las modificaciones por renombrado de ID, que la app no registra).
-- Se audita en el último trigger BEFORE (zz_), donde la cascada sí tiene profundidad > 1. Si la operación
-- falla después, la inserción en auditoría se deshace con ella (misma transacción).
create or replace function app_private.auditar() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  v_pk text := tg_argv[0]; v_ent text := tg_argv[1];
  v_old jsonb; v_new jsonb; v_a jsonb; v_n jsonb; v_op text; v_reg text; v_rol text; v_us text; k text;
  v_ret record;
begin
  if tg_op = 'DELETE' then v_ret := old; else v_ret := new; end if;
  if current_setting('pf.interno', true) = 'on' then return v_ret; end if;
  if tg_op = 'UPDATE' and pg_trigger_depth() > 1 then return v_ret; end if;          -- renombrados en cascada (la app no los registra)
  if tg_table_name = 'usuario' and pg_trigger_depth() > 1 then return v_ret; end if; -- la app no registra fichas de usuario borradas en cascada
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
  return v_ret;
end $$;
revoke all on function app_private.auditar() from public, anon, authenticated;

do $$
declare r record;
begin
  for r in select * from (values ('alumno','id_alumno','Alumno'),('test','id_test','Test'),('intento','id_intento','Intento'),
                                  ('lesion','id_lesion','Lesión'),('baremo','id_baremo','Baremo'),('tramo_base','id_tramo','Tramo'),
                                  ('resultado','id_resultado','Resultado'),('usuario','id_usuario','Usuario')) v(t, pk, ent)
  loop
    execute format('drop trigger z_auditar on public.%I', r.t);
    execute format('create trigger zz_auditar before insert or update or delete on public.%I for each row execute function app_private.auditar(%L, %L)', r.t, r.pk, r.ent);
  end loop;
end $$;
