use axum::{
    body::{Body, Bytes, to_bytes},
    response::IntoResponse,
};
use futures_util::stream;
use jcore_server::{BodyError, read_body};
use serde_json::{Value, json};
use std::{io, time::Duration};
use tokio::time::{Instant, sleep};

const READ: Duration = Duration::from_secs(15);

#[tokio::test]
async fn limits_count_actual_bytes_across_frames() {
    let body = || Body::from_stream(stream::iter([Ok::<_, io::Error>("ab"), Ok("cde")]));
    assert_eq!(read_body(body(), 5, READ).await.unwrap(), "abcde");
    assert_eq!(read_body(body(), 4, READ).await, Err(BodyError::TooLarge));
    assert_eq!(read_body(Body::empty(), 0, READ).await.unwrap().len(), 0);
    assert_eq!(
        read_body(Body::from("x"), 0, READ).await,
        Err(BodyError::TooLarge)
    );
}

#[tokio::test(start_paused = true)]
async fn partial_progress_cannot_extend_the_deadline() {
    let (guard, dropped) = tokio::sync::oneshot::channel::<()>();
    let body = Body::from_stream(stream::unfold(guard, |guard| async move {
        sleep(Duration::from_secs(8)).await;
        Some((Ok::<_, io::Error>(Bytes::from_static(b"a")), guard))
    }));
    let start = Instant::now();
    assert_eq!(read_body(body, 64, READ).await, Err(BodyError::Timeout));
    assert_eq!(start.elapsed(), READ);
    assert!(dropped.await.is_err());
}

#[tokio::test]
async fn errors_keep_the_grouped_shape_without_stream_details() {
    let stream = stream::iter([Ok("a"), Err(io::Error::other("private diagnostic"))]);
    let failed = read_body(Body::from_stream(stream), 16, READ)
        .await
        .unwrap_err();
    for (failure, status, message) in [
        (failed, 400, "error-Invalid request body"),
        (BodyError::Timeout, 408, "error-Request body timed out"),
        (BodyError::TooLarge, 413, "error-Request body too large"),
    ] {
        let response = failure.into_response();
        assert_eq!(response.status().as_u16(), status);
        assert_eq!(response.headers()["content-type"], "application/json");
        let bytes = to_bytes(response.into_body(), 512).await.unwrap();
        assert_eq!(
            serde_json::from_slice::<Value>(&bytes).unwrap(),
            json!({"result":{"message":message},"data":[],"meta":[]})
        );
    }
}
