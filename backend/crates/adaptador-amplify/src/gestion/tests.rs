//! Pruebas del repositorio de gestión contra un Data API falso.

use std::time::Duration;

use serde_json::json;
use url::Url;
use wiremock::matchers::{body_partial_json, header, method, path, query_param};
use wiremock::{Mock, MockServer, ResponseTemplate};

use aplicacion::puertos::RepositorioGestion;
use aplicacion::Contexto;
use dominio::gestion::{NuevaEvaluacion, PreguntaCruda, Rol, UsuarioId};
use dominio::identidad::TokenAcceso;
use dominio::ids::*;
use dominio::institucion::Slug;
use dominio::{ErrorDominio, ReglaIncumplida};

use crate::{ClienteAmplify, ConfigAmplify};

async fn cliente(s: &MockServer) -> ClienteAmplify {
    ClienteAmplify::nuevo(ConfigAmplify {
        backend_url: Url::parse(&format!("{}/", s.uri())).unwrap(),
        clave_publica: "hpk_v1.local".into(),
        origen_app: None,
        tiempo_maximo: Duration::from_secs(5),
    })
    .unwrap()
}

fn ctx() -> Contexto {
    Contexto::con_token(TokenAcceso::parse("jwt-de-docente").unwrap())
}

#[tokio::test]
async fn contexto_lee_roles_con_el_token_del_usuario() {
    let s = MockServer::start().await;
    Mock::given(method("POST"))
        .and(path("/rest/rpc/mi_contexto"))
        .and(header("authorization", "Bearer jwt-de-docente"))
        .and(body_partial_json(json!({ "p_slug": "cartec" })))
        .respond_with(ResponseTemplate::new(200).set_body_json(json!([
            {"tenant_id": uuid::Uuid::from_u128(1), "institucion": "Academia CARTEC", "nombre": "Ana", "roles": ["docente", "alumno", "nuevo_rol"]}
        ])))
        .expect(1)
        .mount(&s)
        .await;
    let c = cliente(&s).await.mi_contexto(&ctx(), &Slug::parse("cartec").unwrap()).await.unwrap();
    assert_eq!(c.roles, vec![Rol::Alumno, Rol::Docente], "un rol desconocido no rompe nada");
    assert!(c.puede_ensenar());
}

#[tokio::test]
async fn evaluacion_viaja_como_un_solo_rpc_con_sus_claves() {
    let s = MockServer::start().await;
    let curso = uuid::Uuid::from_u128(9);
    Mock::given(method("POST"))
        .and(path("/rest/rpc/crear_evaluacion"))
        .and(body_partial_json(json!({
            "p_curso": curso, "p_modulo": null, "p_max_intentos": 2,
            "p_preguntas": [{"enunciado": "¿2 + 2?", "puntaje": 1.0,
                             "opciones": [{"texto": "4", "correcta": true}, {"texto": "5", "correcta": false}]}]
        })))
        .respond_with(ResponseTemplate::new(200).set_body_json(json!(uuid::Uuid::from_u128(77))))
        .expect(1)
        .mount(&s)
        .await;
    let e = NuevaEvaluacion::parse(
        "Examen final",
        None,
        60.0,
        2,
        vec![PreguntaCruda { enunciado: "¿2 + 2?".into(), puntaje: None, opciones: vec![("4".into(), true), ("5".into(), false)] }],
    )
    .unwrap();
    let id = cliente(&s).await.crear_evaluacion(&ctx(), CursoId(curso), &e).await.unwrap();
    assert_eq!(id, EvaluacionId(uuid::Uuid::from_u128(77)));
}

#[tokio::test]
async fn borrar_algo_que_no_veo_es_no_encontrado() {
    let s = MockServer::start().await;
    Mock::given(method("DELETE"))
        .and(path("/rest/lecciones"))
        .and(query_param("id", format!("eq.{}", uuid::Uuid::from_u128(3))))
        .and(header("prefer", "return=representation"))
        .respond_with(ResponseTemplate::new(200).set_body_json(json!([])))
        .mount(&s)
        .await;
    let r = cliente(&s).await.eliminar_leccion(&ctx(), LeccionId(uuid::Uuid::from_u128(3))).await;
    assert_eq!(r, Err(ErrorDominio::NoEncontrado("lección")));
}

#[tokio::test]
async fn ultimo_admin_llega_como_regla() {
    let s = MockServer::start().await;
    Mock::given(method("POST"))
        .and(path("/rest/rpc/quitar_rol"))
        .respond_with(ResponseTemplate::new(400).set_body_json(json!({"code": "P0001", "message": "ULTIMO_ADMIN"})))
        .mount(&s)
        .await;
    let r = cliente(&s)
        .await
        .quitar_rol(&ctx(), TenantId(uuid::Uuid::nil()), &UsuarioId::parse("admin-1").unwrap(), Rol::Admin)
        .await;
    assert_eq!(r, Err(ErrorDominio::Regla(ReglaIncumplida::UltimoAdmin)));
}

#[tokio::test]
async fn asignar_rol_acepta_respuesta_vacia() {
    let s = MockServer::start().await;
    Mock::given(method("POST"))
        .and(path("/rest/rpc/asignar_rol"))
        .and(body_partial_json(json!({ "p_usuario": "alumno-a", "p_rol": "docente" })))
        .respond_with(ResponseTemplate::new(204))
        .expect(1)
        .mount(&s)
        .await;
    cliente(&s)
        .await
        .asignar_rol(&ctx(), TenantId(uuid::Uuid::nil()), &UsuarioId::parse("alumno-a").unwrap(), Rol::Docente)
        .await
        .unwrap();
}
