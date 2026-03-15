#!/usr/bin/env bash
# lib/auth.sh - AWS 认证与凭证管理

# check_credentials(): 检查 AWS 凭证是否可用
# 使用 aws sts get-caller-identity 验证凭证
# 支持 --profile 参数透传
# 失败时输出认证错误并 exit 2
check_credentials() {
  local aws_args=()
  if [[ -n "${S3V_PROFILE:-}" ]]; then
    aws_args+=(--profile "$S3V_PROFILE")
  fi

  print_verbose "Checking AWS credentials..."

  if ! aws sts get-caller-identity "${aws_args[@]}" >/dev/null 2>&1; then
    print_error "Authentication failed. Please configure AWS credentials using 'aws configure'."
    exit 2
  fi

  print_verbose "AWS credentials are valid."
}

# get_region(): 获取当前 AWS 区域
# 优先使用 S3V_REGION（用户通过 --region 指定），回退到 AWS CLI 默认区域
# 支持 --profile 参数透传
get_region() {
  # 优先使用用户通过 --region 指定的区域
  if [[ -n "${S3V_REGION:-}" ]]; then
    echo "$S3V_REGION"
    return 0
  fi

  # 回退到 AWS CLI 默认区域
  local aws_args=(configure get region)
  if [[ -n "${S3V_PROFILE:-}" ]]; then
    aws_args+=(--profile "$S3V_PROFILE")
  fi

  local region
  region=$(aws "${aws_args[@]}" 2>/dev/null) || true

  if [[ -n "$region" ]]; then
    echo "$region"
    return 0
  fi

  # 如果都没有配置，输出错误
  print_error "No AWS region configured. Use --region <region> or configure a default region with 'aws configure'."
  exit 2
}

# get_endpoint(region): 构造 S3 Vectors API 端点 URL
# 参数:
#   $1 - region: AWS 区域
get_endpoint() {
  local region="$1"
  echo "https://s3vectors.${region}.api.aws"
}
