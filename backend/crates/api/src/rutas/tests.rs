//! Pruebas del adaptador HTTP con un backend falso que siempre "falla".
//! Verifican códigos de estado, formato de error y cabeceras de seguridad.

use std::sync::Arc;

use async_trait::async_trait;
use axum::body::Body;
use axum::http::{Request, StatusCode};
use http_body_util::BodyExt;
use tower::ServiceExt;

use aplicacion::puertos::*;
use aplicacion::{Contexto, Lms};
use dominio::aprendizaje::*;
use dominio::catalogo::*;
use dominio::certificado::*;
use dominio::evaluacion::*;
use dominio::gestion::*;
use dominio::identidad::*;
use dominio::ids::*;
use dominio::institucion::*;
use dominio::reportes::*;
use dominio::{ErrorDominio, Resultado};

struct Caido;
fn caido<T>() -> Resultado<T> {
    Err(ErrorDominio::NoDisponible("detalle-interno-secreto".into()))
}

#[async_trait]
impl ProveedorIdentidad for Caido {
    async fn registrar(&self, _: &Credenciales, _: &NombrePersona) -> Resultado<Sesion> { caido() }
    async fn ingresar(&self, _: &Credenciales) -> Resultado<Sesion> { caido() }
    async fn renovar(&self, _: &TokenSesion) -> Resultado<TokenAcceso> { caido() }
    async fn salir(&self, _: &TokenSesion) -> Resultado<()> { caido() }
}
#[async_trait]
impl RepositorioCatalogo for Caido {
    async fn institucion(&self, _: &Slug) -> Resultado<Institucion> { caido() }
    async fn cursos_publicados(&self, _: &Contexto, _: TenantId, _: Option<&TerminoBusqueda>) -> Resultado<Vec<ResumenCurso>> { caido() }
    async fn estructura(&self, _: &Contexto, _: CursoId) -> Resultado<EstructuraCurso> { caido() }
    async fn vista_personal(&self, _: &Contexto, _: CursoId) -> Resultado<VistaPersonal> { caido() }
    async fn crear_curso(&self, _: &Contexto, _: TenantId, _: &NuevoCurso) -> Resultado<CursoId> { caido() }
    async fn publicar(&self, _: &Contexto, _: CursoId) -> Resultado<()> { caido() }
    async fn estadisticas(&self, _: &Slug) -> Resultado<EstadisticasPublicas> { caido() }
    async fn reporte(&self, _: &Contexto, _: TenantId) -> Resultado<Vec<FilaReporte>> { caido() }
}
#[async_trait]
impl RepositorioAprendizaje for Caido {
    async fn unirse(&self, _: &Contexto, _: &Slug, _: Option<&NombrePersona>) -> Resultado<TenantId> { caido() }
    async fn inscribir(&self, _: &Contexto, _: CursoId) -> Resultado<InscripcionId> { caido() }
    async fn contenido(&self, _: &Contexto, _: LeccionId) -> Resultado<ContenidoLeccion> { caido() }
    async fn completar(&self, _: &Contexto, _: LeccionId) -> Resultado<bool> { caido() }
    async fn mis_cursos(&self, _: &Contexto) -> Resultado<Vec<CursoEnProgreso>> { caido() }
}
#[async_trait]
impl RepositorioEvaluaciones for Caido {
    async fn para_rendir(&self, _: &Contexto, _: EvaluacionId) -> Resultado<EvaluacionParaRendir> { caido() }
    async fn enviar(&self, _: &Contexto, _: EvaluacionId, _: &RespuestasEnviadas) -> Resultado<ResultadoIntento> { caido() }
    async fn verificar(&self, _: &CodigoCertificado) -> Resultado<Option<CertificadoVerificado>> { caido() }
}
#[async_trait]
impl RepositorioGestion for Caido {
    async fn mi_contexto(&self, _: &Contexto, _: &Slug) -> Resultado<MiContexto> { caido() }
    async fn cursos_gestionados(&self, _: &Contexto, _: TenantId) -> Resultado<Vec<CursoGestionado>> { caido() }
    async fn crear_modulo(&self, _: &Contexto, _: CursoId, _: &NuevoModulo) -> Resultado<ModuloId> { caido() }
    async fn eliminar_modulo(&self, _: &Contexto, _: ModuloId) -> Resultado<()> { caido() }
    async fn crear_leccion(&self, _: &Contexto, _: ModuloId, _: &NuevaLeccion) -> Resultado<LeccionId> { caido() }
    async fn eliminar_leccion(&self, _: &Contexto, _: LeccionId) -> Resultado<()> { caido() }
    async fn crear_evaluacion(&self, _: &Contexto, _: CursoId, _: &NuevaEvaluacion) -> Resultado<EvaluacionId> { caido() }
    async fn notas(&self, _: &Contexto, _: CursoId) -> Resultado<Vec<NotaAlumno>> { caido() }
    async fn miembros(&self, _: &Contexto, _: TenantId) -> Resultado<Vec<Miembro>> { caido() }
    async fn asignar_rol(&self, _: &Contexto, _: TenantId, _: &UsuarioId, _: Rol) -> Resultado<()> { caido() }
    async fn quitar_rol(&self, _: &Contexto, _: TenantId, _: &UsuarioId, _: Rol) -> Resultado<()> { caido() }
}
#[async_trait]
impl Notificador for Caido {
    async fn certificado_emitido(&self, _: &CodigoCertificado, _: &str) -> Resultado<()> { Ok(()) }
}

fn app() -> axum::Router {
    let c = Arc::new(Caido);
    let lms = Lms { identidad: c.clone(), catalogo: c.clone(), aprendizaje: c.clone(), evaluaciones: c.clone(), gestion: c.clone(), notificador: c };
    super::router(lms, vec![])
}

async fn llamar(req: Request<Body>) -> (StatusCode, axum::http::HeaderMap, serde_json::Value) {
    let r = app().oneshot(req).await.unwrap();
    let (estado, cabeceras) = (r.status(), r.headers().clone());
    let bytes = r.into_body().collect().await.unwrap().to_bytes();
    (estado, cabeceras, serde_json::from_slice(&bytes).unwrap_or(serde_json::Value::Null))
}

fn get(uri: &str) -> Request<Body> {
    Request::get(uri).body(Body::empty()).unwrap()
}

#[tokio::test]
async fn salud_y_cabeceras_de_seguridad() {
    let (estado, h, cuerpo) = llamar(get("/salud")).await;
    assert_eq!(estado, StatusCode::OK);
    assert_eq!(cuerpo["ok"], true);
    assert_eq!(h["x-content-type-options"], "nosniff");
    assert_eq!(h["cache-control"], "no-store");
}

#[tokio::test]
async fn sin_token_pide_sesion() {
    let (estado, _, cuerpo) = llamar(get("/v1/mi-aprendizaje")).await;
    assert_eq!(estado, StatusCode::UNAUTHORIZED);
    assert_eq!(cuerpo["error"], "SIN_SESION");
}

#[tokio::test]
async fn cabecera_authorization_rara_es_401() {
    let req = Request::get("/v1/mi-aprendizaje").header("authorization", "Basic abc").body(Body::empty()).unwrap();
    let (estado, _, _) = llamar(req).await;
    assert_eq!(estado, StatusCode::UNAUTHORIZED);
}

#[tokio::test]
async fn ids_y_codigos_invalidos_son_400() {
    let (e1, _, c1) = llamar(get("/v1/cursos/no-es-uuid")).await;
    assert_eq!((e1, c1["error"].as_str()), (StatusCode::BAD_REQUEST, Some("VALIDACION")));
    let (e2, _, _) = llamar(get("/v1/certificados/hola")).await;
    assert_eq!(e2, StatusCode::BAD_REQUEST);
}

#[tokio::test]
async fn falla_interna_no_filtra_detalles() {
    let (estado, _, cuerpo) = llamar(get("/v1/instituciones/cartec/estadisticas")).await;
    assert_eq!(estado, StatusCode::SERVICE_UNAVAILABLE);
    assert!(!cuerpo.to_string().contains("detalle-interno-secreto"));
}

#[tokio::test]
async fn campos_desconocidos_se_rechazan() {
    let req = Request::post("/v1/auth/ingreso")
        .header("content-type", "application/json")
        .body(Body::from(r#"{"email":"a@b.pe","contrasena":"x","rol":"admin"}"#))
        .unwrap();
    let (estado, _, _) = llamar(req).await;
    assert!(estado.is_client_error(), "un campo extra como 'rol' no se acepta en silencio");
}

#[tokio::test]
async fn gestion_sin_token_pide_sesion() {
    let (e, _, c) = llamar(get("/v1/instituciones/cartec/panel-docente")).await;
    assert_eq!((e, c["error"].as_str()), (StatusCode::UNAUTHORIZED, Some("SIN_SESION")));
    let req = Request::delete("/v1/lecciones/00000000-0000-0000-0000-000000000001").body(Body::empty()).unwrap();
    let (e, _, _) = llamar(req).await;
    assert_eq!(e, StatusCode::UNAUTHORIZED);
}

#[tokio::test]
async fn evaluacion_invalida_se_rechaza_antes_del_backend() {
    let req = Request::post("/v1/cursos/00000000-0000-0000-0000-000000000001/evaluaciones")
        .header("content-type", "application/json")
        .header("authorization", "Bearer jwt")
        .body(Body::from(r#"{"titulo":"Examen","preguntas":[{"enunciado":"¿2+2?","opciones":[{"texto":"4"},{"texto":"5"}]}]}"#))
        .unwrap();
    let (e, _, c) = llamar(req).await;
    assert_eq!(e, StatusCode::BAD_REQUEST, "sin opción correcta: 400 y el backend (caído) ni se entera");
    assert!(c["mensaje"].as_str().unwrap().contains("correcta"));
}
