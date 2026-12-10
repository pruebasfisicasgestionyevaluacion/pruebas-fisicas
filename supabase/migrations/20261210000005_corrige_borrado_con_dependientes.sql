-- Corrección detectada en las pruebas: la versión anterior usaba un único CASE que referenciaba
-- old.id_test / old.id_baremo en todas las tablas y PL/pgSQL fallaba ("record old has no field ...").
-- Cada rama lee solo columnas de OLD que existen en la tabla que dispara el trigger.
create or replace function app_private.impedir_borrado_con_dependientes() returns trigger
language plpgsql security definer set search_path = '' as $$
declare v text;
begin
  if pg_trigger_depth() > 1 or app_private.es_admin() then return old; end if;
  if tg_table_name = 'alumno' then
    v := concat_ws(', ',
      nullif((select count(*) from public.intento where id_alumno = old.id_alumno), 0) || ' intentos',
      nullif((select count(*) from public.lesion  where id_alumno = old.id_alumno), 0) || ' lesiones');
  elsif tg_table_name = 'test' then
    v := concat_ws(', ',
      nullif((select count(*) from public.intento where id_test = old.id_test), 0) || ' intentos',
      nullif((select count(*) from public.baremo  where id_test = old.id_test), 0) || ' baremos');
  elsif tg_table_name = 'intento' then
    v := nullif((select count(*) from public.resultado where id_intento = old.id_intento), 0) || ' resultados';
  elsif tg_table_name = 'baremo' then
    v := concat_ws(', ',
      nullif((select count(*) from public.resultado  where id_baremo = old.id_baremo), 0) || ' resultados',
      nullif((select count(*) from public.tramo_base where id_baremo = old.id_baremo), 0) || ' tramos de baremo');
  end if;
  if coalesce(v, '') <> '' then
    perform app_private.error('No se puede eliminar: hay registros vinculados (' || v || '). Elimínalos antes; solo el administrador puede borrar en cascada.');
  end if;
  return old;
end $$;
revoke all on function app_private.impedir_borrado_con_dependientes() from public, anon, authenticated;
