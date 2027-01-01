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
use dominio::identidad::{Contrasena, Credenciales, Email, NombrePersona, Registro, TokenAcceso, TokenRestablecer};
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
                .set_body_json(json!({"user": {"id": "u1", "name": "Ana Pérez"}})),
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
    let dominio::identidad::Ingreso::Listo(sesion) =
        c.ingresar(&Credenciales::parse("ana@cartec.pe", "clave-muy-larga").unwrap()).await.unwrap()
    else {
        panic!("sin doble factor entra directo")
    };
    assert_eq!(sesion.sesion.revelar(), "amplifygen3.session_token=ses123.firma");
    assert_eq!(sesion.acceso.revelar(), "eyJ.jwt.firmado");
    assert_eq!(sesion.nombre.as_ref().map(|n| n.as_str()), Some("Ana Pérez"));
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

fn ana() -> Credenciales {
    Credenciales::parse("ana@cartec.pe", "clave-muy-larga").unwrap()
}

/// Correo sin verificar: no es "contraseña mala" ni "inicia sesión".
/// Ingresar sin verificar NO manda correo: solo avisa. El reenvío es otro
/// paso, que exige contraseña correcta y correo de la academia.
#[tokio::test]
async fn ingreso_sin_verificar_avisa_sin_mandar_correo() {
    let s = MockServer::start().await;
    Mock::given(method("POST"))
        .and(path("/auth/sign-in/email"))
        .respond_with(ResponseTemplate::new(403).set_body_json(json!({"code": "EMAIL_NOT_VERIFIED", "message": "Email not verified"})))
        .mount(&s)
        .await;
    Mock::given(method("POST"))
        .and(path("/auth/send-verification-email"))
        .and(header("x-amplifygen3-locale", "es"))
        .and(header("origin", "http://localhost:8081"))
        .and(body_partial_json(json!({"email": "ana@cartec.pe", "callbackURL": "http://localhost:8081/ingresar?verificado=1"})))
        .respond_with(ResponseTemplate::new(200).set_body_json(json!({"status": true})))
        .expect(0)
        .mount(&s)
        .await;
    let c = cliente(&s).await;
    assert_eq!(c.ingresar(&ana()).await.unwrap_err(), ErrorDominio::Regla(ReglaIncumplida::CorreoSinVerificar));
    // El enlace sí vuelve a nuestra pantalla de ingreso cuando se pide.
    let otro = MockServer::start().await;
    Mock::given(method("POST"))
        .and(path("/auth/send-verification-email"))
        .and(header("x-amplifygen3-locale", "es"))
        .and(body_partial_json(json!({"email": "ana@cartec.pe", "callbackURL": "http://localhost:8081/ingresar?verificado=1"})))
        .respond_with(ResponseTemplate::new(200).set_body_json(json!({"status": true})))
        .expect(1)
        .mount(&otro)
        .await;
    cliente(&otro).await.reenviar_verificacion(&Email::parse("ana@cartec.pe").unwrap()).await.unwrap();
}

/// Con verificación obligatoria el registro no trae sesión: la cuenta
/// queda creada y Auth ya mandó el enlace (no mandamos otro).
#[tokio::test]
async fn registro_con_verificacion_pide_revisar_el_correo() {
    let s = MockServer::start().await;
    Mock::given(method("POST"))
        .and(path("/auth/sign-up/email"))
        .and(body_partial_json(json!({"name": "Ana Pérez", "callbackURL": "http://localhost:8081/ingresar?verificado=1"})))
        .respond_with(ResponseTemplate::new(200).set_body_json(json!({"token": null, "user": {"id": "u1", "emailVerified": false}})))
        .mount(&s)
        .await;
    Mock::given(method("POST"))
        .and(path("/auth/sign-in/email"))
        .respond_with(ResponseTemplate::new(403).set_body_json(json!({"code": "EMAIL_NOT_VERIFIED"})))
        .mount(&s)
        .await;
    Mock::given(method("POST"))
        .and(path("/auth/send-verification-email"))
        .respond_with(ResponseTemplate::new(200))
        .expect(0)
        .mount(&s)
        .await;
    let c = cliente(&s).await;
    let r = c.registrar(&ana(), &NombrePersona::parse("Ana Pérez").unwrap()).await.unwrap();
    assert!(matches!(r, Registro::VerificarCorreo));
}

#[tokio::test]
async fn registro_sin_verificacion_usa_la_cookie_del_registro() {
    let s = MockServer::start().await;
    Mock::given(method("POST"))
        .and(path("/auth/sign-up/email"))
        .respond_with(ResponseTemplate::new(200).append_header("set-cookie", "amplifygen3.session_token=ses9.f; Path=/; HttpOnly"))
        .mount(&s)
        .await;
    Mock::given(method("GET"))
        .and(path("/auth/token"))
        .respond_with(ResponseTemplate::new(200).set_body_json(json!({"token": "eyJ.a.b"})))
        .mount(&s)
        .await;
    Mock::given(method("POST")).and(path("/auth/sign-in/email")).respond_with(ResponseTemplate::new(500)).expect(0).mount(&s).await;
    let c = cliente(&s).await;
    let Registro::ConSesion(ses) = c.registrar(&ana(), &NombrePersona::parse("Ana Pérez").unwrap()).await.unwrap() else {
        panic!("esperaba sesión")
    };
    assert_eq!(ses.sesion.revelar(), "amplifygen3.session_token=ses9.f");
}

#[tokio::test]
async fn correo_ya_registrado_tiene_su_propio_error() {
    let s = MockServer::start().await;
    Mock::given(method("POST"))
        .and(path("/auth/sign-up/email"))
        .respond_with(ResponseTemplate::new(422).set_body_json(json!({"code": "USER_ALREADY_EXISTS_USE_ANOTHER_EMAIL"})))
        .mount(&s)
        .await;
    let c = cliente(&s).await;
    let e = c.registrar(&ana(), &NombrePersona::parse("Ana Pérez").unwrap()).await.unwrap_err();
    assert_eq!(e, ErrorDominio::Regla(ReglaIncumplida::CorreoYaRegistrado));
}

#[tokio::test]
async fn olvide_mi_contrasena_vuelve_a_nuestra_pagina() {
    let s = MockServer::start().await;
    Mock::given(method("POST"))
        .and(path("/auth/request-password-reset"))
        .and(header("x-amplifygen3-locale", "es"))
        .and(body_partial_json(json!({"email": "ana@cartec.pe", "redirectTo": "http://localhost:8081/restablecer"})))
        .respond_with(ResponseTemplate::new(200).set_body_json(json!({"status": true})))
        .expect(1)
        .mount(&s)
        .await;
    let c = cliente(&s).await;
    c.pedir_restablecer(&Email::parse("ana@cartec.pe").unwrap()).await.unwrap();
}

#[tokio::test]
async fn muchos_pedidos_de_correo_piden_esperar() {
    let s = MockServer::start().await;
    Mock::given(method("POST"))
        .and(path("/auth/send-verification-email"))
        .respond_with(ResponseTemplate::new(429).set_body_json(json!({"code": "over_request_rate_limit"})))
        .mount(&s)
        .await;
    let c = cliente(&s).await;
    assert_eq!(c.reenviar_verificacion(&Email::parse("ana@cartec.pe").unwrap()).await.unwrap_err(), ErrorDominio::DemasiadosIntentos);
}

#[tokio::test]
async fn enlace_vencido_al_restablecer() {
    let s = MockServer::start().await;
    Mock::given(method("POST"))
        .and(path("/auth/reset-password"))
        .and(body_partial_json(json!({"token": "tok123", "newPassword": "una-frase-nueva"})))
        .respond_with(ResponseTemplate::new(400).set_body_json(json!({"code": "INVALID_TOKEN"})))
        .mount(&s)
        .await;
    let c = cliente(&s).await;
    let e = c.restablecer(&TokenRestablecer::parse("tok123").unwrap(), &Contrasena::parse("una-frase-nueva").unwrap()).await.unwrap_err();
    assert_eq!(e, ErrorDominio::Regla(ReglaIncumplida::EnlaceVencido));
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

/// Cuenta con doble factor: Auth responde twoFactorRedirect y la cookie
/// del paso; con el código de la app llega la sesión.
#[tokio::test]
async fn ingreso_con_doble_factor_en_dos_pasos() {
    let s = MockServer::start().await;
    Mock::given(method("POST"))
        .and(path("/auth/sign-in/email"))
        .respond_with(
            ResponseTemplate::new(200)
                .append_header("set-cookie", "amplifygen3.two_factor=paso.firmado; Max-Age=600; Path=/; HttpOnly")
                .set_body_json(json!({"twoFactorRedirect": true, "twoFactorMethods": ["totp"]})),
        )
        .mount(&s)
        .await;
    Mock::given(method("POST"))
        .and(path("/auth/two-factor/verify-totp"))
        .and(header("cookie", "amplifygen3.two_factor=paso.firmado"))
        .and(wiremock::matchers::body_json(json!({"code": "123456"})))
        .respond_with(
            ResponseTemplate::new(200)
                .append_header("set-cookie", "amplifygen3.session_token=ses2fa.firma; Path=/; HttpOnly")
                .set_body_json(json!({"user": {"id": "u1", "name": "Carlos"}})),
        )
        .expect(1)
        .mount(&s)
        .await;
    Mock::given(method("POST"))
        .and(path("/auth/two-factor/verify-backup-code"))
        .respond_with(ResponseTemplate::new(401).set_body_json(json!({"code": "INVALID_BACKUP_CODE"})))
        .mount(&s)
        .await;
    Mock::given(method("GET"))
        .and(path("/auth/token"))
        .and(header("cookie", "amplifygen3.session_token=ses2fa.firma"))
        .respond_with(ResponseTemplate::new(200).set_body_json(json!({"token": "eyJ.jwt.2fa"})))
        .mount(&s)
        .await;

    let c = cliente(&s).await;
    let dominio::identidad::Ingreso::SegundoPaso(desafio) =
        c.ingresar(&Credenciales::parse("carlos@cartec.pe", "clave-muy-larga").unwrap()).await.unwrap()
    else {
        panic!("debía pedir el segundo paso")
    };
    assert_eq!(desafio.revelar(), "amplifygen3.two_factor=paso.firmado");
    let codigo = dominio::identidad::CodigoSegundoPaso::parse("123 456").unwrap();
    let sesion = c.segundo_paso(&desafio, &codigo).await.unwrap();
    assert_eq!(sesion.acceso.revelar(), "eyJ.jwt.2fa");
    assert_eq!(sesion.nombre.as_ref().map(|n| n.as_str()), Some("Carlos"));
    let malo = dominio::identidad::CodigoSegundoPaso::parse("abcd-efgh-ij").unwrap();
    assert_eq!(
        c.segundo_paso(&desafio, &malo).await.unwrap_err(),
        ErrorDominio::Regla(dominio::ReglaIncumplida::CodigoIncorrecto),
        "un código de respaldo malo no abre sesión"
    );
}

#[tokio::test]
async fn activar_doble_factor_devuelve_qr_y_respaldo_y_la_sesion_nueva() {
    let s = MockServer::start().await;
    Mock::given(method("POST"))
        .and(path("/auth/two-factor/enable"))
        .and(header("cookie", "amplifygen3.session_token=vieja.firma"))
        .respond_with(ResponseTemplate::new(200).set_body_json(json!({
            "totpURI": "otpauth://totp/CARTEC:carlos?secret=JBSWY3DP&issuer=CARTEC",
            "backupCodes": ["aaaa-1111", "bbbb-2222"]
        })))
        .mount(&s)
        .await;
    Mock::given(method("POST"))
        .and(path("/auth/two-factor/verify-totp"))
        .and(header("cookie", "amplifygen3.session_token=vieja.firma"))
        .respond_with(
            ResponseTemplate::new(200)
                .append_header("set-cookie", "amplifygen3.session_token=nueva.firma; Path=/; HttpOnly")
                .set_body_json(json!({"token": "x"})),
        )
        .mount(&s)
        .await;
    Mock::given(method("GET"))
        .and(path("/auth/token"))
        .respond_with(ResponseTemplate::new(200).set_body_json(json!({"token": "eyJ.nuevo"})))
        .mount(&s)
        .await;
    let c = cliente(&s).await;
    let vieja = dominio::identidad::TokenSesion::parse("amplifygen3.session_token=vieja.firma").unwrap();
    let a = c.activar_doble_factor(&vieja, &dominio::identidad::Contrasena::parse("clave-muy-larga").unwrap()).await.unwrap();
    assert!(a.uri_totp.starts_with("otpauth://"));
    assert_eq!(a.codigos_respaldo.len(), 2);
    let nueva = c.confirmar_doble_factor(&vieja, &dominio::identidad::CodigoSegundoPaso::parse("654321").unwrap()).await.unwrap();
    assert_eq!(nueva.unwrap().sesion.revelar(), "amplifygen3.session_token=nueva.firma");
}
