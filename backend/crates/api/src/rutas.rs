//! Rutas HTTP. Cada handler hace solo tres cosas:
//!   1. leer la petición (JSON, ruta, token),
//!   2. llamar a UN caso de uso,
//!   3. convertir el resultado en JSON.
//!
//! Ninguna regla de negocio vive aquí.

use std::str::FromStr;

use axum::extract::{DefaultBodyLimit, Path, Query, State};
use axum::http::{header, HeaderMap, HeaderName, HeaderValue, Method, StatusCode};
use axum::response::{IntoResponse, Response};
use axum::routing::{delete, get, post};
use axum::{Json, Router};
use tower_http::cors::{AllowOrigin, CorsLayer};
use tower_http::set_header::SetResponseHeaderLayer;
use tower_http::trace::TraceLayer;

use aplicacion::Lms;
use dominio::identidad::Registro;
use dominio::ErrorDominio;

use crate::dto::*;
use crate::error::RespuestaApi;
use crate::sesion::Ctx;

type Estado = State<Lms>;

/// Convierte el texto de la ruta en un id con tipo (400 si no es UUID).
fn id<T: FromStr<Err = ErrorDominio>>(texto: &str) -> Result<T, ErrorDominio> {
    texto.parse()
}

/// Orígenes permitidos para CORS al correr LOCAL (p. ej. Flutter en
/// localhost). En Lambda el CORS lo pone la Function URL, así que esta
/// variable va vacía y no se duplican cabeceras.
pub fn origenes_cors_desde_entorno() -> Vec<HeaderValue> {
    std::env::var("CORS_ORIGENES")
        .unwrap_or_default()
        .split(',')
        .map(str::trim)
        .filter(|o| o.starts_with("http://") || o.starts_with("https://"))
        .filter_map(|o| HeaderValue::from_str(o).ok())
        .collect()
}

pub fn router(lms: Lms, origenes_cors: Vec<HeaderValue>) -> Router {
    let api = Router::new()
        .route("/salud", get(|| async { Json(serde_json::json!({ "ok": true })) }))
        // Identidad
        .route("/v1/auth/registro", post(registro))
        .route("/v1/auth/ingreso", post(ingreso))
        .route("/v1/auth/renovar", post(renovar))
        .route("/v1/auth/verificacion/reenviar", post(reenviar_verificacion))
        .route("/v1/auth/contrasena/olvide", post(olvide_contrasena))
        .route("/v1/auth/contrasena/restablecer", post(restablecer_contrasena))
        .route("/v1/auth/salir", post(salir))
        .route("/v1/auth/doble-factor", post(segundo_paso))
        .route("/v1/auth/doble-factor/activar", post(activar_doble_factor))
        .route("/v1/auth/doble-factor/confirmar", post(confirmar_doble_factor))
        .route("/v1/auth/doble-factor/respaldo", post(nuevos_codigos_respaldo))
        .route("/v1/auth/doble-factor/qr", post(uri_doble_factor))
        .route("/v1/auth/contrasena/cambiar", post(cambiar_contrasena))
        .route("/v1/auth/sesiones", post(sesiones_abiertas))
        .route("/v1/auth/sesiones/cerrar", post(cerrar_sesion))
        .route("/v1/auth/sesiones/cerrar-otras", post(cerrar_otras_sesiones))
        // Mi perfil y Ajustes (todos los roles)
        .route("/v1/instituciones/{slug}/mi-perfil", get(mi_perfil))
        .route("/v1/mi-perfil", post(guardar_mi_perfil))
        // La foto (ya achicada en la app) puede pasar de 64 KB.
        .route("/v1/mi-perfil/foto", post(guardar_mi_foto).layer(DefaultBodyLimit::max(160 * 1024)))
        .route("/v1/mi-perfil/preferencias", post(guardar_preferencias))
        // Institución
        .route("/v1/instituciones/{slug}/estadisticas", get(estadisticas))
        .route("/v1/instituciones/{slug}/cursos", get(catalogo).post(crear_curso))
        .route("/v1/instituciones/{slug}/cursos/{curso}/inscripcion", post(inscribirme))
        .route("/v1/instituciones/{slug}/reporte", get(reporte))
        .route("/v1/instituciones/{slug}/yo", get(yo))
        .route("/v1/instituciones/{slug}/panel-docente", get(panel_docente))
        .route("/v1/instituciones/{slug}/miembros", get(miembros))
        // /cartec-dashboard (solo admin: lo hace cumplir la base)
        .route("/v1/instituciones/{slug}/autorizados", get(autorizados).post(autorizar))
        .route("/v1/autorizados/{id}", post(editar_autorizado))
        .route("/v1/autorizados/{id}/renovar", post(renovar_acceso))
        .route("/v1/autorizados/{id}/revocar", post(revocar_acceso))
        .route("/v1/autorizados/{id}/restaurar", post(restaurar_acceso))
        .route("/v1/autorizados/{id}/perfil", get(perfil_alumno))
        .route("/v1/instituciones/{slug}/pagos", get(pagos))
        .route("/v1/instituciones/{slug}/planes", get(planes).post(crear_plan))
        .route("/v1/planes/{id}/activo", post(activar_plan))
        .route("/v1/instituciones/{slug}/equipo", post(dar_rol_por_correo))
        .route("/v1/instituciones/{slug}/miembros/{usuario}/roles", post(asignar_rol))
        .route("/v1/instituciones/{slug}/miembros/{usuario}/roles/{rol}", delete(quitar_rol))
        // Cursos y lecciones
        .route("/v1/cursos/{curso}", get(detalle_curso).patch(editar_curso).delete(eliminar_curso))
        .route("/v1/cursos/{curso}/estado", post(estado_curso))
        .route("/v1/cursos/{curso}/restaurar", post(restaurar_curso))
        .route("/v1/cursos/{curso}/deshacer", post(deshacer_curso))
        .route("/v1/cursos/{curso}/definitivo", delete(eliminar_curso_definitivo))
        .route("/v1/instituciones/{slug}/papelera", get(papelera))
        .route("/v1/cursos/{curso}/pedidos-ejercicios", get(pedidos_del_curso).post(crear_pedido))
        .route("/v1/instituciones/{slug}/pedidos-ejercicios", get(pedidos_pendientes))
        .route("/v1/pedidos-ejercicios/{id}/ejercicios", post(guardar_ejercicio_de_pedido))
        // Matrícula por grupos
        .route("/v1/instituciones/{slug}/matricula", get(estructura_matricula))
        .route("/v1/instituciones/{slug}/matricula/modo", post(modo_matricula))
        .route("/v1/instituciones/{slug}/periodos", post(guardar_periodo))
        .route("/v1/instituciones/{slug}/alumnos/buscar", get(buscar_alumnos))
        .route("/v1/instituciones/{slug}/mi-matricula", get(mi_matricula))
        .route("/v1/instituciones/{slug}/calendario", get(calendario))
        .route("/v1/periodos/{id}", delete(eliminar_periodo))
        .route("/v1/periodos/{id}/grupos", post(guardar_grupo))
        .route("/v1/grupos/{id}", delete(eliminar_grupo))
        .route("/v1/grupos/{id}/cursos", post(curso_en_grupo))
        .route("/v1/grupos/{id}/horarios", post(guardar_horario))
        .route("/v1/grupos/{id}/matriculas", post(matricular))
        .route("/v1/horarios/{id}", delete(eliminar_horario))
        .route("/v1/cursos/{curso}/docentes", post(docente_a_cargo))
        .route("/v1/matriculas/{id}/retirar", post(retirar_matricula))
        .route("/v1/matriculas/{id}/trasladar", post(trasladar))
        .route("/v1/alumnos/{id}/cursos", post(asignar_curso_alumno))
        .route("/v1/pedidos-ejercicios/{id}/{accion}", post(cambiar_pedido))
        .route("/v1/cursos/{curso}/publicar", post(publicar_curso))
        .route("/v1/cursos/{curso}/modulos", post(crear_modulo))
        .route("/v1/cursos/{curso}/evaluaciones", post(crear_evaluacion))
        .route("/v1/cursos/{curso}/notas", get(notas))
        .route("/v1/modulos/{modulo}", delete(eliminar_modulo))
        .route("/v1/modulos/{modulo}/lecciones", post(crear_leccion))
        .route("/v1/lecciones/{leccion}", delete(eliminar_leccion))
        .route("/v1/lecciones/{leccion}/contenido", get(contenido))
        .route("/v1/lecciones/{leccion}/completar", post(completar))
        .route("/v1/mi-aprendizaje", get(mi_aprendizaje))
        // Materiales: la API solo firma URL; el archivo va directo a S3.
        .route("/v1/cursos/{curso}/materiales", get(materiales).post(preparar_subida))
        .route("/v1/materiales/{material}", delete(eliminar_material).patch(reubicar_material))
        .route("/v1/materiales/{material}/partes", post(urls_partes))
        .route("/v1/materiales/{material}/completar", post(completar_subida))
        .route("/v1/materiales/{material}/cancelar", post(cancelar_subida))
        .route("/v1/materiales/{material}/enlace", get(enlace_material))
        // Práctica y Refuerzo
        .route("/v1/cursos/{curso}/ejercicios", get(ejercicios_del_curso).post(crear_ejercicio))
        .route("/v1/ejercicios/{id}/variantes", post(crear_variante))
        .route("/v1/ejercicios/{id}/variantes/generar", post(generar_variantes))
        .route("/v1/ejercicios/{id}/publicar", post(publicar_ejercicio))
        .route("/v1/ejercicios/{id}", delete(borrar_ejercicio))
        .route("/v1/ejercicios/{id}/revisar", post(revisar_ejercicio))
        .route("/v1/ejercicios/{id}/a-evaluacion", post(ejercicio_a_evaluacion))
        // Video HLS: sin cabecera de sesión (el reproductor no la manda);
        // los autoriza el pase firmado de /enlace, que vence en 2 h.
        .route("/v1/materiales/{material}/hls.m3u8", get(playlist_hls))
        .route("/v1/materiales/{material}/llave", get(llave_hls))
        .route("/v1/cursos/{curso}/aperturas", get(aperturas_de_curso))
        // Evaluaciones y certificados
        .route("/v1/evaluaciones/{evaluacion}", get(evaluacion))
        .route("/v1/evaluaciones/{evaluacion}/intentos", post(rendir))
        .route("/v1/certificados/{codigo}", get(verificar))
        .with_state(lms)
        // Seguridad básica (OWASP A05)
        .layer(DefaultBodyLimit::max(64 * 1024))
        .layer(SetResponseHeaderLayer::overriding(header::CACHE_CONTROL, HeaderValue::from_static("no-store")))
        .layer(SetResponseHeaderLayer::overriding(header::X_CONTENT_TYPE_OPTIONS, HeaderValue::from_static("nosniff")))
        .layer(SetResponseHeaderLayer::overriding(header::REFERRER_POLICY, HeaderValue::from_static("no-referrer")))
        .layer(SetResponseHeaderLayer::overriding(
            header::STRICT_TRANSPORT_SECURITY,
            HeaderValue::from_static("max-age=63072000; includeSubDomains"),
        ))
        .layer(SetResponseHeaderLayer::overriding(header::X_FRAME_OPTIONS, HeaderValue::from_static("DENY")))
        .layer(SetResponseHeaderLayer::overriding(
            HeaderName::from_static("permissions-policy"),
            HeaderValue::from_static("camera=(), microphone=(), geolocation=(), payment=()"),
        ))
        .layer(SetResponseHeaderLayer::overriding(
            HeaderName::from_static("content-security-policy"),
            HeaderValue::from_static("default-src 'none'; frame-ancestors 'none'"),
        ))
        .layer(TraceLayer::new_for_http());

    if origenes_cors.is_empty() {
        api
    } else {
        api.layer(
            CorsLayer::new()
                .allow_origin(AllowOrigin::list(origenes_cors))
                .allow_methods([Method::GET, Method::POST, Method::PATCH, Method::DELETE])
                .allow_headers([header::AUTHORIZATION, header::CONTENT_TYPE]),
        )
    }
}

// ---------------------------- Identidad -------------------------------

/// IP de quien llama, para el límite de intentos. En Lambda la pone la
/// Function URL en X-Forwarded-For (la primera es la del cliente).
fn ip_cliente(cabeceras: &HeaderMap) -> Option<String> {
    let primera = cabeceras.get("x-forwarded-for")?.to_str().ok()?.split(',').next()?.trim();
    primera.parse::<std::net::IpAddr>().ok().map(|ip| ip.to_string())
}

const INSTITUCION_POR_DEFECTO: &str = "cartec";

/// 201 con la sesión, o 202 cuando hay que verificar el correo antes de
/// entrar (la app muestra "revisa tu correo").
async fn registro(State(lms): Estado, cabeceras: HeaderMap, Json(b): Json<RegistroIn>) -> RespuestaApi<Response> {
    let ip = ip_cliente(&cabeceras);
    Ok(match lms.registrar(&b.institucion, &b.email, &b.contrasena, &b.nombre, ip.as_deref()).await? {
        Registro::ConSesion(s) => (StatusCode::CREATED, Json(SesionOut::from(s))).into_response(),
        Registro::VerificarCorreo => (
            StatusCode::ACCEPTED,
            Json(serde_json::json!({
                "verificar_correo": true,
                // Misma respuesta para correos autorizados y no autorizados.
                "mensaje": "Si la academia registró tu correo, te enviamos un enlace para activar tu cuenta. Ábrelo y luego ingresa.",
            })),
        )
            .into_response(),
    })
}

async fn ingreso(State(lms): Estado, cabeceras: HeaderMap, Json(b): Json<IngresoIn>) -> RespuestaApi<Json<serde_json::Value>> {
    let ip = ip_cliente(&cabeceras);
    Ok(Json(ingreso_out(lms.ingresar(&b.email, &b.contrasena, b.institucion.as_deref(), ip.as_deref()).await?)))
}

async fn segundo_paso(State(lms): Estado, cabeceras: HeaderMap, Json(b): Json<SegundoPasoIn>) -> RespuestaApi<Json<SesionOut>> {
    let ip = ip_cliente(&cabeceras);
    Ok(Json(lms.segundo_paso(&b.desafio, &b.codigo, b.institucion.as_deref(), ip.as_deref()).await?.into()))
}

async fn activar_doble_factor(State(lms): Estado, Json(b): Json<DobleFactorContrasenaIn>) -> RespuestaApi<Json<ActivacionOut>> {
    Ok(Json(lms.activar_doble_factor(&b.sesion, &b.contrasena).await?.into()))
}

async fn confirmar_doble_factor(State(lms): Estado, Json(b): Json<DobleFactorCodigoIn>) -> RespuestaApi<Json<serde_json::Value>> {
    let nueva = lms.confirmar_doble_factor(&b.sesion, &b.codigo).await?;
    Ok(Json(serde_json::json!({ "activo": true, "sesion": nueva.map(SesionOut::from) })))
}

async fn uri_doble_factor(State(lms): Estado, Json(b): Json<DobleFactorContrasenaIn>) -> RespuestaApi<Json<ActivacionOut>> {
    Ok(Json(lms.uri_doble_factor(&b.sesion, &b.contrasena).await?.into()))
}

async fn nuevos_codigos_respaldo(State(lms): Estado, Json(b): Json<DobleFactorContrasenaIn>) -> RespuestaApi<Json<serde_json::Value>> {
    Ok(Json(serde_json::json!({ "codigos_respaldo": lms.nuevos_codigos_respaldo(&b.sesion, &b.contrasena).await? })))
}

async fn cambiar_contrasena(State(lms): Estado, Json(b): Json<CambiarContrasenaIn>) -> RespuestaApi<Json<serde_json::Value>> {
    let nueva = lms.cambiar_contrasena(&b.sesion, &b.actual, &b.nueva, b.cerrar_otras).await?;
    Ok(Json(serde_json::json!({ "ok": true, "sesion": nueva.map(SesionOut::from) })))
}

async fn sesiones_abiertas(State(lms): Estado, Json(b): Json<SoloSesionIn>) -> RespuestaApi<Json<Vec<SesionAbiertaOut>>> {
    Ok(Json(lms.sesiones(&b.sesion).await?.into_iter().map(Into::into).collect()))
}

async fn cerrar_sesion(State(lms): Estado, Json(b): Json<CerrarSesionIn>) -> RespuestaApi<StatusCode> {
    lms.cerrar_sesion(&b.sesion, &b.id).await?;
    Ok(StatusCode::NO_CONTENT)
}

async fn cerrar_otras_sesiones(State(lms): Estado, Json(b): Json<SoloSesionIn>) -> RespuestaApi<StatusCode> {
    lms.cerrar_otras_sesiones(&b.sesion).await?;
    Ok(StatusCode::NO_CONTENT)
}

async fn mi_perfil(State(lms): Estado, Ctx(ctx): Ctx, Path(slug): Path<String>) -> RespuestaApi<Json<serde_json::Value>> {
    Ok(Json(lms.mi_perfil(&ctx, &slug).await?))
}

async fn guardar_mi_perfil(State(lms): Estado, Ctx(ctx): Ctx, Json(b): Json<MiPerfilIn>) -> RespuestaApi<StatusCode> {
    lms.guardar_mi_perfil(&ctx, &b.nombre, b.telefono.as_deref()).await?;
    Ok(StatusCode::NO_CONTENT)
}

async fn guardar_mi_foto(State(lms): Estado, Ctx(ctx): Ctx, Json(b): Json<MiFotoIn>) -> RespuestaApi<StatusCode> {
    lms.guardar_mi_foto(&ctx, b.foto.as_deref()).await?;
    Ok(StatusCode::NO_CONTENT)
}

async fn guardar_preferencias(
    State(lms): Estado,
    Ctx(ctx): Ctx,
    Json(b): Json<serde_json::Value>,
) -> RespuestaApi<Json<serde_json::Value>> {
    Ok(Json(lms.guardar_preferencias(&ctx, &b).await?))
}

/// Los pedidos de correo responden IGUAL exista o no la cuenta
/// (OWASP A07: no revelar qué correos están registrados).
fn correo_en_camino(mensaje: &str) -> (StatusCode, Json<serde_json::Value>) {
    (StatusCode::ACCEPTED, Json(serde_json::json!({ "ok": true, "mensaje": mensaje })))
}

async fn reenviar_verificacion(
    State(lms): Estado,
    cabeceras: HeaderMap,
    Json(b): Json<ReenviarIn>,
) -> RespuestaApi<(StatusCode, Json<serde_json::Value>)> {
    let ip = ip_cliente(&cabeceras);
    let slug = b.institucion.as_deref().unwrap_or(INSTITUCION_POR_DEFECTO);
    lms.reenviar_verificacion(slug, &b.email, &b.contrasena, ip.as_deref()).await?;
    Ok(correo_en_camino("Te enviamos un enlace nuevo. Revisa también la carpeta de spam o promociones."))
}

async fn olvide_contrasena(
    State(lms): Estado,
    cabeceras: HeaderMap,
    Json(b): Json<CorreoIn>,
) -> RespuestaApi<(StatusCode, Json<serde_json::Value>)> {
    let ip = ip_cliente(&cabeceras);
    lms.pedir_restablecer(b.institucion.as_deref().unwrap_or(INSTITUCION_POR_DEFECTO), &b.email, ip.as_deref()).await?;
    Ok(correo_en_camino(
        "Si ese correo tiene una cuenta, te enviamos un enlace para elegir una contraseña nueva. Revisa también la carpeta de spam.",
    ))
}

async fn restablecer_contrasena(State(lms): Estado, Json(b): Json<RestablecerIn>) -> RespuestaApi<Json<serde_json::Value>> {
    lms.restablecer(&b.token, &b.contrasena).await?;
    Ok(Json(serde_json::json!({ "ok": true, "mensaje": "Listo, ya tienes tu contraseña nueva. Ingresa con ella." })))
}

async fn renovar(State(lms): Estado, Json(b): Json<SesionIn>) -> RespuestaApi<Json<AccesoOut>> {
    let t = lms.renovar(&b.sesion).await?;
    Ok(Json(AccesoOut { acceso: t.revelar().into(), acceso_expira_en_seg: 14 * 60 }))
}

async fn salir(State(lms): Estado, Json(b): Json<SesionIn>) -> RespuestaApi<StatusCode> {
    lms.salir(&b.sesion).await?;
    Ok(StatusCode::NO_CONTENT)
}

// ---------------------------- Institución -----------------------------

async fn estadisticas(State(lms): Estado, Path(slug): Path<String>) -> RespuestaApi<Json<EstadisticasOut>> {
    Ok(Json(lms.estadisticas(&slug).await?.into()))
}

async fn catalogo(
    State(lms): Estado,
    Ctx(ctx): Ctx,
    Path(slug): Path<String>,
    Query(b): Query<BusquedaIn>,
) -> RespuestaApi<Json<CatalogoOut>> {
    let (inst, cursos) = lms.catalogo(&ctx, &slug, b.q.as_deref()).await?;
    Ok(Json(CatalogoOut { institucion: (&inst).into(), cursos: cursos.iter().map(Into::into).collect() }))
}

async fn crear_curso(
    State(lms): Estado,
    Ctx(ctx): Ctx,
    Path(slug): Path<String>,
    Json(b): Json<NuevoCursoIn>,
) -> RespuestaApi<(StatusCode, Json<IdOut>)> {
    let id = lms.crear_curso(&ctx, &slug, &b.titulo, &b.descripcion, b.categoria_id).await?;
    Ok((StatusCode::CREATED, Json(IdOut { id: id.0 })))
}

async fn inscribirme(State(lms): Estado, Ctx(ctx): Ctx, Path((slug, curso)): Path<(String, String)>) -> RespuestaApi<Json<IdOut>> {
    let i = lms.inscribirme(&ctx, &slug, id(&curso)?).await?;
    Ok(Json(IdOut { id: i.0 }))
}

async fn reporte(State(lms): Estado, Ctx(ctx): Ctx, Path(slug): Path<String>) -> RespuestaApi<Json<Vec<FilaReporteOut>>> {
    Ok(Json(lms.reporte(&ctx, &slug).await?.into_iter().map(Into::into).collect()))
}

// ---------------------------- Cursos ----------------------------------

async fn detalle_curso(State(lms): Estado, Ctx(ctx): Ctx, Path(curso): Path<String>) -> RespuestaApi<Json<DetalleOut>> {
    Ok(Json(lms.detalle_curso(&ctx, id(&curso)?).await?.into()))
}

async fn crear_pedido(
    State(lms): Estado,
    Ctx(ctx): Ctx,
    Path(curso): Path<String>,
    Json(b): Json<PedidoEjerciciosIn>,
) -> RespuestaApi<(StatusCode, Json<IdOut>)> {
    let p = lms.crear_pedido_ejercicios(&ctx, id(&curso)?, b.material_id, b.ejercicio_id, &b.dominio()).await?;
    Ok((StatusCode::CREATED, Json(IdOut { id: p })))
}

async fn pedidos_del_curso(State(lms): Estado, Ctx(ctx): Ctx, Path(curso): Path<String>) -> RespuestaApi<Json<serde_json::Value>> {
    Ok(Json(lms.pedidos_del_curso(&ctx, id(&curso)?).await?))
}

async fn pedidos_pendientes(State(lms): Estado, Ctx(ctx): Ctx, Path(slug): Path<String>) -> RespuestaApi<Json<serde_json::Value>> {
    Ok(Json(lms.pedidos_pendientes(&ctx, &slug).await?))
}

async fn cambiar_pedido(
    State(lms): Estado,
    Ctx(ctx): Ctx,
    Path((pedido, accion)): Path<(String, String)>,
    cuerpo: Option<Json<CambioPedidoIn>>,
) -> RespuestaApi<StatusCode> {
    let b = cuerpo.map(|Json(b)| b).unwrap_or_default();
    let pedido: uuid::Uuid = pedido.parse().map_err(|_| dominio::ErrorDominio::validacion("id inválido"))?;
    lms.cambiar_pedido(&ctx, pedido, &accion, b.resultado.as_deref()).await?;
    Ok(StatusCode::NO_CONTENT)
}

async fn guardar_ejercicio_de_pedido(
    State(lms): Estado,
    Ctx(ctx): Ctx,
    Path(pedido): Path<String>,
    Json(b): Json<EjercicioDePedidoIn>,
) -> RespuestaApi<Json<IdOut>> {
    let pedido: uuid::Uuid = pedido.parse().map_err(|_| dominio::ErrorDominio::validacion("id inválido"))?;
    let x = &b.ejercicio;
    let e = dominio::ejercicios::NuevoEjercicio::parse(&x.enunciado, &x.nivel, &x.opciones, &x.clave, &x.solucion)?;
    Ok(Json(IdOut { id: lms.guardar_ejercicio_de_pedido(&ctx, pedido, b.numero, b.origen_id, &e).await? }))
}

async fn editar_curso(
    State(lms): Estado,
    Ctx(ctx): Ctx,
    Path(curso): Path<String>,
    Json(b): Json<EditarCursoIn>,
) -> RespuestaApi<StatusCode> {
    lms.editar_curso(&ctx, id(&curso)?, &b.titulo, &b.descripcion).await?;
    Ok(StatusCode::NO_CONTENT)
}

async fn estado_curso(
    State(lms): Estado,
    Ctx(ctx): Ctx,
    Path(curso): Path<String>,
    Json(b): Json<EstadoCursoIn>,
) -> RespuestaApi<StatusCode> {
    lms.cambiar_estado_curso(&ctx, id(&curso)?, &b.estado).await?;
    Ok(StatusCode::NO_CONTENT)
}

async fn eliminar_curso(State(lms): Estado, Ctx(ctx): Ctx, Path(curso): Path<String>) -> RespuestaApi<StatusCode> {
    lms.eliminar_curso(&ctx, id(&curso)?).await?;
    Ok(StatusCode::NO_CONTENT)
}

async fn restaurar_curso(State(lms): Estado, Ctx(ctx): Ctx, Path(curso): Path<String>) -> RespuestaApi<StatusCode> {
    lms.restaurar_curso(&ctx, id(&curso)?).await?;
    Ok(StatusCode::NO_CONTENT)
}

async fn deshacer_curso(State(lms): Estado, Ctx(ctx): Ctx, Path(curso): Path<String>) -> RespuestaApi<Json<DeshechoOut>> {
    Ok(Json(DeshechoOut { deshecho: lms.deshacer_cambio_curso(&ctx, id(&curso)?).await? }))
}

async fn eliminar_curso_definitivo(State(lms): Estado, Ctx(ctx): Ctx, Path(curso): Path<String>) -> RespuestaApi<StatusCode> {
    lms.eliminar_curso_definitivo(&ctx, id(&curso)?).await?;
    Ok(StatusCode::NO_CONTENT)
}

async fn papelera(State(lms): Estado, Ctx(ctx): Ctx, Path(slug): Path<String>) -> RespuestaApi<Json<serde_json::Value>> {
    Ok(Json(lms.cursos_en_papelera(&ctx, &slug).await?))
}

async fn publicar_curso(State(lms): Estado, Ctx(ctx): Ctx, Path(curso): Path<String>) -> RespuestaApi<StatusCode> {
    lms.publicar_curso(&ctx, id(&curso)?).await?;
    Ok(StatusCode::NO_CONTENT)
}

async fn contenido(State(lms): Estado, Ctx(ctx): Ctx, Path(leccion): Path<String>) -> RespuestaApi<Json<ContenidoOut>> {
    Ok(Json(lms.contenido_leccion(&ctx, id(&leccion)?).await?.into()))
}

async fn completar(State(lms): Estado, Ctx(ctx): Ctx, Path(leccion): Path<String>) -> RespuestaApi<Json<CompletadaOut>> {
    Ok(Json(CompletadaOut { nueva: lms.completar_leccion(&ctx, id(&leccion)?).await? }))
}

async fn mi_aprendizaje(State(lms): Estado, Ctx(ctx): Ctx) -> RespuestaApi<Json<Vec<MiCursoOut>>> {
    Ok(Json(lms.mi_aprendizaje(&ctx).await?.into_iter().map(Into::into).collect()))
}

// ---------------------------- Evaluaciones ----------------------------

async fn evaluacion(State(lms): Estado, Ctx(ctx): Ctx, Path(ev): Path<String>) -> RespuestaApi<Json<EvaluacionOut>> {
    Ok(Json(lms.evaluacion(&ctx, id(&ev)?).await?.into()))
}

async fn rendir(State(lms): Estado, Ctx(ctx): Ctx, Path(ev): Path<String>, Json(b): Json<IntentoIn>) -> RespuestaApi<Json<ResultadoOut>> {
    if b.respuestas.len() > 500 {
        return Err(ErrorDominio::validacion("demasiadas respuestas").into());
    }
    let crudas = b.respuestas.into_iter().map(|r| (r.pregunta_id, r.opciones)).collect();
    Ok(Json(lms.rendir(&ctx, id(&ev)?, crudas).await?.into()))
}

async fn verificar(State(lms): Estado, Path(codigo): Path<String>) -> RespuestaApi<Json<CertificadoOut>> {
    Ok(Json(lms.verificar_certificado(&codigo).await?.into()))
}

// ---------------------------- Gestión ---------------------------------

async fn yo(State(lms): Estado, Ctx(ctx): Ctx, Path(slug): Path<String>) -> RespuestaApi<Json<ContextoOut>> {
    Ok(Json(lms.mi_contexto(&ctx, &slug).await?.into()))
}

async fn panel_docente(State(lms): Estado, Ctx(ctx): Ctx, Path(slug): Path<String>) -> RespuestaApi<Json<PanelDocenteOut>> {
    Ok(Json(lms.panel_docente(&ctx, &slug).await?.into()))
}

async fn crear_modulo(
    State(lms): Estado,
    Ctx(ctx): Ctx,
    Path(curso): Path<String>,
    Json(b): Json<TituloIn>,
) -> RespuestaApi<(StatusCode, Json<IdOut>)> {
    let m = lms.crear_modulo(&ctx, id(&curso)?, &b.titulo).await?;
    Ok((StatusCode::CREATED, Json(IdOut { id: m.0 })))
}

async fn eliminar_modulo(State(lms): Estado, Ctx(ctx): Ctx, Path(modulo): Path<String>) -> RespuestaApi<StatusCode> {
    lms.eliminar_modulo(&ctx, id(&modulo)?).await?;
    Ok(StatusCode::NO_CONTENT)
}

async fn crear_leccion(
    State(lms): Estado,
    Ctx(ctx): Ctx,
    Path(modulo): Path<String>,
    Json(b): Json<NuevaLeccionIn>,
) -> RespuestaApi<(StatusCode, Json<IdOut>)> {
    let l = lms.crear_leccion(&ctx, id(&modulo)?, &b.titulo, &b.tipo, b.duracion_min, &b.cuerpo, b.url_video.as_deref()).await?;
    Ok((StatusCode::CREATED, Json(IdOut { id: l.0 })))
}

async fn eliminar_leccion(State(lms): Estado, Ctx(ctx): Ctx, Path(leccion): Path<String>) -> RespuestaApi<StatusCode> {
    lms.eliminar_leccion(&ctx, id(&leccion)?).await?;
    Ok(StatusCode::NO_CONTENT)
}

async fn crear_evaluacion(
    State(lms): Estado,
    Ctx(ctx): Ctx,
    Path(curso): Path<String>,
    Json(b): Json<NuevaEvaluacionIn>,
) -> RespuestaApi<(StatusCode, Json<IdOut>)> {
    let preguntas = b.preguntas.into_iter().map(Into::into).collect();
    let e = lms.crear_evaluacion(&ctx, id(&curso)?, &b.titulo, b.modulo_id, b.nota_aprobacion, b.max_intentos, preguntas).await?;
    Ok((StatusCode::CREATED, Json(IdOut { id: e.0 })))
}

async fn notas(State(lms): Estado, Ctx(ctx): Ctx, Path(curso): Path<String>) -> RespuestaApi<Json<Vec<NotaOut>>> {
    Ok(Json(lms.notas_curso(&ctx, id(&curso)?).await?.into_iter().map(Into::into).collect()))
}

// ------------------------------ Acceso --------------------------------

async fn autorizados(State(lms): Estado, Ctx(ctx): Ctx, Path(slug): Path<String>) -> RespuestaApi<Json<Vec<AutorizadoOut>>> {
    Ok(Json(lms.autorizados(&ctx, &slug).await?.into_iter().map(Into::into).collect()))
}

async fn autorizar(
    State(lms): Estado,
    Ctx(ctx): Ctx,
    Path(slug): Path<String>,
    Json(b): Json<AutorizarIn>,
) -> RespuestaApi<(StatusCode, Json<AltaOut>)> {
    let (id, p) = lms.autorizar(&ctx, &slug, &b.email, &b.nombre, &b.periodo()).await?;
    Ok((StatusCode::CREATED, Json(AltaOut { id: id.0, inicio: p.inicio.as_str().into(), vence: p.vence.as_str().into() })))
}

async fn editar_autorizado(
    State(lms): Estado,
    Ctx(ctx): Ctx,
    Path(id): Path<String>,
    Json(b): Json<EditarAutorizadoIn>,
) -> RespuestaApi<StatusCode> {
    lms.editar_autorizado(&ctx, &id, &b.nombre, &b.email).await?;
    Ok(StatusCode::NO_CONTENT)
}

async fn renovar_acceso(
    State(lms): Estado,
    Ctx(ctx): Ctx,
    Path(id): Path<String>,
    Json(b): Json<PeriodoIn>,
) -> RespuestaApi<Json<PeriodoOut>> {
    Ok(Json(lms.renovar_acceso(&ctx, &id, &b.into()).await?.into()))
}

async fn revocar_acceso(State(lms): Estado, Ctx(ctx): Ctx, Path(id): Path<String>, Json(b): Json<MotivoIn>) -> RespuestaApi<StatusCode> {
    lms.revocar_acceso(&ctx, &id, b.motivo.as_deref()).await?;
    Ok(StatusCode::NO_CONTENT)
}

async fn restaurar_acceso(State(lms): Estado, Ctx(ctx): Ctx, Path(id): Path<String>) -> RespuestaApi<StatusCode> {
    lms.restaurar_acceso(&ctx, &id).await?;
    Ok(StatusCode::NO_CONTENT)
}

async fn perfil_alumno(State(lms): Estado, Ctx(ctx): Ctx, Path(id): Path<String>) -> RespuestaApi<Json<PerfilAlumnoOut>> {
    Ok(Json(lms.perfil_alumno(&ctx, &id).await?.into()))
}

async fn pagos(
    State(lms): Estado,
    Ctx(ctx): Ctx,
    Path(slug): Path<String>,
    Query(q): Query<PagosQuery>,
) -> RespuestaApi<Json<Vec<PagoOut>>> {
    Ok(Json(lms.pagos(&ctx, &slug, q.autorizado.as_deref()).await?.into_iter().map(Into::into).collect()))
}

async fn dar_rol_por_correo(
    State(lms): Estado,
    Ctx(ctx): Ctx,
    Path(slug): Path<String>,
    Json(b): Json<RolPorCorreoIn>,
) -> RespuestaApi<StatusCode> {
    lms.dar_rol_por_correo(&ctx, &slug, &b.email, &b.rol).await?;
    Ok(StatusCode::NO_CONTENT)
}

async fn planes(State(lms): Estado, Ctx(ctx): Ctx, Path(slug): Path<String>) -> RespuestaApi<Json<Vec<PlanSuscripcionOut>>> {
    Ok(Json(lms.planes(&ctx, &slug).await?.into_iter().map(Into::into).collect()))
}

async fn crear_plan(
    State(lms): Estado,
    Ctx(ctx): Ctx,
    Path(slug): Path<String>,
    Json(b): Json<NuevoPlanIn>,
) -> RespuestaApi<(StatusCode, Json<IdOut>)> {
    let id = lms.crear_plan(&ctx, &slug, &b.nombre, b.duracion_dias, b.precio_centimos).await?;
    Ok((StatusCode::CREATED, Json(IdOut { id: id.0 })))
}

async fn activar_plan(State(lms): Estado, Ctx(ctx): Ctx, Path(id): Path<String>, Json(b): Json<ActivoIn>) -> RespuestaApi<StatusCode> {
    lms.activar_plan(&ctx, &id, b.activo).await?;
    Ok(StatusCode::NO_CONTENT)
}

async fn miembros(State(lms): Estado, Ctx(ctx): Ctx, Path(slug): Path<String>) -> RespuestaApi<Json<Vec<MiembroOut>>> {
    Ok(Json(lms.miembros(&ctx, &slug).await?.into_iter().map(Into::into).collect()))
}

async fn asignar_rol(
    State(lms): Estado,
    Ctx(ctx): Ctx,
    Path((slug, usuario)): Path<(String, String)>,
    Json(b): Json<RolIn>,
) -> RespuestaApi<StatusCode> {
    lms.asignar_rol(&ctx, &slug, &usuario, &b.rol).await?;
    Ok(StatusCode::NO_CONTENT)
}

async fn quitar_rol(
    State(lms): Estado,
    Ctx(ctx): Ctx,
    Path((slug, usuario, rol)): Path<(String, String, String)>,
) -> RespuestaApi<StatusCode> {
    lms.quitar_rol(&ctx, &slug, &usuario, &rol).await?;
    Ok(StatusCode::NO_CONTENT)
}

async fn materiales(State(lms): Estado, Ctx(ctx): Ctx, Path(curso): Path<String>) -> RespuestaApi<Json<Vec<MaterialOut>>> {
    Ok(Json(lms.materiales_curso(&ctx, id(&curso)?).await?.into_iter().map(Into::into).collect()))
}

async fn reubicar_material(
    State(lms): Estado,
    Ctx(ctx): Ctx,
    Path(material): Path<String>,
    Json(b): Json<ReubicarMaterialIn>,
) -> RespuestaApi<StatusCode> {
    let donde =
        dominio::materiales::UbicacionMaterial::desde(b.modulo_id.map(dominio::ids::ModuloId), b.leccion_id.map(dominio::ids::LeccionId))?;
    lms.reubicar_material(&ctx, id(&material)?, donde, b.seccion.parse()?).await?;
    Ok(StatusCode::NO_CONTENT)
}

async fn preparar_subida(
    State(lms): Estado,
    Ctx(ctx): Ctx,
    Path(curso): Path<String>,
    Json(b): Json<NuevoMaterialIn>,
) -> RespuestaApi<(StatusCode, Json<PlanOut>)> {
    let donde =
        dominio::materiales::UbicacionMaterial::desde(b.modulo_id.map(dominio::ids::ModuloId), b.leccion_id.map(dominio::ids::LeccionId))?;
    let seccion: dominio::materiales::SeccionMaterial = b.seccion.as_deref().unwrap_or("material").parse()?;
    let (mid, plan) =
        lms.preparar_subida(&ctx, id(&curso)?, donde, &b.titulo, &b.nombre_archivo, &b.tipo_mime, b.tamano_bytes, seccion).await?;
    Ok((StatusCode::CREATED, Json(PlanOut::de(mid.0, plan))))
}

async fn urls_partes(
    State(lms): Estado,
    Ctx(ctx): Ctx,
    Path(material): Path<String>,
    Json(b): Json<PartesIn>,
) -> RespuestaApi<Json<Vec<UrlParteOut>>> {
    let urls = lms.urls_de_partes(&ctx, id(&material)?, &b.upload_id, &b.numeros).await?;
    Ok(Json(urls.into_iter().map(|(numero, url)| UrlParteOut { numero, url }).collect()))
}

async fn completar_subida(
    State(lms): Estado,
    Ctx(ctx): Ctx,
    Path(material): Path<String>,
    Json(b): Json<CompletarIn>,
) -> RespuestaApi<Json<EstadoOut>> {
    let partes = b.partes.iter().map(|p| dominio::materiales::ParteSubida::parse(p.numero, &p.etag)).collect::<Result<Vec<_>, _>>()?;
    let estado = lms.completar_subida(&ctx, id(&material)?, b.upload_id.as_deref(), partes).await?;
    Ok(Json(EstadoOut { estado: estado.como_texto() }))
}

async fn cancelar_subida(
    State(lms): Estado,
    Ctx(ctx): Ctx,
    Path(material): Path<String>,
    Json(b): Json<CancelarIn>,
) -> RespuestaApi<StatusCode> {
    lms.cancelar_subida(&ctx, id(&material)?, b.upload_id.as_deref()).await?;
    Ok(StatusCode::NO_CONTENT)
}

fn uuid_de(texto: &str) -> Result<uuid::Uuid, ErrorDominio> {
    texto.parse().map_err(|_| ErrorDominio::NoEncontrado("ejercicio"))
}

async fn ejercicios_del_curso(State(lms): Estado, Ctx(ctx): Ctx, Path(curso): Path<String>) -> RespuestaApi<Json<serde_json::Value>> {
    Ok(Json(lms.ejercicios_del_curso(&ctx, dominio::ids::CursoId(uuid_de(&curso)?)).await?))
}

async fn crear_ejercicio(
    State(lms): Estado,
    Ctx(ctx): Ctx,
    Path(curso): Path<String>,
    Json(b): Json<EjercicioIn>,
) -> RespuestaApi<(StatusCode, Json<serde_json::Value>)> {
    let id = lms.crear_ejercicio(&ctx, dominio::ids::CursoId(uuid_de(&curso)?), b.dominio()?, b.fuente.as_deref()).await?;
    Ok((StatusCode::CREATED, Json(serde_json::json!({ "id": id }))))
}

async fn crear_variante(
    State(lms): Estado,
    Ctx(ctx): Ctx,
    Path(id): Path<String>,
    Json(b): Json<EjercicioIn>,
) -> RespuestaApi<(StatusCode, Json<serde_json::Value>)> {
    let nuevo = lms.crear_variante(&ctx, uuid_de(&id)?, b.dominio()?).await?;
    Ok((StatusCode::CREATED, Json(serde_json::json!({ "id": nuevo }))))
}

async fn generar_variantes(
    State(lms): Estado,
    Ctx(ctx): Ctx,
    Path(id): Path<String>,
    Json(b): Json<GenerarIn>,
) -> RespuestaApi<Json<serde_json::Value>> {
    let ids = lms
        .generar_variantes(&ctx, dominio::ids::CursoId(b.curso), uuid_de(&id)?, &b.grado, b.cantidad, b.nivel.as_deref(), b.con_figura)
        .await?;
    Ok(Json(serde_json::json!({ "creadas": ids })))
}

async fn publicar_ejercicio(
    State(lms): Estado,
    Ctx(ctx): Ctx,
    Path(id): Path<String>,
    Json(b): Json<PublicarIn>,
) -> RespuestaApi<StatusCode> {
    lms.publicar_ejercicio(&ctx, uuid_de(&id)?, b.publicar).await?;
    Ok(StatusCode::NO_CONTENT)
}

async fn borrar_ejercicio(State(lms): Estado, Ctx(ctx): Ctx, Path(id): Path<String>) -> RespuestaApi<StatusCode> {
    lms.borrar_ejercicio(&ctx, uuid_de(&id)?).await?;
    Ok(StatusCode::NO_CONTENT)
}

async fn revisar_ejercicio(
    State(lms): Estado,
    Ctx(ctx): Ctx,
    Path(id): Path<String>,
    Json(b): Json<RevisarIn>,
) -> RespuestaApi<Json<serde_json::Value>> {
    Ok(Json(lms.revisar_ejercicio(&ctx, uuid_de(&id)?, &b.letra).await?))
}

async fn ejercicio_a_evaluacion(
    State(lms): Estado,
    Ctx(ctx): Ctx,
    Path(id): Path<String>,
    Json(b): Json<AEvaluacionIn>,
) -> RespuestaApi<(StatusCode, Json<serde_json::Value>)> {
    let p = lms.ejercicio_a_evaluacion(&ctx, uuid_de(&id)?, dominio::ids::EvaluacionId(b.evaluacion)).await?;
    Ok((StatusCode::CREATED, Json(serde_json::json!({ "pregunta": p }))))
}

#[derive(serde::Deserialize)]
struct PaseQuery {
    pase: String,
}

async fn playlist_hls(State(lms): Estado, Path(material): Path<String>, Query(q): Query<PaseQuery>) -> RespuestaApi<Response> {
    let texto = lms.playlist_hls(&material, &q.pase).await?;
    Ok(([(header::CONTENT_TYPE, "application/vnd.apple.mpegurl"), (header::CACHE_CONTROL, "no-store")], texto).into_response())
}

async fn llave_hls(State(lms): Estado, Path(material): Path<String>, Query(q): Query<PaseQuery>) -> RespuestaApi<Response> {
    let llave = lms.llave_hls(&material, &q.pase).await?;
    Ok(([(header::CONTENT_TYPE, "application/octet-stream"), (header::CACHE_CONTROL, "no-store")], llave).into_response())
}

async fn enlace_material(State(lms): Estado, Ctx(ctx): Ctx, Path(material): Path<String>) -> RespuestaApi<Json<EnlaceOut>> {
    Ok(Json(lms.enlace_material(&ctx, id(&material)?).await?.into()))
}

/// Para el docente o admin: quién abrió más materiales del curso.
async fn aperturas_de_curso(
    State(lms): Estado,
    Ctx(ctx): Ctx,
    Path(curso): Path<String>,
    Query(q): Query<DiasQuery>,
) -> RespuestaApi<Json<Vec<AperturasOut>>> {
    let lista = lms.aperturas_de_curso(&ctx, id(&curso)?, q.dias.unwrap_or(7)).await?;
    Ok(Json(lista.into_iter().map(Into::into).collect()))
}

async fn eliminar_material(State(lms): Estado, Ctx(ctx): Ctx, Path(material): Path<String>) -> RespuestaApi<StatusCode> {
    lms.eliminar_material(&ctx, id(&material)?).await?;
    Ok(StatusCode::NO_CONTENT)
}

#[cfg(test)]
mod tests;

// ----------------------------------------------------------------------
// Matrícula por grupos
// ----------------------------------------------------------------------

async fn estructura_matricula(State(lms): Estado, Ctx(ctx): Ctx, Path(slug): Path<String>) -> RespuestaApi<Json<serde_json::Value>> {
    Ok(Json(lms.estructura_matricula(&ctx, &slug).await?))
}

async fn modo_matricula(State(lms): Estado, Ctx(ctx): Ctx, Path(slug): Path<String>, Json(b): Json<UsarIn>) -> RespuestaApi<StatusCode> {
    lms.usar_matricula_por_grupos(&ctx, &slug, b.usar).await?;
    Ok(StatusCode::NO_CONTENT)
}

async fn guardar_periodo(
    State(lms): Estado,
    Ctx(ctx): Ctx,
    Path(slug): Path<String>,
    Json(b): Json<PeriodoMatriculaIn>,
) -> RespuestaApi<Json<IdOut>> {
    let d = aplicacion::matricula::DatosPeriodo { id: b.id, nombre: &b.nombre, inicio: &b.inicio, fin: &b.fin, plan: b.plan_id };
    Ok(Json(IdOut { id: lms.guardar_periodo(&ctx, &slug, d).await? }))
}

async fn eliminar_periodo(State(lms): Estado, Ctx(ctx): Ctx, Path(p): Path<String>) -> RespuestaApi<StatusCode> {
    lms.eliminar_periodo(&ctx, uuid_de(&p)?).await?;
    Ok(StatusCode::NO_CONTENT)
}

async fn guardar_grupo(State(lms): Estado, Ctx(ctx): Ctx, Path(p): Path<String>, Json(b): Json<GrupoIn>) -> RespuestaApi<Json<IdOut>> {
    let d = aplicacion::matricula::DatosGrupo { id: b.id, nombre: &b.nombre, turno: b.turno.as_deref(), cupo: b.cupo };
    Ok(Json(IdOut { id: lms.guardar_grupo(&ctx, uuid_de(&p)?, d).await? }))
}

async fn eliminar_grupo(State(lms): Estado, Ctx(ctx): Ctx, Path(g): Path<String>) -> RespuestaApi<StatusCode> {
    lms.eliminar_grupo(&ctx, uuid_de(&g)?).await?;
    Ok(StatusCode::NO_CONTENT)
}

async fn curso_en_grupo(
    State(lms): Estado,
    Ctx(ctx): Ctx,
    Path(g): Path<String>,
    Json(b): Json<CursoEnGrupoIn>,
) -> RespuestaApi<StatusCode> {
    lms.curso_en_grupo(&ctx, uuid_de(&g)?, b.curso_id, b.poner).await?;
    Ok(StatusCode::NO_CONTENT)
}

async fn guardar_horario(State(lms): Estado, Ctx(ctx): Ctx, Path(g): Path<String>, Json(b): Json<HorarioIn>) -> RespuestaApi<Json<IdOut>> {
    let d = aplicacion::matricula::DatosHorario {
        id: b.id,
        curso: b.curso_id,
        dia: b.dia,
        inicio: &b.inicio,
        fin: &b.fin,
        lugar: b.lugar.as_deref(),
    };
    Ok(Json(IdOut { id: lms.guardar_horario(&ctx, uuid_de(&g)?, d).await? }))
}

async fn eliminar_horario(State(lms): Estado, Ctx(ctx): Ctx, Path(h): Path<String>) -> RespuestaApi<StatusCode> {
    lms.eliminar_horario(&ctx, uuid_de(&h)?).await?;
    Ok(StatusCode::NO_CONTENT)
}

async fn docente_a_cargo(
    State(lms): Estado,
    Ctx(ctx): Ctx,
    Path(c): Path<String>,
    Json(b): Json<DocenteACargoIn>,
) -> RespuestaApi<StatusCode> {
    lms.docente_a_cargo(&ctx, uuid_de(&c)?, b.grupo_id, &b.usuario_id, b.poner).await?;
    Ok(StatusCode::NO_CONTENT)
}

async fn matricular(
    State(lms): Estado,
    Ctx(ctx): Ctx,
    Path(g): Path<String>,
    Json(b): Json<MatricularIn>,
) -> RespuestaApi<(StatusCode, Json<IdOut>)> {
    Ok((StatusCode::CREATED, Json(IdOut { id: lms.matricular(&ctx, uuid_de(&g)?, b.autorizado_id).await? })))
}

async fn retirar_matricula(State(lms): Estado, Ctx(ctx): Ctx, Path(m): Path<String>) -> RespuestaApi<StatusCode> {
    lms.retirar_matricula(&ctx, uuid_de(&m)?).await?;
    Ok(StatusCode::NO_CONTENT)
}

async fn trasladar(State(lms): Estado, Ctx(ctx): Ctx, Path(m): Path<String>, Json(b): Json<TrasladarIn>) -> RespuestaApi<Json<IdOut>> {
    Ok(Json(IdOut { id: lms.trasladar(&ctx, uuid_de(&m)?, b.grupo_id).await? }))
}

async fn asignar_curso_alumno(
    State(lms): Estado,
    Ctx(ctx): Ctx,
    Path(a): Path<String>,
    Json(b): Json<AsignarCursoIn>,
) -> RespuestaApi<StatusCode> {
    lms.asignar_curso_alumno(&ctx, uuid_de(&a)?, b.curso_id, b.periodo_id, b.tipo.as_deref()).await?;
    Ok(StatusCode::NO_CONTENT)
}

async fn buscar_alumnos(
    State(lms): Estado,
    Ctx(ctx): Ctx,
    Path(slug): Path<String>,
    Query(q): Query<BuscarAlumnosQ>,
) -> RespuestaApi<Json<serde_json::Value>> {
    let f = aplicacion::matricula::FiltrosAlumnos {
        texto: q.texto.as_deref(),
        periodo: q.periodo,
        grupo: q.grupo,
        curso: q.curso,
        acceso: q.acceso.as_deref(),
        sin_grupo: q.sin_grupo.unwrap_or(false),
    };
    Ok(Json(lms.buscar_alumnos(&ctx, &slug, f).await?))
}

async fn mi_matricula(State(lms): Estado, Ctx(ctx): Ctx, Path(slug): Path<String>) -> RespuestaApi<Json<serde_json::Value>> {
    Ok(Json(lms.mi_matricula(&ctx, &slug).await?))
}

async fn calendario(
    State(lms): Estado,
    Ctx(ctx): Ctx,
    Path(slug): Path<String>,
    Query(q): Query<CalendarioQ>,
) -> RespuestaApi<Json<serde_json::Value>> {
    Ok(Json(lms.calendario(&ctx, &slug, &q.desde, &q.hasta, q.grupo).await?))
}
