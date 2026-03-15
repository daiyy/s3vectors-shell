#!/usr/bin/env bash
# lib/api.sh - S3 Vectors API 调用封装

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

  # 获取区域和端点
  local region
  region=$(get_region)

  local endpoint
  endpoint=$(get_endpoint "$region")

  local url="${endpoint}${path}"

  print_verbose "Request: ${method} ${url}"

  # 获取 AWS 凭证
  local aws_access_key_id=""
  local aws_secret_access_key=""
  local aws_session_token=""

  # 优先使用环境变量
  if [[ -n "${AWS_ACCESS_KEY_ID:-}" && -n "${AWS_SECRET_ACCESS_KEY:-}" ]]; then
    aws_access_key_id="$AWS_ACCESS_KEY_ID"
    aws_secret_access_key="$AWS_SECRET_ACCESS_KEY"
    aws_session_token="${AWS_SESSION_TOKEN:-}"
  else
    # 从 AWS CLI 配置获取凭证
    local profile_args=()
    if [[ -n "${S3V_PROFILE:-}" ]]; then
      profile_args=(--profile "$S3V_PROFILE")
    fi

    aws_access_key_id=$(aws configure get aws_access_key_id "${profile_args[@]}" 2>/dev/null) || true
    aws_secret_access_key=$(aws configure get aws_secret_access_key "${profile_args[@]}" 2>/dev/null) || true
    aws_session_token=$(aws configure get aws_session_token "${profile_args[@]}" 2>/dev/null) || true
  fi

  if [[ -z "$aws_access_key_id" || -z "$aws_secret_access_key" ]]; then
    print_error "Authentication failed. Please configure AWS credentials using 'aws configure'."
    exit 2
  fi

  # 构建 curl 参数
  local curl_args=(
    --silent
    --show-error
    --write-out "\n%{http_code}"
    --request "$method"
    --aws-sigv4 "aws:amz:${region}:s3vectors"
    --user "${aws_access_key_id}:${aws_secret_access_key}"
    --header "Content-Type: application/json"
  )

  # 如果有 session token，添加到请求头
  if [[ -n "$aws_session_token" ]]; then
    curl_args+=(--header "x-amz-security-token: ${aws_session_token}")
  fi

  # 如果有请求体，添加到 curl 参数
  if [[ -n "$body" ]]; then
    curl_args+=(--data "$body")
  fi

  curl_args+=("$url")

  # 执行请求，捕获响应和状态码
  local response
  if ! response=$(curl "${curl_args[@]}" 2>&1); then
    print_error "Network error: Failed to connect to ${url}. Please check your network connection and endpoint configuration."
    exit 5
  fi

  # 分离响应体和 HTTP 状态码
  local http_code
  http_code=$(echo "$response" | tail -n1)
  local response_body
  response_body=$(echo "$response" | sed '$d')

  print_verbose "Response status: ${http_code}"

  # 处理 HTTP 状态码
  case "$http_code" in
    2[0-9][0-9])
      # 成功响应
      echo "$response_body"
      return 0
      ;;
    401|403)
      print_error "Authentication failed. Please check your AWS credentials and permissions."
      exit 2
      ;;
    404)
      # 资源不存在
      local error_message
      error_message=$(echo "$response_body" | jq -r '.message // .Message // .error // "Resource not found"' 2>/dev/null) || error_message="Resource not found"
      print_error "$error_message"
      exit 3
      ;;
    409)
      # 冲突（如维度不匹配）
      local error_message
      error_message=$(echo "$response_body" | jq -r '.message // .Message // .error // "Conflict"' 2>/dev/null) || error_message="Conflict"
      print_error "$error_message"
      exit 3
      ;;
    *)
      # 其他 API 错误
      local error_code=""
      local error_message=""
      error_code=$(echo "$response_body" | jq -r '.code // .Code // .error // "UnknownError"' 2>/dev/null) || error_code="UnknownError"
      error_message=$(echo "$response_body" | jq -r '.message // .Message // .error_description // "An API error occurred"' 2>/dev/null) || error_message="An API error occurred"
      print_error "API error (${error_code}): ${error_message} [HTTP ${http_code}]"
      exit 4
      ;;
  esac
}
