// DOCS: docs/development-standards.md
// DOCS: docs/core/api.md — update that file when you edit this one.

sealed class ApiResult<T> {
  const ApiResult();
}

final class ApiSuccess<T> extends ApiResult<T> {
  const ApiSuccess(this.data);
  final T data;
}

final class ApiValidationError<T> extends ApiResult<T> {
  const ApiValidationError(this.errors, {this.message, this.data});
  final Map<String, List<String>> errors;
  final String? message;

  /// Raw response body, preserved so machine-readable `code` fields
  /// (e.g. `CONFIRMATION_CODE_REQUIRED`) survive the 422 mapping.
  final dynamic data;
}

final class ApiBadRequest<T> extends ApiResult<T> {
  const ApiBadRequest(this.message, {this.data});
  final String message;
  final dynamic data;
}

final class ApiNetworkError<T> extends ApiResult<T> {
  const ApiNetworkError(this.message);
  final String message;
}

final class ApiUnauthorized<T> extends ApiResult<T> {
  const ApiUnauthorized([this.message]);
  final String? message;
}

final class ApiRateLimited<T> extends ApiResult<T> {
  const ApiRateLimited(this.message, {this.retryAfterSeconds});
  final String message;
  final int? retryAfterSeconds;
}

final class ApiConflict<T> extends ApiResult<T> {
  const ApiConflict(this.message, {this.data});
  final String message;
  final dynamic data;
}

final class ApiServerError<T> extends ApiResult<T> {
  const ApiServerError(this.message, {this.data});
  final String message;
  final dynamic data;
}

final class ApiNotFound<T> extends ApiResult<T> {
  const ApiNotFound(this.message);
  final String message;
}
