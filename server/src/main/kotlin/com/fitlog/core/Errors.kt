package com.fitlog.core

import io.ktor.http.HttpStatusCode
import kotlinx.serialization.Serializable

enum class ErrorCode(val status: HttpStatusCode) {
    VALIDATION_FAILED(HttpStatusCode.BadRequest),
    UNAUTHENTICATED(HttpStatusCode.Unauthorized),
    FORBIDDEN(HttpStatusCode.Forbidden),
    NOT_FOUND(HttpStatusCode.NotFound),
    CONFLICT(HttpStatusCode.Conflict),
    RATE_LIMITED(HttpStatusCode.TooManyRequests),
    PARENT_MISSING(HttpStatusCode.Conflict),
    /** v0.3 가져오기: 해결 안 된 충돌 */
    CONFLICT_UNRESOLVED(HttpStatusCode.Conflict),
    /** v0.3 만료된 삭제 요청 결정 시도 */
    GONE(HttpStatusCode.Gone),
    /** v1.0 Play Integrity 실패(contracts/v1.0/security.md) */
    INTEGRITY_FAILED(HttpStatusCode.Forbidden),
    // ---- v2.0 트레이너 모드(contracts/v2.0/trainer.md)
    TRAINER_DISABLED(HttpStatusCode.Forbidden),
    TRAINER_SELF_ENABLE_OFF(HttpStatusCode.Forbidden),
    HAS_ACTIVE_MEMBERS(HttpStatusCode.Conflict),
    /** 연결이 없거나 끝난 회원(존재 여부를 숨기려고 404) */
    MEMBER_NOT_FOUND(HttpStatusCode.NotFound),
    BODY_NOT_SHARED(HttpStatusCode.Forbidden),
    NOT_ASSIGNED_BY_YOU(HttpStatusCode.Forbidden),
    INVITE_INVALID(HttpStatusCode.NotFound),
    INVITE_SELF(HttpStatusCode.Conflict),
    ALREADY_LINKED(HttpStatusCode.Conflict),
    TARGET_NOT_FOUND(HttpStatusCode.NotFound),
    // ---- v1.2 카카오 지도 장소 검색(contracts/v1.2/gym-map.md)
    PLACE_SEARCH_NOT_CONFIGURED(HttpStatusCode.ServiceUnavailable),
    PLACE_SEARCH_FAILED(HttpStatusCode.BadGateway),
    // ---- v1.2 종목 합치기(contracts/v1.2/gym-machine-stage5-merge.md)
    TYPE_MISMATCH(HttpStatusCode.BadRequest),
    SESSION_IN_PROGRESS(HttpStatusCode.Conflict),
}

/** 핸들러에서 던지면 StatusPages가 계약의 에러 형식으로 바꾼다 */
class ApiException(
    val code: ErrorCode,
    override val message: String,
    val field: String? = null,
    /** 프로그램 검증 등 여러 에러를 JSON 포인터 경로별로 줄 때 */
    val details: List<ErrorDetail>? = null,
) :
    RuntimeException(message)

fun validation(message: String, field: String? = null): Nothing =
    throw ApiException(ErrorCode.VALIDATION_FAILED, message, field)

fun notFound(message: String = "not found"): Nothing = throw ApiException(ErrorCode.NOT_FOUND, message)
fun forbidden(message: String = "forbidden"): Nothing = throw ApiException(ErrorCode.FORBIDDEN, message)
fun unauthenticated(message: String = "unauthenticated"): Nothing =
    throw ApiException(ErrorCode.UNAUTHENTICATED, message)

@Serializable
data class ErrorBody(
    val code: String,
    val message: String,
    val field: String? = null,
    val details: List<ErrorDetail>? = null,
)

/** path = JSON 포인터(예: /days/0/exercises/1/lift) */
@Serializable
data class ErrorDetail(val path: String, val message: String)

@Serializable
data class ErrorResponse(val error: ErrorBody)
