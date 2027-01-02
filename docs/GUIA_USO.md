# Guía de uso del aula virtual de CARTEC

Tres tipos de cuenta: **admin** (la academia), **docente** y **alumno**. Cada uno ve solo su parte del menú.

## Doble factor (obligatorio para admin)

Los admins entran con su contraseña **y** un código de 6 dígitos de una app autenticadora gratuita (Google Authenticator, Microsoft Authenticator, 1Password…). Es gratis: no usa SMS ni correos.

**Activarlo**: menú de tu cuenta → **Seguridad (doble factor)**. Si eres admin y no lo tienes, al abrir el Dashboard o Institución te lleva ahí solo.

1. Escribe tu contraseña.
2. Escanea el QR con la app (o escribe la clave que sale debajo).
3. Guarda los **10 códigos de respaldo** fuera del celular (papel o gestor de contraseñas). Se ven una sola vez.
4. Escribe el código que muestra la app. Listo.

Hasta activarlo, la base no te deja administrar (tu rol de docente sí sigue). Docentes y alumnos pueden activarlo si quieren.

**Si pierdes o cambias el celular**

- **Cambié de celular y tengo el viejo**: entra, ve a **Seguridad → Ver el QR para un celular nuevo** y escanéalo en el nuevo.
- **Perdí el celular**: al entrar, en vez del código de la app escribe **uno de tus códigos de respaldo** (cada uno sirve una vez). Ya dentro, en **Seguridad**, escanea el QR en tu celular nuevo y crea códigos de respaldo nuevos.
- **Perdí el celular y los códigos**: ningún admin puede saltarse el doble factor desde la app. Solo tú, como dueño de la cuenta de AWS, desde la consola de Amplify → **Base de datos → Editor de SQL**, entorno **preview**, cambiando el correo:

  ```sql
  delete from auth."twoFactor" where "userId" = (select id from auth."user" where email = 'TU_CORREO');
  update auth."user" set "twoFactorEnabled" = false where email = 'TU_CORREO';
  ```

  Con eso entras solo con la contraseña y lo vuelves a activar. Es un cambio de emergencia en las tablas de Auth: úsalo solo en ese caso.
- **Lo más seguro**: que la academia tenga **dos admins**, cada uno con su doble factor. Así nunca dependes de un solo celular.

## Admin

**Dar acceso a un alumno** (después de que pague):

1. Entra a **Dashboard** (`/cartec-dashboard`).
2. La primera vez, ve a **Planes** y crea uno, por ejemplo "Mensual", 30 días, con su precio.
3. En **Accesos → Nuevo acceso**, escribe el correo con el que la persona creará su cuenta y su nombre. Elige el plan, desde cuándo, el método de pago (Yape, Plin, efectivo, transferencia...) y el número de operación si lo hay.
4. Avísale que ya puede entrar a **Crear cuenta** con ese correo. Le llegará un enlace de "CARTEC Aula Virtual" para verificarlo.

**Código de estudiante**: cada acceso recibe uno al crearlo, por ejemplo `CAR-2027-0001` (las 3 primeras letras de la academia, el año y un número que sube). Lo pone la base y no cambia nunca, ni si corriges el nombre o el correo. Los alumnos que ya estaban recibieron el suyo en el orden en que se registraron.

**Buscar**: el buscador de Accesos encuentra por código (basta una parte, como `0007`), correo o nombre.

**Cada tarjeta de Accesos** muestra su código y su estado: *Vigente*, *Vence en N días* (desde 7 días antes), *Vencido*, *Revocado* o *Empieza pronto*. Desde ahí:

- **Renovar y registrar pago**: suma otro periodo. Si todavía le quedaban días, el nuevo empieza al terminar esos.
- **Perfil**: todo de esa persona en una vista: código, si ya creó su cuenta, sus periodos, sus pagos, sus cursos con el avance y certificados, y cuántas veces abrió materiales en los últimos 30 días.
- **Pagos**: el historial de esa persona.
- **Editar**: corregir nombre o correo (el correo ya no se puede cambiar si la persona creó su cuenta).
- **Revocar**: deja de entrar al instante. El motivo que escribas lo verá al intentar ingresar. **Restaurar** lo revierte.

**Pagos**: todos los pagos registrados y el total.

**Equipo**: escribe un correo y elige *Docente* o *Admin*. Si ya tiene cuenta, el rol es inmediato; si no, lo recibe al crear su cuenta con ese correo. Docentes y admins no necesitan plan. Para quitar un rol: **Institución → Miembros y roles**. Tu propio rol de admin sale con candado: nadie puede quitarse el suyo (lo impide la base, no solo la pantalla) y la academia nunca queda sin admin. Si alguna vez hace falta, otro admin te lo quita.

**Institución**: resultados por curso (inscritos, nota promedio, aprobación, certificados) y la lista de miembros.

## Docente

1. **Enseñar → Nuevo curso**: título, área y descripción. Queda como borrador (los alumnos no lo ven).
2. **Editar**: agrega módulos y, dentro, lecciones de **Texto** o **Video** (pega el enlace de YouTube o Vimeo). **Ver como alumno** muestra cómo se verá.
3. **Evaluaciones**: una por módulo y una final. La final es la que da el certificado. Cada pregunta con sus opciones y la correcta marcada.
4. **Materiales**: guías, separatas o videos propios (PDF, Word, Excel, PowerPoint, imágenes, MP4). Los **PDF** se convierten en imágenes por página y los **MP4** en video cifrado: el alumno nunca recibe el archivo original (tú sí, con **Bajar el original**). Tarda unos minutos después de subir; mientras tanto el alumno ve "Se está preparando". Sube los videos en MP4 normal (H.264): así se preparan en segundos aunque sean largos. Word, PowerPoint y Excel se descargan tal cual: si quieres protegerlos, súbelos como PDF.
5. **Publicar curso** cuando esté listo.
6. **Notas**: avance, intentos y mejor nota de cada alumno. **Copiar como tabla** para pegar en Excel.
7. **Materiales → Quién abrió**: cuántas veces abrió cada alumno los materiales en los últimos 7 días. Si alguien aparece con "Revisar", puede estar descargando todo para repartirlo.

### Mis cursos: editar, archivar, papelera y deshacer (docente)

En cada tarjeta, el botón ⋮ tiene: **Ver como alumno**, **Editar título y
descripción**, **Publicar**, **Pasar a borrador**, **Archivar** y **Enviar a
la papelera**. Después de cada acción sale un aviso con **Deshacer**, que
vuelve el curso a como estaba (funciona aunque recargues la página).
- La papelera no borra nada: el curso deja de verse y se restaura tal cual.
- **Borrar para siempre** (solo admin) se hace desde la Papelera y solo si
  nadie se inscribió nunca, para no perder notas ni certificados.

### Práctica y refuerzo (docente)

En el editor del curso, "Práctica y refuerzo":
- **Nuevo ejercicio**: enunciado, alternativas A–E, clave, nivel, solución
  y de dónde salió (fuente). Queda publicado en "Práctica".
- **Agregar variante**: un ejercicio parecido con datos nuevos. Queda en
  borrador dentro de "Refuerzo (N)"; al pulsar **Aprobar y publicar** los
  alumnos lo ven como 12a, 12b…
- **Generar con IA**: pide grado, cuántas y dificultad. Está apagado hasta
  que la academia lo active; mientras tanto avisa y no crea nada.
- **Solucionario**: cada original y, debajo, sus variantes.

## Alumno

1. Tu correo lo registra la academia cuando pagas. Luego entra a **Crear cuenta** con ese mismo correo y abre el enlace que te llega (revisa spam).
2. **Cursos**: elige uno e inscríbete.
3. **Mi aprendizaje**: tus cursos en curso y terminados. Cada lección tiene **Marcar como completada** y botones para avanzar.
4. Las evaluaciones muestran tu nota al enviar. Al aprobar la final recibes un **certificado** con un código.
5. Cualquiera puede comprobar un certificado en **Certificados** (`/verificar`) con ese código.
6. Los videos, PDF e imágenes se ven dentro del aula y llevan tu nombre y correo encima: son de uso personal.
7. Desde 7 días antes de que venza tu acceso verás un aviso. Al vencer ya no podrás entrar a los cursos, pero tus certificados siguen siendo válidos.

En cada curso, debajo del temario, el alumno tiene "Práctica" y, cuando
el docente publica más, "Refuerzo". Elige una alternativa, pulsa
**Revisar** y ve si acertó y la solución.

## Mensajes que pueden salir al ingresar

| Mensaje | Qué significa | Qué hacer |
|---|---|---|
| Correo o contraseña incorrectos | Alguno de los dos está mal, o el correo no está registrado por la academia | Revisa los datos o usa "¿Olvidaste tu contraseña?" |
| Verifica tu correo | Falta abrir el enlace de verificación | Ábrelo; si no lo tienes, ingresa con tu correo y contraseña y pulsa "Reenviar el enlace" |
| No tienes acceso por ahora | La academia no registró el correo, lo revocó o venció el plan | Pide a la academia que registre o renueve tu acceso |
| Hiciste muchos intentos seguidos | Límite de seguridad | Espera unos minutos |
