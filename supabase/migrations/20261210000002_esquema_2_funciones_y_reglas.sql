-- ============ FUNCIONES AUXILIARES ============
-- 'sistema' = SQL del propietario (migraciones, SQL Editor). NO depende de que falte el JWT:
-- exige que la conexión sea del propietario (session_user postgres/supabase_admin) y que no se haya hecho
-- SET ROLE. Toda petición de la API llega con session_user = authenticator y role = anon/authenticated,
-- así que un cliente nunca obtiene 'sistema'; sin JWT válido (anon) el rol es NULL y no hay privilegios.
-- current_setting('role') no cambia dentro de funciones SECURITY DEFINER, por eso sirve aquí.
create function app_private.rol_actual() returns text
language sql stable security definer set search_path = '' as $$
  select case
    when session_user in ('postgres', 'supabase_admin')
         and coalesce(current_setting('role', true), 'none') in ('none', '')
      then 'sistema'
    else (select u.rol from public.usuario u where u.auth_uid = auth.uid())
  end
$$;

create function app_private.alumno_actual() returns bigint
language sql stable security definer set search_path = '' as $$
  select u.id_alumno from public.usuario u where u.auth_uid = auth.uid() and u.rol = 'alumno'
$$;

create function app_private.es_admin() returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce(app_private.rol_actual() in ('admin','sistema'), false)
$$;

create function app_private.es_personal() returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce(app_private.rol_actual() in ('personal','admin','sistema'), false)
$$;

create function app_private.hoy() returns date
language sql stable set search_path = '' as $$ select (now() at time zone 'Europe/Madrid')::date $$;

-- Igual que age(b,d) de la app: años cumplidos en la fecha del intento.
create function app_private.edad(p_nac date, p_fecha date) returns integer
language sql immutable set search_path = '' as $$ select extract(year from age(p_fecha, p_nac))::integer $$;

-- Igual que selB(i).
create function app_private.baremos_aplicables(p_alumno bigint, p_test bigint, p_fecha date, p_altura numeric, p_peso numeric)
returns setof bigint language sql stable security definer set search_path = '' as $$
  select b.id_baremo
  from public.baremo b join public.alumno a on a.id_alumno = p_alumno
  where b.id_test = p_test
    and b.sexo_referencia = a.sexo
    and app_private.edad(a.fecha_nacimiento, p_fecha) between b.edad_minima and b.edad_maxima
    and p_altura between b.altura_minima and b.altura_maxima
    and p_peso between b.peso_minimo and b.peso_maximo
  order by b.id_baremo
$$;

-- Igual que calcNota(m,bid): tramo con mayor marca mínima alcanzada (mm inicial = -1).
create function app_private.calc_nota(p_marca numeric, p_baremo bigint) returns numeric
language sql stable security definer set search_path = '' as $$
  select t.nota from public.tramo_base t
  where t.id_baremo = p_baremo and t.marca_minima <= p_marca and t.marca_minima > -1
  order by t.marca_minima desc limit 1
$$;

create function app_private.siguiente_num(p_alumno bigint, p_test bigint) returns integer
language sql volatile security definer set search_path = '' as $$
  insert into app_private.contador_intento as c (id_alumno, id_test, ultimo) values (p_alumno, p_test, 1)
  on conflict (id_alumno, id_test) do update set ultimo = c.ultimo + 1
  returning ultimo
$$;

create function app_private.error(p_msg text) returns void
language plpgsql set search_path = '' as $$ begin raise exception using message = p_msg, errcode = 'P0001'; end $$;

-- ============ TRIGGERS: IDENTIFICADORES ============
-- Solo admin cambia IDs (solo en la petición directa; los cambios en cascada de FK pasan).
create function app_private.proteger_id() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if (to_jsonb(new) ->> tg_argv[0]) is distinct from (to_jsonb(old) ->> tg_argv[0])
     and pg_trigger_depth() = 1 and not app_private.es_admin() then
    perform app_private.error('Solo el administrador puede modificar identificadores.');
  end if;
  return new;
end $$;

-- Tras cambiar un ID, la secuencia no debe volver a generar uno ya usado (equivale a seq[e]=max(seq[e],v.id+1)).
create function app_private.ajustar_secuencia() returns trigger
language plpgsql security definer set search_path = '' as $$
declare v_seq text; v_max bigint; v_ult bigint;
begin
  v_seq := pg_get_serial_sequence(format('public.%I', tg_table_name), tg_argv[0]);
  execute format('select max(%I) from public.%I', tg_argv[0], tg_table_name) into v_max;
  select s.last_value into v_ult from pg_catalog.pg_sequences s where format('%I.%I', s.schemaname, s.sequencename) = v_seq;
  if v_max is not null and v_max > coalesce(v_ult, 0) then perform setval(v_seq, v_max); end if;
  return null;
end $$;

-- Deja cada secuencia en max(ID existente, último valor ya generado): nunca retrocede, así que no se reutilizan IDs
-- (ni tras cargar datos con ID explícito ni tras restablecer).
create function app_private.ajustar_secuencias() returns void
language plpgsql security definer set search_path = '' as $$
declare r record; v_seq text; v_max bigint; v_ult bigint;
begin
  for r in select * from (values ('alumno','id_alumno'),('test','id_test'),('intento','id_intento'),('lesion','id_lesion'),
                                  ('baremo','id_baremo'),('tramo_base','id_tramo'),('resultado','id_resultado'),('usuario','id_usuario')) v(t, pk)
  loop
    v_seq := pg_get_serial_sequence(format('public.%I', r.t), r.pk);
    execute format('select max(%I) from public.%I', r.pk, r.t) into v_max;
    select s.last_value into v_ult from pg_catalog.pg_sequences s where format('%I.%I', s.schemaname, s.sequencename) = v_seq;
    if greatest(v_max, v_ult) is not null then perform setval(v_seq, greatest(v_max, v_ult)); end if;
  end loop;
end $$;

do $$
declare r record;
begin
  for r in select * from (values ('alumno','id_alumno'),('test','id_test'),('intento','id_intento'),('lesion','id_lesion'),
                                  ('baremo','id_baremo'),('tramo_base','id_tramo'),('resultado','id_resultado'),('usuario','id_usuario')) v(t, pk)
  loop
    execute format('create trigger a_proteger_id before update on public.%I for each row execute function app_private.proteger_id(%L)', r.t, r.pk);
    execute format('create trigger z_ajustar_secuencia after update of %I on public.%I for each row when (old.%I is distinct from new.%I) execute function app_private.ajustar_secuencia(%L)', r.pk, r.t, r.pk, r.pk, r.pk);
  end loop;
end $$;

-- Al cambiar el ID de alumno o test se renombran los contadores (equivale a cascade() sobre cnt).
create function app_private.renombrar_contadores() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if tg_table_name = 'alumno' then
    insert into app_private.contador_intento (id_alumno, id_test, ultimo)
      select new.id_alumno, c.id_test, c.ultimo from app_private.contador_intento c where c.id_alumno = old.id_alumno
      on conflict (id_alumno, id_test) do update set ultimo = excluded.ultimo;
    delete from app_private.contador_intento where id_alumno = old.id_alumno;
  else
    insert into app_private.contador_intento (id_alumno, id_test, ultimo)
      select c.id_alumno, new.id_test, c.ultimo from app_private.contador_intento c where c.id_test = old.id_test
      on conflict (id_alumno, id_test) do update set ultimo = excluded.ultimo;
    delete from app_private.contador_intento where id_test = old.id_test;
  end if;
  return null;
end $$;
create trigger renombrar_contadores after update of id_alumno on public.alumno
  for each row when (old.id_alumno is distinct from new.id_alumno) execute function app_private.renombrar_contadores();
create trigger renombrar_contadores after update of id_test on public.test
  for each row when (old.id_test is distinct from new.id_test) execute function app_private.renombrar_contadores();

-- ============ TRIGGERS: VALIDACIONES (mismos mensajes que E.*.v) ============
create function app_private.validar_alumno() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.grupo ~ '^[A-Za-z]$' then new.grupo := upper(new.grupo); end if;
  if new.fecha_nacimiento > app_private.hoy() then perform app_private.error('Fecha no válida o futura'); end if;
  return new;
end $$;
create trigger b_validar before insert or update on public.alumno for each row execute function app_private.validar_alumno();

create function app_private.validar_intento() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.fecha_realizacion > app_private.hoy() then perform app_private.error('Fecha no válida o futura'); end if;
  if tg_op = 'INSERT' then
    new.num_intento := app_private.siguiente_num(new.id_alumno, new.id_test);
    return new;
  end if;
  if pg_trigger_depth() > 1 then return new; end if;  -- renombrado en cascada por cambio de ID
  if new.id_alumno <> old.id_alumno or new.id_test <> old.id_test then
    new.num_intento := app_private.siguiente_num(new.id_alumno, new.id_test);
  else
    new.num_intento := old.num_intento;
  end if;
  if new.id_test <> old.id_test and exists (
       select 1 from public.resultado r join public.baremo b on b.id_baremo = r.id_baremo
       where r.id_intento = old.id_intento and b.id_test <> new.id_test) then
    perform app_private.error('No se puede cambiar el test: el resultado de este intento usa un baremo de otro test');
  end if;
  return new;
end $$;
create trigger b_validar before insert or update on public.intento for each row execute function app_private.validar_intento();

create function app_private.validar_lesion() returns trigger
language plpgsql security definer set search_path = '' as $$
declare v_rol text := app_private.rol_actual();
begin
  if new.fecha_inicio > app_private.hoy() then perform app_private.error('Fecha no válida o futura'); end if;
  if new.fecha_alta is not null and new.fecha_alta > app_private.hoy() then perform app_private.error('Fecha no válida o futura'); end if;
  if new.fecha_alta is not null and new.fecha_alta < new.fecha_inicio then perform app_private.error('No puede ser anterior a la fecha de inicio'); end if;
  if new.estado = 'Recuperada' then
    if v_rol = 'alumno' then perform app_private.error('Solo el técnico deportivo puede marcar Recuperada'); end if;
    if new.fecha_alta is null then perform app_private.error('Obligatoria para marcar la lesión como Recuperada'); end if;
  end if;
  if v_rol = 'alumno' then
    if new.id_alumno is distinct from app_private.alumno_actual() then perform app_private.error('Solo puedes modificar tus propias lesiones.'); end if;
    if tg_op = 'INSERT' and new.fecha_alta is not null then perform app_private.error('Solo el técnico deportivo puede registrar la fecha de alta.'); end if;
    if tg_op = 'UPDATE' then
      if old.id_alumno is distinct from app_private.alumno_actual() then perform app_private.error('Solo puedes modificar tus propias lesiones.'); end if;
      if old.estado = 'Recuperada' then perform app_private.error('Esta lesión ya está Recuperada: solo el técnico deportivo puede modificarla.'); end if;
      if new.fecha_alta is distinct from old.fecha_alta then perform app_private.error('Solo el técnico deportivo puede registrar la fecha de alta.'); end if;
    end if;
  end if;
  return new;
end $$;
create trigger b_validar before insert or update on public.lesion for each row execute function app_private.validar_lesion();

create function app_private.validar_baremo() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'INSERT' then
    if not (current_setting('pf.interno', true) = 'on' and new.fecha_creacion is not null) then
      new.fecha_creacion := app_private.hoy();   -- fecha de creación automática
    end if;
    return new;
  end if;
  new.fecha_creacion := old.fecha_creacion;
  if pg_trigger_depth() = 1 and new.id_test <> old.id_test and exists (
       select 1 from public.resultado r join public.intento i on i.id_intento = r.id_intento
       where r.id_baremo = old.id_baremo and i.id_test <> new.id_test) then
    perform app_private.error('No se puede cambiar el test: hay resultados que usan este baremo con intentos de otro test');
  end if;
  return new;
end $$;
create trigger b_validar before insert or update on public.baremo for each row execute function app_private.validar_baremo();

-- Resultado: misma lógica que E.resultados.v. La nota la calcula siempre el servidor.
create function app_private.validar_resultado() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  i public.intento; b public.baremo; v_l bigint[]; v_nota numeric; v_admin boolean := app_private.es_admin();
begin
  if tg_op = 'UPDATE' and pg_trigger_depth() > 1 then return new; end if;
  select * into i from public.intento where id_intento = new.id_intento;
  if not found then perform app_private.error('El intento no existe'); end if;

  if tg_op = 'UPDATE' and new.id_intento = old.id_intento and new.marca_obtenida = old.marca_obtenida
     and (new.id_baremo is null or new.id_baremo = old.id_baremo) then
    new.id_baremo := old.id_baremo; new.nota_obtenida := old.nota_obtenida;   -- nota histórica
    return new;
  end if;

  if v_admin and new.id_baremo is not null and not (tg_op = 'UPDATE' and new.id_intento = old.id_intento and new.id_baremo = old.id_baremo) then
    null;                                                     -- asignación excepcional del admin
  elsif tg_op = 'UPDATE' and new.id_intento = old.id_intento then
    new.id_baremo := old.id_baremo;
  else
    select array_agg(x) into v_l from app_private.baremos_aplicables(i.id_alumno, i.id_test, i.fecha_realizacion, i.altura_registrada, i.peso_registrado) x;
    if coalesce(cardinality(v_l), 0) = 1 then
      new.id_baremo := v_l[1];
    elsif coalesce(cardinality(v_l), 0) > 1 then
      perform app_private.error(format('Ambigüedad: %s baremos coinciden (%s). No se asigna nota automáticamente.',
        cardinality(v_l), (select string_agg('#' || x, ', ') from unnest(v_l) x)));
    else
      perform app_private.error('No existe un baremo aplicable (test, sexo, edad en la fecha del intento, altura y peso).');
    end if;
  end if;

  select * into b from public.baremo where id_baremo = new.id_baremo;
  if not found then perform app_private.error('El baremo no existe'); end if;
  if b.id_test <> i.id_test then
    perform app_private.error(format('Operación rechazada: el baremo es de «%s» y el intento de «%s»',
      (select nombre from public.test where id_test = b.id_test), (select nombre from public.test where id_test = i.id_test)));
  end if;
  v_nota := app_private.calc_nota(new.marca_obtenida, new.id_baremo);
  if v_nota is null then
    perform app_private.error(format('El baremo «%s» no tiene un tramo aplicable: está pendiente de completar. No se asigna nota.', b.nombre));
  end if;
  new.nota_obtenida := v_nota;
  return new;
end $$;
create trigger b_validar before insert or update on public.resultado for each row execute function app_private.validar_resultado();

-- Intento y lesión asociados deben ser del mismo alumno (se comprueba al final de la transacción).
-- Cada rama solo lee los campos de NEW que existen en la tabla que dispara el trigger
-- (PL/pgSQL prepara cada sentencia al ejecutarla, así que las ramas no ejecutadas no fallan).
-- Se comparan los valores actuales de las tablas, no los de NEW, por si la fila cambió después en la transacción.
create function app_private.verificar_asociacion() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if tg_table_name = 'se_asocia_a' then
    if exists (select 1 from public.intento i, public.lesion l
               where i.id_intento = new.id_intento and l.id_lesion = new.id_lesion and i.id_alumno <> l.id_alumno) then
      perform app_private.error('Solo puedes asociar lesiones del alumno seleccionado');
    end if;
  elsif tg_table_name = 'intento' then
    if exists (select 1 from public.se_asocia_a s
                 join public.intento i on i.id_intento = s.id_intento
                 join public.lesion  l on l.id_lesion  = s.id_lesion
               where s.id_intento = new.id_intento and i.id_alumno <> l.id_alumno) then
      perform app_private.error('Solo puedes asociar lesiones del alumno seleccionado');
    end if;
  elsif tg_table_name = 'lesion' then
    if exists (select 1 from public.se_asocia_a s
                 join public.intento i on i.id_intento = s.id_intento
                 join public.lesion  l on l.id_lesion  = s.id_lesion
               where s.id_lesion = new.id_lesion and i.id_alumno <> l.id_alumno) then
      perform app_private.error('No se puede cambiar el alumno: la lesión está asociada a intentos de otro alumno');
    end if;
  end if;
  return null;
end $$;
create constraint trigger verificar_asociacion after insert or update on public.se_asocia_a
  deferrable initially deferred for each row execute function app_private.verificar_asociacion();
create constraint trigger verificar_asociacion after update of id_alumno on public.intento
  deferrable initially deferred for each row execute function app_private.verificar_asociacion();
create constraint trigger verificar_asociacion after update of id_alumno on public.lesion
  deferrable initially deferred for each row execute function app_private.verificar_asociacion();

-- Borrado: solo admin borra con dependientes (en cascada). Excluye se_asocia_a y usuario, como deps() en la app.
create function app_private.impedir_borrado_con_dependientes() returns trigger
language plpgsql security definer set search_path = '' as $$
declare v text;
begin
  if pg_trigger_depth() > 1 or app_private.es_admin() then return old; end if;
  v := case tg_table_name
    when 'alumno' then concat_ws(', ',
      nullif((select count(*) from public.intento where id_alumno = old.id_alumno), 0) || ' intentos',
      nullif((select count(*) from public.lesion  where id_alumno = old.id_alumno), 0) || ' lesiones')
    when 'test' then concat_ws(', ',
      nullif((select count(*) from public.intento where id_test = old.id_test), 0) || ' intentos',
      nullif((select count(*) from public.baremo  where id_test = old.id_test), 0) || ' baremos')
    when 'intento' then
      nullif((select count(*) from public.resultado where id_intento = old.id_intento), 0) || ' resultados'
    when 'baremo' then concat_ws(', ',
      nullif((select count(*) from public.resultado  where id_baremo = old.id_baremo), 0) || ' resultados',
      nullif((select count(*) from public.tramo_base where id_baremo = old.id_baremo), 0) || ' tramos de baremo')
  end;
  if coalesce(v, '') <> '' then
    perform app_private.error('No se puede eliminar: hay registros vinculados (' || v || '). Elimínalos antes; solo el administrador puede borrar en cascada.');
  end if;
  return old;
end $$;
create trigger b_borrado before delete on public.alumno  for each row execute function app_private.impedir_borrado_con_dependientes();
create trigger b_borrado before delete on public.test    for each row execute function app_private.impedir_borrado_con_dependientes();
create trigger b_borrado before delete on public.intento for each row execute function app_private.impedir_borrado_con_dependientes();
create trigger b_borrado before delete on public.baremo  for each row execute function app_private.impedir_borrado_con_dependientes();

-- Número de administradores con bloqueo de sus filas: dos operaciones simultáneas no pueden dejar 0
-- (la segunda espera, vuelve a evaluar las filas bloqueadas y ve el cambio de la primera).
create function app_private.contar_admins_bloqueando() returns bigint
language sql volatile security definer set search_path = '' as $$
  select count(*) from (select 1 from public.usuario where rol = 'admin' for update) s
$$;

-- Usuarios: coherencia rol/alumno, vínculo seguro con la cuenta y último administrador.
-- Vínculo: auth_uid nunca lo envía el cliente. Lo calcula el servidor a partir de una cuenta de Supabase Auth
-- con ese correo Y con el correo verificado (email_confirmed_at). Auth garantiza que el correo es único y
-- solo cambia tras confirmarlo. Solo el admin puede escribir en usuario (RLS); el rol se lee de esta tabla,
-- nunca de los metadatos que el usuario puede editar en su JWT.
create function app_private.cuenta_verificada(p_email text) returns uuid
language sql stable security definer set search_path = '' as $$
  select u.id from auth.users u
  where lower(u.email) = lower(p_email) and u.email_confirmed_at is not null and u.deleted_at is null
  limit 1
$$;

create function app_private.validar_usuario() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  new.email := lower(btrim(new.email));
  if new.rol = 'alumno' and new.id_alumno is null then perform app_private.error('Un usuario con rol Alumno debe estar vinculado a un alumno'); end if;
  if new.rol <> 'alumno' then new.id_alumno := null; end if;
  if tg_op = 'UPDATE' and old.rol = 'admin' and new.rol <> 'admin' and app_private.contar_admins_bloqueando() < 2 then
    perform app_private.error('Debe quedar al menos un administrador');
  end if;
  new.auth_uid := app_private.cuenta_verificada(new.email);
  return new;
end $$;
create trigger b_validar before insert or update on public.usuario for each row execute function app_private.validar_usuario();

create function app_private.proteger_ultimo_admin() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if old.rol = 'admin' and app_private.contar_admins_bloqueando() < 2 then
    perform app_private.error('No se puede eliminar: debe quedar al menos un administrador.');
  end if;
  return old;
end $$;
create trigger b_ultimo_admin before delete on public.usuario for each row execute function app_private.proteger_ultimo_admin();

-- Cuando Auth crea una cuenta, la verifica, le cambia el correo o la borra, se recalcula el vínculo de las fichas
-- afectadas (la ficha con ese correo y la que estuviera vinculada a esa cuenta). Sin auditoría: no lo hace un usuario.
create function app_private.vincular_cuenta() returns trigger
language plpgsql security definer set search_path = '' as $$
declare v_prev text := current_setting('pf.interno', true); v_id uuid; v_email text;
begin
  if tg_op = 'DELETE' then v_id := old.id; v_email := old.email; else v_id := new.id; v_email := new.email; end if;
  perform set_config('pf.interno', 'on', true);
  update public.usuario u set email = u.email           -- dispara validar_usuario, que recalcula auth_uid
  where u.auth_uid = v_id or u.email = lower(v_email);
  perform set_config('pf.interno', coalesce(nullif(v_prev, ''), 'off'), true);
  return null;
end $$;
create trigger pf_vincular_cuenta after insert or update of email, email_confirmed_at, deleted_at on auth.users
  for each row execute function app_private.vincular_cuenta();
-- (Si se borra la cuenta, la FK auth_uid ... on delete set null ya desvincula la ficha.)
grant usage on schema app_private to supabase_auth_admin;   -- el servicio de Auth dispara el trigger
