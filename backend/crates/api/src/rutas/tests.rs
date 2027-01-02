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
use dominio::acceso::*;
use dominio::aprendizaje::*;
use dominio::catalogo::*;
use dominio::certificado::*;
use dominio::evaluacion::*;
use dominio::gestion::*;
use dominio::identidad::*;
use dominio::ids::*;
use dominio::institucion::*;
use dominio::materiales::*;
use dominio::reportes::*;
use dominio::{ErrorDominio, Resultado};

struct Caido;
fn caido<T>() -> Resultado<T> {
    Err(ErrorDominio::NoDisponible("detalle-interno-secreto".into()))
}

#[async_trait]
impl ProveedorIdentidad for Caido {
    async fn registrar(&self, _: &Credenciales, _: &NombrePersona) -> Resultado<Registro> {
        caido()
    }
    async fn ingresar(&self, _: &Credenciales) -> Resultado<dominio::identidad::Ingreso> {
        caido()
    }
    async fn segundo_paso(&self, _: &dominio::identidad::TokenDesafio, _: &dominio::identidad::CodigoSegundoPaso) -> Resultado<Sesion> {
        caido()
    }
    async fn activar_doble_factor(&self, _: &TokenSesion, _: &Contrasena) -> Resultado<dominio::identidad::ActivacionDobleFactor> {
        caido()
    }
    async fn confirmar_doble_factor(&self, _: &TokenSesion, _: &dominio::identidad::CodigoSegundoPaso) -> Resultado<Option<Sesion>> {
        caido()
    }
    async fn uri_doble_factor(&self, _: &TokenSesion, _: &Contrasena) -> Resultado<String> {
        caido()
    }
    async fn nuevos_codigos_respaldo(&self, _: &TokenSesion, _: &Contrasena) -> Resultado<Vec<String>> {
        caido()
    }
    async fn reenviar_verificacion(&self, _: &Email) -> Resultado<()> {
        caido()
    }
    async fn pedir_restablecer(&self, _: &Email) -> Resultado<()> {
        caido()
    }
    async fn restablecer(&self, _: &TokenRestablecer, _: &Contrasena) -> Resultado<()> {
        caido()
    }
    async fn renovar(&self, _: &TokenSesion) -> Resultado<TokenAcceso> {
        caido()
    }
    async fn salir(&self, _: &TokenSesion) -> Resultado<()> {
        caido()
    }
}
#[async_trait]
impl aplicacion::puertos::RepositorioCuenta for Caido {
    async fn llamar(&self, _: &Contexto, _: aplicacion::puertos::OpCuenta, _: serde_json::Value) -> Resultado<serde_json::Value> {
        caido()
    }
}
#[async_trait]
impl aplicacion::puertos::RepositorioMatricula for Caido {
    async fn llamar(&self, _: &Contexto, _: aplicacion::puertos::OpMatricula, _: serde_json::Value) -> Resultado<serde_json::Value> {
        caido()
    }
}

#[async_trait]
impl aplicacion::puertos::RepositorioPedidos for Caido {
    async fn crear(
        &self,
        _: &Contexto,
        _: dominio::ids::CursoId,
        _: Option<uuid::Uuid>,
        _: Option<uuid::Uuid>,
        _: &dominio::ejercicios::PedidoEjercicios,
    ) -> Resultado<uuid::Uuid> {
        caido()
    }
    async fn del_curso(&self, _: &Contexto, _: dominio::ids::CursoId) -> Resultado<serde_json::Value> {
        caido()
    }
    async fn pendientes(&self, _: &Contexto, _: dominio::ids::TenantId) -> Resultado<serde_json::Value> {
        caido()
    }
    async fn cambiar(&self, _: &Contexto, _: uuid::Uuid, _: &str, _: Option<&str>) -> Resultado<()> {
        caido()
    }
    async fn guardar(
        &self,
        _: &Contexto,
        _: uuid::Uuid,
        _: u32,
        _: Option<uuid::Uuid>,
        _: &dominio::ejercicios::NuevoEjercicio,
    ) -> Resultado<uuid::Uuid> {
        caido()
    }
}

#[async_trait]
impl aplicacion::puertos::RepositorioCursos for Caido {
    async fn editar(&self, _: &Contexto, _: dominio::ids::CursoId, _: &dominio::catalogo::NuevoCurso) -> Resultado<()> {
        caido()
    }
    async fn cambiar_estado(&self, _: &Contexto, _: dominio::ids::CursoId, _: &str) -> Resultado<()> {
        caido()
    }
    async fn eliminar(&self, _: &Contexto, _: dominio::ids::CursoId) -> Resultado<()> {
        caido()
    }
    async fn restaurar(&self, _: &Contexto, _: dominio::ids::CursoId) -> Resultado<()> {
        caido()
    }
    async fn deshacer(&self, _: &Contexto, _: dominio::ids::CursoId) -> Resultado<String> {
        caido()
    }
    async fn papelera(&self, _: &Contexto, _: dominio::ids::TenantId) -> Resultado<serde_json::Value> {
        caido()
    }
    async fn eliminar_definitivo(&self, _: &Contexto, _: dominio::ids::CursoId) -> Resultado<()> {
        caido()
    }
}

#[async_trait]
impl aplicacion::puertos::RepositorioEjercicios for Caido {
    async fn del_curso(&self, _: &Contexto, _: dominio::ids::CursoId) -> Resultado<serde_json::Value> {
        caido()
    }
    async fn crear(
        &self,
        _: &Contexto,
        _: dominio::ids::CursoId,
        _: &dominio::ejercicios::NuevoEjercicio,
        _: Option<&str>,
    ) -> Resultado<uuid::Uuid> {
        caido()
    }
    async fn crear_variante(&self, _: &Contexto, _: uuid::Uuid, _: &dominio::ejercicios::NuevoEjercicio, _: bool) -> Resultado<uuid::Uuid> {
        caido()
    }
    async fn publicar(&self, _: &Contexto, _: uuid::Uuid, _: bool) -> Resultado<()> {
        caido()
    }
    async fn borrar(&self, _: &Contexto, _: uuid::Uuid) -> Resultado<()> {
        caido()
    }
    async fn revisar(&self, _: &Contexto, _: uuid::Uuid, _: char) -> Resultado<serde_json::Value> {
        caido()
    }
    async fn a_evaluacion(&self, _: &Contexto, _: uuid::Uuid, _: dominio::ids::EvaluacionId) -> Resultado<uuid::Uuid> {
        caido()
    }
    async fn reservar_ia(&self, _: &Contexto, _: uuid::Uuid, _: u8) -> Resultado<u32> {
        caido()
    }
}
#[async_trait]
impl RepositorioAcceso for Caido {
    async fn correo_autorizado(&self, _: &Slug, _: &Email) -> Resultado<bool> {
        caido()
    }
    async fn activar_acceso(&self, _: &Contexto, _: &Slug, _: Option<&NombrePersona>) -> Resultado<EstadoAcceso> {
        caido()
    }
    async fn autorizados(&self, _: &Contexto, _: TenantId) -> Resultado<Vec<Autorizado>> {
        caido()
    }
    async fn autorizar(
        &self,
        _: &Contexto,
        _: TenantId,
        _: &Email,
        _: &NombrePersona,
        _: &Periodo,
    ) -> Resultado<(AutorizadoId, PeriodoDado)> {
        caido()
    }
    async fn renovar(&self, _: &Contexto, _: AutorizadoId, _: &Periodo) -> Resultado<PeriodoDado> {
        caido()
    }
    async fn revocar(&self, _: &Contexto, _: AutorizadoId, _: Option<&str>) -> Resultado<()> {
        caido()
    }
    async fn restaurar(&self, _: &Contexto, _: AutorizadoId) -> Resultado<()> {
        caido()
    }
    async fn editar(&self, _: &Contexto, _: AutorizadoId, _: &NombrePersona, _: &Email) -> Resultado<()> {
        caido()
    }
    async fn pagos(&self, _: &Contexto, _: TenantId, _: Option<AutorizadoId>) -> Resultado<Vec<PagoRegistrado>> {
        caido()
    }
    async fn perfil_alumno(&self, _: &Contexto, _: AutorizadoId) -> Resultado<dominio::acceso::PerfilAlumno> {
        caido()
    }
    async fn planes(&self, _: &Contexto, _: TenantId) -> Resultado<Vec<Plan>> {
        caido()
    }
    async fn crear_plan(&self, _: &Contexto, _: TenantId, _: &NuevoPlan) -> Resultado<PlanId> {
        caido()
    }
    async fn activar_plan(&self, _: &Contexto, _: PlanId, _: bool) -> Resultado<()> {
        caido()
    }
    async fn dar_rol_por_correo(&self, _: &Contexto, _: TenantId, _: &Email, _: Rol) -> Resultado<bool> {
        caido()
    }
    async fn permitir_intento(&self, _: &str, _: u32, _: u32) -> Resultado<bool> {
        caido()
    }
}
#[async_trait]
impl RepositorioCatalogo for Caido {
    async fn institucion(&self, _: &Slug) -> Resultado<Institucion> {
        caido()
    }
    async fn cursos_publicados(&self, _: &Contexto, _: TenantId, _: Option<&TerminoBusqueda>) -> Resultado<Vec<ResumenCurso>> {
        caido()
    }
    async fn estructura(&self, _: &Contexto, _: CursoId) -> Resultado<EstructuraCurso> {
        caido()
    }
    async fn vista_personal(&self, _: &Contexto, _: CursoId) -> Resultado<VistaPersonal> {
        caido()
    }
    async fn crear_curso(&self, _: &Contexto, _: TenantId, _: &NuevoCurso) -> Resultado<CursoId> {
        caido()
    }
    async fn publicar(&self, _: &Contexto, _: CursoId) -> Resultado<()> {
        caido()
    }
    async fn estadisticas(&self, _: &Slug) -> Resultado<EstadisticasPublicas> {
        caido()
    }
    async fn reporte(&self, _: &Contexto, _: TenantId) -> Resultado<Vec<FilaReporte>> {
        caido()
    }
}
#[async_trait]
impl RepositorioAprendizaje for Caido {
    async fn inscribir(&self, _: &Contexto, _: CursoId) -> Resultado<InscripcionId> {
        caido()
    }
    async fn contenido(&self, _: &Contexto, _: LeccionId) -> Resultado<ContenidoLeccion> {
        caido()
    }
    async fn completar(&self, _: &Contexto, _: LeccionId) -> Resultado<bool> {
        caido()
    }
    async fn mis_cursos(&self, _: &Contexto) -> Resultado<Vec<CursoEnProgreso>> {
        caido()
    }
}
#[async_trait]
impl RepositorioEvaluaciones for Caido {
    async fn para_rendir(&self, _: &Contexto, _: EvaluacionId) -> Resultado<EvaluacionParaRendir> {
        caido()
    }
    async fn enviar(&self, _: &Contexto, _: EvaluacionId, _: &RespuestasEnviadas) -> Resultado<ResultadoIntento> {
        caido()
    }
    async fn verificar(&self, _: &CodigoCertificado) -> Resultado<Option<CertificadoVerificado>> {
        caido()
    }
}
#[async_trait]
impl RepositorioGestion for Caido {
    async fn mi_contexto(&self, _: &Contexto, _: &Slug) -> Resultado<MiContexto> {
        caido()
    }
    async fn cursos_gestionados(&self, _: &Contexto, _: TenantId) -> Resultado<Vec<CursoGestionado>> {
        caido()
    }
    async fn crear_modulo(&self, _: &Contexto, _: CursoId, _: &NuevoModulo) -> Resultado<ModuloId> {
        caido()
    }
    async fn eliminar_modulo(&self, _: &Contexto, _: ModuloId) -> Resultado<()> {
        caido()
    }
    async fn crear_leccion(&self, _: &Contexto, _: ModuloId, _: &NuevaLeccion) -> Resultado<LeccionId> {
        caido()
    }
    async fn eliminar_leccion(&self, _: &Contexto, _: LeccionId) -> Resultado<()> {
        caido()
    }
    async fn crear_evaluacion(&self, _: &Contexto, _: CursoId, _: &NuevaEvaluacion) -> Resultado<EvaluacionId> {
        caido()
    }
    async fn notas(&self, _: &Contexto, _: CursoId) -> Resultado<Vec<NotaAlumno>> {
        caido()
    }
    async fn miembros(&self, _: &Contexto, _: TenantId) -> Resultado<Vec<Miembro>> {
        caido()
    }
    async fn asignar_rol(&self, _: &Contexto, _: TenantId, _: &UsuarioId, _: Rol) -> Resultado<()> {
        caido()
    }
    async fn quitar_rol(&self, _: &Contexto, _: TenantId, _: &UsuarioId, _: Rol) -> Resultado<()> {
        caido()
    }
}
#[async_trait]
impl RepositorioMateriales for Caido {
    async fn registrar(&self, _: &Contexto, _: CursoId, _: UbicacionMaterial, _: &NuevoMaterial) -> Resultado<MaterialRegistrado> {
        caido()
    }
    async fn de_curso(&self, _: &Contexto, _: CursoId) -> Resultado<Vec<Material>> {
        caido()
    }
    async fn uno(&self, _: &Contexto, _: MaterialId) -> Resultado<Material> {
        caido()
    }
    async fn marcar_subido(&self, _: &Contexto, _: MaterialId, _: u64, _: &str) -> Resultado<EstadoMaterial> {
        caido()
    }
    async fn reubicar(
        &self,
        _: &Contexto,
        _: MaterialId,
        _: dominio::materiales::UbicacionMaterial,
        _: dominio::materiales::SeccionMaterial,
    ) -> Resultado<()> {
        caido()
    }
    async fn eliminar(&self, _: &Contexto, _: MaterialId) -> Resultado<ClaveObjeto> {
        caido()
    }
    async fn abrir(&self, _: &Contexto, _: MaterialId) -> Resultado<String> {
        caido()
    }
    async fn aperturas(&self, _: &Contexto, _: CursoId, _: u32) -> Resultado<Vec<dominio::materiales::AperturasAlumno>> {
        caido()
    }
}
#[async_trait]
impl Notificador for Caido {
    async fn certificado_emitido(&self, _: &CodigoCertificado, _: &str) -> Resultado<()> {
        Ok(())
    }
}

fn app() -> axum::Router {
    let c = Arc::new(Caido);
    let lms = Lms {
        identidad: c.clone(),
        acceso: c.clone(),
        catalogo: c.clone(),
        aprendizaje: c.clone(),
        evaluaciones: c.clone(),
        gestion: c.clone(),
        materiales: c.clone(),
        almacen: Arc::new(aplicacion::AlmacenNoConfigurado),
        notificador: c.clone(),
        ejercicios: c,
        generador: Arc::new(aplicacion::puertos::GeneradorApagado),
        cursos: Arc::new(Caido),
        pedidos: Arc::new(Caido),
        matricula: Arc::new(Caido),
        cuenta: Arc::new(Caido),
    };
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
    assert_eq!(h["x-frame-options"], "DENY");
    assert!(h["strict-transport-security"].to_str().unwrap().starts_with("max-age="));
    assert!(h.contains_key("permissions-policy"));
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

#[tokio::test]
async fn materiales_validan_antes_de_tocar_la_base() {
    let post = |uri: &str, cuerpo: &str| {
        Request::post(uri)
            .header("content-type", "application/json")
            .header("authorization", "Bearer jwt")
            .body(Body::from(cuerpo.to_owned()))
            .unwrap()
    };
    let curso = "/v1/cursos/00000000-0000-0000-0000-000000000001/materiales";
    // Un .exe se rechaza en la API: la base (caída) ni se entera.
    let (e, _, c) =
        llamar(post(curso, r#"{"titulo":"Programa","nombre_archivo":"a.exe","tipo_mime":"application/x-msdownload","tamano_bytes":10}"#))
            .await;
    assert_eq!((e, c["error"].as_str()), (StatusCode::UNPROCESSABLE_ENTITY, Some("ARCHIVO_NO_PERMITIDO")));
    // Un campo extra (p. ej. la clave de S3) no se acepta.
    let (e, _, _) =
        llamar(post(curso, r#"{"titulo":"Guía","nombre_archivo":"g.pdf","tipo_mime":"application/pdf","tamano_bytes":10,"clave_s3":"x"}"#))
            .await;
    assert!(e.is_client_error());
    // Sin token: 401.
    let (e, _, _) = llamar(get("/v1/materiales/00000000-0000-0000-0000-000000000001/enlace")).await;
    assert_eq!(e, StatusCode::UNAUTHORIZED);
    // ETag con caracteres raros: 400.
    let (e, _, _) = llamar(post(
        "/v1/materiales/00000000-0000-0000-0000-000000000001/completar",
        r#"{"upload_id":"u","partes":[{"numero":1,"etag":"<x>"}]}"#,
    ))
    .await;
    assert_eq!(e, StatusCode::BAD_REQUEST);
}

#[tokio::test]
async fn leccion_con_codigo_iframe_se_rechaza_antes_del_backend() {
    let req = Request::post("/v1/modulos/00000000-0000-0000-0000-000000000001/lecciones")
        .header("content-type", "application/json")
        .header("authorization", "Bearer jwt")
        .body(Body::from(
            r#"{"titulo":"Clase","tipo":"video","url_video":"<iframe src=\"https://www.youtube.com/embed/dQw4w9WgXcQ\"></iframe>"}"#,
        ))
        .unwrap();
    let (e, _, c) = llamar(req).await;
    assert_eq!(e, StatusCode::BAD_REQUEST);
    assert!(c["mensaje"].as_str().unwrap().contains("iframe"));
}

#[tokio::test]
async fn recuperar_con_correo_invalido_es_400_y_no_llama_a_auth() {
    let req = Request::post("/v1/auth/contrasena/olvide")
        .header("content-type", "application/json")
        .body(Body::from(r#"{"email":"no-es-correo"}"#))
        .unwrap();
    let (e, _, c) = llamar(req).await;
    assert_eq!((e, c["error"].as_str()), (StatusCode::BAD_REQUEST, Some("VALIDACION")));
}

#[test]
fn errores_de_cuenta_tienen_su_estado_y_codigo() {
    use axum::response::IntoResponse;
    use dominio::ReglaIncumplida;
    let r = crate::error::ErrorApi::from(ErrorDominio::Regla(ReglaIncumplida::CorreoSinVerificar)).into_response();
    assert_eq!(r.status(), StatusCode::FORBIDDEN);
    let r = crate::error::ErrorApi::from(ErrorDominio::Regla(ReglaIncumplida::CorreoYaRegistrado)).into_response();
    assert_eq!(r.status(), StatusCode::CONFLICT);
    let r = crate::error::ErrorApi::from(ErrorDominio::DemasiadosIntentos).into_response();
    assert_eq!(r.status(), StatusCode::TOO_MANY_REQUESTS);
}

#[tokio::test]
async fn correo_no_autorizado_es_403_con_su_mensaje() {
    use axum::response::IntoResponse;
    let e = dominio::acceso::EstadoAcceso::NoAutorizado.como_error().unwrap();
    let r = crate::error::ErrorApi::from(e).into_response();
    assert_eq!(r.status(), StatusCode::FORBIDDEN);
    let cuerpo: serde_json::Value = serde_json::from_slice(&r.into_body().collect().await.unwrap().to_bytes()).unwrap();
    assert_eq!(cuerpo["error"], "ACCESO_NO_AUTORIZADO");
    assert!(cuerpo["mensaje"].as_str().unwrap().contains("registre este correo"));
}

#[tokio::test]
async fn panel_de_acceso_pide_sesion_y_valida_la_entrada() {
    let (e, _, c) = llamar(get("/v1/instituciones/cartec/autorizados")).await;
    assert_eq!((e, c["error"].as_str()), (StatusCode::UNAUTHORIZED, Some("SIN_SESION")));
    let req = Request::post("/v1/autorizados/no-es-uuid/renovar")
        .header("content-type", "application/json")
        .header("authorization", "Bearer jwt")
        .body(Body::from(r#"{"plan_id":"00000000-0000-0000-0000-000000000001","metodo":"yape"}"#))
        .unwrap();
    let (e, _, _) = llamar(req).await;
    assert_eq!(e, StatusCode::BAD_REQUEST);
    let req = Request::post("/v1/instituciones/cartec/planes")
        .header("content-type", "application/json")
        .header("authorization", "Bearer jwt")
        .body(Body::from(r#"{"nombre":"X","duracion_dias":30,"precio_centimos":5000}"#))
        .unwrap();
    let (e, _, c) = llamar(req).await;
    assert_eq!((e, c["error"].as_str()), (StatusCode::BAD_REQUEST, Some("VALIDACION")), "nombre muy corto, antes de llamar a la base");
}

#[test]
fn ip_del_cliente_sale_de_x_forwarded_for() {
    let mut h = axum::http::HeaderMap::new();
    h.insert("x-forwarded-for", "190.42.1.7, 10.0.0.1".parse().unwrap());
    assert_eq!(super::ip_cliente(&h).as_deref(), Some("190.42.1.7"));
    h.insert("x-forwarded-for", "no-es-ip".parse().unwrap());
    assert_eq!(super::ip_cliente(&h), None);
}
