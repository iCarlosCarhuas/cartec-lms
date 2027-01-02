//! Mi perfil y Ajustes (migración 25).

use async_trait::async_trait;
use serde_json::Value;

use aplicacion::puertos::{Contexto, OpCuenta, RepositorioCuenta};
use dominio::Resultado;

use crate::cliente::ClienteAmplify;

#[async_trait]
impl RepositorioCuenta for ClienteAmplify {
    async fn llamar(&self, ctx: &Contexto, op: OpCuenta, args: Value) -> Resultado<Value> {
        let v: Option<Value> = self.rpc(ctx, op.funcion(), args).await?;
        Ok(v.unwrap_or(Value::Null))
    }
}
