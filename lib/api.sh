#!/usr/bin/env bash
# lib/api.sh - S3 Vectors API 调用封装（手动 AWS SigV4 签名）

# _hmac_sha256(key_spec, data): HMAC-SHA256 辅助函数
# 使用 perl Digest::SHA 实现，密钥通过环境变量传递，避免在进程参数中暴露
_hmac_sha256() {
  local key_spec="$1"
  local data="$2"
  local key_type="${key_spec%%:*}"
  local key_value="${key_spec#*:}"
  if [[ "$key_type" == "hexkey" ]]; then
    echo -n "$data" | S3V_HMAC_KEY="$key_value" perl -MDigest::SHA=hmac_sha256_hex -e 'print hmac_sha256_hex(do { local $/; <STDIN> }, pack("H*", $ENV{S3V_HMAC_KEY}))'
  else
    echo -n "$data" | S3V_HMAC_KEY="$key_value" perl -MDigest::SHA=hmac_sha256_hex -e 'print hmac_sha256_hex(do { local $/; <STDIN> }, $ENV{S3V_HMAC_KEY})'
  fi
}

# _sha256(data): SHA256 哈希
_sha256() {
  printf '%s' "$1" | perl -MDigest::SHA=sha256_hex -e 'print sha256_hex(do { local $/; <STDIN> })'
}

# api_call(method, path, body): 封装 HTTP 请求到 S3 Vectors API
#   $1 - method: HTTP 方法 (GET/POST/PUT/DELETE)
#   $2 - path: API 路径 (e.g., /buckets, /buckets/{name}/indexes)
#   $3 - body: 请求体 JSON（可选）
# 输出: API 响应 JSON 到 stdout
# 退出码:
#   0 - 成功
#   2 - 认证失败
#   3 - 资源不存在 / 维度不匹配
#   4 - 其他 API 错误
#   5 - 网络错误
api_call() {
  local method="$1"
  local path="$2"
  local body="${3:-}"

  local region
  region=$(get_region)

  local endpoint
  endpoint=$(get_endpoint "$region")

  local url="${endpoint}${path}"
  local host
  host=$(echo "$endpoint" | sed 's|https://||')

  print_verbose "Request: ${method} ${url}"

  # 获取 AWS 凭证
  local aws_access_key_id=""
  local aws_secret_access_key=""
  local aws_session_token=""

  if [[ -n "${AWS_ACCESS_KEY_ID:-}" && -n "${AWS_SECRET_ACCESS_KEY:-}" ]]; then
    aws_access_key_id="$AWS_ACCESS_KEY_ID"
    aws_secret_access_key="$AWS_SECRET_ACCESS_KEY"
    aws_session_token="${AWS_SESSION_TOKEN:-}"
  else
    local profile_args=(--profile default)
    if [[ -n "${S3V_PROFILE:-}" ]]; then
      profile_args=(--profile "$S3V_PROFILE")
    fi

    aws_access_key_id=$(aws configure get aws_access_key_id "${profile_args[@]}" 2>/dev/null) || true
    aws_secret_access_key=$(aws configure get aws_secret_access_key "${profile_args[@]}" 2>/dev/null) || true
    aws_session_token=$(aws configure get aws_session_token "${profile_args[@]}" 2>/dev/null) || true
  fi

  if [[ -z "$aws_access_key_id" || -z "$aws_secret_access_key" ]]; then
    # Retreive IAM credentials from EC2 instance metadata by IMDSv2
    local TOKEN=""
    TOKEN=$(curl --connect-timeout 1 -X PUT "http://169.254.169.254/latest/api/token" -H "X-aws-ec2-metadata-token-ttl-seconds: 30" 2>/dev/null)
    if [[ -z "$TOKEN" ]]; then
      print_error "Authentication failed, Unable to get AWS credentials."
      exit 2
    fi
    local INSTANCE_PROFILE=$(curl --connect-timeout 1 -H "X-aws-ec2-metadata-token: $TOKEN" "http://169.254.169.254/latest/meta-data/iam/security-credentials/" 2>/dev/null)
    local INSTANCE_METADATA=$(curl --connect-timeout 1 -H "X-aws-ec2-metadata-token: $TOKEN" "http://169.254.169.254/latest/meta-data/iam/security-credentials/$INSTANCE_PROFILE" 2>/dev/null)
    aws_access_key_id=$(echo "$INSTANCE_METADATA" | jq -r '.AccessKeyId // empty')
    aws_secret_access_key=$(echo "$INSTANCE_METADATA" | jq -r '.SecretAccessKey // empty')
    aws_session_token=$(echo "$INSTANCE_METADATA" | jq -r '.Token // empty')
  fi

  if [[ -z "$aws_access_key_id" || -z "$aws_secret_access_key" ]]; then
    print_error "Authentication failed, Unable to get AWS credentials."
    exit 2
  fi

  # SigV4 签名
  local service="s3vectors"
  local date_time
  date_time=$(date -u +"%Y%m%dT%H%M%SZ")
  local date_stamp
  date_stamp=$(date -u +"%Y%m%d")

  local content_hash
  content_hash=$(_sha256 "$body")

  # 构建 signed headers 和 canonical headers
  local signed_headers="content-type;host;x-amz-content-sha256;x-amz-date"
  local canonical_headers=$(printf 'content-type:application/json\nhost:%s\nx-amz-content-sha256:%s\nx-amz-date:%s' "${host}" "${content_hash}" "${date_time}")

  if [[ -n "$aws_session_token" ]]; then
    signed_headers="${signed_headers};x-amz-security-token"
    canonical_headers=$(printf '%s\nx-amz-security-token:%s' "${canonical_headers}" "${aws_session_token}")
  fi

  # Canonical Request
  local canonical_request=$(printf '%s\n%s\n\n%s\n\n%s\n%s' "${method}" "${path}" "${canonical_headers}" "${signed_headers}" "${content_hash}")
  local canonical_request_hash=$(printf '%s' "${canonical_request}" | perl -MDigest::SHA=sha256_hex -e 'print sha256_hex(do { local $/; <STDIN> })')

  # String to Sign
  local credential_scope=$(printf '%s/%s/%s/aws4_request' "${date_stamp}" "${region}" "${service}")
  local string_to_sign=$(printf 'AWS4-HMAC-SHA256\n%s\n%s\n%s' "${date_time}" "${credential_scope}" "${canonical_request_hash}")

  # Signing Key
  local date_key
  date_key=$(_hmac_sha256 "key:AWS4${aws_secret_access_key}" "$date_stamp")
  local date_region_key
  date_region_key=$(_hmac_sha256 "hexkey:${date_key}" "$region")
  local date_region_service_key
  date_region_service_key=$(_hmac_sha256 "hexkey:${date_region_key}" "$service")
  local signing_key
  signing_key=$(_hmac_sha256 "hexkey:${date_region_service_key}" "aws4_request")

  # Signature
  local signature
  signature=$(_hmac_sha256 "hexkey:${signing_key}" "${string_to_sign}")

  local authorization="AWS4-HMAC-SHA256 Credential=${aws_access_key_id}/${credential_scope}, SignedHeaders=${signed_headers}, Signature=${signature}"

  # 构建 curl 参数（通过 write-out 同时提取 http_code 和 x-amz-request-id）
  local curl_args=(
    --silent
    --show-error
    --write-out $'\n%{http_code}\n%header{x-amz-request-id}'
    --request "$method"
    --header "Content-Type: application/json"
    --header "Host: ${host}"
    --header "x-amz-date: ${date_time}"
    --header "x-amz-content-sha256: ${content_hash}"
    --header "Authorization: ${authorization}"
  )

  if [[ -n "$aws_session_token" ]]; then
    curl_args+=(--header "x-amz-security-token: ${aws_session_token}")
  fi

  curl_args+=("$url")

  # 执行请求（通过 stdin 传递 body，避免在进程参数中暴露数据）
  local response
  if [[ -n "$body" ]]; then
    response=$(printf '%s' "$body" | curl "${curl_args[@]}" --data-binary @- 2>&1)
  else
    response=$(curl "${curl_args[@]}" 2>&1)
  fi
  if [[ $? -ne 0 ]]; then
    print_error "Network error: Failed to connect to ${url}. Please check your network connection and endpoint configuration."
    exit 5
  fi

  # 分离响应体、HTTP 状态码和 request-id
  local request_id
  request_id=$(echo "$response" | tail -n1)
  local http_code
  http_code=$(echo "$response" | tail -n2 | head -n1)
  local response_body
  response_body=$(echo "$response" | sed '$d' | sed '$d')

  print_verbose "Response status: ${http_code}"
  [[ -n "$request_id" ]] && print_verbose "Request ID: ${request_id}"

  case "$http_code" in
    2[0-9][0-9])
      echo "$response_body"
      return 0
      ;;
    401|403)
      print_error "Authentication failed. Please check your AWS credentials and permissions."
      [[ -n "$request_id" ]] && print_error "Request ID: ${request_id}"
      exit 2
      ;;
    404)
      local error_message
      error_message=$(echo "$response_body" | jq -r '.message // .Message // .error // "Resource not found"' 2>/dev/null) || error_message="Resource not found"
      print_error "$error_message"
      [[ -n "$request_id" ]] && print_error "Request ID: ${request_id}"
      exit 3
      ;;
    409)
      local error_message
      error_message=$(echo "$response_body" | jq -r '.message // .Message // .error // "Conflict"' 2>/dev/null) || error_message="Conflict"
      print_error "$error_message"
      [[ -n "$request_id" ]] && print_error "Request ID: ${request_id}"
      exit 3
      ;;
    *)
      local error_code=""
      local error_message=""
      error_code=$(echo "$response_body" | jq -r '.code // .Code // .error // "UnknownError"' 2>/dev/null) || error_code="UnknownError"
      error_message=$(echo "$response_body" | jq -r '.message // .Message // .error_description // "An API error occurred"' 2>/dev/null) || error_message="An API error occurred"
      print_error "API error (${error_code}): ${error_message} [HTTP ${http_code}]"
      [[ -n "$request_id" ]] && print_error "Request ID: ${request_id}"
      exit 4
      ;;
  esac
}
