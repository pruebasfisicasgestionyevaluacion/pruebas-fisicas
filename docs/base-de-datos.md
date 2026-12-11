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
- **Aplicación (fase 3, en la rama de trabajo):** `index.html` ya lee y escribe en Supabase, con inicio de sesión real. Ha superado las pruebas automáticas contra un servidor simulado. Falta la prueba manual con la base de datos real (lista al final).
- **Cuentas:** las 6 cuentas de demostración existen en Authentication, tienen el correo verificado y están vinculadas a su ficha con el rol correcto (3 alumnos, 2 técnicos, 1 administrador). No hay cuentas sin ficha.
- **Publicación:** no se ha fusionado nada con `main` ni se ha publicado una versión nueva en GitHub Pages.
- **Seguridad del repositorio:** no se guardan contraseñas, `service_role`, claves secretas ni cadenas de conexión. La app solo usará la URL del proyecto y la clave *publishable*, que son públicas por diseño.

## Correspondencia modelo EC ↔ tablas ↔ propiedades JS
| Modelo EC (`modelo_ec.json`) | Tabla | Columnas → propiedad JS actual |
|---|---|---|
| Alumno | `alumno` | id_alumno→id, nombre, apellidos, dni, sexo, fecha_nacimiento→nac, curso, grupo |
| Test | `test` | id_test→id, nombre, unidad_medida→unidad, descripcion→desc, video_url→video (opcional) |
| Intento | `intento` | id_intento→id, id_alumno→alumno, id_test→test, fecha_realizacion→fecha, num_intento→num, peso_registrado→peso, altura_registrada→altura, estado, observaciones→obs (*) |
| Lesión | `lesion` | id_lesion→id, id_alumno→alumno, nombre, tipo, grado, fecha_inicio→ini, fecha_alta→alta, descripcion→desc, estado |
| Baremo | `baremo` | id_baremo→id, id_test→test, nombre, sexo_referencia→sexo, edad_minima/maxima→emin/emax, altura_minima/maxima→hmin/hmax, peso_minimo/maximo→pmin/pmax, version→ver, fecha_creacion→creado |
| Tramo base | `tramo_base` | id_tramo→id, id_baremo→baremo, marca_minima→marca, nota |
| Resultado | `resultado` | id_resultado→id, id_intento→intento (única), id_baremo→baremo, marca_obtenida→marca, nota_obtenida→nota, observaciones→obs |
| Se asocia a (N:M) | `se_asocia_a` | PK (id_intento, id_lesion) |

(*) `observaciones` en `intento` es una **extensión documentada**: la app ya la usa, pero no figura en el JSON. El JSON original solo se ha modificado después para añadir el atributo opcional «Vídeo explicativo» de Test (ver la última sección).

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
  - el inicio de sesión real a través de la API de Supabase desde el navegador (pendiente de la prueba manual);
  - dos operaciones simultáneas sobre el último administrador (implementado con bloqueo de filas, no comprobable en una sola sesión);
  - las pruebas de interfaz con la base de datos real (las automáticas usaron un servidor simulado).
- **Huecos en los IDs:** las pruebas consumieron números de las secuencias (por ejemplo, el próximo intento será el 22 y el próximo alumno el 72). Es inofensivo y coherente con no reutilizar IDs. Por decisión del usuario no se reajustan.
- **Panel Authentication:** las altas públicas están desactivadas y las 6 cuentas de demostración ya están creadas con *Auto Confirm User*. Conviene comprobar que la Site URL es la de GitHub Pages. Las contraseñas no van al repositorio.
- **Acceso del profesor:** con una cuenta de demostración de permisos limitados (por ejemplo, «Prof. Xoán Varela», técnico deportivo, u opcionalmente una de alumno). La contraseña se entrega en persona.
- **Conector MCP:** aunque se configuró como «solo lectura», permite escribir (ejecuta como `postgres`). Solo se ha escrito con autorización expresa.
- **Fase 3:** ver la sección siguiente.

## Fase 3: cliente (`index.html`)
Rama `claude/serene-davinci-srokpb`. No se ha fusionado con `main` ni se ha publicado.

### Qué cambia y qué no
- **Sin cambios:** diseño, CSS, secciones, tablas, formularios, validaciones en el cliente, cálculo de baremo y nota (`selB`, `calcNota`), permisos (`can`, `perm`, `VIS`, `rows`), mensajes, metodología y tema.
- **Datos:**
  - `D` empieza vacío y se rellena desde Supabase al iniciar sesión, solo con lo que la RLS deja ver a cada rol.
  - Se recarga después de cada cambio y al volver a la pestaña.
  - Los datos de ejemplo y el generador de baremos ya no están en el HTML: están en la base de datos (migración 4).
  - `localStorage` solo guarda el tema y la sesión de Supabase. La antigua clave `pf_beta_v3` no se lee, no se migra y no se borra.
- **Correspondencias:** el objeto `M` de `index.html` es el único sitio donde se relaciona cada propiedad JS con su columna (ver la tabla de arriba). La auditoría traduce con él las claves de las columnas, así que «Ver cambios» se muestra como antes.
- **Escrituras:**
  - Intentos: RPC `guardar_intento`, una sola transacción con sus lesiones asociadas. El número de intento lo da el servidor.
  - Resto de entidades: `insert`, `update` o `delete` por clave primaria. Si la base de datos devuelve 0 filas: «El registro ya no existe o no tienes permiso para modificarlo.».
  - Errores del servidor: se muestran en el aviso inferior. Los mensajes de las reglas (P0001) salen tal cual.
  - Fallo de red durante una escritura: se avisa de que **no se puede confirmar** si el cambio se ha guardado y se recargan los datos en cuanto vuelve la conexión.
- **Inicio de sesión:**
  - Pantalla con correo y contraseña.
  - Rol, nombre y alumno vinculado se toman de la ficha `usuario` vinculada a la cuenta. Si la cuenta no tiene ficha, se cierra la sesión con un aviso.
  - La cabecera muestra el rol y el nombre y ofrece «Cerrar sesión» en lugar del selector de roles. Del panel se ha quitado la frase «Cambia de rol arriba para comparar permisos».
- **Usuarios y roles:** campo «Correo electrónico» obligatorio. El correo se muestra bajo el nombre, y aparece la etiqueta «Sin cuenta vinculada» si aún no existe una cuenta verificada con ese correo.
- **Restablecer datos de ejemplo:**
  - Solo se muestra al administrador y en modo demostración.
  - Doble confirmación: un aviso y después escribir RESTABLECER.
  - El servidor vuelve a comprobar el rol, el modo y la palabra.
- **Pie de página:** «Datos guardados en la base de datos (Supabase), compartidos entre dispositivos para los usuarios autorizados.», más «Modo demostración: datos ficticios.» si está activo.
- **Seguridad:**
  - Todo texto que viene de la base de datos se escapa antes de mostrarse. Los campos que antes no se escapaban se han corregido.
  - En los `onclick` solo hay identificadores numéricos.
  - Supabase JS se carga en una versión fijada (2.120.0) con comprobación de integridad (SRI).
  - En el HTML solo están la URL del proyecto y la clave *publishable*.
- **Diferencia visible para el alumno:** en el detalle de un test ya no aparecen los números de intento de otros alumnos, ni los baremos que no usan sus resultados. La RLS no se los envía. En la versión local se veían porque todos los datos estaban en el navegador.

### Pruebas automáticas (servidor simulado, sin tocar Supabase)
Playwright con Chromium y un simulador de las rutas `auth/v1` y `rest/v1` (RLS simplificada por rol). **606 comprobaciones, 0 fallidas:**
- Todas las vistas de administrador, técnico y alumno (secciones, fichas, tests, baremos, detalles y formularios) muestran **el mismo texto que la app original**, salvo:
  - la frase retirada del panel;
  - la columna de usuarios;
  - la diferencia del alumno descrita arriba.
- Inicio de sesión:
  - credenciales incorrectas;
  - campos vacíos;
  - cuenta sin ficha;
  - cierre de sesión y recarga.
- Escrituras con columnas correctamente mapeadas:
  - intento por RPC con lesiones;
  - edición de alumno (grupo normalizado);
  - cambio de ID por el administrador;
  - resultado con nota 5,5;
  - baremo y tramo;
  - usuario con correo (formato y duplicados);
  - borrado en cascada.
- Errores:
  - mensaje del servidor;
  - fallo de red con el aviso «no se puede confirmar»;
  - el botón «Guardar» se reactiva.
- Restablecimiento: palabra incorrecta (no se llama al servidor) y RESTABLECER.
- Técnico:
  - sin usuarios ni auditoría;
  - sin campo ID;
  - borrado con dependientes bloqueado;
  - alta de lesión validada.
- Alumno:
  - solo sus datos;
  - comunica su lesión sin fecha de alta;
  - una lesión Recuperada no se puede editar;
  - no crea intentos.
- Inyección: nombres, DNI, descripciones, observaciones, tipo «Otras», baremos, usuarios y auditoría con `<img onerror>`, `<script>` y comillas. Ningún script se ejecuta y el texto aparece literal.
- Vista móvil en tema oscuro sin desbordamiento, sin errores de JavaScript, y ninguna clave secreta en el HTML.

### Lista de comprobación manual (con la base de datos real)
Descarga `index.html` de la rama `claude/serene-davinci-srokpb` (botón «Download raw file» en GitHub) y ábrelo en el navegador.
1. Sin iniciar sesión no se ve ningún dato. Con una contraseña incorrecta aparece «Correo o contraseña incorrectos.».
2. **Admin** (`admin@example.com`):
   - aparecen Usuarios y roles (con correos) y Auditoría;
   - el pie muestra el botón de restablecer.
3. **Técnico** (`xoan.varela@example.com`):
   - crea un intento de Test de Cooper para Lucía (fecha pasada, 49 kg, 1,57 m) y añade un resultado de 1750 m: la nota debe ser 5,5;
   - no ve Usuarios ni Auditoría.
4. Abre la app en **otro navegador o dispositivo** con otra cuenta de personal (`marta.iglesias@example.com`): el intento nuevo aparece.
5. **Alumno** (`lucia.fernandez@example.com`):
   - solo ve sus datos, incluido el intento nuevo;
   - comunica una lesión;
   - la lesión «Fisura de muñeca» (Recuperada) no se puede editar.
6. **Admin:** la auditoría muestra las operaciones anteriores con usuario y rol reales.
7. Opcional:
   - borrar el intento de prueba como técnico (primero su resultado);
   - o restablecer como admin escribiendo RESTABLECER (conserva cuentas y auditoría).
8. Cerrar sesión vuelve a la pantalla de inicio.

## Vídeo explicativo de cada test (migración `20261211000007`)
- **Modelo E-C:** la entidad Test incorpora el atributo opcional «Vídeo explicativo», añadido en `modelo_ec.json` con autorización.
- **Base de datos:** nueva columna `test.video_url text` que admite nulos. La restricción `test_video_url_https` exige un enlace `https://` sin espacios de hasta 500 caracteres.
- **Almacenamiento:** se guarda solo el enlace (YouTube, Google Drive…). No se suben archivos ni se usa Supabase Storage.
- **Permisos:** no cambian.
  - Todos los usuarios con ficha ven el vídeo (`test_sel`).
  - Solo el administrador y el técnico deportivo pueden añadirlo, cambiarlo o quitarlo (`test_ins` / `test_upd`).
  - La auditoría registra los cambios, porque guarda la fila completa.
- **Datos de ejemplo:** los tests de ejemplo no tienen vídeo; no se inventan enlaces.
- **App:**
  - columna «Vídeo» en la pestaña Tests, con el botón «Ver vídeo» que abre una pestaña nueva (`rel="noopener noreferrer"`), o «Sin vídeo»;
  - campo opcional en el formulario del test, con la misma validación que la base de datos;
  - botón en la página del test dentro de Baremos.
