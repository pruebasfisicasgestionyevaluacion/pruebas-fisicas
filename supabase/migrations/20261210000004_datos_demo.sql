create function app_private.cargar_datos_demo() returns void
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.alumno (id_alumno, nombre, apellidos, dni, sexo, fecha_nacimiento, curso, grupo) values
   (1,'Lucía','Fernández Rey','32145678K','Femenino','2013-03-14','1.º de Secundaria','A'),
   (2,'Mateo','Souto Pérez','76543210B','Masculino','2012-07-02','2.º de Secundaria','B'),
   (3,'Carla','Vázquez Lage','44332211L','Femenino','2011-11-20','3.º de Secundaria','A'),
   (4,'Hugo','Barreiro Díaz','33221144T','Masculino','2011-01-09','3.º de Secundaria','C'),
   (5,'Noa','Pardo Castro','55667788P','Femenino','2013-05-30','1.º de Secundaria','B'),
   (6,'Iker','Lage Mosquera','11223344Z','Masculino','2010-09-17','4.º de Secundaria','A'),
   (7,'Sara','Otero Vila','99887766Q','Femenino','2012-02-25','2.º de Secundaria','A');

  insert into public.test (id_test, nombre, descripcion, unidad_medida) values
   (1,'Test de Cooper','Prueba de resistencia aeróbica consistente en recorrer la máxima distancia posible durante 12 minutos de carrera continua.','metros'),
   (2,'Course Navette','Prueba de resistencia cardiorrespiratoria progresiva consistente en desplazarse entre dos líneas separadas por 20 metros, siguiendo el ritmo marcado por señales sonoras que aumentan progresivamente de frecuencia.','períodos'),
   (3,'Salto horizontal','Prueba de fuerza explosiva del tren inferior consistente en realizar un salto horizontal con los pies juntos desde una línea de salida, intentando alcanzar la máxima distancia posible.','centímetros'),
   (4,'Salto vertical','Prueba de fuerza explosiva del tren inferior consistente en medir la altura alcanzada mediante un salto vertical, siguiendo siempre el mismo protocolo de ejecución.','centímetros'),
   (5,'Lanzamiento frontal de balón medicinal sentado (2 kg)','Prueba de fuerza explosiva del tren superior en la que el alumno, sentado en el suelo con la espalda apoyada contra una pared, el tronco en posición vertical y las piernas extendidas, lanza frontalmente un balón medicinal de 2 kg con ambas manos desde la altura del pecho. Se realizan tres intentos, con dos minutos de descanso entre ellos, y se registra la mayor distancia alcanzada. La medición se realiza desde la posición inicial establecida hasta el primer punto de contacto del balón con el suelo.','metros'),
   (6,'Flexibilidad sit and reach','Flexión de tronco sentado, piernas extendidas, sobre cajón graduado.','centímetros');

  -- num_intento lo asigna el trigger (sale 1 en todos salvo el #8, que es 2: igual que en la app).
  insert into public.intento (id_intento, fecha_realizacion, num_intento, peso_registrado, altura_registrada, observaciones, estado, id_alumno, id_test) values
   (1,'2026-09-22',1,49,1.57,null,'Completado',1,1),
   (2,'2026-09-23',1,49,1.57,null,'Completado',1,5),
   (3,'2026-09-22',1,61.2,1.72,null,'Completado',2,1),
   (4,'2026-09-23',1,61.2,1.72,'Molestia en el tobillo al final; el técnico valida la ejecución','Completado',2,5),
   (5,'2026-09-23',1,61.2,1.72,'Se resiente del tobillo al aterrizar','Interrumpido por lesión',2,3),
   (6,'2026-09-24',1,55,1.65,null,'Completado',3,1),
   (7,'2026-09-24',1,70.4,1.78,'Despega la espalda de la pared: ejecución no válida','Completado',4,5),
   (8,'2026-10-05',1,70.4,1.78,null,'Completado',4,5),
   (9,'2026-10-06',1,44.8,1.51,null,'Completado',5,4),
   (10,'2026-10-06',1,66,1.74,'Abandona por dolor en el hombro','Interrumpido por lesión',6,1),
   (11,'2026-10-07',1,52.3,1.6,'Prueba suspendida','Interrumpido por otros motivos',7,2),
   (12,'2026-10-12',1,55.4,1.66,null,'Completado',3,6);

  insert into public.lesion (id_lesion, nombre, tipo, grado, fecha_inicio, fecha_alta, estado, descripcion, id_alumno) values
   (1,'Esguince de tobillo','Ligamentosa',2,'2026-09-23',null,'En recuperación','Torsión al pisar mal tras el sprint. Reposo y vendaje.',2),
   (2,'Sobrecarga de isquiotibial','Muscular',1,'2026-08-30','2026-09-20','Recuperada','Molestia leve tras un entrenamiento.',4),
   (3,'Tendinitis de hombro','Tendinosa',2,'2026-10-06',null,'Activa','Dolor al elevar el brazo por encima de la cabeza.',6),
   (4,'Fisura de muñeca','Ósea',3,'2026-05-10','2026-07-15','Recuperada','Caída en bicicleta; seis semanas de inmovilización.',1),
   (5,'Cefalea de esfuerzo','Otras: Cefalea por esfuerzo',1,'2026-10-07',null,'Pendiente de alta','Dolor de cabeza tras la prueba.',7);

  insert into public.se_asocia_a (id_intento, id_lesion) values (4,1),(5,1),(10,3);

  insert into public.baremo (id_baremo, nombre, sexo_referencia, edad_minima, edad_maxima, altura_minima, altura_maxima, peso_minimo, peso_maximo, version, fecha_creacion, id_test) values
   (1,'Cooper, chicos 13–14 años [orientativo, escala académica]','Masculino',13,14,0.5,2.5,20,150,'1.0','2026-11-02',1),
   (2,'Cooper, chicas 13–14 años [orientativo, escala académica]','Femenino',13,14,0.5,2.5,20,150,'1.0','2026-11-02',1),
   (3,'Cooper, chicos 15–16 años [orientativo, escala académica]','Masculino',15,16,0.5,2.5,20,150,'1.0','2026-11-02',1),
   (4,'Cooper, chicas 15–16 años [orientativo, escala académica]','Femenino',15,16,0.5,2.5,20,150,'1.0','2026-11-02',1),
   (5,'Cooper, chicos 12 años [EXTRAPOLADO desde 13–14, pendiente de validar]','Masculino',12,12,0.5,2.5,20,150,'1.0','2026-11-02',1),
   (6,'Cooper, chicas 12 años [EXTRAPOLADO desde 13–14, pendiente de validar]','Femenino',12,12,0.5,2.5,20,150,'1.0','2026-11-02',1),
   (7,'Utah SMBT 2 kg, chicos 12–13 años [PROVISIONAL: media ± 2 DT]','Masculino',12,13,0.5,2.5,20,150,'1.0','2026-11-02',5),
   (8,'Utah SMBT 2 kg, chicas 12–13 años [PROVISIONAL: media ± 2 DT]','Femenino',12,13,0.5,2.5,20,150,'1.0','2026-11-02',5),
   (9,'Utah SMBT 2 kg, chicos 14–15 años [PROVISIONAL: media ± 2 DT]','Masculino',14,15,0.5,2.5,20,150,'1.0','2026-11-02',5),
   (10,'Utah SMBT 2 kg, chicas 14–15 años [PROVISIONAL: media ± 2 DT]','Femenino',14,15,0.5,2.5,20,150,'1.0','2026-11-02',5);

  -- 19 tramos por baremo (notas 1 a 10 de 0,5 en 0,5), en el mismo orden que la app → id_tramo 1..190.
  insert into public.tramo_base (id_tramo, id_baremo, marca_minima, nota)
  select row_number() over (order by v.b, u.ord), v.b, u.m, 1 + (u.ord - 1) / 2.0
  from (values
    (1, array[0,2133,2167,2200,2233,2267,2300,2333,2367,2400,2433,2467,2500,2533,2567,2600,2633,2667,2700]::numeric[]),
    (2, array[0,1528,1556,1583,1611,1639,1667,1694,1722,1750,1778,1806,1833,1861,1889,1917,1944,1972,2000]::numeric[]),
    (3, array[0,2233,2267,2300,2333,2367,2400,2433,2467,2500,2533,2567,2600,2633,2667,2700,2733,2767,2800]::numeric[]),
    (4, array[0,1628,1656,1683,1711,1739,1767,1794,1822,1850,1878,1906,1933,1961,1989,2017,2044,2072,2100]::numeric[]),
    (5, array[0,2133,2167,2200,2233,2267,2300,2333,2367,2400,2433,2467,2500,2533,2567,2600,2633,2667,2700]::numeric[]),
    (6, array[0,1528,1556,1583,1611,1639,1667,1694,1722,1750,1778,1806,1833,1861,1889,1917,1944,1972,2000]::numeric[]),
    (7, array[0,3.06,3.21,3.37,3.52,3.68,3.83,3.99,4.14,4.3,4.46,4.61,4.77,4.92,5.08,5.23,5.39,5.54,5.7]::numeric[]),
    (8, array[0,2.51,2.62,2.73,2.84,2.96,3.07,3.18,3.29,3.4,3.51,3.62,3.73,3.84,3.96,4.07,4.18,4.29,4.4]::numeric[]),
    (9, array[0,3.78,3.96,4.13,4.31,4.49,4.67,4.84,5.02,5.2,5.38,5.56,5.73,5.91,6.09,6.27,6.44,6.62,6.8]::numeric[]),
    (10,array[0,2.81,2.92,3.03,3.14,3.26,3.37,3.48,3.59,3.7,3.81,3.92,4.03,4.14,4.26,4.37,4.48,4.59,4.7]::numeric[])
  ) v(b, ms), unnest(v.ms) with ordinality u(m, ord);

  -- Baremo explícito = el que elige selB(); la nota la recalcula el trigger (5,5 / 5,5 / 4,5 / 4,5 / 7 / 6,5).
  insert into public.resultado (id_resultado, id_intento, id_baremo, marca_obtenida, nota_obtenida, observaciones) values
   (1,1,2,1750,1,null),
   (2,2,8,3.5,1,null),
   (3,3,1,2350,1,null),
   (4,4,9,5,1,'Marca válida pese a la molestia final; la valida el técnico'),
   (5,6,2,1850,1,null),
   (6,8,9,5.6,1,null);

  -- Fichas de usuario ficticias (las cuentas se crean en Authentication con estos correos).
  insert into public.usuario (id_usuario, nombre, email, rol, id_alumno) values
   (1,'Lucía Fernández Rey','lucia.fernandez@example.com','alumno',1),
   (2,'Mateo Souto Pérez','mateo.souto@example.com','alumno',2),
   (3,'Carla Vázquez Lage','carla.vazquez@example.com','alumno',3),
   (4,'Dra. Marta Iglesias','marta.iglesias@example.com','personal',null),
   (5,'Prof. Xoán Varela','xoan.varela@example.com','personal',null),
   (6,'Admin. Sistema','admin@example.com','admin',null)
  on conflict do nothing;

  -- Secuencias: nunca retroceden (los ID no se reutilizan).
  perform app_private.ajustar_secuencias();
end $$;
revoke all on function app_private.cargar_datos_demo() from public, anon, authenticated;

-- Carga inicial (sin auditoría automática) + los 5 ejemplos de auditoría de la app.
select set_config('pf.interno', 'on', false);
select app_private.cargar_datos_demo();
insert into public.auditoria (fecha_hora, usuario, rol, operacion, entidad, registro, valores_anteriores, valores_nuevos) values
 ('2026-10-12 09:14 Europe/Madrid','Dra. Marta Iglesias','Técnico deportivo','Creación','Intento','#12',null,to_jsonb('alumno: 3 · test: 6 · num: 1'::text)),
 ('2026-10-08 10:02 Europe/Madrid','Dra. Marta Iglesias','Técnico deportivo','Modificación','Lesión','#5',to_jsonb('estado: Activa'::text),to_jsonb('estado: Pendiente de alta'::text)),
 ('2026-10-07 12:40 Europe/Madrid','Sara Otero Vila','Alumno','Creación','Lesión','#5',null,to_jsonb('nombre: Cefalea de esfuerzo · estado: Activa'::text)),
 ('2026-10-02 17:30 Europe/Madrid','Admin. Sistema','Administrador','Modificación','Baremo','#2',to_jsonb('ver: 1.0'::text),to_jsonb('ver: 1.1'::text)),
 ('2026-09-30 08:55 Europe/Madrid','Admin. Sistema','Administrador','Eliminación','Resultado','#9',to_jsonb('marca: 12,3 · baremo: 3'::text),null);
select set_config('pf.interno', 'off', false);
