use axum::{
    Json,
    body::{Body, Bytes, to_bytes},
    http::StatusCode,
    response::{IntoResponse, Response},
};
use http_body_util::LengthLimitError;
use serde_json::json;
use std::{error::Error, time::Duration};
use tokio::time::timeout;

/// Return the grouped JSON failure envelope. Only pass public, static messages.
pub fn error(status: StatusCode, message: &'static str) -> Response {
    (
        status,
        Json(json!({"result":{"message":format!("error-{message}")},"data":[],"meta":[]})),
    )
        .into_response()
}

/// Public outcomes of collecting a request body. Underlying stream errors stay private.
#[derive(Debug, Clone, Copy, Eq, PartialEq)]
pub enum BodyError {
    /// Total read deadline expired.
    Timeout,
    /// The byte limit was exceeded.
    TooLarge,
    /// The body stream failed.
    Invalid,
}

impl IntoResponse for BodyError {
    fn into_response(self) -> Response {
        match self {
            Self::Timeout => error(StatusCode::REQUEST_TIMEOUT, "Request body timed out"),
            Self::TooLarge => error(StatusCode::PAYLOAD_TOO_LARGE, "Request body too large"),
            Self::Invalid => error(StatusCode::BAD_REQUEST, "Invalid request body"),
        }
    }
}

/// Collect at most `max_bytes` across all frames within one total deadline.
/// A failed or timed-out read drops the stream, including any partial data.
pub async fn read_body(
    body: Body,
    max_bytes: usize,
    deadline: Duration,
) -> Result<Bytes, BodyError> {
    timeout(deadline, to_bytes(body, max_bytes))
        .await
        .map_err(|_| BodyError::Timeout)?
        .map_err(|e| {
            if e.source()
                .is_some_and(|cause| cause.is::<LengthLimitError>())
            {
                BodyError::TooLarge
            } else {
                BodyError::Invalid
            }
        })
}
