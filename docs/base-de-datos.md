# Base de datos Supabase: estado, decisiones, pruebas y limitaciones

Fecha: 10 de diciembre de 2026. Proyecto Supabase de desarrollo «Pruebas Físicas: Gestión y evaluación» (región eu-west-1).

## Estado actual
- **Supabase:** esquema creado y datos ficticios cargados mediante las 6 migraciones de `supabase/migrations/`, aplicadas en este orden:
  1. `esquema_1_tablas`
  2. `esquema_2_funciones_y_reglas`
  3. `esquema_3_auditoria_rpc_rls_grants`
  4. `datos_demo`
  5. `corrige_borrado_con_dependientes`
  6. `auditoria_before_trigger`
- **Aplicación:** `index.html` **no se ha modificado**. Sigue usando `localStorage` y roles simulados. La conexión con Supabase JS/Auth es la fase siguiente y está pendiente de autorización.
- **Publicación:** no se ha fusionado nada con `main` ni se ha publicado una versión nueva en GitHub Pages.
- **Seguridad del repositorio:** no se guardan contraseñas, `service_role`, claves secretas ni cadenas de conexión. La app solo usará la URL del proyecto y la clave *publishable*, que son públicas por diseño.

## Correspondencia modelo EC ↔ tablas ↔ propiedades JS
| Modelo EC (`modelo_ec.json`) | Tabla | Columnas → propiedad JS actual |
|---|---|---|
| Alumno | `alumno` | id_alumno→id, nombre, apellidos, dni, sexo, fecha_nacimiento→nac, curso, grupo |
| Test | `test` | id_test→id, nombre, unidad_medida→unidad, descripcion→desc |
| Intento | `intento` | id_intento→id, id_alumno→alumno, id_test→test, fecha_realizacion→fecha, num_intento→num, peso_registrado→peso, altura_registrada→altura, estado, observaciones→obs (*) |
| Lesión | `lesion` | id_lesion→id, id_alumno→alumno, nombre, tipo, grado, fecha_inicio→ini, fecha_alta→alta, descripcion→desc, estado |
| Baremo | `baremo` | id_baremo→id, id_test→test, nombre, sexo_referencia→sexo, edad_minima/maxima→emin/emax, altura_minima/maxima→hmin/hmax, peso_minimo/maximo→pmin/pmax, version→ver, fecha_creacion→creado |
| Tramo base | `tramo_base` | id_tramo→id, id_baremo→baremo, marca_minima→marca, nota |
| Resultado | `resultado` | id_resultado→id, id_intento→intento (única), id_baremo→baremo, marca_obtenida→marca, nota_obtenida→nota, observaciones→obs |
| Se asocia a (N:M) | `se_asocia_a` | PK (id_intento, id_lesion) |

(*) `observaciones` en `intento` es una **extensión documentada**: la app ya la usa, pero no figura en el JSON. El JSON original no se ha modificado.

Tablas auxiliares, fuera de las 7 entidades del modelo EC:
- `usuario`: ficha con nombre, correo, rol y alumno vinculado, enlazada con Supabase Auth.
- `auditoria`
- `app_private.contador_intento`: numeración no reutilizable y segura ante operaciones simultáneas.
- `app_private.configuracion`: indicador `modo_demo`.

El esquema `app_private` no se publica en la API.

## Decisiones tomadas (autorizadas)
1. **Sin mejoras funcionales.** Se replican el diseño, los cálculos, los permisos, los roles y las reglas actuales; las validaciones de la app se reproducen en el servidor con los mismos mensajes.
2. **Acceso:** pantalla de inicio de sesión con correo y contraseña, en lugar del selector de rol. Se implementará en la fase 3.
3. **Cuentas:** el administrador crea la ficha en «Usuarios y roles», con un campo nuevo de correo. La cuenta se crea en el panel de Supabase (Authentication › Add user), y la base de datos la vincula por correo **solo si el correo está verificado**.
4. **Restablecer datos de ejemplo:**
   - Solo puede hacerlo el administrador, comprobado en el servidor.
   - Solo funciona con `modo_demo = true` y escribiendo RESTABLECER.
   - No borra cuentas, fichas de técnico o administrador ni la auditoría; solo añade un registro «Restablecimiento».
   - Para desactivarlo con datos reales: `update app_private.configuracion set valor='false' where clave='modo_demo';`
5. **Guardado de intentos:** la función `guardar_intento` guarda el intento y sus lesiones asociadas en una sola transacción.

## Reglas implementadas en el servidor
- **Permisos (RLS por rol).** El rol se lee de `usuario`, a partir del `auth.uid()` del JWT firmado. Nunca se toma de los metadatos editables del usuario.
  - **Alumno:** consulta solo sus datos; comunica y edita sus lesiones (excepto las Recuperadas), sin fecha de alta ni estado Recuperada; no borra.
  - **Técnico deportivo:** gestiona todo salvo usuarios, auditoría e IDs.
  - **Administrador:** todo, incluidos los IDs y el borrado en cascada.
  - **Sin sesión (`anon`):** ningún permiso. Además se retira TRUNCATE, que se salta RLS.
- **Rol `sistema`.** Solo lo obtiene una conexión del propietario (postgres) sin cambio de rol, nunca un cliente de la API. Sin JWT, o con JWT sin ficha, el rol es NULL y no hay privilegios.
- **Integridad:**
  - Claves primarias y foráneas.
  - Restricciones de unicidad: DNI y nombre de test sin distinguir mayúsculas; un resultado por intento; marca única dentro de cada baremo.
  - Comprobaciones de valores y fechas no futuras.
  - Asociación intento–lesión solo del mismo alumno, comprobada al final de la transacción.
  - Borrado con dependientes solo para el administrador.
  - Cambio de ID con propagación automática a las tablas relacionadas y a los contadores.
  - Las secuencias de IDs nunca retroceden.
  - El último administrador está protegido, con bloqueo de filas.
- **Baremación:**
  - El servidor elige el baremo con la misma lógica que `selB`: debe haber exactamente uno aplicable.
  - Calcula la nota con la misma lógica que `calcNota`: tramo con la mayor marca mínima alcanzada.
  - Conserva la nota histórica y rechaza un baremo de otro test.
- **Auditoría:**
  - Se genera en el servidor y los clientes no pueden escribirla.
  - Registra a todos los roles, igual que la app: usuario, rol, fecha y hora, operación, entidad, registro, valores anteriores y nuevos.
  - Al ser un trigger previo a la operación, si esta falla el registro también se deshace.

## Datos ficticios
Son los mismos que en la app:
- 7 alumnos, 6 tests, 12 intentos, 5 lesiones, 3 asociaciones, 10 baremos y 190 tramos.
- 6 resultados con notas 5,5 / 5,5 / 4,5 / 4,5 / 7 / 6,5.
- 6 fichas de usuario con correos `@example.com` y los 5 registros de auditoría de ejemplo.

Los tramos de Cooper y Utah SMBT se generaron con las fórmulas de `index.html`. La suma de verificación MD5 de los 190 tramos coincide entre la base de datos y la app. No se ha añadido ningún baremo, nota ni referencia.

## Pruebas realizadas
Todas se hicieron en SQL, simulando cada rol con JWT y cuentas Auth ficticias temporales, dentro de transacciones deshechas al final (ROLLBACK).

- **Sin sesión o sin ficha:**
  - `anon` no puede leer tablas, vaciarlas ni llamar al restablecimiento.
  - `authenticated` sin JWT, o con JWT sin ficha, tiene rol NULL, `es_admin = false` y no ve ningún dato.
- **Vínculo de cuentas:** un correo sin verificar no se vincula; tras verificarlo, sí. El cliente no puede fijar `auth_uid`, y nadie salvo el administrador puede cambiar roles.
- **Alumno:**
  - Ve solo lo suyo y solo los baremos de sus resultados.
  - Comunica sus lesiones y puede pasarlas a «Pendiente de alta».
  - No puede crear intentos, marcar una lesión como Recuperada, poner fecha de alta, tocar lesiones ajenas o Recuperadas, cambiar notas ni borrar.
- **Técnico deportivo:**
  - No puede cambiar IDs, leer la auditoría ni restablecer.
  - No puede borrar registros con dependientes.
  - La numeración no se reutiliza (nº 2, se borra, el siguiente es nº 3).
  - La nota la calcula el servidor y la nota histórica se conserva.
  - Funcionan todas las validaciones de fechas, valores, tramos, duplicados y asociaciones.
- **Administrador:**
  - Al cambiar el ID 7 → 70 se actualizan las referencias y los contadores, y la siguiente alta recibe el ID 71.
  - El borrado en cascada funciona y se audita como en la app.
  - Se rechaza un baremo de otro test.
  - El último administrador está protegido y la auditoría no es modificable.
- **Restablecimiento:**
  - Rechaza la palabra incorrecta y no funciona con `modo_demo = false`.
  - Recupera los datos de ejemplo y conserva las fichas de técnico y administrador, su vínculo con la cuenta y la auditoría.
  - Las secuencias no retroceden.
- **Revisión de Supabase:**
  - Seguridad: solo avisos intencionados (tablas privadas sin políticas; funciones de modo demostración y restablecimiento) y uno sobre `public.rls_auto_enable()`, una función que ya existía en el proyecto y no se ha modificado.
  - Rendimiento: sin avisos.

## Correcciones detectadas por las pruebas
- **Migración 5:** el control de borrado con dependientes usaba un `CASE` con columnas inexistentes en algunas tablas, y todos los borrados fallaban.
- **Migración 6:** la auditoría registraba cambios en cascada que la app no registra. Se pasó a un trigger previo a la operación.

## Limitaciones pendientes
- **No probado todavía:**
  - el inicio de sesión real a través de la API de Supabase (solo se simuló en SQL);
  - el trigger lanzado por el propio servicio de Auth (simulado como postgres);
  - dos operaciones simultáneas sobre el último administrador (implementado con bloqueo de filas, no comprobable en una sola sesión);
  - las pruebas de interfaz (responsive, zoom, otro navegador, errores de red).
- **Huecos en los IDs:** las pruebas consumieron números de las secuencias (por ejemplo, el próximo intento será el 22 y el próximo alumno el 72). Es inofensivo y coherente con no reutilizar IDs. Por decisión del usuario no se reajustan.
- **Pasos manuales en el panel Authentication:**
  - Desactivar las altas públicas.
  - Poner como Site URL la de GitHub Pages.
  - Crear las cuentas de demostración con *Auto Confirm User* y los correos de las fichas. Las contraseñas no van al repositorio.
- **Acceso del profesor:** con una cuenta de demostración de permisos limitados (por ejemplo, «Prof. Xoán Varela», técnico deportivo, u opcionalmente una de alumno). La contraseña se entrega en persona.
- **Conector MCP:** aunque se configuró como «solo lectura», permite escribir (ejecuta como `postgres`). Solo se ha escrito con autorización expresa.
- **Fase 3, pendiente de autorización:** adaptar `index.html` a Supabase JS/Auth:
  - Mapear nombres de columnas a propiedades JS en un único sitio.
  - Cargar los datos visibles en `D`.
  - Escribir los cambios en Supabase y mostrar los errores del servidor.
  - Pantalla de inicio de sesión.
  - Actualizar el aviso de persistencia del pie.
  - Después: pruebas completas y fusión con `main` solo con autorización.
