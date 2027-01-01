//! Pruebas del adaptador contra un servidor HTTP falso (wiremock) que
//! imita al Data API y a Auth. Verifican cabeceras, consultas y el
//! mapeo de respuestas, sin tocar AWS.

use std::time::Duration;

use serde_json::json;
use url::Url;
use wiremock::matchers::{body_partial_json, header, method, path, query_param};
use wiremock::{Mock, MockServer, ResponseTemplate};

use aplicacion::puertos::{ProveedorIdentidad, RepositorioCatalogo, RepositorioEvaluaciones};
use aplicacion::Contexto;
use dominio::evaluacion::RespuestasEnviadas;
use dominio::identidad::{Credenciales, NombrePersona, TokenAcceso};
use dominio::ids::*;
use dominio::{ErrorDominio, ReglaIncumplida};

use crate::{ClienteAmplify, ConfigAmplify};

async fn cliente(servidor: &MockServer) -> ClienteAmplify {
    ClienteAmplify::nuevo(ConfigAmplify {
        backend_url: Url::parse(&format!("{}/", servidor.uri())).unwrap(),
        clave_publica: "hpk_v1.local".into(),
        origen_app: Some("http://localhost:8081".into()),
        tiempo_maximo: Duration::from_secs(5),
    })
    .unwrap()
}

fn ctx() -> Contexto {
    Contexto::con_token(TokenAcceso::parse("jwt-de-ana").unwrap())
}

#[tokio::test]
async fn catalogo_envia_clave_token_y_filtros() {
    let s = MockServer::start().await;
    let tenant = uuid::Uuid::from_u128(7);
    Mock::given(method("GET"))
        .and(path("/rest/cursos"))
        .and(header("apikey", "hpk_v1.local"))
        .and(header("authorization", "Bearer jwt-de-ana"))
        .and(query_param("estado", "eq.publicado"))
        .and(query_param("tenant_id", format!("eq.{tenant}")))
        .and(query_param("busqueda", "wfts(spanish).caída libre"))
        .respond_with(ResponseTemplate::new(200).set_body_json(json!([
            {"id": uuid::Uuid::from_u128(1), "titulo": "Cinemática", "descripcion": "x", "estado": "publicado",
             "categoria": {"nombre": "Física"}}
        ])))
        .expect(1)
        .mount(&s)
        .await;

    let c = cliente(&s).await;
    let b = dominio::catalogo::TerminoBusqueda::parse(Some("caída libre"));
    let cursos = c.cursos_publicados(&ctx(), TenantId(tenant), b.as_ref()).await.unwrap();
    assert_eq!(cursos[0].categoria.as_deref(), Some("Física"));
}

#[tokio::test]
async fn regla_de_la_base_llega_como_error_de_dominio() {
    let s = MockServer::start().await;
    let ev = uuid::Uuid::from_u128(9);
    let p = uuid::Uuid::from_u128(1);
    let o = uuid::Uuid::from_u128(11);
    Mock::given(method("GET"))
        .and(path("/rest/evaluaciones"))
        .respond_with(ResponseTemplate::new(200).set_body_json(json!([{
            "id": ev, "titulo": "Final", "nota_aprobacion": 60.00, "max_intentos": 3, "modulo_id": null,
            "preguntas": [{"id": p, "enunciado": "¿?", "puntaje": "1.00", "orden": 1,
                           "opciones": [{"id": o, "texto": "a", "orden": 1}]}]
        }])))
        .mount(&s)
        .await;
    Mock::given(method("POST"))
        .and(path("/rest/rpc/enviar_intento"))
        .and(body_partial_json(json!({"p_evaluacion": ev})))
        .respond_with(ResponseTemplate::new(400).set_body_json(json!({"code": "P0001", "message": "SIN_INTENTOS"})))
        .mount(&s)
        .await;

    let c = cliente(&s).await;
    let e = c.para_rendir(&ctx(), EvaluacionId(ev)).await.unwrap();
    assert!(e.es_final && e.preguntas[0].puntaje == 1.0, "acepta numeric como número o texto");
    let r = RespuestasEnviadas::validar(&e, vec![(PreguntaId(p), vec![OpcionId(o)])]).unwrap();
    let err = c.enviar(&ctx(), EvaluacionId(ev), &r).await.unwrap_err();
    assert_eq!(err, ErrorDominio::Regla(ReglaIncumplida::SinIntentos));
}

#[tokio::test]
async fn ingreso_toma_la_cookie_y_pide_el_jwt() {
    let s = MockServer::start().await;
    Mock::given(method("POST"))
        .and(path("/auth/sign-in/email"))
        .and(body_partial_json(json!({"email": "ana@cartec.pe"})))
        .respond_with(
            ResponseTemplate::new(200)
                .append_header("set-cookie", "amplifygen3.session_token=; Max-Age=0; Path=/")
                .append_header("set-cookie", "amplifygen3.session_token=ses123.firma; Path=/; HttpOnly")
                .set_body_json(json!({"user": {"id": "u1"}})),
        )
        .mount(&s)
        .await;
    Mock::given(method("GET"))
        .and(path("/auth/token"))
        .and(header("cookie", "amplifygen3.session_token=ses123.firma"))
        .respond_with(ResponseTemplate::new(200).set_body_json(json!({"token": "eyJ.jwt.firmado"})))
        .expect(1)
        .mount(&s)
        .await;

    let c = cliente(&s).await;
    let sesion = c.ingresar(&Credenciales::parse("ana@cartec.pe", "clave-muy-larga").unwrap()).await.unwrap();
    assert_eq!(sesion.sesion.revelar(), "amplifygen3.session_token=ses123.firma");
    assert_eq!(sesion.acceso.revelar(), "eyJ.jwt.firmado");
}

#[tokio::test]
async fn contrasena_mala_es_credencial_invalida() {
    let s = MockServer::start().await;
    Mock::given(method("POST"))
        .and(path("/auth/sign-in/email"))
        .respond_with(ResponseTemplate::new(401).set_body_json(json!({"code": "INVALID_EMAIL_OR_PASSWORD"})))
        .mount(&s)
        .await;
    let c = cliente(&s).await;
    let e = c.ingresar(&Credenciales::parse("ana@cartec.pe", "clave-muy-larga").unwrap()).await.unwrap_err();
    assert_eq!(e, ErrorDominio::CredencialesInvalidas);
}

/// Lo que pasó en preview el 1 ene: Auth rechazó el registro (401) porque
/// la API no tenía la clave pública. No debe verse como "inicia sesión".
#[tokio::test]
async fn registro_rechazado_por_auth_es_falla_de_configuracion() {
    let s = MockServer::start().await;
    Mock::given(method("POST"))
        .and(path("/auth/sign-up/email"))
        .respond_with(ResponseTemplate::new(401).set_body_json(json!({"code": "invalid_credential"})))
        .mount(&s)
        .await;
    let c = cliente(&s).await;
    let e = c
        .registrar(&Credenciales::parse("ana@cartec.pe", "clave-muy-larga").unwrap(), &NombrePersona::parse("Ana Pérez").unwrap())
        .await
        .unwrap_err();
    assert!(matches!(e, ErrorDominio::NoDisponible(_)), "{e:?}");
}

#[tokio::test]
async fn publicar_sin_permiso_devuelve_no_autorizado() {
    let s = MockServer::start().await;
    Mock::given(method("PATCH"))
        .and(path("/rest/cursos"))
        .and(header("prefer", "return=representation"))
        .respond_with(ResponseTemplate::new(200).set_body_json(json!([])))
        .mount(&s)
        .await;
    let c = cliente(&s).await;
    assert_eq!(c.publicar(&ctx(), CursoId(uuid::Uuid::nil())).await.unwrap_err(), ErrorDominio::NoAutorizado);
}
